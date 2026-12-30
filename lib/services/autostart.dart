// win32 / ffi 是 window_manager 的传递依赖，直接 import 可正常编译；
// 不提升为直接依赖，是为了避开 flutter pub add 在未开启开发者模式的机器上破坏插件符号链接。
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:ffi/ffi.dart' as ffi;
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart';

/// 开机自启：在 Windows「启动」文件夹放一个快捷方式，不写注册表 Run 项。
///
/// 设计要点（1.0.14 重写）：
/// 1. 运行时用 COM `IShellLink` 原生生成 .lnk，不依赖安装包模板，也不启动
///    powershell / reg 等外部进程——全程在本进程内完成，杀软误报面最小。
///    若 COM 失败（极端情况），回退到复制安装目录里的 `autostart.lnk` 模板。
/// 2. 若应用以管理员身份运行（甚至用的是另一个管理员账号），`%APPDATA%` 会
///    指向管理员的启动目录，日常用户登录后触发不到（1.0.12 注册表方案踩过的
///    坑）。因此写当前用户启动目录成功后，再尽力写一份到「所有用户」启动目录
///    （ProgramData\...\Startup），写不进去就忽略，覆盖跨账号提权场景。
/// 3. 每次操作都写诊断日志到 `%LOCALAPPDATA%\FanqieUploader\autostart.log`，
///    便于定位「开关开了但没自启」到底卡在哪一步。
class AutoStart {
  AutoStart._();

  static const _shortcutName = 'FanqieUploader.lnk';

  /// 当前用户的启动目录（%APPDATA%\...\Startup）
  static String? get _userStartupDir {
    final appData = Platform.environment['APPDATA'];
    if (appData == null || appData.isEmpty) return null;
    return p.join(appData, 'Microsoft', 'Windows', 'Start Menu', 'Programs', 'Startup');
  }

  /// 所有用户共用的启动目录（%ProgramData%\...\Startup），需要管理员权限才能写
  static String? get _commonStartupDir {
    final programData = Platform.environment['ProgramData'];
    if (programData == null || programData.isEmpty) return null;
    return p.join(programData, 'Microsoft', 'Windows', 'Start Menu', 'Programs', 'Startup');
  }

  /// 诊断日志路径：和引擎数据放一起，用户好找
  static String get _logPath {
    final base =
        Platform.environment['LOCALAPPDATA'] ?? Platform.environment['APPDATA'] ?? '.';
    return p.join(base, 'FanqieUploader', 'autostart.log');
  }

  static String get _targetPath => Platform.resolvedExecutable;
  static String get _workDir => p.dirname(Platform.resolvedExecutable);

  static void _log(String message) {
    try {
      final file = File(_logPath);
      file.parent.createSync(recursive: true);
      final ts = DateTime.now().toIso8601String();
      file.writeAsStringSync('$ts $message\n', mode: FileMode.append, flush: false);
    } catch (_) {
      // 日志写失败不影响主流程
    }
  }

  static bool _shortcutExists(String? dir) {
    if (dir == null || dir.isEmpty) return false;
    return File(p.join(dir, _shortcutName)).existsSync();
  }

  /// 自启是否已生效：当前用户或所有用户启动目录里存在快捷方式即算开启
  static Future<bool> isEnabled() async {
    if (!Platform.isWindows) return false;
    return _shortcutExists(_userStartupDir) || _shortcutExists(_commonStartupDir);
  }

  /// 让实际快捷方式与期望状态对齐。每次启动调用一次即可「自愈」：
  /// 杀软删掉快捷方式、或升级安装清空了旧机制，下次启动都会自动重建/清理。
  static Future<void> reconcile(bool enabled) async {
    if (!Platform.isWindows) return;
    try {
      final actual = await isEnabled();
      if (actual == enabled) {
        _log('reconcile: desired=$enabled, already match');
        return;
      }
      _log('reconcile: desired=$enabled but actual=$actual, fixing');
      await setEnabled(enabled, silent: true);
    } catch (err) {
      _log('reconcile failed: $err');
    }
  }

