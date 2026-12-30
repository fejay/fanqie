import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../app_shell.dart';
import '../theme.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  Timer? _qrTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = AppState.instance;
      // 停留本页期间持续自动检测登录态，扫码成功即自动推进，无需手动确认
      state.watchLogin();
      if (state.engineReady && !state.loggedIn && state.loginQr == null && state.loginQrError == null) {
        state.loadLoginQr();
      }
    });
    _qrTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      final state = AppState.instance;
      if (!mounted || state.loggedIn || !state.engineReady) return;
      state.loadLoginQr(silent: true);
    });
  }

  @override
  void dispose() {
    _qrTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;

    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        // 已登录则无需停留在登录页，直接进入选书
        if (state.loggedIn && NavController.instance.index == 1) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && NavController.instance.index == 1) {
              NavController.instance.goTo(2);
            }
          });
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(48, 44, 48, 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeading(
                title: '扫码登录',
                subtitle: '二维码直接显示在这里，用番茄小说或番茄作家助手 App 扫一扫即可；登录状态保存在本地，下次免扫。',
              ),
              const SizedBox(height: 32),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _qrPanel(state),
                  const SizedBox(width: 28),
                  Expanded(child: _guidePanel(state)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _qrPanel(AppState state) {
    return SizedBox(
      width: 320,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
          child: Column(
            children: [
              if (state.loggedIn)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Column(
                    children: [
                      const SealBox(text: '过', size: 64, fontSize: 30),
                      const SizedBox(height: 18),
                      Text('登录状态已就绪', style: displayStyle(size: 19, weight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      const Text('可以继续选择作品', style: TextStyle(fontSize: 13, color: Palette.inkSoft)),
                    ],
                  ),
                )
              else
                _qrContent(state),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  if (!state.loggedIn)
                    OutlinedButton.icon(
                      onPressed: state.loadLoginQr,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('刷新二维码'),
                    ),
                  if (!state.loggedIn)
                    TextButton(
                      onPressed: state.engineReady ? state.startBrowser : null,
                      child: const Text('打开浏览器窗口'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _qrContent(AppState state) {
    final bytes = _decodeDataUrl(state.loginQr);
    if (bytes != null) {
      return Column(
        children: [
          _QrFrame(child: Image.memory(bytes, width: 212, height: 212, gaplessPlayback: true, filterQuality: FilterQuality.none)),
          const SizedBox(height: 16),
          const Text('打开番茄小说 或 番茄作家助手 App 扫一扫', style: TextStyle(fontSize: 13, color: Palette.inkSoft)),
          const SizedBox(height: 4),
          Text(
            '二维码每 10 秒自动更新，失效时点「刷新二维码」',
            style: TextStyle(fontSize: 11.5, color: Palette.inkSoft.withValues(alpha: 0.7)),
          ),
        ],
      );
    }

    if (state.loginQrLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 56),
        child: Column(
          children: [
            SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 3)),
            SizedBox(height: 16),
            Text('正在获取二维码…', style: TextStyle(fontSize: 13.5, color: Palette.inkSoft)),
          ],
        ),
      );
    }

    final message = state.loginQrError ?? '尚未获取二维码';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          Icon(Icons.qr_code_2, size: 52, color: Palette.inkSoft.withValues(alpha: 0.4)),
          const SizedBox(height: 14),
          Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: Palette.inkSoft)),
          if (!state.engineReady) ...[
            const SizedBox(height: 6),
            Text('请等待引擎就绪后重试', style: TextStyle(fontSize: 11.5, color: Palette.inkSoft.withValues(alpha: 0.7))),
          ],
        ],
      ),
    );
  }

  Widget _guidePanel(AppState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(state.loggedIn ? Icons.verified_user : Icons.qr_code_2, color: state.loggedIn ? Palette.success : Palette.vermilion),
                    const SizedBox(width: 10),
                    Text(
                      state.loggedIn ? '登录成功' : '等待扫码登录',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(state.loginHint, style: const TextStyle(fontSize: 13, color: Palette.inkSoft, height: 1.6)),
                if (state.engineError != null) ...[
                  const SizedBox(height: 8),
                  Text(state.engineError!, style: const TextStyle(fontSize: 12, color: Color(0xFFAE2E2E))),
                ],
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
                Text('登录说明', style: displayStyle(size: 17, weight: FontWeight.w600)),
                const SizedBox(height: 12),
                const Text(
                  '1. 进入本页后，应用自动在后台打开番茄登录页并把二维码取到这里。\n'
                  '2. 用手机上的「番茄小说」或「番茄作家助手」App 扫一扫。\n'
                  '3. 登录成功后本页自动识别（每 2 秒刷新状态）。\n'
                  '4. 登录状态保存在本地，下次启动无需重复扫码。',
                  style: TextStyle(fontSize: 13.5, height: 1.8, color: Palette.ink),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: state.loggedIn ? () => NavController.instance.goTo(2) : null,
            icon: const Icon(Icons.arrow_forward),
            label: const Text('下一步：选择作品'),
          ),
        ),
      ],
    );
  }

  Uint8List? _decodeDataUrl(String? dataUrl) {
    if (dataUrl == null || dataUrl.isEmpty) return null;
    final comma = dataUrl.indexOf(',');
    final payload = comma >= 0 ? dataUrl.substring(comma + 1) : dataUrl;
    try {
      return base64Decode(payload);
    } catch (_) {
      return null;
    }
  }
}

/// 朱砂四角印章边框。
class _QrFrame extends StatelessWidget {
  const _QrFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    const corner = SizedBox(width: 18, height: 18);
    Widget mark(Alignment a) {
      return Align(
        alignment: a,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              top: a == Alignment.topLeft || a == Alignment.topRight ? const BorderSide(color: Palette.vermilion, width: 3) : BorderSide.none,
              bottom: a == Alignment.bottomLeft || a == Alignment.bottomRight ? const BorderSide(color: Palette.vermilion, width: 3) : BorderSide.none,
              left: a == Alignment.topLeft || a == Alignment.bottomLeft ? const BorderSide(color: Palette.vermilion, width: 3) : BorderSide.none,
              right: a == Alignment.topRight || a == Alignment.bottomRight ? const BorderSide(color: Palette.vermilion, width: 3) : BorderSide.none,
            ),
          ),
          child: corner,
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Palette.line),
      ),
      child: Stack(
        children: [
          Padding(padding: const EdgeInsets.all(6), child: child),
          mark(Alignment.topLeft),
          mark(Alignment.topRight),
          mark(Alignment.bottomLeft),
          mark(Alignment.bottomRight),
        ],
      ),
    );
  }
}
