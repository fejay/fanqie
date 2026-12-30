import 'package:fanqie_uploader/models/book.dart';
import 'package:fanqie_uploader/state/app_state.dart';
import 'package:fanqie_uploader/ui/pages/book_page.dart';
import 'package:fanqie_uploader/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 保守端口，避免与开发引擎冲突（测试内不会真正启动引擎）
  tearDown(() {
    final state = AppState.instance;
    state.book = null;
    state.books = const [];
    state.volumes = const [];
    state.selectedVolume = null;
    state.activeVolume = null;
    state.loggedIn = false;
  });

  testWidgets('分卷以胶囊展示且可选中', (tester) async {
    final state = AppState.instance;
    state.loggedIn = true;
    state.books = const [Book(bookId: '123', title: '测试作品')];
    state.book = state.books.first;
    state.volumes = const ['第一卷', '第二卷'];
    state.selectedVolume = null;
    state.activeVolume = '第一卷';

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(body: BookPage()),
      ),
    );
    await tester.pumpAndSettle();

    // 未选中分卷时显示「沿用当前（当前卷名）」，且各分卷胶囊齐全
    expect(find.text('沿用当前（第一卷）'), findsOneWidget);
    expect(find.text('第一卷'), findsOneWidget);
    expect(find.text('第二卷'), findsOneWidget);
    expect(find.text('共 2 卷'), findsOneWidget);
    expect(state.selectedVolume, isNull);

    // 点选「第二卷」后状态切换
    await tester.ensureVisible(find.text('第二卷'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第二卷'));
    await tester.pump();
    expect(state.selectedVolume, '第二卷');

    // 点「沿用当前」恢复不切换
    await tester.tap(find.text('沿用当前（第一卷）'));
    await tester.pump();
    expect(state.selectedVolume, isNull);
  });

  testWidgets('无分卷时显示引导文案', (tester) async {
    final state = AppState.instance;
    state.loggedIn = true;
    state.books = const [Book(bookId: '123', title: '测试作品')];
    state.book = state.books.first;
    state.volumes = const [];
    state.selectedVolume = null;
    state.activeVolume = '';

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(body: BookPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('沿用当前分卷'), findsOneWidget);
    expect(find.text('未读取到分卷列表，可沿用当前分卷继续'), findsOneWidget);
  });
}
