const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright-core');
const config = require('./config');

let browserContext = null;
let browserHeadless = false;
let launchingPromise = null;

function isRunning() {
  return browserContext !== null;
}

async function getPage() {
  if (!browserContext) throw new Error('浏览器尚未启动，请先点击“打开登录窗口”');
  const pages = browserContext.pages().filter((p) => !p.isClosed());
  if (pages.length) return pages[0];
  return browserContext.newPage();
}

async function startBrowser(options = {}) {
  const wantHeadless = !!options.headless;
  if (browserContext) {
    if (wantHeadless === browserHeadless) return getPage();
    // 切换窗口形态：先关闭旧上下文，登录态会通过持久化配置保留
    await closeBrowser();
  }
  if (launchingPromise) return launchingPromise;

  launchingPromise = (async () => {
    fs.mkdirSync(config.PROFILE_DIR, { recursive: true });
    const baseOptions = {
      headless: wantHeadless,
      viewport: wantHeadless ? { width: 1440, height: 900 } : null,
      locale: 'zh-CN',
      acceptDownloads: true,
      args: wantHeadless
        ? ['--disable-blink-features=AutomationControlled']
        : ['--start-maximized', '--disable-blink-features=AutomationControlled'],
    };

    // 启动优先级：本机 Chrome → 本机 Edge（Windows 自带，覆盖未装 Chrome 的机器）→ Playwright 内置 Chromium
    const attempts = [
      { label: '本机 Chrome', options: { ...baseOptions, channel: 'chrome' } },
      { label: '本机 Edge', options: { ...baseOptions, channel: 'msedge' } },
      { label: 'Playwright 内置 Chromium', options: baseOptions },
    ];
    const failures = [];
    let ctx;
    for (const attempt of attempts) {
      try {
        ctx = await chromium.launchPersistentContext(config.PROFILE_DIR, attempt.options);
        config.log(`浏览器已通过${attempt.label}启动`);
        break;
      } catch (err) {
        config.log(`使用${attempt.label}启动失败：${err.message.split('\n')[0]}`);
        failures.push(`${attempt.label}：${err.message.split('\n')[0]}`);
      }
    }
    if (!ctx) {
      const detail = failures.join('\n');
      // ProcessSingleton / 拒绝访问 基本都是 profile 目录不可写或被占用引起的
      const permissionIssue = /ProcessSingleton|Access is denied|EACCES|EPERM|拒绝访问/i.test(detail);
      const advice = permissionIssue
        ? '检测到登录数据目录无法使用（权限不足或已被占用）。请先关闭所有自动打开的浏览器窗口后重试；若程序安装在 C:\\Program Files 下且以普通用户运行，请右键程序选择“以管理员身份运行”，或安装最新版本（登录数据已迁移到用户目录，不再需要管理员权限）。'
        : '请确认本机已安装 Chrome 或 Edge 后重试。';
      throw new Error(
        `浏览器启动失败，已依次尝试 Chrome / Edge / 内置 Chromium：\n${detail}\n${advice}\n数据目录：${config.DATA_DIR}`
      );
    }

    browserContext = ctx;
    browserHeadless = wantHeadless;
    ctx.on('close', () => {
      browserContext = null;
      config.log('浏览器上下文已关闭');
    });

    const page = await getPage();
    config.log(wantHeadless ? '浏览器已启动（后台模式，二维码显示在应用内）' : '浏览器已启动（窗口模式）');
    try {
      await page.goto(wantHeadless ? config.LOGIN_URL : config.WRITER_HOME, {
        waitUntil: 'domcontentloaded',
        timeout: 30000,
      });
    } catch (err) {
      config.log(`打开页面失败：${err.message}`);
    }
    return page;
  })();

  try {
    return await launchingPromise;
  } finally {
    launchingPromise = null;
  }
}

async function closeBrowser() {
  const ctx = browserContext;
  browserContext = null;
  if (ctx) {
    try {
      await ctx.close();
    } catch (err) {
      config.log(`关闭浏览器失败：${err.message}`);
    }
  }
}

