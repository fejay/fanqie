const path = require('path');
const { chromium } = require('playwright-core');
const config = require('./config');
(async () => {
  const context = await chromium.launchPersistentContext(path.join(__dirname, 'data', 'profile'), {
    channel: 'chrome', headless: true, viewport: { width: 1440, height: 900 },
    locale: 'zh-CN', acceptDownloads: true,
    args: ['--disable-blink-features=AutomationControlled'],
  });
  const page = context.pages()[0] || (await context.newPage());
  await page.goto(config.LOGIN_URL, { waitUntil: 'domcontentloaded', timeout: 30000 });
  await page.waitForTimeout(1500);
  const firstUrl = page.url();
  await page.goto(config.WRITER_HOME, { waitUntil: 'domcontentloaded', timeout: 30000 });
  await page.waitForTimeout(4000);
  const cards = await page.evaluate(() => {
    const out = [];
    const anchors = Array.from(document.querySelectorAll('a[href*="chapter-manage/"]'));
    for (const anchor of anchors.slice(0, 3)) {
      let node = anchor, best = '';
      for (let i = 0; i < 6 && node; i++) {
        node = node.parentElement;
        if (!node) break;
        const t = (node.innerText || '').trim();
        if (t.split('\n').length >= 3) best = t;
      }
      out.push(best.split('\n').map((s) => s.trim()).filter(Boolean));
    }
    return out;
  });
  console.log(JSON.stringify({ firstUrl, finalUrl: page.url(), cards }, null, 2));
  await context.close();
})().catch((err) => { console.error('ERR', err.message); process.exit(1); });
