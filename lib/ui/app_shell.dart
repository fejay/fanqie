import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../state/app_state.dart';
import 'pages/book_page.dart';
import 'pages/chapters_page.dart';
import 'pages/launch_page.dart';
import 'pages/login_page.dart';
import 'pages/settings_page.dart';
import 'pages/upload_page.dart';
import 'theme.dart';

/// 简单的页面导航控制器：左侧栏步骤切换。
class NavController extends ChangeNotifier {
  NavController._();
  static final NavController instance = NavController._();

  int _index = 0;
  int get index => _index;

  /// 选书/章节/发布属于登录后才可用的步骤：未登录时统一拦到登录页。
  void goTo(int index) {
    if (index >= 2 && index <= 4 && !AppState.instance.loggedIn) {
      index = 1;
    }
    if (index == _index) return;
    _index = index;
    notifyListeners();
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WindowListener {
  static const _pages = [
    LaunchPage(),
    LoginPage(),
    BookPage(),
    ChaptersPage(),
    UploadPage(),
    SettingsPage(),
  ];

  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _applyWindowChrome();
  }

  Future<void> _applyWindowChrome() async {
    await windowManager.setPreventClose(true);
    _isMaximized = await windowManager.isMaximized();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  // 关闭窗口不退出程序：隐藏到托盘，引擎继续待命；真正退出走托盘菜单
  @override
  Future<void> onWindowClose() async {
    await windowManager.hide();
  }

  @override
  void onWindowMaximize() {
    setState(() => _isMaximized = true);
  }

  @override
  void onWindowUnmaximize() {
    setState(() => _isMaximized = false);
  }

  void _toggleMaximize() {
    windowManager.isMaximized().then((maxed) {
      if (maxed) {
        windowManager.unmaximize();
      } else {
        windowManager.maximize();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: NavController.instance,
        builder: (context, _) {
          return Row(
            children: [
              // 左侧通栏：侧栏一路到顶，头部印章区承担标题栏拖拽
              _Sidebar(
                index: NavController.instance.index,
                onToggleMaximize: _toggleMaximize,
                onSelect: NavController.instance.goTo,
              ),
              Expanded(
                child: Column(
                  children: [
                    // 右侧顶部只留窗口键条，与侧栏同色，浑然一体
                    _TitleBar(
                      isMaximized: _isMaximized,
                      onMinimize: () => windowManager.minimize(),
                      onToggleMaximize: _toggleMaximize,
                      onClose: () => windowManager.close(),
                    ),
                    Expanded(
                      child: IndexedStack(index: NavController.instance.index, children: _pages),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 右侧顶部窗口键条：整条可拖拽移动、双击最大化。
class _TitleBar extends StatelessWidget {
  const _TitleBar({
    required this.isMaximized,
    required this.onMinimize,
    required this.onToggleMaximize,
    required this.onClose,
  });

  final bool isMaximized;
  final VoidCallback onMinimize;
  final VoidCallback onToggleMaximize;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      decoration: const BoxDecoration(
        color: Palette.sidebar,
        border: Border(bottom: BorderSide(color: Palette.sidebarLine)),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onDoubleTap: onToggleMaximize,
              child: DragToMoveArea(child: Container(color: Colors.transparent)),
            ),
          ),
          // 引擎状态灯
          ListenableBuilder(
            listenable: AppState.instance,
            builder: (context, _) {
              final state = AppState.instance;
              final Color color;
              final String label;
              if (state.launching) {
                color = Palette.gold;
                label = '引擎启动中…';
              } else if (state.engineError != null) {
                color = const Color(0xFFAE2E2E);
                label = '引擎异常';
              } else if (state.engineReady) {
                color = Palette.success;
                label = '引擎就绪 · 端口 ${state.settings.port}';
              } else {
                color = Palette.sidebarText;
                label = '引擎等待启动';
              }
              return Padding(
                padding: const EdgeInsets.only(right: 14),
                child: StatusDot(color: color, label: label, textColor: Palette.sidebarText),
              );
            },
          ),
          _WinButton(icon: Icons.horizontal_rule, size: 17, onTap: onMinimize),
          _WinButton(
            icon: isMaximized ? Icons.copy_outlined : Icons.crop_square,
            size: isMaximized ? 13 : 14,
            onTap: onToggleMaximize,
          ),
          _WinButton(icon: Icons.close, size: 17, onTap: onClose, danger: true),
        ],
      ),
    );
  }
}

class _WinButton extends StatelessWidget {
  const _WinButton({required this.icon, required this.size, required this.onTap, this.danger = false});

  final IconData icon;
  final double size;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        hoverColor: danger ? const Color(0xFFC0392B) : Palette.sidebarActive,
        highlightColor: danger ? const Color(0xFFC0392B) : Palette.sidebarActive,
        child: SizedBox(
          width: 46,
          height: 40,
          child: Icon(icon, size: size, color: Palette.sidebarText),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.index, required this.onSelect, required this.onToggleMaximize});

  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback onToggleMaximize;

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    return Container(
      width: 232,
      decoration: const BoxDecoration(
        color: Palette.sidebar,
        border: Border(right: BorderSide(color: Palette.sidebarLine)),
      ),
      child: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final steps = [
            _Step(icon: Icons.home_outlined, label: '首页', num: '〇', page: 0, enabled: true),
            _Step(icon: Icons.menu_book_outlined, label: '选择作品', num: '壹', page: 2, enabled: true),
            _Step(icon: Icons.article_outlined, label: '导入章节', num: '贰', page: 3, enabled: state.book != null),
            _Step(icon: Icons.rocket_launch_outlined, label: '发布进度', num: '叁', page: 4, enabled: state.chapters.isNotEmpty),
          ];

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 头部印章区：即标题栏，可拖拽移动窗口、双击最大化
              GestureDetector(
                onDoubleTap: onToggleMaximize,
                child: DragToMoveArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
                    child: Row(
                      children: [
                        const SealBox(text: '番', size: 40, fontSize: 21),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('番茄上传', style: displayStyle(size: 20, color: Colors.white)),
                              const SizedBox(height: 3),
                              const Text(
                                '章节批量发布工具',
                                style: TextStyle(fontSize: 11, color: Palette.sidebarText, letterSpacing: 1.5),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const Divider(color: Palette.sidebarLine, height: 1),
              const SizedBox(height: 14),
              for (final step in steps) _navTile(step),
              const Spacer(),
              const Divider(color: Palette.sidebarLine, height: 1),
              _navTile(_Step(icon: Icons.settings_outlined, label: '设置', num: '', page: 5, enabled: true, compact: true)),
              const SizedBox(height: 4),
            ],
          );
        },
      ),
    );
  }

  Widget _navTile(_Step step) {
    final active = step.page == index;
    final textColor = !step.enabled
        ? Palette.sidebarText.withValues(alpha: 0.35)
        : active
            ? Colors.white
            : Palette.sidebarText;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: active ? Palette.sidebarActive : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: step.enabled ? () => onSelect(step.page) : null,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: step.compact ? 8 : 12),
            decoration: BoxDecoration(
              border: active ? const Border(left: BorderSide(color: Palette.vermilion, width: 3)) : null,
            ),
            child: Row(
              children: [
                if (step.num.isNotEmpty)
                  SizedBox(
                    width: 26,
                    child: Text(
                      step.num,
                      style: TextStyle(
                        fontSize: 14,
                        color: active ? Palette.vermilion : textColor.withValues(alpha: 0.7),
                        fontWeight: FontWeight.w700,
                        fontFamilyFallback: kDisplayFallback,
                      ),
                    ),
                  )
                else
                  SizedBox(width: 26, child: Icon(step.icon, size: 17, color: textColor)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    step.label,
                    style: TextStyle(fontSize: 14, color: textColor, letterSpacing: 1, fontWeight: active ? FontWeight.w600 : FontWeight.w400),
                  ),
                ),
                if (active) const Icon(Icons.chevron_right, size: 16, color: Palette.vermilion),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Step {
  _Step({required this.icon, required this.label, required this.num, required this.page, required this.enabled, this.compact = false});
  final IconData icon;
  final String label;
  final String num;
  final int page;
  final bool enabled;
  final bool compact;
}