/**
 * 退出登录：清空番茄站点的登录凭据（cookie + 本地存储）并关闭浏览器窗口。
 * 浏览器未运行时直接视为已退出，下次启动浏览器即为未登录状态。
 */
async function logout() {
  const ctx = browserContext;
  if (ctx) {
    try {
      for (const page of ctx.pages()) {
        try {
          await page.evaluate(() => {
            try {
              window.localStorage.clear();
              window.sessionStorage.clear();
            } catch (err) {
              // 跨域或页面已关闭时忽略
            }
          });
        } catch (err) {
          // 页面已关闭或无法注入时不阻塞退出流程
        }
      }
      await ctx.clearCookies();
      config.log('已清除登录凭据（cookie 与本地存储）');
    } catch (err) {
      config.log(`清除登录凭据失败：${err.message}`);
    }
  }
  await closeBrowser();
  return { running: false, loggedIn: false, hint: '已退出登录，请重新扫码' };
}

async function getLoginState() {
  if (!browserContext) {
    return { running: false, loggedIn: false, currentUrl: '', hint: '浏览器尚未启动' };
  }
  const page = await getPage();
  const currentUrl = page.url();
  if (!currentUrl || currentUrl === 'about:blank') {
    return { running: true, loggedIn: false, currentUrl, hint: '浏览器已启动，等待页面加载' };
  }
  if (/login|passport/i.test(currentUrl)) {
    return { running: true, loggedIn: false, currentUrl, hint: '请使用番茄作家助手 App 扫描应用内的二维码' };
  }

  let markers = [];
  try {
    markers = await page.evaluate(() => {
      const text = (document.body && document.body.innerText) || '';
      const words = ['作品管理', '新建章节', '我的作品', '作家助手', '全部作品', '数据看板'];
      return words.filter((word) => text.includes(word));
    });
  } catch (err) {
    // 页面切换过程中读取 DOM 可能失败，按未登录处理
  }

  const loggedIn = markers.length > 0;
  return {
    running: true,
    loggedIn,
    currentUrl,
    markers,
    hint: loggedIn ? '已登录' : '未检测到登录态，请在打开的窗口中扫码登录',
  };
}

const QR_IMAGE_SELECTOR = 'img.slogin-qrcode-scan-page__content__code__img';

async function getLoginQr() {
  if (!browserContext && !launchingPromise) {
    await startBrowser({ headless: true });
  }
  const page = await getPage();
  if (!/login|passport/i.test(page.url())) {
    const state = await getLoginState();
    if (state.loggedIn) {
      return { available: false, loggedIn: true, browserRunning: true, hint: '已登录，无需扫码' };
    }
    try {
      await page.goto(config.LOGIN_URL, { waitUntil: 'domcontentloaded', timeout: 30000 });
    } catch (err) {
      throw new Error(`打开登录页失败：${err.message}`);
    }
  }

  let image = await firstVisible(page, [QR_IMAGE_SELECTOR], 1500);
  if (!image) {
    // 登录页默认可能是「验证码登录」页签，需要切到「扫码登录」
    await page.waitForTimeout(400);
    await clickText(page, ['扫码登录'], { timeoutMs: 3000 });
    image = await firstVisible(page, [QR_IMAGE_SELECTOR], 8000);
  }
  if (!image) throw new Error('未在登录页找到二维码，请点击“打开登录窗口”手动扫码');

  // 刚切到扫码页签时，图片可能还是空白占位图，等真正的二维码数据生成
  const src = await waitQrSrc(image, 6000);
  let dataUrl;
  if (src.startsWith('data:image')) {
    dataUrl = src;
  } else {
    const buffer = await image.screenshot({ type: 'png' });
    dataUrl = `data:image/png;base64,${buffer.toString('base64')}`;
  }

  return {
    available: true,
    loggedIn: false,
    browserRunning: true,
    image: dataUrl,
    hint: '打开番茄小说或番茄作家助手 App 扫一扫',
    updatedAt: new Date().toISOString(),
  };
}

