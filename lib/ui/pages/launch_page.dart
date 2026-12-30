import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../app_shell.dart';
import '../theme.dart';

class LaunchPage extends StatefulWidget {
  const LaunchPage({super.key});

  @override
  State<LaunchPage> createState() => _LaunchPageState();
}

class _LaunchPageState extends State<LaunchPage> {
  bool _started = false;
  bool _autoAdvanced = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (_started) return;
      _started = true;
      await AppState.instance.init();
    });
  }

  /// 引擎就绪后自动判定登录态并推进：已登录直达选书，未登录直达登录页。只推一次。
  Future<void> _autoAdvance(AppState state) async {
    await state.loadLoginQr(silent: true);
    if (!mounted) return;
    NavController.instance.goTo(state.loggedIn ? 2 : 1);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;

    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        if (!_autoAdvanced && state.engineReady && !state.launching && state.engineError == null) {
          _autoAdvanced = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _autoAdvance(state);
          });
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(48, 44, 48, 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('笔墨不停', style: displayStyle(size: 44)),
              const SizedBox(height: 6),
              Row(
                children: [
                  Container(width: 54, height: 4, color: Palette.vermilion),
                  const SizedBox(width: 12),
                  Text(
                    '章节自达',
                    style: displayStyle(size: 20, color: Palette.vermilion, weight: FontWeight.w500),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const Text(
                '本地自动化批量上传番茄小说章节：手机扫码登录，逐章填写并立即发布，全程可见可控。',
                style: TextStyle(fontSize: 14, color: Palette.inkSoft, height: 1.7),
              ),
              const SizedBox(height: 32),
              if (state.launching || state.engineError != null) ...[
                _statusBanner(state),
                const SizedBox(height: 28),
              ],
              Text('使用流程', style: displayStyle(size: 19, weight: FontWeight.w600)),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Expanded(child: _FlowCard(num: '壹', title: '扫码登录', desc: '登录页内直接显示二维码，番茄作家助手 App 扫一扫即可')),
                  SizedBox(width: 14),
                  Expanded(child: _FlowCard(num: '贰', title: '选择作品', desc: '粘贴章节管理页链接，或从作品列表中选择目标书与分卷')),
                  SizedBox(width: 14),
                  Expanded(child: _FlowCard(num: '叁', title: '导入章节', desc: '一章一个 txt / md 文件，自动识别章号与标题')),
                  SizedBox(width: 14),
                  Expanded(child: _FlowCard(num: '肆', title: '逐章发布', desc: '自动填写、存草稿、检测、确认发布，并回后台核验状态')),
                ],
              ),
              const SizedBox(height: 36),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: state.engineReady && !state.launching
                      ? () => NavController.instance.goTo(state.loggedIn ? 2 : 1)
                      : null,
                  icon: const Icon(Icons.arrow_forward),
                  label: Text(!state.engineReady ? '等待引擎启动' : (state.loggedIn ? '进入选书' : '进入登录')),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _statusBanner(AppState state) {
    if (state.launching) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(
            children: const [
              SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)),
              SizedBox(width: 14),
              Text('正在启动本地引擎…', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      );
    }
    if (state.engineError != null) {
      return Card(
        color: const Color(0xFFFBEDEA),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.error_outline, color: Color(0xFFAE2E2E)),
                  SizedBox(width: 8),
                  Text('引擎启动失败', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFFAE2E2E))),
                ],
              ),
              const SizedBox(height: 10),
              SelectableText(state.engineError!, style: const TextStyle(fontSize: 13, color: Palette.inkSoft)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: state.restartEngine,
                icon: const Icon(Icons.refresh),
                label: const Text('重试启动'),
              ),
            ],
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

class _FlowCard extends StatelessWidget {
  const _FlowCard({required this.num, required this.title, required this.desc});

  final String num;
  final String title;
  final String desc;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              num,
              style: const TextStyle(
                fontSize: 22,
                color: Palette.vermilion,
                fontWeight: FontWeight.w700,
                fontFamilyFallback: kDisplayFallback,
              ),
            ),
            const SizedBox(height: 10),
            Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, letterSpacing: 0.5)),
            const SizedBox(height: 8),
            Text(desc, style: const TextStyle(fontSize: 12.5, color: Palette.inkSoft, height: 1.6)),
          ],
        ),
      ),
    );
  }
}