  /// 开启/关闭。开启成功返回作用域提示（给 UI 用），关闭返回 null。
  /// [silent] 为 true 时不抛异常（供启动自愈调用），失败只写日志。
  static Future<String?> setEnabled(bool enabled, {bool silent = false}) async {
    if (!Platform.isWindows) return null;

    final userDir = _userStartupDir;
    if (userDir == null) {
      _log('setEnabled: APPDATA env not found');
      if (silent) return null;
      throw Exception('找不到当前用户的启动目录');
    }

    final userShortcut = p.join(userDir, _shortcutName);
    final commonDir = _commonStartupDir;
    final commonShortcut = commonDir == null ? null : p.join(commonDir, _shortcutName);

    if (!enabled) {
      _deleteIfExists(userShortcut);
      if (commonShortcut != null) _deleteIfExists(commonShortcut);
      _log('setEnabled: disabled, shortcuts removed');
      return null;
    }

    // 1) 当前用户启动目录：必选
    Directory(userDir).createSync(recursive: true);
    final userOk = _createShortcut(userShortcut);
    if (!userOk) {
      _log('setEnabled: failed to create user shortcut at $userShortcut');
      if (silent) return null;
      throw Exception('创建开机自启快捷方式失败，详见 $_logPath');
    }

    // 2) 所有用户启动目录：尽力而为（跨账号提权兜底），失败忽略
    var commonOk = false;
    if (commonDir != null && commonShortcut != null) {
      try {
        Directory(commonDir).createSync(recursive: true);
        commonOk = _createShortcut(commonShortcut);
      } catch (err) {
        _log('setEnabled: common startup write skipped: $err');
      }
    }

    final scope = commonOk ? '当前用户 / 所有用户' : '当前用户';
    _log(
      'setEnabled: enabled scope=$scope | target=$_targetPath | workDir=$_workDir | '
      'userDir=$userDir | commonOk=$commonOk | '
      'APPDATA=${Platform.environment['APPDATA']} | '
      'ProgramData=${Platform.environment['ProgramData']}',
    );
    return scope;
  }

  static void _deleteIfExists(String path) {
    try {
      final file = File(path);
      if (file.existsSync()) file.deleteSync();
    } catch (err) {
      _log('delete failed for $path: $err');
    }
  }

  /// 生成 .lnk：优先 COM，失败回退到复制安装目录模板
  static bool _createShortcut(String outputPath) {
    try {
      _createShortcutViaCom(outputPath);
      final ok = File(outputPath).existsSync();
      _log('COM shortcut $outputPath -> ${ok ? 'ok' : 'file missing after save'}');
      return ok;
    } catch (err) {
      _log('COM shortcut failed ($outputPath): $err');
      return _copyTemplateFallback(outputPath);
    }
  }

  /// 用 IShellLink / IPersistFile 在本进程内生成快捷方式，不启动任何外部程序
  static void _createShortcutViaCom(String outputPath) {
    // 确保当前线程 COM 已初始化。Flutter 主线程通常已是 STA，重复调用会返回
    // S_FALSE（无害）；这里不调用 CoUninitialize，避免影响 Flutter 自己的引用计数。
    CoInitializeEx(COINIT_APARTMENTTHREADED);

    // CLSID_ShellLink = {00021401-0000-0000-C000-000000000046}
    final clsid = GUID('{00021401-0000-0000-C000-000000000046}').toNative();

    IShellLink? link;
    IPersistFile? persist;
    try {
      final l = CoCreateInstance<IShellLink>(clsid, null, CLSCTX_INPROC_SERVER);
      link = l;
      final pr = IPersistFile.from(l);
      persist = pr;
      ffi.using((arena) {
        l.setPath(arena.pcwstr(_targetPath));
        l.setWorkingDirectory(arena.pcwstr(_workDir));
        pr.save(arena.pcwstr(outputPath), true);
      });
    } finally {
      persist?.release();
      link?.release();
      free(clsid);
    }
  }

  /// COM 不可用时的兜底：复制安装目录里由安装包生成的 autostart.lnk 模板
  static bool _copyTemplateFallback(String outputPath) {
    final template = File(p.join(_workDir, 'autostart.lnk'));
    if (!template.existsSync()) {
      _log('fallback: template not found at ${template.path}');
      return false;
    }
    try {
      template.copySync(outputPath);
      final ok = File(outputPath).existsSync();
      _log('fallback copy $outputPath -> ${ok ? 'ok' : 'failed'}');
      return ok;
    } catch (err) {
      _log('fallback copy failed: $err');
      return false;
    }
  }
}
