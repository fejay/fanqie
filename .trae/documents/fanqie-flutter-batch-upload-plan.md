# 番茄小说批量上传桌面工具 — 实施计划

## 一、目标概述

开发一个 Windows 本地桌面应用：使用 **Flutter** 构建界面，通过本地 **Node.js + Playwright 引擎**驱动 Chrome 访问番茄小说作家后台，实现：

1. 手机扫码登录（在引擎打开的 Chrome 窗口中扫描，登录态持久化保存）
2. 选择目标作品（支持粘贴 `chapter-manage` 链接自动解析 bookId，或从后台作品列表选择）
3. 从本地目录/多选文件导入章节（**一章一个文件**），自动解析章号与标题并预览
4. 批量逐章填写并 **立即发布**（走完 下一步 → 错别字确认 → 风险检测 → 是否使用AI=否 → 确认发布）
5. 实时进度、失败重试、暂停/停止、发布后回章节管理页核验
6. 提供"只填不发布"（fill-only）安全模式，先验证一章节再批量

技术栈：Flutter 3.44.6（Windows desktop）+ Node 22 + Playwright + Express。

---

## 二、当前状态分析

- 工作目录 `e:\DEV\worksapce\aiwork\fanqie` **为空项目**，需从零搭建。
- 本机环境已验证：Flutter 3.44.6 / Dart 3.12.2、Visual Studio 2019 BuildTools（Windows 10 SDK）、Chrome 121、Node 22.19.0、npm 10.9.3。
- `flutter doctor` 仅 Android 工具链缺失（本项目不需要）；Windows 桌面构建可用。
- 已调研到可用的第三方自动化参考（`amm10090/fanqie-publisher-skill`，Playwright + CDP），其中已验证的选择器与发布流程可直接作为实现依据（见第五节）。
- 番茄后台页面结构可能随版本更新漂移，因此所有选择器都要做"语义优先 + CSS 降级 + 诊断截图"三层策略。

---

## 三、总体架构

```
┌─────────────────────────────┐        HTTP + SSE (localhost:7788)
│  Flutter Windows 桌面界面    │ ───────────────────────────────┐
│  登录 / 选书 / 导入 / 进度   │                                │
└─────────────────────────────┘                                ▼
                                              ┌──────────────────────────────┐
                                              │ Node.js 引擎 (engine/server.js)│
                                              │  Playwright 持久化 Chrome 上下文 │
                                              │  → 番茄作家后台页面自动化         │
                                              └──────────────────────────────┘
```

- Flutter 启动时拉起 Node 引擎子进程（`node engine/server.js --port 7788`），退出时关闭。
- 引擎使用 Playwright `launchPersistentContext`，用户数据目录 `engine/data/profile`，登录态跨重启保留。
- 扫码登录发生在引擎打开的 Chrome 窗口中；Flutter 只轮询登录状态并展示指引。
- 上传过程通过 SSE 推送逐章事件，Flutter 侧渲染进度列表。
- 所有自动化逻辑集中在引擎（Node），Flutter 只负责 UI 与编排，避免 Dart 侧实现易碎的编辑器输入逻辑。

## 四、目录结构（目标）

```
fanqie/
├── pubspec.yaml
├── lib/
│   ├── main.dart                  # 入口、窗口初始化
│   ├── app.dart                   # 应用壳、路由/页面切换
│   ├── models/
│   │   ├── book.dart
│   │   ├── chapter.dart
│   │   ├── job_event.dart
│   │   └── app_settings.dart
│   ├── services/
│   │   ├── engine_process.dart    # 定位 node/engine 目录、子进程生命周期、健康检查
│   │   ├── engine_client.dart     # HTTP 封装 + SSE 订阅
│   │   └── settings_store.dart    # shared_preferences 持久化
│   ├── state/
│   │   └── app_state.dart         # ChangeNotifier：会话/章节/任务状态
│   └── ui/
│       ├── pages/
│       │   ├── launch_page.dart   # 引擎启动 + 扫码登录
│       │   ├── book_page.dart     # 作品选择（URL 解析 / 列表）
│       │   ├── chapters_page.dart # 章节导入、解析预览、编辑
│       │   ├── upload_page.dart   # 上传进度、日志、暂停/停止
│       │   └── settings_page.dart # 间隔、重试、dry-run 等
│       └── widgets/...
├── windows/                       # flutter create 生成
└── engine/
    ├── package.json
    ├── server.js                  # Express API + SSE
    ├── browser.js                 # 持久化上下文、登录检测、通用等待/重试
    ├── fanqie.js                  # 作品/分卷抓取 + 单章发布状态机
    ├── chapters.js                # 文件扫描、编码识别、章号/标题解析
    ├── job.js                     # 队列、暂停/停止、重试、事件总线
    ├── config.js                  # 路径、默认参数、选择器常量
    └── data/                      # profile/、engine.log、last-job.json（运行时生成）
```

