import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_settings.dart';
import '../models/book.dart';
import '../models/chapter.dart';
import '../models/job_event.dart';
import '../services/autostart.dart';
import '../services/engine_client.dart';
import '../services/engine_process.dart';
import '../services/settings_store.dart';

class AppState extends ChangeNotifier {
  AppState._();

  static final AppState instance = AppState._();

  final SettingsStore _settingsStore = SettingsStore();

  AppSettings settings = const AppSettings();
  EngineProcess? _engine;
  EngineClient? _client;
  Timer? _loginTimer;
  StreamSubscription<JobEvent>? _eventSub;

  bool launching = false;
  bool engineReady = false;
  String? engineError;

  bool browserRunning = false;
  bool loggedIn = false;
  String loginHint = '浏览器尚未启动';
  String? loginQr;
  bool loginQrLoading = false;
  String? loginQrError;

  Book? book;
  List<Book> books = const [];
  List<String> volumes = const [];
  String? activeVolume;
  String? selectedVolume;
  String? volumeError;
  bool volumeBusy = false;
  bool chapterClearBusy = false;
  String? bookError;

  List<Chapter> chapters = const [];
  // 发布进度页展示的是任务启动时的快照，避免导入页剔除成功章节后行列错位
  List<Chapter> jobChapters = const [];
  String? chapterError;

  bool jobActive = false;
  String jobState = 'idle';
  int jobTotal = 0;
  int jobIndex = -1;
  String currentLabel = '';
  final Map<int, JobEvent> chapterResults = {};
  final List<String> logs = [];
  JobEvent? jobSummary;
  String? jobError;

  Future<void> init() async {
    settings = await _settingsStore.load();
    // 按用户持久化的意图对齐开机自启快捷方式：升级安装/被杀软清理后能自愈
    await AutoStart.reconcile(settings.autoStartEnabled);
    await startEngine();
  }

  Future<void> startEngine() async {
    launching = true;
    engineError = null;
    notifyListeners();
    try {
      final engine = EngineProcess(port: settings.port);
      await engine.ensureStarted();
      final client = EngineClient(baseUrl: engine.baseUrl);
      _engine = engine;
      _client = client;
      engineReady = true;
      await _refreshLogin();
      if (browserRunning) _startLoginPolling();
    } catch (err) {
      engineReady = false;
      engineError = _cleanError(err);
    } finally {
      launching = false;
      notifyListeners();
    }
  }

  Future<void> restartEngine() async {
    _loginTimer?.cancel();
    await _closeEventStream();
    _client?.dispose();
    _client = null;
    await _engine?.stop();
    _engine = null;
    await startEngine();
  }

  Future<void> startBrowser() async {
    final client = _client;
    if (client == null) {
      engineError = '引擎尚未就绪';
      notifyListeners();
      return;
    }
    try {
      final result = await client.postJson('/api/browser/start');
      browserRunning = true;
      loggedIn = (result['loggedIn'] as bool?) ?? false;
      loginHint = loggedIn ? '已登录' : '浏览器已打开，请使用番茄作家助手 App 扫码登录';
      _startLoginPolling();
    } catch (err) {
      engineError = _cleanError(err);
    }
    notifyListeners();
  }

  void _startLoginPolling() {
    _loginTimer?.cancel();
    _loginTimer = Timer.periodic(const Duration(seconds: 2), (_) => _refreshLogin());
  }

  Future<void> refreshLogin() async {
    await _refreshLogin();
    notifyListeners();
  }

  /// 登录页驻留期间持续检测登录态：登录成功后自动停止轮询，无需用户手动确认
  void watchLogin() {
    if (!loggedIn) _startLoginPolling();
  }

  Future<void> _refreshLogin() async {
    final client = _client;
    if (client == null) return;
    try {
      final status = await client.getJson('/api/login/status');
      browserRunning = (status['running'] as bool?) ?? false;
      loggedIn = (status['loggedIn'] as bool?) ?? false;
      loginHint = (status['hint'] ?? '').toString();
      if (loggedIn) _loginTimer?.cancel();
    } catch (_) {
      // 轮询失败保持原状态
    }
  }

