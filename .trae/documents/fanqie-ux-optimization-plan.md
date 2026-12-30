# 番茄上传工具 · 功能与界面优化计划

## 概要

两个目标：

1. **启动后自动推进**：应用启动 → 引擎就绪 → 后台浏览器自动检查登录态 → 已登录直达选书页（自动列出作品），未登录直达登录页（二维码自动显示）。全程无需点击。
2. **重做「选择作品」页**：当前竖排三卡片（链接解析 / 作品列表 / 分卷）信息密度低、选中反馈弱。改为左右分栏布局，加作品搜索过滤，强化选中状态。

不涉及：引擎（engine/）任何逻辑、发布流程、其他页面结构。

## 现状分析

- `lib/ui/pages/launch_page.dart`：首页只提供「进入登录/进入选书」手动按钮；`AppState.init()` 启动引擎后没有任何自动推进。
- `lib/state/app_state.dart`：`loadLoginQr({silent})` 已具备「未启动浏览器时自动后台启动 + 已登录时返回 loggedIn」的完整能力（登录二维码功能时实现），可直接复用做登录态自动检测。
- `lib/ui/pages/login_page.dart`：已实现「登录页上若检测到已登录则自动 goTo(2)」；二维码自动加载与 10 秒刷新已有。
- `lib/ui/pages/book_page.dart`：已实现进入页面自动 `loadBooks()`；但布局为三张卡片竖排——链接解析卡占首屏、作品列表无搜索、选中态仅一个 radio 图标、分卷选择沉底，桌面宽屏下右侧空间浪费。
- `lib/ui/app_shell.dart`：`NavController.goTo(index)` 页面切换：0 首页 / 1 登录 / 2 选书 / 3 章节 / 4 发布 / 5 设置。
- 侧栏步骤守卫：选书需 `loggedIn`、章节需 `book != null`，自动推进不会越权。

## 变更内容

### 1. 启动后自动推进 — `lib/ui/pages/launch_page.dart`

- `_LaunchPageState` 增加 `_autoAdvanced = false` 标志。
- 在 `ListenableBuilder` 中监听：当 `state.engineReady && !state.launching && !_autoAdvanced` 时置标志并 `addPostFrameCallback` 执行 `_autoAdvance()`。
- `_autoAdvance()`：
  ```dart
  await state.loadLoginQr(silent: true);   // 自动拉起后台浏览器并判定登录态
  if (!mounted) return;
  NavController.instance.goTo(state.loggedIn ? 2 : 1);
  ```
- 只自动推一次；用户之后手动回首页不会被再次踢走。
- 首页手动按钮逻辑保持不变（已登录显示「进入选书」）。

### 2. 重做选择作品页 — `lib/ui/pages/book_page.dart`（整页重写）

保持现有状态调用不变（`resolveBook / loadBooks / selectBook / loadVolumes / setSelectedVolume`、自动加载作品），布局改为左右分栏：

- **左栏（宽 ~46%）「我的作品」卡片**：
  - 标题行：`我的作品`（楷体）+ 数量徽标 + 刷新按钮（原「读取我的作品」功能，图标化）。
  - 搜索框：本地过滤 `state.books`（书名或 bookId 包含关键字，不区分大小写）。
  - 作品列表：选中行左侧 3px 朱砂竖条 + 浅朱砂底（`Palette.vermilionSoft`），书名加粗，下方小字 bookId；加载中 / 错误 / 空态各有占位。
- **右栏（自适应）**：
  - 上卡「链接直达」：输入框 + 「解析」按钮（原功能），压缩为单行紧凑样式。
  - 下卡「当前作品」：未选时显示引导占位（印章「选」+ 提示文案）；已选时显示书名（楷体）、bookId、分卷下拉（原逻辑含 `activeVolume` 提示与错误重读）、醒目的「下一步：导入章节」朱砂按钮。
- 选中作品后右栏内容即时联动；分卷错误态保留「重新读取分卷」。

### 3. 细节打磨（顺手的小项）

- 选书页自动加载触发条件保持现状（`loggedIn && books.isEmpty && book == null`），不因重做回退。
- 登录页、首页不动；仅通过自动推进改变「到达方式」。

## 假设与决策

- 自动推进必须启动后台浏览器才能判定登录态（`/api/login/status` 在浏览器未启动时无法区分「未启动」与「未登录」），复用 `loadLoginQr` 是最小改动且已验证的路径。
- 不改动引擎；不新增接口。
- 自动推进只发生一次，避免和用户手动导航打架。

## 验证

1. `flutter analyze` 零问题；`flutter test` 通过。
2. `flutter build windows --release`，重启应用。
3. 场景 A（已登录）：启动应用 → 不点任何按钮 → 自动落到选书页且作品列表自动出现。
4. 场景 B（未登录，可临时改名 `engine/data/profile` 验证后恢复）：启动 → 自动落到登录页且二维码自动显示。
5. 选书页：搜索过滤正确；选中作品后右栏联动；分卷下拉正常；「下一步」进入章节页。
6. 手动从侧栏回首页后不被再次自动踢走。