依赖：Flutter 侧 `http`、`file_selector`、`shared_preferences`、`path`；引擎侧 `express`、`playwright`、`iconv-lite`。

---

## 五、引擎详细设计

### 5.1 页面流程（依据已验证流程）

单章"立即发布"状态机：

1. 打开该书 `https://fanqienovel.com/main/writer/chapter-manage/{bookId}`。
2. 如指定分卷，先在章节管理页切换到目标分卷（下拉框选择）。
3. 点击 `新建章节`（`a[href*="/publish/"][href*="enter_from=newchapter"]`），等待编辑器就绪。
4. 关闭引导/新手弹窗（按文本顺序尝试 `知道了 / 我知道了 / 下一步 / 完成 / 跳过 / 关闭`，或点 `[aria-label="Close"]`）。
5. 填写章节号：`input[inputmode="numeric"]` / `input.serial-input`，先清空再输入。
6. 填写标题：`input[placeholder="请输入标题"]`。
7. 填写正文：定位主编辑器（可见且面积 ≥300×100 的 `[contenteditable="true"]`，优先 `.ProseMirror`），聚焦后采用分段/逐字符插入，插入完成后**回读正文做归一化比对**（允许空白差异），失败则重试或标记 `input-validation-failed`。
8. 点击 `存草稿`（`button:has-text("存草稿")` / `.auto-editor-save-btn`），确认字数不再是 0。
9. 点击 `下一步`（`button:has-text("下一步")` / `.publish-button.auto-editor-next`）。
10. 处理拦路弹窗：
    - 含"错别字" → 点击 `提交`
    - 含"内容风险检测" → 点击 `确定`
    - 其他引导弹窗 → 依次尝试关闭按钮
11. 最终发布弹窗（`[role="dialog"]` 含"确认发布" / `.arco-modal.publish-confirm-container-new`）：
    - 校验弹窗内出现目标标题与分卷名
    - **必须选择 `是否使用AI` → `否`**
    - 确认 `定时发布` 开关处于关闭状态
    - 点击 `确认发布`
12. 回章节管理页核验：存在 `第N章 标题` 行，状态为 `审核中` 或 `已发布`；否则记为"已提交未确认"并继续后续章节。
13. 等待设定的间隔（默认 5s）后处理下一章。

安全模式 `dryRun=true`：在第 11 步到达最终弹窗后**停止**，不点 `确认发布`，记录为"已验证可发布"。

失败策略：单章最多重试 `retries`（默认 2）次；重试仍失败 → 记录失败并继续；连续 3 章失败 → 自动暂停任务并在 UI 提示。

### 5.2 章节文件解析规则（一章一个文件）

- 支持 `.txt` / `.md`。
- 编码：先按 UTF-8（含 BOM）解码；出现替换字符则回退 `GB18030`（`iconv-lite`）。
- 章号与标题提取顺序：
  1. 文件名匹配 `第(\d+|[一二三四五六七八九十百千零〇两]+)章[\s_\-—]*([^\n]*)` → 章号（中文数字转阿拉伯）+ 标题
  2. 文件名匹配 `(\d+)[\s_\-—]+([^\n]*)` → 章号 + 标题
  3. 都无法匹配 → 标题取文件名，章号按导入顺序自动递增
- 正文：文件全文；若首个非空行与标题结构重复，则剔除该行。
- 预览项包含 `serial / title / chars / warnings`；警告覆盖：正文为空、章号重复、章号缺失。
- 排序：按解析出的章号升序；同章号按文件名。

