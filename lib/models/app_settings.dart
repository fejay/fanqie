class AppSettings {
  const AppSettings({
    this.port = 7788,
    this.intervalMs = 5000,
    this.retries = 2,
    this.dryRun = false,
    this.skipExisting = true,
    this.useApiPublish = true,
    this.lastChapterDir = '',
    this.autoStartEnabled = true,
  });

  final int port;
  final int intervalMs;
  final int retries;
  final bool dryRun;
  final bool skipExisting;

  /// 走番茄后台接口直连发布（快），关闭后回退到编辑器页面流程
  final bool useApiPublish;

  /// 上次导入章节时选择的文件目录，用于下次打开同目录
  final String lastChapterDir;

  /// 用户是否希望开机自启（意图）。实际是否生效由 AutoStart.reconcile 在启动时
  /// 对齐到启动文件夹快捷方式——把意图单独存下来，升级/被杀软清掉后能自愈。
  final bool autoStartEnabled;

  AppSettings copyWith({
    int? port,
    int? intervalMs,
    int? retries,
    bool? dryRun,
    bool? skipExisting,
    bool? useApiPublish,
    String? lastChapterDir,
    bool? autoStartEnabled,
  }) {
    return AppSettings(
      port: port ?? this.port,
      intervalMs: intervalMs ?? this.intervalMs,
      retries: retries ?? this.retries,
      dryRun: dryRun ?? this.dryRun,
      skipExisting: skipExisting ?? this.skipExisting,
      useApiPublish: useApiPublish ?? this.useApiPublish,
      lastChapterDir: lastChapterDir ?? this.lastChapterDir,
      autoStartEnabled: autoStartEnabled ?? this.autoStartEnabled,
    );
  }

  Map<String, dynamic> toJobOptions() {
    return {
      'intervalMs': intervalMs,
      'retries': retries,
      'dryRun': dryRun,
      'skipExisting': skipExisting,
      'useApiPublish': useApiPublish,
    };
  }
}
