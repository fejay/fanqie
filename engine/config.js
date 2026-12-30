const fs = require('fs');
const path = require('path');

const LEGACY_DATA_DIR = path.join(__dirname, 'data');
// 运行时数据（登录态 profile、日志、截图）必须放在用户可写目录：
// 安装目录默认在 Program Files，标准用户没有写权限，浏览器会以 ProcessSingleton 报错
const DATA_DIR = process.env.FANQIE_DATA_DIR
  ? path.resolve(process.env.FANQIE_DATA_DIR)
  : process.env.LOCALAPPDATA
    ? path.join(process.env.LOCALAPPDATA, 'FanqieUploader')
    : LEGACY_DATA_DIR;
const PROFILE_DIR = path.join(DATA_DIR, 'profile');
const DEBUG_DIR = path.join(DATA_DIR, 'debug');
const LOG_FILE = path.join(DATA_DIR, 'engine.log');
const LAST_JOB_FILE = path.join(DATA_DIR, 'last-job.json');

// 老版本把数据放在安装目录，首次运行新版本时把登录态搬过来，避免重新扫码
function migrateLegacyData() {
  if (DATA_DIR === LEGACY_DATA_DIR) return;
  try {
    const legacyProfile = path.join(LEGACY_DATA_DIR, 'profile');
    // 目标目录可能已被上次启动创建成空目录，空目录也要继续迁移
    const profileMissing =
      !fs.existsSync(PROFILE_DIR) || fs.readdirSync(PROFILE_DIR).length === 0;
    if (profileMissing && fs.existsSync(legacyProfile)) {
      fs.mkdirSync(DATA_DIR, { recursive: true });
      fs.cpSync(legacyProfile, PROFILE_DIR, {
        recursive: true,
        // 跳过上一次异常退出残留的锁文件，否则新位置仍会被判定为“已被占用”
        filter: (src) => !/^Singleton(Lock|Cookie|Socket)$/i.test(path.basename(src)),
      });
    }
    const legacyLastJob = path.join(LEGACY_DATA_DIR, 'last-job.json');
    if (fs.existsSync(legacyLastJob) && !fs.existsSync(LAST_JOB_FILE)) {
      fs.copyFileSync(legacyLastJob, LAST_JOB_FILE);
    }
  } catch (err) {
    // 迁移失败不阻塞启动，最多重新扫码登录
  }
}

migrateLegacyData();

for (const dir of [DATA_DIR, PROFILE_DIR, DEBUG_DIR]) {
  fs.mkdirSync(dir, { recursive: true });
}

const BASE_URL = 'https://fanqienovel.com';
const WRITER_HOME = `${BASE_URL}/main/writer/`;
const LOGIN_URL = `${BASE_URL}/main/writer/login`;
const CHAPTER_MANAGE_URL = (bookId) => `${BASE_URL}/main/writer/chapter-manage/${bookId}`;

const DEFAULT_PORT = 7788;

const DEFAULTS = {
  intervalMs: 5000,
  retries: 2,
  dryRun: false,
  skipExisting: true,
  stepTimeoutMs: 20000,
  dailyCharWarn: 50000,
};

const SELECTORS = {
  newChapter: [
    'a[href*="/publish/"][href*="enter_from=newchapter"]',
    'a:has-text("新建章节")',
    'button:has-text("新建章节")',
  ],
  serialInput: [
    'input.serial-input:not(.serial-editor-input-hint-area)',
    'input[inputmode="numeric"]',
    'input[placeholder="章节号"]',
    'input[aria-label="章节号"]',
  ],
  titleInput: [
    'input[placeholder="请输入标题"]',
    'input[aria-label="标题"]',
  ],
  bodyEditor: ['[contenteditable="true"]'],
  saveDraft: [
    'button:has-text("存草稿")',
    '.auto-editor-save-btn',
  ],
  next: [
    'button:has-text("下一步")',
    '.publish-button.auto-editor-next',
  ],
  volumeTrigger: [
    '.chapter-select .serial-select.flat-serial-select.byte-select.byte-select-size-default',
    '.chapter-select .serial-select',
    '.chapter-select .byte-select-view-value',
    '[role="combobox"]',
  ],
  volumeOption: [
    '.byte-select-popup .byte-select-option.chapter-select-option',
    '.byte-select-option',
    '[role="option"]',
  ],
  editVolumeButton: ['button:has-text("编辑分卷")'],
  volumeModal: ['.serial-modal.chapter-volume'],
  volumeRow: ['.chapter-volume-list-item'],
  volumeAddButton: ['.chapter-volume-footer-add-volume'],
  volumeNameInput: ['input[placeholder="请输入分卷名字"]'],
  volumeConfirmIcon: ['.tomato-confirm'],
  volumeDeleteIcon: ['.tomato-delete'],
  chapterRow: ['.arco-table-tr'],
  chapterDeleteIcon: ['.auto-editor-chapter-delete'],
  publishConfirmButton: [
    'button:has-text("确认发布")',
    'button[aria-label="确认发布"]',
  ],
};

function timestamp() {
  const d = new Date();
  const pad = (n, size = 2) => String(n).padStart(size, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}.${pad(d.getMilliseconds(), 3)}`;
}

function log(...args) {
  const line = `[${timestamp()}] ${args.map((a) => (typeof a === 'string' ? a : JSON.stringify(a))).join(' ')}`;
  try {
    fs.appendFileSync(LOG_FILE, line + '\n');
  } catch (err) {
    // 日志写入失败不应影响主流程
  }
  try {
    console.log(line);
  } catch (err) {
    // 父进程退出后 stdout 管道断开，console.log 会抛 EPIPE，绝不能让日志把引擎打死
  }
}

module.exports = {
  DATA_DIR,
  PROFILE_DIR,
  DEBUG_DIR,
  LOG_FILE,
  LAST_JOB_FILE,
  BASE_URL,
  WRITER_HOME,
  LOGIN_URL,
  CHAPTER_MANAGE_URL,
  DEFAULT_PORT,
  DEFAULTS,
  SELECTORS,
  log,
};