  /// 退出登录：让引擎清空登录凭据并关闭浏览器，桌面端同步回到未登录状态
  Future<bool> logout() async {
    final client = _client;
    if (client == null) {
      loginHint = '引擎尚未就绪，无法退出登录';
      notifyListeners();
      return false;
    }
    _loginTimer?.cancel();
    if (jobActive) {
      try {
        await client.postJson('/api/job/stop');
      } catch (_) {
        // 停止失败不阻塞退出流程
      }
      jobActive = false;
      jobState = 'idle';
    }
    try {
      await client.postJson('/api/logout');
    } catch (err) {
      loginHint = '退出登录失败：${_cleanError(err)}';
      notifyListeners();
      return false;
    }
    loggedIn = false;
    browserRunning = false;
    loginHint = '已退出登录，请重新扫码';
    loginQr = null;
    loginQrError = null;
    book = null;
    books = const [];
    volumes = const [];
    activeVolume = null;
    selectedVolume = null;
    volumeError = null;
    bookError = null;
    notifyListeners();
    return true;
  }

  Future<void> loadLoginQr({bool silent = false}) async {
    final client = _client;
    if (client == null) {
      loginQrError = '引擎尚未就绪';
      notifyListeners();
      return;
    }
    if (!silent) {
      loginQrLoading = true;
      loginQrError = null;
      notifyListeners();
    }
    try {
      final result = await client.getJson('/api/login/qr');
      final logged = (result['loggedIn'] as bool?) ?? false;
      final available = (result['available'] as bool?) ?? false;
      if (logged) {
        loggedIn = true;
        loginHint = '已登录';
        loginQr = null;
        loginQrError = null;
        _loginTimer?.cancel();
      } else if (available) {
        browserRunning = true;
        loginQr = (result['image'] ?? '').toString();
        loginHint = (result['hint'] ?? loginHint).toString();
        loginQrError = null;
        if (_loginTimer == null || !_loginTimer!.isActive) _startLoginPolling();
      } else {
        loginQrError = (result['hint'] ?? '未获取到二维码').toString();
      }
    } catch (err) {
      loginQrError = _cleanError(err);
    } finally {
      loginQrLoading = false;
      notifyListeners();
    }
  }

  Future<void> resolveBook(String url) async {
    final client = _client;
    if (client == null) return;
    try {
      final result = await client.postJson('/api/books/resolve', {'url': url});
      book = Book(
        bookId: (result['bookId'] ?? '').toString(),
        title: (result['bookName'] ?? '').toString(),
      );
      bookError = null;
      volumes = const [];
      activeVolume = null;
      selectedVolume = null;
      volumeError = null;
      notifyListeners();
      await loadVolumes();
    } catch (err) {
      bookError = _cleanError(err);
      notifyListeners();
    }
  }

  Future<void> loadBooks() async {
    final client = _client;
    if (client == null) return;
    try {
      final result = await client.getJson('/api/books');
      final list = ((result['books'] as List?) ?? const [])
          .whereType<Map>()
          .map((item) => Book.fromJson(item.cast<String, dynamic>()))
          .where((item) => item.bookId.isNotEmpty)
          .toList();
      books = list;
      bookError = null;
    } catch (err) {
      bookError = _cleanError(err);
    }
    notifyListeners();
  }

  Future<void> selectBook(Book selected) async {
    book = selected;
    volumes = const [];
    activeVolume = null;
    selectedVolume = null;
    volumeError = null;
    notifyListeners();
    await loadVolumes();
  }

  Future<void> loadVolumes() async {
    final client = _client;
    final current = book;
    if (client == null || current == null) return;
    try {
      final result = await client.postJson('/api/volumes', {'bookId': current.bookId});
      volumes = ((result['volumes'] as List?) ?? const []).map((e) => e.toString()).toList();
      activeVolume = (result['active'] ?? '').toString();
      volumeError = null;
    } catch (err) {
      volumeError = _cleanError(err);
    }
    notifyListeners();
  }

  void setSelectedVolume(String? volume) {
    selectedVolume = volume;
    notifyListeners();
  }

  /// 新建分卷（卷号由番茄自动递增，这里只传卷名），返回错误信息，null 表示成功
  Future<String?> createVolume(String name) async {
    final client = _client;
    final current = book;
    if (client == null || current == null) return '请先选择作品';
    volumeBusy = true;
    notifyListeners();
    String? error;
    try {
      final result = await client.postJson('/api/volumes/create', {
        'bookId': current.bookId,
        'name': name,
      });
      volumes = ((result['volumes'] as List?) ?? const []).map((e) => e.toString()).toList();
      activeVolume = (result['active'] ?? '').toString();
      final matched = volumes.firstWhere((v) => v.contains(name), orElse: () => '');
      if (matched.isNotEmpty) selectedVolume = matched;
      volumeError = null;
    } catch (err) {
      error = _cleanError(err);
      volumeError = error;
    } finally {
      volumeBusy = false;
      notifyListeners();
    }
    return error;
  }