### 5.3 HTTP API（引擎，默认 7788）

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/health` | `{ ok, playwrightReady, browserRunning, loggedIn }` |
| POST | `/api/browser/start` | 启动持久化 Chrome 并打开登录页，返回 `{ running, loginUrl }` |
| GET | `/api/login/status` | `{ loggedIn, currentUrl, hint }`（DOM 判定的"已登录"特征：出现 `作品管理`/`新建章节`/用户面板，且 URL 不含 login） |
| POST | `/api/books/resolve` | body `{ url }` → `{ bookId, bookName }`（解析 `chapter-manage/{id}&{name}?type=1`，`&` 或 `?` 截断，书名 URL 解码） |
| GET | `/api/books` | 抓取作家后台作品列表 `{ books:[{bookId,title,status}] }` |
| POST | `/api/volumes` | body `{ bookId }` → `{ volumes:[名称], active }`（从章节管理页下拉框抓取） |
| POST | `/api/chapters/parse` | body `{ files:[绝对路径] }` → `{ chapters:[...] }` |
| POST | `/api/job/start` | body `{ bookId, volume?, chapters, options:{ intervalMs, retries, dryRun, skipExisting } }` → `{ jobId }` |
| GET | `/api/job/events` | SSE：`chapter-start / chapter-filled / chapter-published / chapter-failed / job-done / log` |
| POST | `/api/job/pause` / `resume` / `stop` | 任务控制 |
| POST | `/api/browser/close` | 关闭浏览器上下文 |

SSE 事件统一结构：`{ type, index, total, serial, title, status, message, ts }`。

### 5.4 关键实现细节

- 浏览器启动优先 `channel: 'chrome'`（复用本机 Chrome，免下载 Chromium）；失败回退 `chromium` 并提示执行 `npx playwright install chromium`。
- 所有点击/填写封装 `waitAndClick` / `waitForState`，单步超时 20s；失败自动截图到 `engine/data/debug/{jobId}-{index}.png` 并在事件中带上路径。
- 文本输入采用 `page.keyboard.insertText`（对中文/Emoji 安全）；正文按段插入并在段间插入换行，最后比对。
- 账号风险控制：单日累计正文字数超过 50000 时在任务开始前给出警告（不阻断，用户已选择立即发布）；章节间隔下限 3000ms。
- 引擎日志同时写文件 `engine/data/engine.log`，便于界面外排查。

---

## 六、Flutter 应用设计

### 6.1 页面与流程

1. **启动页**：检查 Node 是否存在 → 启动引擎 → 健康检查；失败展示具体错误（Node 未安装 / 端口占用 / 依赖未安装）。
2. **登录页**：按钮"打开登录窗口" → 引擎启动 Chrome 并跳转 `https://fanqienovel.com/main/writer/`；提示用番茄 App 扫码；每 2s 轮询登录状态，成功后进入下一步（也提供"我已登录"手动确认兜底）。
3. **作品页**：输入框粘贴作品链接 → 调 `/api/books/resolve`；或"读取我的作品"拉取列表；选定后拉取分卷列表并选择目标分卷（默认"不切换/当前分卷"）。
4. **章节页**：`file_selector` 选目录或多文件 → `/api/chapters/parse` → 章节表格（序号可编辑、标题可编辑、字数、警告）；支持移除、上移/下移；全部校验通过后"开始上传"。
5. **上传页**：展示总体进度、当前章节、每章状态（待处理/填写中/已发布/审核中未确认/失败）、失败原因与截图路径；支持暂停/继续/停止；结束后展示汇总（成功/失败/跳过）。
6. **设置页**：间隔毫秒、重试次数、安全模式（只填不发布）、跳过已存在章节、引擎端口；持久化到 `shared_preferences`。

### 6.2 状态与通信

- `AppState extends ChangeNotifier`：`engineReady / loggedIn / book / volumes / chapters / job` 状态机。
- `EngineClient`：基于 `http` 封装各 API；SSE 用 `http.Request` + `StreamedResponse` 逐行解析 `data: {...}`。
- `EngineProcess`：启动子进程（`Process.start('node', ['server.js','--port','7788'], workingDirectory: engineDir)`），捕获 stdout 写日志，应用退出时 `kill`；端口占用时提示关闭旧进程。
- 引擎目录解析：开发态 `<项目根>/engine`；打包态 `<exe 同级>/engine`（查找失败给出路径设置提示）。

### 6.3 UI 约束

