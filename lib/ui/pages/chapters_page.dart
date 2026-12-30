import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../models/chapter.dart';
import '../../state/app_state.dart';
import '../app_shell.dart';
import '../theme.dart';

class ChaptersPage extends StatelessWidget {
  const ChaptersPage({super.key});

  String? _initialDir(AppState state) => state.settings.lastChapterDir.isEmpty ? null : state.settings.lastChapterDir;

  Future<void> _rememberDir(AppState state, List<String> paths) async {
    if (paths.isEmpty) return;
    final dir = p.dirname(paths.first);
    if (dir.isEmpty || dir == state.settings.lastChapterDir) return;
    await state.saveSettings(state.settings.copyWith(lastChapterDir: dir));
  }

  Future<void> _pickFiles(BuildContext context) async {
    final state = AppState.instance;
    const typeGroup = XTypeGroup(label: '章节文件', extensions: ['txt', 'md']);
    final files = await openFiles(acceptedTypeGroups: [typeGroup], initialDirectory: _initialDir(state));
    if (files.isEmpty) return;
    await _rememberDir(state, files.map((file) => file.path).toList());
    await state.parseChapters(files.map((file) => file.path).toList());
  }

  Future<void> _pickFolder(BuildContext context) async {
    final state = AppState.instance;
    final directory = await getDirectoryPath(initialDirectory: _initialDir(state));
    if (directory == null) return;
    if (directory != state.settings.lastChapterDir) {
      await state.saveSettings(state.settings.copyWith(lastChapterDir: directory));
    }
    await state.parseChapters([directory]);
  }

  Future<void> _start(BuildContext context) async {
    final state = AppState.instance;
    if (state.chapters.isEmpty) return;

    final dryRun = state.settings.dryRun;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dryRun ? '安全模式：只填不发布' : '开始逐章立即发布'),
        content: Text(
          dryRun
              ? '将只处理首章：填写内容并停在最终发布弹窗，不会点击「确认发布」。\n\n章节：${state.chapters.length} 章，建议先检查填写效果。'
              : '将把 ${state.chapters.length} 个章节依次填写并立即发布到番茄后台，发布后状态为审核中或已发布。\n\n请确认作品、分卷、章号与标题无误。',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dryRun ? '开始填写' : '确认发布'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }

    final started = await state.startJob();
    if (!started) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(state.jobError ?? '启动任务失败')),
        );
      }
      return;
    }
    NavController.instance.goTo(4);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;

    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final totalChars = state.chapters.fold<int>(0, (sum, item) => sum + item.chars);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(48, 44, 48, 0),
              child: PageHeading(
                title: '导入章节',
                subtitle: '一章一个 txt / md 文件，自动识别章号与标题；可手动修正、排序与移除。',
                trailing: state.chapters.isNotEmpty
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: Palette.vermilionSoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${state.chapters.length} 章 · $totalChars 字',
                          style: const TextStyle(fontSize: 13, color: Palette.vermilionDark, fontWeight: FontWeight.w600),
                        ),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 22),
            if (state.book != null) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 48),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _infoChip('作品', '《${state.book!.title}》'),
                    _infoChip('分卷', state.selectedVolume ?? '沿用当前分卷'),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 48),
              child: Row(
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () => _pickFiles(context),
                    icon: const Icon(Icons.note_add_outlined, size: 18),
                    label: const Text('选择文件'),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: () => _pickFolder(context),
                    icon: const Icon(Icons.folder_open, size: 18),
                    label: const Text('选择文件夹'),
                  ),
                  const SizedBox(width: 10),
                  TextButton.icon(
                    onPressed: state.chapters.isEmpty ? null : state.clearChapters,
                    icon: const Icon(Icons.clear_all, size: 18),
                    label: const Text('清空'),
                  ),
                ],
              ),
            ),
            if (state.chapterError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(48, 14, 48, 0),
                child: Card(
                  color: const Color(0xFFFBEDEA),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(state.chapterError!, style: const TextStyle(fontSize: 13, color: Color(0xFFAE2E2E))),
                  ),
                ),
              ),
            const SizedBox(height: 14),
            Expanded(
              child: state.chapters.isEmpty
                  ? _emptyState()
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(48, 0, 48, 24),
                      itemCount: state.chapters.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        return _ChapterRow(
                          key: ValueKey('${state.chapters[index].file}-$index'),
                          index: index,
                          chapter: state.chapters[index],
                        );
                      },
                    ),
            ),
            _bottomBar(context, state),
          ],
        );
      },
    );
  }

  Widget _infoChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Palette.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Palette.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$label · ', style: const TextStyle(fontSize: 12.5, color: Palette.inkSoft)),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Palette.ink),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 92,
            height: 92,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Palette.paperDeep,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Palette.line),
            ),
            child: Text(
              '稿',
              style: TextStyle(fontSize: 40, color: Palette.inkSoft.withValues(alpha: 0.55), fontFamilyFallback: kDisplayFallback),
            ),
          ),
          const SizedBox(height: 18),
          const Text('还没有章节', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Palette.inkSoft)),
          const SizedBox(height: 6),
          const Text('选择一个目录或多个 txt / md 文件（一章一个文件）', style: TextStyle(fontSize: 12.5, color: Palette.inkSoft)),
        ],
      ),
    );
  }

  Widget _bottomBar(BuildContext context, AppState state) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 14),
      decoration: const BoxDecoration(
        color: Palette.card,
        border: Border(top: BorderSide(color: Palette.line)),
      ),
      child: Row(
        children: [
          if (state.settings.dryRun)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(color: const Color(0xFFFBF3DC), borderRadius: BorderRadius.circular(20)),
              child: const Text('安全模式', style: TextStyle(fontSize: 12, color: Palette.gold, fontWeight: FontWeight.w600)),
            ),
          Text(
            '间隔 ${state.settings.intervalMs / 1000}s · 失败重试 ${state.settings.retries} 次',
            style: const TextStyle(fontSize: 12.5, color: Palette.inkSoft),
          ),
          const Spacer(),
          FilledButton.icon(
            onPressed: state.chapters.isEmpty ? null : () => _start(context),
            icon: Icon(state.settings.dryRun ? Icons.edit_note : Icons.rocket_launch, size: 19),
            label: Text(state.settings.dryRun ? '开始填写（不发布）' : '开始上传并发布'),
          ),
        ],
      ),
    );
  }
}

