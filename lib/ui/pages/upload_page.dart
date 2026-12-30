import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/chapter.dart';
import '../../state/app_state.dart';
import '../app_shell.dart';
import '../theme.dart';

class UploadPage extends StatefulWidget {
  const UploadPage({super.key});

  @override
  State<UploadPage> createState() => _UploadPageState();
}

class _UploadPageState extends State<UploadPage> with SingleTickerProviderStateMixin {
  final ScrollController _logScroll = ScrollController();
  int _lastLogCount = 0;
  bool _logExpanded = false;
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    _logScroll.dispose();
    super.dispose();
  }

  void _scrollLogToEnd(int count) {
    if (count == _lastLogCount) return;
    _lastLogCount = count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logScroll.hasClients) {
        _logScroll.jumpTo(_logScroll.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;

    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        _scrollLogToEnd(state.logs.length);
        final total = state.settings.dryRun ? 1 : state.jobTotal;
        final completed = state.chapterResults.length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(48, 40, 48, 0),
              child: PageHeading(
                title: '发布进度',
                subtitle: state.book?.title.isNotEmpty == true ? state.book!.title : '作品 ${state.book?.bookId ?? ''}',
                trailing: _stateChip(state.jobState),
              ),
            ),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 48),
              child: _heroCard(state, total, completed),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 48),
                child: _chapterListCard(state),
              ),
            ),
            const SizedBox(height: 14),
            _controls(context, state),
          ],
        );
      },
    );
  }

  // ── 顶部进度仪表盘 ────────────────────────────────────────────

  Widget _heroCard(AppState state, int total, int completed) {
    int ok = 0, filled = 0, fail = 0, skip = 0;
    state.chapterResults.forEach((_, e) {
      if (e.type == 'chapter-failed') {
        fail++;
      } else if (e.status == 'skipped') {
        skip++;
      } else if (e.type == 'chapter-filled') {
        filled++;
      } else {
        ok++;
      }
    });

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 22, 28, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // 大计数：已处理 / 总数
                Text('$completed', style: displayStyle(size: 52, color: Palette.vermilion)),
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Text(' / $total 章', style: displayStyle(size: 18, color: Palette.inkSoft, weight: FontWeight.w500)),
                ),
                const SizedBox(width: 20),
                Container(width: 1, height: 44, margin: const EdgeInsets.only(bottom: 6), color: Palette.line),
                const SizedBox(width: 20),
                // 当前章节 + 状态
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (state.jobActive && state.jobState == 'running') ...[
                              _pulseDot(),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Text(
                                switch (state.jobState) {
                                  'done' => '任务已完成',
                                  'error' => '任务异常中止',
                                  _ => state.currentLabel.isEmpty ? '等待开始…' : '正在刊发：${state.currentLabel}',
                                },
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Palette.ink),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          state.settings.dryRun ? '安全模式：只处理首章，不点击确认发布' : '逐章填写并立即发布，每章自动回后台核验',
                          style: const TextStyle(fontSize: 11.5, color: Palette.inkSoft),
                        ),
                      ],
                    ),
                  ),
                ),
                // 统计小块
                _stat('已刊', ok, Palette.success),
                if (state.settings.dryRun || filled > 0) ...[
                  const SizedBox(width: 18),
                  _stat('已填', filled, Palette.gold),
                ],
                const SizedBox(width: 18),
                _stat('失败', fail, fail > 0 ? const Color(0xFFAE2E2E) : Palette.inkSoft),
                const SizedBox(width: 18),
                _stat('跳过', skip, Palette.inkSoft),
              ],
            ),
            const SizedBox(height: 18),
            // 分段进度轨：一章一格，颜色即状态
            if (total > 0) _progressRail(state, total),
            if (state.jobError != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFFFBEDEA),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFAE2E2E).withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, size: 16, color: Color(0xFFAE2E2E)),
                    const SizedBox(width: 8),
                    Expanded(child: Text(state.jobError!, style: const TextStyle(fontSize: 12.5, color: Color(0xFFAE2E2E)))),
                  ],
                ),
              ),
            ],
            if (state.jobSummary != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFFE9F3EC),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.verified_outlined, size: 16, color: Palette.success),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '任务结束：成功 ${state.jobSummary!.data['successCount']} · '
                        '失败 ${state.jobSummary!.data['failCount']} · '
                        '跳过 ${state.jobSummary!.data['skipCount']}',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Palette.success),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _pulseDot() {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        return Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Color.lerp(Palette.vermilionSoft, Palette.vermilion, _pulse.value),
          ),
        );
      },
    );
  }

  Widget _stat(String label, int value, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text('$value', style: displayStyle(size: 22, color: color, weight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 11, color: Palette.inkSoft)),
        ],
      ),
    );
  }

  Widget _progressRail(AppState state, int total) {
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (var i = 0; i < total; i++) _railBlock(state, i),
      ],
    );
  }

  Widget _railBlock(AppState state, int index) {
    final event = state.chapterResults[index];
    final isCurrent = state.jobActive && state.jobIndex == index;

    if (isCurrent) {
      // 正在刊发的格子呼吸闪烁
      return AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) {
          return Container(
            width: 18,
            height: 10,
            decoration: BoxDecoration(
              color: Color.lerp(Palette.vermilionSoft, Palette.vermilion, _pulse.value),
              borderRadius: BorderRadius.circular(3),
            ),
          );
        },
      );
    }

    Color color = Palette.paperDeep;
    if (event != null) {
      color = switch (event.type) {
        'chapter-failed' => const Color(0xFFAE2E2E),
        'chapter-filled' => Palette.gold,
        _ => switch (event.status) {
            'submitted-unverified' => Palette.gold,
            'skipped' => Palette.inkSoft,
            _ => Palette.success,
          },
      };
    }
    return Container(
      width: 18,
      height: 10,
      decoration: BoxDecoration(
        color: event == null ? color : color,
        borderRadius: BorderRadius.circular(3),
        border: event == null ? Border.all(color: Palette.line) : null,
      ),
    );
  }

  // ── 章节清单 ──────────────────────────────────────────────────

  Widget _chapterListCard(AppState state) {
    if (state.jobChapters.isEmpty) {
      return Card(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SealBox(text: '刊', size: 52, fontSize: 22, inverted: true),
              const SizedBox(height: 14),
              Text('尚无发布任务', style: displayStyle(size: 16, weight: FontWeight.w600, color: Palette.inkSoft)),
              const SizedBox(height: 6),
              const Text('先在「导入章节」页选择章节文件并启动任务', style: TextStyle(fontSize: 12, color: Palette.inkSoft)),
            ],
          ),
        ),
      );
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 13, 20, 11),
            child: Row(
              children: [
                Text('章节清单', style: displayStyle(size: 14.5, weight: FontWeight.w600)),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: BoxDecoration(color: Palette.vermilionSoft, borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    '${state.chapterResults.length}/${state.jobChapters.length}',
                    style: const TextStyle(fontSize: 11.5, color: Palette.vermilionDark, fontWeight: FontWeight.w600),
                  ),
                ),
                const Spacer(),
                const Text('一章一格，颜色即状态', style: TextStyle(fontSize: 11, color: Palette.inkSoft)),
              ],
            ),
          ),
          const Divider(height: 1, color: Palette.line),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: state.jobChapters.length,
              separatorBuilder: (_, _) => const Divider(height: 1, indent: 66, endIndent: 20, color: Palette.line),
              itemBuilder: (context, index) => _chapterTile(state, index, state.jobChapters[index]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chapterTile(AppState state, int index, Chapter chapter) {
    final event = state.chapterResults[index];
    final isCurrent = state.jobActive && state.jobIndex == index;
    IconData icon = Icons.circle_outlined;
    Color color = Palette.inkSoft;
    String text = '待刊发';

    if (event != null) {
      switch (event.type) {
        case 'chapter-failed':
          icon = Icons.error_outline;
          color = const Color(0xFFAE2E2E);
          text = '失败：${event.message}';
          break;
        case 'chapter-filled':
          icon = Icons.edit_note;
          color = Palette.gold;
          text = event.status == 'skipped' ? '已跳过（章节已存在）' : '已填写，未发布';
          break;
        default:
          icon = Icons.check_circle_outline;
          color = Palette.success;
          text = switch (event.status) {
            'submitted-unverified' => '已提交，未在列表确认',
            'skipped' => '已跳过（章节已存在）',
            _ => '刊发成功',
          };
      }
    } else if (isCurrent) {
      icon = Icons.sync;
      color = Palette.vermilion;
      text = '正在刊发…';
    }

    return Container(
      color: isCurrent ? Palette.vermilionSoft.withValues(alpha: 0.45) : null,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      child: Row(
        children: [
          SealBox(text: '${chapter.serial}', size: 30, fontSize: chapter.serial >= 100 ? 11 : 13, inverted: event == null && !isCurrent),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  chapter.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                    color: isCurrent ? Palette.vermilionDark : Palette.ink,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '${chapter.fileName} · ${chapter.chars} 字',
                  style: const TextStyle(fontSize: 11.5, color: Palette.inkSoft),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (isCurrent)
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          else
            Icon(icon, color: color, size: 18),
          const SizedBox(width: 7),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: Text(text, textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: color), overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  // ── 底部：日志控制台 + 控制按钮 ───────────────────────────────

  Widget _stateChip(String jobState) {
    final (label, color, bg) = switch (jobState) {
      'running' => ('进行中', Palette.vermilionDark, Palette.vermilionSoft),
      'paused' => ('已暂停', Palette.gold, const Color(0xFFFBF3DC)),
      'stopped' => ('已停止', Palette.inkSoft, Palette.paperDeep),
      'done' => ('已完成', Palette.success, const Color(0xFFE9F3EC)),
      'error' => ('异常', const Color(0xFFAE2E2E), const Color(0xFFFBEDEA)),
      _ => ('空闲', Palette.inkSoft, Palette.paperDeep),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Text(label, style: TextStyle(fontSize: 12.5, color: color, fontWeight: FontWeight.w600)),
    );
  }

  Widget _controls(BuildContext context, AppState state) {
    return Container(
      decoration: const BoxDecoration(
        color: Palette.sidebar,
        border: Border(top: BorderSide(color: Palette.sidebarLine)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 展开时才显示完整控制台；默认收起，把空间留给章节清单
          if (_logExpanded)
            Container(
              height: 190,
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF120E0A),
                borderRadius: BorderRadius.circular(8),
              ),
              child: state.logs.isEmpty
                  ? const Center(
                      child: Text('任务开始后将实时显示引擎日志', style: TextStyle(fontSize: 12, color: Palette.sidebarText)),
                    )
                  : ListView.builder(
                      controller: _logScroll,
                      itemCount: state.logs.length,
                      itemBuilder: (context, index) {
                        return Text(
                          state.logs[index],
                          style: const TextStyle(fontSize: 11.5, color: Palette.sidebarText, fontFamily: 'Consolas', height: 1.5),
                        );
                      },
                    ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 7, 20, 9),
            child: Row(
              children: [
                // 日志展开/收起切换
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _logExpanded = !_logExpanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                    child: Row(
                      children: [
                        AnimatedRotation(
                          turns: _logExpanded ? 0.25 : 0,
                          duration: const Duration(milliseconds: 160),
                          child: const Icon(Icons.chevron_right, size: 17, color: Palette.sidebarText),
                        ),
                        const SizedBox(width: 3),
                        const Icon(Icons.terminal, size: 15, color: Palette.sidebarText),
                        const SizedBox(width: 6),
                        Text('刊发日志（${state.logs.length}）', style: const TextStyle(fontSize: 12.5, color: Palette.sidebarText)),
                      ],
                    ),
                  ),
                ),
                // 收起时预览最新一行日志
                if (!_logExpanded && state.logs.isNotEmpty)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Text(
                        state.logs.last,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5, color: Palette.sidebarText, fontFamily: 'Consolas'),
                      ),
                    ),
                  )
                else
                  const Spacer(),
                if (state.logs.isNotEmpty)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: state.logs.join('\n')));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('日志已复制到剪贴板')),
                      );
                    },
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      child: Row(
                        children: [
                          Icon(Icons.copy, size: 14, color: Palette.sidebarText),
                          SizedBox(width: 4),
                          Text('复制', style: TextStyle(fontSize: 12, color: Palette.sidebarText)),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(width: 10),
                // 控制按钮
                if (state.jobActive && state.jobState == 'running')
                  _darkButton(icon: Icons.pause, label: '暂停', onTap: state.pauseJob),
                if (state.jobActive && state.jobState == 'paused')
                  _darkButton(icon: Icons.play_arrow, label: '继续', onTap: state.resumeJob, primary: true),
                if (state.jobActive) ...[
                  const SizedBox(width: 8),
                  _darkButton(icon: Icons.stop, label: '停止', onTap: state.stopJob),
                ],
                if (!state.jobActive)
                  _darkButton(
                    icon: Icons.arrow_back,
                    label: '返回章节列表',
                    onTap: () => NavController.instance.goTo(3),
                    primary: true,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _darkButton({required IconData icon, required String label, required VoidCallback onTap, bool primary = false}) {
    return Material(
      color: primary ? Palette.vermilion : Palette.sidebarActive,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          child: Row(
            children: [
              Icon(icon, size: 15, color: Colors.white),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(fontSize: 12.5, color: Colors.white, fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }
}