async function waitQrSrc(image, timeoutMs) {
  const deadline = Date.now() + timeoutMs;
  let src = '';
  while (Date.now() < deadline) {
    try {
      src = (await image.getAttribute('src', { timeout: 1000 })) || '';
    } catch (err) {
      src = '';
    }
    // 真正的二维码 PNG 体积明显大于占位图（base64 长度约 3KB 以上）
    if (src.length >= 2000) return src;
    await new Promise((resolve) => setTimeout(resolve, 400));
  }
  if (src.startsWith('data:image')) throw new Error('二维码尚未生成，请稍后刷新');
  return src;
}

async function firstVisible(page, selectors, timeoutMs = 3000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    for (const selector of selectors) {
      const locator = page.locator(selector).first();
      try {
        if (await locator.isVisible()) return locator;
      } catch (err) {
        // 忽略无效选择器
      }
    }
    await page.waitForTimeout(200);
  }
  return null;
}

async function clickFirst(page, selectors, options = {}) {
  const { timeoutMs = 10000, label = selectors[0], enabled = true } = options;
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    for (const selector of selectors) {
      const locator = page.locator(selector).first();
      try {
        if (!(await locator.isVisible())) continue;
        if (enabled && (await locator.isDisabled())) continue;
        await locator.click({ timeout: 3000 });
        config.log(`已点击：${label}（${selector}）`);
        return selector;
      } catch (err) {
        // 继续尝试下一个选择器
      }
    }
    await page.waitForTimeout(300);
  }
  throw new Error(`找不到可点击的元素：${label}`);
}

async function clickText(page, texts, options = {}) {
  const { timeoutMs = 8000 } = options;
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    for (const text of texts) {
      const candidates = [
        page.getByRole('button', { name: text, exact: false }),
        page.locator(`button:has-text("${text}")`),
        page.getByText(text, { exact: false }),
      ];
      for (const locator of candidates) {
        try {
          const first = locator.first();
          if (await first.isVisible()) {
            await first.click({ timeout: 3000 });
            config.log(`已点击文本：${text}`);
            return true;
          }
        } catch (err) {
          // 继续尝试
        }
      }
    }
    await page.waitForTimeout(300);
  }
  return false;
}

async function visibleDialogs(page) {
  const dialogs = page.locator('[role="dialog"], [role="alertdialog"], .arco-modal, .byte-modal, .reactour__helper');
  const count = await dialogs.count().catch(() => 0);
  const result = [];
  for (let i = 0; i < count; i += 1) {
    const dialog = dialogs.nth(i);
    try {
      if (!(await dialog.isVisible())) continue;
      const text = (await dialog.innerText({ timeout: 1000 }).catch(() => '')) || '';
      result.push({ locator: dialog, text: text.replace(/[\u200b\u200c\u200d\ufeff]/g, '') });
    } catch (err) {
      // 忽略已消失的弹窗
    }
  }
  return result;
}

async function screenshot(page, name) {
  try {
    const safe = String(name).replace(/[^\w\u4e00-\u9fa5-]+/g, '_').slice(0, 80);
    const file = path.join(config.DEBUG_DIR, `${safe}-${Date.now()}.png`);
    await page.screenshot({ path: file, fullPage: false });
    config.log(`已保存截图：${file}`);
    return file;
  } catch (err) {
    config.log(`截图失败：${err.message}`);
    return null;
  }
}

async function waitForText(page, texts, timeoutMs = 15000) {
  const list = Array.isArray(texts) ? texts : [texts];
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const found = await page.evaluate((words) => {
        const content = (document.body && document.body.innerText) || '';
        return words.some((word) => content.includes(word));
      }, list);
      if (found) return true;
    } catch (err) {
      // 继续等待
    }
    await page.waitForTimeout(400);
  }
  return false;
}

module.exports = {
  startBrowser,
  closeBrowser,
  logout,
  getPage,
  getLoginState,
  getLoginQr,
  isRunning,
  firstVisible,
  clickFirst,
  clickText,
  visibleDialogs,
  screenshot,
  waitForText,
  CONFIG: config,
};
