import 'package:flutter/material.dart';

import '../../models/book.dart';
import '../../state/app_state.dart';
import '../app_shell.dart';
import '../theme.dart';

class BookPage extends StatefulWidget {
  const BookPage({super.key});

  @override
  State<BookPage> createState() => _BookPageState();
}

class _BookPageState extends State<BookPage> {
  final TextEditingController _searchController = TextEditingController();
  String _keyword = '';
  bool _loadingBooks = false;
  bool _autoLoadTriggered = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadBooks() async {
    setState(() => _loadingBooks = true);
    await AppState.instance.loadBooks();
    if (mounted) setState(() => _loadingBooks = false);
  }

  List<Book> _filtered(List<Book> books) {
    final kw = _keyword.trim().toLowerCase();
    if (kw.isEmpty) return books;
    return books
        .where((b) => b.title.toLowerCase().contains(kw) || b.bookId.toLowerCase().contains(kw))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;

    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        // 进入选书页时默认读取账号下所有作品，免去手动点击
        if (!_autoLoadTriggered && state.loggedIn && state.books.isEmpty && state.book == null) {
          _autoLoadTriggered = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _loadBooks();
          });
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(48, 44, 48, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeading(
                title: '选择作品',
                subtitle: '账号下的全部作品自动读取，点击选中即可继续。',
              ),
              const SizedBox(height: 24),
              if (state.bookError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Card(
                    color: const Color(0xFFFBEDEA),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(state.bookError!, style: const TextStyle(fontSize: 13, color: Color(0xFFAE2E2E))),
                    ),
                  ),
                ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 46, child: _bookListCard(state)),
                    const SizedBox(width: 20),
                    Expanded(flex: 54, child: _currentBookCard(state)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── 左栏：作品列表 ─────────────────────────────────────────────

  Widget _bookListCard(AppState state) {
    final books = _filtered(state.books);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
            child: Row(
              children: [
                Text('我的作品', style: displayStyle(size: 17, weight: FontWeight.w600)),
                const SizedBox(width: 10),
                if (state.books.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                    decoration: BoxDecoration(
                      color: Palette.vermilionSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${state.books.length}',
                      style: const TextStyle(fontSize: 12, color: Palette.vermilionDark, fontWeight: FontWeight.w600),
                    ),
                  ),
                const Spacer(),
                IconButton(
                  tooltip: '刷新作品列表',
                  onPressed: _loadingBooks ? null : _loadBooks,
                  icon: _loadingBooks
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.refresh, size: 19),
                ),
              ],
            ),
          ),
          if (state.books.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _keyword = value),
                decoration: InputDecoration(
                  hintText: '搜索书名或作品 ID',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  isDense: true,
                  suffixIcon: _keyword.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close, size: 16),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _keyword = '');
                          },
                        ),
                ),
              ),
            ),
          const Divider(height: 1, color: Palette.line),
          Expanded(child: _bookListBody(state, books)),
        ],
      ),
    );
  }

  Widget _bookListBody(AppState state, List<Book> books) {
    if (_loadingBooks && state.books.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4)),
            SizedBox(height: 12),
            Text('正在读取作品列表…', style: TextStyle(fontSize: 13, color: Palette.inkSoft)),
          ],
        ),
      );
    }
    if (state.books.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SealBox(text: '书', size: 52, fontSize: 22, inverted: true),
            const SizedBox(height: 14),
            const Text('还没有读取作品', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Palette.inkSoft)),
            const SizedBox(height: 6),
            const Text('点击右上角刷新按钮读取账号下的作品', style: TextStyle(fontSize: 12, color: Palette.inkSoft)),
          ],
        ),
      );
    }
    if (books.isEmpty) {
      return Center(
        child: Text('没有匹配「$_keyword」的作品', style: const TextStyle(fontSize: 13, color: Palette.inkSoft)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: books.length,
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 20, endIndent: 20, color: Palette.line),
      itemBuilder: (context, index) => _bookTile(state, books[index]),
    );
  }

  Widget _bookTile(AppState state, Book item) {
    final selected = state.book?.bookId == item.bookId;
    return InkWell(
      onTap: () => state.selectBook(item),
      child: Container(
        decoration: BoxDecoration(
          color: selected ? Palette.vermilionSoft : null,
          border: Border(
            left: BorderSide(
              color: selected ? Palette.vermilion : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(17, 13, 18, 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title.isEmpty ? item.bookId : item.title,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? Palette.vermilionDark : Palette.ink,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  if (item.latestChapter.isNotEmpty)
                    Text(
                      '最新：${item.latestChapter}',
                      style: TextStyle(fontSize: 12, color: selected ? Palette.vermilion.withValues(alpha: 0.85) : Palette.inkSoft),
                      overflow: TextOverflow.ellipsis,
                    )
                  else
                    Text('ID：${item.bookId}', style: const TextStyle(fontSize: 11.5, color: Palette.inkSoft)),
                ],
              ),
            ),
            if (selected) const Icon(Icons.check_circle, size: 18, color: Palette.vermilion),
          ],
        ),
      ),
    );
  }

  // ── 右栏下卡：当前作品 + 分卷 + 下一步 ─────────────────────────

  Future<void> _clearAllChapters(AppState state) async {
    final book = state.book;
    if (book == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空作品章节'),
        content: Text(
          '将逐章删除《${book.title}》在番茄后台的全部章节。\n'
          '删除后无法恢复，当月已发布字数也不再计入打卡日历。',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFAE2E2E)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('全部删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const AlertDialog(
        content: Row(
          children: [
            SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
            SizedBox(width: 14),
            Expanded(child: Text('正在逐章删除，章节较多时需要几分钟，请勿关闭应用…')),
          ],
        ),
      ),
    );

    final error = await state.clearAllChapters();
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error ?? '已删除该作品全部章节')),
    );
  }

  Future<void> _createVolume(AppState state) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('新建分卷'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 16,
          decoration: const InputDecoration(
            hintText: '卷名，如「逆转时刻」（无需填第X卷）',
            helperText: '番茄不允许同时存在多个无章节的分卷',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final error = await state.createVolume(name);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error ?? '已新建分卷：$name')),
    );
  }

  Future<void> _deleteVolume(AppState state) async {
    final volume = state.selectedVolume;
    if (volume == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先在下拉框选中要删除的分卷')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除分卷'),
        content: Text('将从番茄后台删除「$volume」。\n仅允许删除空分卷，卷内还有章节时会被拒绝。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFAE2E2E)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final error = await state.deleteVolume(volume);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error ?? '已删除分卷：$volume')),
    );
  }

  Widget _currentBookCard(AppState state) {
    if (state.book == null) {
      return Card(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SealBox(text: '选', size: 56, fontSize: 24),
              const SizedBox(height: 16),
              Text('尚未选择作品', style: displayStyle(size: 16, weight: FontWeight.w600, color: Palette.inkSoft)),
              const SizedBox(height: 6),
              const Text('从左侧列表选择一部作品继续', style: TextStyle(fontSize: 12.5, color: Palette.inkSoft)),
            ],
          ),
        ),
      );
    }

    final book = state.book!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SealBox(text: '卷', size: 34, fontSize: 16),
                const SizedBox(width: 12),
                Text('当前作品', style: displayStyle(size: 15, weight: FontWeight.w600, color: Palette.inkSoft)),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              book.title.isEmpty ? book.bookId : book.title,
              style: displayStyle(size: 24, weight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (book.latestChapter.isNotEmpty) ...[
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Palette.vermilionSoft,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '最新：${book.latestChapter}',
                        style: const TextStyle(fontSize: 12, color: Palette.vermilionDark),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Text('bookId：${book.bookId}', style: const TextStyle(fontSize: 12, color: Palette.inkSoft)),
              ],
            ),
            const SizedBox(height: 18),
            // 分卷可能很多，中间区可滚动，底部操作栏固定
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (state.volumeError != null) ...[
                      Text(state.volumeError!, style: const TextStyle(fontSize: 12.5, color: Color(0xFFAE2E2E))),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: state.loadVolumes,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('重新读取分卷'),
                      ),
                    ] else ...[
                      Row(
                        children: [
                          const Text('目标分卷', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          const SizedBox(width: 8),
                          if (state.volumes.isNotEmpty)
                            Text('共 ${state.volumes.length} 卷', style: const TextStyle(fontSize: 12, color: Palette.inkSoft)),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: state.volumeBusy ? null : () => _createVolume(state),
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('新建分卷', style: TextStyle(fontSize: 12.5)),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: const Size(0, 30),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: state.volumeBusy ? null : () => _deleteVolume(state),
                            icon: const Icon(Icons.delete_outline, size: 16),
                            label: const Text('删除分卷', style: TextStyle(fontSize: 12.5)),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: const Size(0, 30),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          border: Border.all(color: Palette.line),
                          borderRadius: BorderRadius.circular(10),
                          color: Palette.paper,
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String?>(
                            value: state.selectedVolume == null || state.volumes.contains(state.selectedVolume)
                                ? state.selectedVolume
                                : null,
                            isExpanded: true,
                            borderRadius: BorderRadius.circular(10),
                            icon: const Icon(Icons.expand_more, size: 20, color: Palette.inkSoft),
                            items: [
                              DropdownMenuItem<String?>(
                                value: null,
                                child: Text(
                                  state.activeVolume != null && state.activeVolume!.isNotEmpty
                                      ? '沿用当前（${state.activeVolume}）'
                                      : '沿用当前分卷',
                                  style: const TextStyle(fontSize: 13.5),
                                ),
                              ),
                              for (final volume in state.volumes)
                                DropdownMenuItem<String?>(
                                  value: volume,
                                  child: Text(volume, style: const TextStyle(fontSize: 13.5), overflow: TextOverflow.ellipsis),
                                ),
                            ],
                            onChanged: (value) => state.setSelectedVolume(value),
                          ),
                        ),
                      ),
                      if (state.volumes.isEmpty) ...[
                        const SizedBox(height: 8),
                        const Text('未读取到分卷列表，可沿用当前分卷继续', style: TextStyle(fontSize: 12, color: Palette.inkSoft)),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 28, color: Palette.line),
            Row(
              children: [
                TextButton.icon(
                  onPressed: state.chapterClearBusy ? null : () => _clearAllChapters(state),
                  icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                  label: const Text('清空作品章节', style: TextStyle(fontSize: 13)),
                  style: TextButton.styleFrom(foregroundColor: const Color(0xFFAE2E2E)),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: () => NavController.instance.goTo(3),
                  icon: const Icon(Icons.arrow_forward),
                  label: const Text('下一步：导入章节'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
