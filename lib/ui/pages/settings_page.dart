import 'package:flutter/material.dart';

import '../../services/autostart.dart';
import '../../state/app_state.dart';
import '../app_shell.dart';
import '../theme.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _intervalController;
  late final TextEditingController _retriesController;
  late final TextEditingController _portController;
  late bool _dryRun;
  late bool _skipExisting;
  late bool _useApiPublish;

  /// null 表示正在读取状态，此时开关不可点；值 = 用户持久化的自启意图
  bool? _autoStart;

  @override
  void initState() {
    super.initState();
    final settings = AppState.instance.settings;
    _intervalController = TextEditingController(text: settings.intervalMs.toString());
    _retriesController = TextEditingController(text: settings.retries.toString());
    _portController = TextEditingController(text: settings.port.toString());
    _dryRun = settings.dryRun;
    _skipExisting = settings.skipExisting;
    _useApiPublish = settings.useApiPublish;
    _loadAutoStart();
  }

  Future<void> _loadAutoStart() async {
    // 展示用户存下来的意图；同时后台对齐一次实际快捷方式，被杀软删掉也能补回来
    final enabled = AppState.instance.settings.autoStartEnabled;
    if (mounted) setState(() => _autoStart = enabled);
    AutoStart.reconcile(enabled);
  }

  Future<void> _toggleAutoStart(bool value) async {
    setState(() => _autoStart = value);
    // 先记住意图：即使本次写文件失败，下次启动也会自愈重试，不会丢
    await AppState.instance.saveSettings(
      AppState.instance.settings.copyWith(autoStartEnabled: value),
    );
    try {
      final scope = await AutoStart.setEnabled(value);
      _toast(value ? '已开启开机自启（$scope）' : '已关闭开机自启');
    } catch (err) {
      if (!mounted) return;
      _toast('设置开机自启失败：$err');
    }
  }

  @override
  void dispose() {
    _intervalController.dispose();
    _retriesController.dispose();
    _portController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final interval = int.tryParse(_intervalController.text.trim());
    final retries = int.tryParse(_retriesController.text.trim());
    final port = int.tryParse(_portController.text.trim());
    if (interval == null || interval < 3000) {
      _toast('章节间隔不能小于 3000 毫秒');
      return;
    }
    if (retries == null || retries < 0 || retries > 5) {
      _toast('重试次数需在 0 ~ 5 之间');
      return;
    }
    if (port == null || port < 1024 || port > 65535) {
      _toast('端口需在 1024 ~ 65535 之间');
      return;
    }
    final next = AppState.instance.settings.copyWith(
      port: port,
      intervalMs: interval,
      retries: retries,
      dryRun: _dryRun,
      skipExisting: _skipExisting,
      useApiPublish: _useApiPublish,
    );
    await AppState.instance.saveSettings(next);
    if (mounted) _toast('设置已保存');
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _logout() async {
    final state = AppState.instance;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('将清除本机保存的登录状态并关闭浏览器窗口，下次使用需要重新扫码登录。\n\n已导入的章节列表会保留。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('退出登录')),
        ],
      ),
    );
    if (confirmed != true) return;
    final ok = await state.logout();
    if (!mounted) return;
    _toast(ok ? '已退出登录，请重新扫码' : state.loginHint);
    if (ok) NavController.instance.goTo(1);
  }

  Widget _accountCard() {
    final state = AppState.instance;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('账号', style: displayStyle(size: 17, weight: FontWeight.w600)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      state.loggedIn ? Icons.verified_user_outlined : Icons.person_off_outlined,
                      size: 18,
                      color: state.loggedIn ? Palette.success : Palette.inkSoft,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      state.loggedIn ? '已登录' : '未登录',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        state.loginHint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5, color: Palette.inkSoft),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: state.loggedIn ? _logout : null,
                  icon: const Icon(Icons.logout, size: 18),
                  label: const Text('退出登录'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(48, 44, 48, 40),
      children: [
        const PageHeading(title: '设置', subtitle: '上传节奏与本地引擎参数，保存后立即生效（端口需重启应用）。'),
        const SizedBox(height: 28),
        _accountCard(),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('启动', style: displayStyle(size: 17, weight: FontWeight.w600)),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('开机自动启动', style: TextStyle(fontSize: 14.5)),
                  subtitle: const Text(
                    '登录 Windows 后自动打开本工具；重复启动会复用已有窗口，不需要再次扫码',
                    style: TextStyle(fontSize: 12),
                  ),
                  value: _autoStart ?? false,
                  onChanged: _autoStart == null ? null : _toggleAutoStart,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('上传节奏', style: displayStyle(size: 17, weight: FontWeight.w600)),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _intervalController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '章节间隔（毫秒）',
                          helperText: '建议 5000 以上，最小 3000',
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: TextField(
                        controller: _retriesController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '失败重试次数',
                          helperText: '0 ~ 5，默认 2',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('接口直连上传（推荐）', style: TextStyle(fontSize: 14.5)),
                  subtitle: const Text('直接调用番茄后台发布接口，单章 1-2 秒；关闭后回退到逐页填写编辑器', style: TextStyle(fontSize: 12)),
                  value: _useApiPublish,
                  onChanged: (value) => setState(() => _useApiPublish = value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('安全模式（只填不发布）', style: TextStyle(fontSize: 14.5)),
                  subtitle: const Text('只执行首章：填入内容并停在最终发布弹窗，不点击确认发布', style: TextStyle(fontSize: 12)),
                  value: _dryRun,
                  onChanged: (value) => setState(() => _dryRun = value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('跳过已存在的章节', style: TextStyle(fontSize: 14.5)),
                  subtitle: const Text('章节管理页已有相同章号与标题时跳过', style: TextStyle(fontSize: 12)),
                  value: _skipExisting,
                  onChanged: (value) => setState(() => _skipExisting = value),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('引擎', style: displayStyle(size: 17, weight: FontWeight.w600)),
                const SizedBox(height: 16),
                TextField(
                  controller: _portController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '本地引擎端口',
                    helperText: '修改端口后需重启应用生效',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 28),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text('保存设置'),
          ),
        ),
      ],
    );
  }
}