class _ChapterRow extends StatefulWidget {
  const _ChapterRow({super.key, required this.index, required this.chapter});

  final int index;
  final Chapter chapter;

  @override
  State<_ChapterRow> createState() => _ChapterRowState();
}

class _ChapterRowState extends State<_ChapterRow> {
  late TextEditingController _serialController;
  late TextEditingController _titleController;

  @override
  void initState() {
    super.initState();
    _serialController = TextEditingController(text: widget.chapter.serial.toString());
    _titleController = TextEditingController(text: widget.chapter.title);
  }

  @override
  void didUpdateWidget(covariant _ChapterRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.chapter.serial.toString() != _serialController.text) {
      _serialController.text = widget.chapter.serial.toString();
    }
    if (widget.chapter.title != _titleController.text) {
      _titleController.text = widget.chapter.title;
    }
  }

  @override
  void dispose() {
    _serialController.dispose();
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    final chapter = widget.chapter;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SealBox(text: '${chapter.serial}', size: 40, fontSize: chapter.serial >= 100 ? 14 : 17),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 84,
                        child: TextField(
                          controller: _serialController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: '章号'),
                          onChanged: (value) {
                            final serial = int.tryParse(value);
                            if (serial != null && serial > 0) state.updateChapterSerial(widget.index, serial);
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _titleController,
                          decoration: const InputDecoration(labelText: '标题'),
                          onChanged: (value) => state.updateChapterTitle(widget.index, value),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${chapter.fileName} · ${chapter.chars} 字',
                          style: const TextStyle(fontSize: 12, color: Palette.inkSoft),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      for (final warning in chapter.warnings)
                        Container(
                          margin: const EdgeInsets.only(left: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: const Color(0xFFFBF3DC), borderRadius: BorderRadius.circular(10)),
                          child: Text(warning, style: const TextStyle(fontSize: 11, color: Palette.gold)),
                        ),
                    ],
                  ),
                  if (chapter.preview.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        chapter.preview,
                        style: TextStyle(fontSize: 12, color: Palette.inkSoft.withValues(alpha: 0.75)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
            Column(
              children: [
                IconButton(
                  tooltip: '上移',
                  icon: const Icon(Icons.arrow_upward, size: 17),
                  onPressed: widget.index == 0 ? null : () => state.moveChapter(widget.index, -1),
                ),
                IconButton(
                  tooltip: '下移',
                  icon: const Icon(Icons.arrow_downward, size: 17),
                  onPressed: widget.index < state.chapters.length - 1 ? () => state.moveChapter(widget.index, 1) : null,
                ),
              ],
            ),
            IconButton(
              tooltip: '移除',
              icon: const Icon(Icons.delete_outline, size: 18),
              onPressed: () => state.removeChapter(widget.index),
            ),
          ],
        ),
      ),
    );
  }
}
