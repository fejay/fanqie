import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_settings.dart';

class SettingsStore {
  static const _portKey = 'enginePort';
  static const _intervalKey = 'uploadIntervalMs';
  static const _retriesKey = 'uploadRetries';
  static const _dryRunKey = 'dryRun';
  static const _skipExistingKey = 'skipExisting';
  static const _useApiPublishKey = 'useApiPublish';
  static const _lastChapterDirKey = 'lastChapterDir';
  static const _autoStartKey = 'autoStartEnabled';

  Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    // 首次没有记录时默认开启自启；老用户若已在设置页切换过，尊重其持久化选择
    final storedAutoStart = prefs.getBool(_autoStartKey);
    final autoStartEnabled = storedAutoStart ?? true;
    return AppSettings(
      port: prefs.getInt(_portKey) ?? 7788,
      intervalMs: prefs.getInt(_intervalKey) ?? 5000,
      retries: prefs.getInt(_retriesKey) ?? 2,
      dryRun: prefs.getBool(_dryRunKey) ?? false,
      skipExisting: prefs.getBool(_skipExistingKey) ?? true,
      useApiPublish: prefs.getBool(_useApiPublishKey) ?? true,
      lastChapterDir: prefs.getString(_lastChapterDirKey) ?? '',
      autoStartEnabled: autoStartEnabled,
    );
  }

  Future<void> save(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_portKey, settings.port);
    await prefs.setInt(_intervalKey, settings.intervalMs);
    await prefs.setInt(_retriesKey, settings.retries);
    await prefs.setBool(_dryRunKey, settings.dryRun);
    await prefs.setBool(_skipExistingKey, settings.skipExisting);
    await prefs.setBool(_useApiPublishKey, settings.useApiPublish);
    await prefs.setString(_lastChapterDirKey, settings.lastChapterDir);
    await prefs.setBool(_autoStartKey, settings.autoStartEnabled);
  }
}
