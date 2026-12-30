import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../state/app_state.dart';

/// 托盘由原生 runner 实现（windows/runner/tray_icon.cpp），
/// 这里接收托盘菜单指令并负责恢复窗口、退出程序。
class TrayService {
  TrayService._();

  static const _channel = MethodChannel('fanqie/tray');
  static bool _installed = false;

  static void init() {
    if (_installed) return;
    _installed = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'show') {
        await showWindow();
      } else if (call.method == 'quit') {
        await quit();
      }
      return null;
    });
  }

  /// 双击托盘图标或点击「显示主窗口」
  static Future<void> showWindow() async {
    await windowManager.show();
    if (await windowManager.isMinimized()) {
      await windowManager.restore();
    }
    await windowManager.focus();
  }

  /// 托盘菜单「退出程序」：先收尾引擎再关窗口
  static Future<void> quit() async {
    try {
      await AppState.instance.shutdown().timeout(
            const Duration(seconds: 3),
            onTimeout: () {},
          );
    } finally {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    }
  }
}