  /// 删除作品全部章节（不可恢复），返回错误信息，null 表示成功
  Future<String?> clearAllChapters() async {
    final client = _client;
    final current = book;
    if (client == null || current == null) return '请先选择作品';
    chapterClearBusy = true;
    notifyListeners();
    String? error;
    try {
      // 逐章删除耗时较长，超时放宽到 15 分钟
      await client.postJson(
        '/api/chapters/delete-all',
        {'bookId': current.bookId},
        const Duration(minutes: 15),
      );
    } catch (err) {
      error = _cleanError(err);
    } finally {
      chapterClearBusy = false;
      notifyListeners();
    }
    return error;
  }

  /// 删除分卷（引擎只允许删除空分卷），返回错误信息，null 表示成功
  Future<String?> deleteVolume(String volumeName) async {
    final client = _client;
    final current = book;
    if (client == null || current == null) return '请先选择作品';
    volumeBusy = true;
    notifyListeners();
    String? error;
    try {
      final result = await client.postJson('/api/volumes/delete', {
        'bookId': current.bookId,
        'volume': volumeName,
      });
      volumes = ((result['volumes'] as List?) ?? const []).map((e) => e.toString()).toList();
      activeVolume = (result['active'] ?? '').toString();
      if (selectedVolume == volumeName) selectedVolume = null;
      volumeError = null;
    } catch (err) {
      error = _cleanError(err);
      volumeError = error;
    } finally {
      volumeBusy = false;
      notifyListeners();
    }
    return error;
  }

  Future<void> parseChapters(List<String> paths) async {
    final client = _client;
    if (client == null) return;
    try {
      final result = await client.postJson('/api/chapters/parse', {'files': paths});
      final list = ((result['chapters'] as List?) ?? const [])
          .whereType<Map>()
          .map((item) => Chapter.fromJson(item.cast<String, dynamic>()))
          .toList();
      chapters = list;
      chapterError = null;
    } catch (err) {
      chapterError = _cleanError(err);
    }
    notifyListeners();
  }

  void updateChapterSerial(int index, int serial) {
    if (index < 0 || index >= chapters.length) return;
    final updated = List<Chapter>.from(chapters);
    updated[index] = updated[index].copyWith(serial: serial);
    chapters = updated;
    notifyListeners();
  }

  void updateChapterTitle(int index, String title) {
    if (index < 0 || index >= chapters.length) return;
    final updated = List<Chapter>.from(chapters);
    updated[index] = updated[index].copyWith(title: title);
    chapters = updated;
    notifyListeners();
  }

  void removeChapter(int index) {
    if (index < 0 || index >= chapters.length) return;
    final updated = List<Chapter>.from(chapters)..removeAt(index);
    chapters = updated;
    notifyListeners();
  }

  void moveChapter(int index, int delta) {
    final target = index + delta;
    if (index < 0 || index >= chapters.length || target < 0 || target >= chapters.length) return;
    final updated = List<Chapter>.from(chapters);
    final item = updated.removeAt(index);
    updated.insert(target, item);
    chapters = updated;
    notifyListeners();
  }

  void clearChapters() {
    chapters = const [];
    chapterError = null;
    notifyListeners();
  }

  Future<bool> startJob() async {
    final client = _client;
    final current = book;
    if (client == null || current == null || chapters.isEmpty) return false;

    jobError = null;
    jobSummary = null;
    chapterResults.clear();
    logs.clear();
    jobActive = true;
    jobState = 'running';
    jobChapters = List<Chapter>.from(chapters);
    jobTotal = chapters.length;
    jobIndex = -1;
    currentLabel = '';
    notifyListeners();

    await _closeEventStream();
    _eventSub = client.jobEvents().listen(
      _handleEvent,
      onError: (Object err) {
        _handleEngineLost('事件流断开：$err');
      },
      onDone: () {
        // 引擎进程消失时 SSE 会安静地结束，此时若任务还在转圈必须立刻收尾
        if (jobActive) _handleEngineLost('与引擎的连接已断开');
      },
    );

    try {
      await client.postJson('/api/job/start', {
        'bookId': current.bookId,
        'volume': selectedVolume ?? '',
        'chapters': chapters.map((item) => item.toJobJson()).toList(),
        'options': settings.toJobOptions(),
      });
      return true;
    } catch (err) {
      jobError = _cleanError(err);
      jobActive = false;
      jobState = 'error';
      notifyListeners();
      return false;
    }
  }