- Material 3、中文文案、单窗口（`window_manager` 可选，暂不引入以减依赖）。
- 只做必要交互，不引入路由库；用 `Navigator` 简单 push/pop。

---

## 七、实施步骤（按顺序执行）

1. **脚手架**：`flutter create --project-name fanqie_uploader --org fanqie --platforms windows .`；修改 `pubspec.yaml` 加入依赖；`flutter pub get`。
2. **引擎骨架**：`engine/package.json`（`express`、`playwright`、`iconv-lite`），`npm install`；实现 `config.js`、`server.js`（健康检查 + 浏览器启动 + SSE 通路）。
3. **章节解析**：实现 `chapters.js`（编码回退、文件名解析、中文数字转换、警告生成）；用临时脚本跑真实样例校验解析结果。
4. **页面自动化**：实现 `browser.js`（持久化上下文、登录判定、通用等待/截图）与 `fanqie.js`（作品/分卷抓取、单章发布状态机、`dryRun` 截断）。
5. **任务队列**：`job.js` 实现入队、逐章执行、暂停/恢复/停止、重试与连续失败熔断、SSE 事件发射、任务结果落盘 `data/last-job.json`。
6. **Flutter 服务层**：`engine_process.dart`、`engine_client.dart`、`settings_store.dart`、`models/*`。
7. **Flutter 界面**：按 6.1 实现五个页面并串联到 `AppState`。
8. **编译与联调**：`flutter analyze`；`flutter build windows --release`；启动引擎验证 `/api/health`；启动 App 验证引擎自动拉起。
9. **真机验证**（需用户配合扫码）：
   - 扫码登录 → 确认登录状态被识别；
   - 导入 1 个章节文件 → `dryRun` 填到最终弹窗 → 检查内容/章号/分卷/是否使用AI；
   - 关闭安全模式，真实发布 1 章 → 回章节管理页确认状态；
   - 再跑 3~5 章批量，验证间隔、进度与失败重试。

---

## 八、假设与决策

| 项目 | 决策 |
|---|---|
| 应用形态 | Flutter Windows 桌面应用（非 Web、非 Electron） |
| 自动化实现 | Flutter UI + 本地 Node/Playwright 引擎（独立进程，localhost HTTP+SSE） |
| 登录方式 | 扫码登录，登录态存于 `engine/data/profile`，重启后自动复用 |
| 稿源 | 一章一个 `.txt` / `.md` 文件；支持目录批量导入；不做 docx 解析 |
| 章节最终状态 | **立即发布**（默认）；另提供"只填不发布"安全开关 |
| 分卷 | 默认沿用章节管理页当前分卷，允许用户显式选择 |
| 章号 | 优先取文件名；无法解析时按顺序自动递增 |
| 发布次数上限 | 仅做 50,000 字/日 提醒，不硬性阻断 |
| 作品范围 | 单次任务只对一本书上传，可多次执行 |

## 九、风险与应对

1. **页面选择器漂移**：语义优先 + CSS 降级 + 零匹配/多匹配时截图诊断，选择器集中在 `config.js` 便于维护。
2. **富文本编辑器输入不可靠**：插入后回读校验；失败标记并重试；保留"只填不发布"用于先验证。
3. **立即发布误操作风险**：默认安全模式需用户主动关闭；单章试跑为验证流程的必经步骤；最终弹窗二次校验标题与分卷。
4. **Node 环境依赖**：启动页明确检测与提示；引擎目录/端口错误给出可执行修复建议。
5. **登录态失效**：轮询登录状态，失效时在 UI 提示重新扫码，不影响已有任务数据。

## 十、验证清单

- [ ] `node --check` 通过所有引擎 JS 文件；`npm install` 成功
- [ ] `/api/health` 返回 `ok: true`；Chrome 可由引擎拉起
- [ ] 章节解析对 UTF-8 / GBK、中文章号、无章号文件名给出正确结果
- [ ] `flutter analyze` 无 error；`flutter build windows --release` 产物可启动
- [ ] 扫码登录被识别，重启应用后仍保持登录
- [ ] `dryRun` 单章填到最终弹窗，内容与回读一致，未点击确认发布
- [ ] 真实发布单章后，章节管理页出现对应行且状态为 `审核中`/`已发布`
- [ ] 3~5 章批量执行时进度事件连续、失败重试与暂停/停止生效