  /// 引擎进程失联（崩溃/被杀）时收尾：任务标记异常，避免发布页一直转圈
  void _handleEngineLost(String reason) {
    logs.add('引擎连接中断：$reason');
    engineReady = false;
    if (jobActive) {
      jobActive = false;
      jobState = 'error';
      jobError = '引擎连接中断，任务已中止。请到番茄作家后台核对实际发布情况后，重启应用再试。';
    }
    notifyListeners();
  }

  void _handleEvent(JobEvent event) {
    switch (event.type) {
      case 'job-start':
        jobActive = true;
        jobState = 'running';
        jobTotal = event.total ?? chapters.length;
        logs.add('任务开始：共 ${event.total} 章');
        break;
      case 'chapter-start':
        jobIndex = event.index ?? -1;
        currentLabel = '第${event.serial}章 ${event.title}';
        break;
      case 'chapter-published':
      case 'chapter-filled':
      case 'chapter-failed':
        final index = event.index;
        if (index != null) chapterResults[index] = event;
        break;
      case 'job-state':
        jobState = event.state;
        if (jobState == 'done' || jobState == 'stopped' || jobState == 'error') {
          jobActive = false;
        }
        break;
      case 'job-done':
        jobActive = false;
        jobState = event.state;
        jobSummary = event;
        logs.add('任务结束：成功 ${event.data['successCount']}，失败 ${event.data['failCount']}，跳过 ${event.data['skipCount']}');
        _prunePublishedChapters();
        break;
      case 'job-snapshot':
        if ((event.data['active'] as bool?) ?? false) {
          jobActive = true;
          jobState = event.state;
          jobTotal = (event.data['total'] as num?)?.toInt() ?? jobTotal;
        }
        break;
      case 'log':
        logs.add(event.message);
        break;
      default:
        break;
    }

    if (logs.length > 500) {
      logs.removeRange(0, logs.length - 500);
    }
    notifyListeners();
  }

  /// 任务结束后把已发布成功（含已存在跳过）的章节从导入清单里移除，
  /// 剩下的失败章节可直接再导入/重发，不必逐行手动删
  void _prunePublishedChapters() {
    final finished = <int>{};
    chapterResults.forEach((index, event) {
      if (event.type != 'chapter-published') return;
      // 仅提交但未核验成功的章节先留着，等人工确认
      if (event.status == 'submitted-unverified') return;
      finished.add(index);
    });
    if (finished.isEmpty) return;

    final kept = <Chapter>[];
    for (var i = 0; i < chapters.length; i += 1) {
      if (!finished.contains(i)) kept.add(chapters[i]);
    }
    chapters = kept;
  }

  Future<void> pauseJob() async {
    try {
      await _client?.postJson('/api/job/pause');
    } catch (err) {
      jobError = _cleanError(err);
    }
    notifyListeners();
  }

  Future<void> resumeJob() async {
    try {
      await _client?.postJson('/api/job/resume');
    } catch (err) {
      jobError = _cleanError(err);
    }
    notifyListeners();
  }

  Future<void> stopJob() async {
    try {
      await _client?.postJson('/api/job/stop');
    } catch (err) {
      jobError = _cleanError(err);
    }
    notifyListeners();
  }

  Future<void> saveSettings(AppSettings value) async {
    settings = value;
    await _settingsStore.save(value);
    notifyListeners();
  }

  String _cleanError(Object error) {
    if (error is EngineException) return error.message;
    final text = error.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  Future<void> shutdown() async {
    _loginTimer?.cancel();
    // 先强制断开底层连接（SSE 立即终止），再取消订阅——顺序反了 cancel 会等流退出
    _client?.dispose();
    _client = null;
    await _eventSub?.cancel();
    await _engine?.stop();
    _engine = null;
  }

  /// 关闭当前事件流：先强制断开 SSE 连接再 cancel 订阅，避免 cancel 永久挂起；
  /// 同时摘掉 onError/onDone，防止强制断开误触发引擎失联收尾
  Future<void> _closeEventStream() async {
    final oldSub = _eventSub;
    _eventSub = null;
    if (oldSub != null) {
      oldSub.onError(null);
      oldSub.onDone(null);
      await _client?.closeEvents();
      await oldSub.cancel();
    }
  }
}
