const config = require('./config');
const browser = require('./browser');

const norm = (s) => String(s || '').replace(/\s+/g, '');

function resolveBookUrl(input) {
  const raw = String(input || '').trim();
  if (!raw) throw new Error('请输入作品链接或作品 ID');

  const numeric = raw.match(/^\d{8,}$/);
  if (numeric) return { bookId: numeric[0], bookName: '' };

  const idMatch = raw.match(/chapter-manage\/(\d+)/) || raw.match(/\/writer\/(\d+)/);
  if (!idMatch) throw new Error('无法从链接中解析作品 ID，请粘贴章节管理页链接');

  const bookId = idMatch[1];
  let bookName = '';
  const afterId = raw.slice(raw.indexOf(bookId) + bookId.length);
  const namePart = afterId.replace(/^[&?]/, '').split(/[&?]/)[0];
  if (namePart && !/^type=/.test(namePart)) {
    try {
      bookName = decodeURIComponent(namePart);
    } catch (err) {
      bookName = namePart;
    }
  }
  return { bookId, bookName };
}

async function gotoChapterManage(page, bookId, timeoutMs = 30000) {
  const url = config.CHAPTER_MANAGE_URL(bookId);
  await page.goto(url, { waitUntil: 'domcontentloaded', timeout: timeoutMs });
  await page.waitForTimeout(1500);
  const ready = await browser.waitForText(page, ['新建章节', '章节管理', '作品管理'], 15000);
  if (!ready) {
    const shot = await browser.screenshot(page, `chapter-manage-${bookId}`);
    throw new Error(`章节管理页未加载完成，请检查是否仍处于登录状态（截图：${shot || '无'}）`);
  }
  await dismissMarketingModals(page);
}

// 运营活动弹窗（如「番茄原创平台全新上线」）只有右上角关闭图标，会挡住新建章节等操作
async function dismissMarketingModals(page) {
  const closeSelectors = [
    '[role="dialog"] [aria-label="Close"]',
    '[role="dialog"] [aria-label="close"]',
    '[role="dialog"] [class*="icon-close"]',
    '[class*="modal"] [class*="icon-close"]',
    '[class*="dialog"] [class*="icon-close"]',
    '.semi-modal-close',
    '.semi-icon-close',
  ];
  for (let round = 0; round < 3; round += 1) {
    let acted = false;
    for (const selector of closeSelectors) {
      const btn = page.locator(selector).first();
      try {
        if (await btn.isVisible()) {
          await btn.click({ timeout: 1500 });
          acted = true;
          config.log(`已关闭运营弹窗（${selector}）`);
          await page.waitForTimeout(400);
        }
      } catch (err) {
        // 该选择器没有可关闭的弹窗，继续
      }
    }
    if (!acted) break;
  }
}

async function fetchBooks(page) {
  await page.goto(config.WRITER_HOME, { waitUntil: 'domcontentloaded', timeout: 30000 });
  await page.waitForTimeout(2000);

  const books = await page.evaluate(() => {
    // 这些是操作按钮文案，不是书名
    const GENERIC = /^(章节管理|创建章节|作品管理|继续写作|去写作)$/;
    const anchors = Array.from(document.querySelectorAll('a[href*="chapter-manage/"]'));
    const seen = new Set();
    const result = [];
    for (const anchor of anchors) {
      const href = anchor.getAttribute('href') || '';
      const match = href.match(/chapter-manage\/(\d+)/);
      if (!match) continue;
      const bookId = match[1];
      if (seen.has(bookId)) continue;
      seen.add(bookId);

      // 链接自带 URL 编码的书名：chapter-manage/{id}&{encodeURIComponent(书名)}?type=1
      let title = '';
      const nameMatch = href.match(/chapter-manage\/\d+&([^?]+)/);
      if (nameMatch) {
        try {
          title = decodeURIComponent(nameMatch[1]);
        } catch (err) {
          title = nameMatch[1];
        }
      }

      // 兜底：向上找作品卡片，取第一行文字（真书名），排除按钮文案
      let cardLines = [];
      if (!title || GENERIC.test(title.trim())) {
        let node = anchor;
        for (let i = 0; i < 5 && node; i += 1) {
          node = node.parentElement;
          if (!node) break;
          if (!/completion-book-item/.test(String(node.className || ''))) continue;
          cardLines = (node.innerText || '').split('\n').map((s) => s.trim());
          const first = cardLines.find((s) => s && !GENERIC.test(s));
          if (first) title = first;
          break;
        }
      }

      // 最新章节：优先带「最新章节/最近更新」前缀的行；兜底在祖先里取文本最完整的卡片
      let latestChapter = '';
      if (cardLines.length === 0) {
        let node = anchor;
        let bestLines = [];
        for (let i = 0; i < 6 && node; i += 1) {
          node = node.parentElement;
          if (!node) break;
          const lines = (node.innerText || '').split('\n').map((s) => s.trim()).filter(Boolean);
          // 行数明显超出单张书卡时说明爬到页面级容器了，停住
          if (lines.length > bestLines.length && lines.length <= 30) bestLines = lines;
        }
        cardLines = bestLines;
      }
      const latestLine = cardLines.find((s) => /最新章节|最近更新|最新[:：]/.test(s));
      if (latestLine) {
        latestChapter = latestLine.replace(/^.*?(最新章节|最近更新|最新)[:：]?\s*/, '').trim();
      } else {
        const chLine = [...cardLines].reverse().find((s) => /第\d+[章话节回]/.test(s) && s !== title);
        if (chLine) latestChapter = chLine.trim();
      }

      if (!title) title = (anchor.innerText || '').replace(/\s+/g, ' ').trim();
      result.push({ bookId, title: String(title).trim().slice(0, 60), latestChapter: String(latestChapter).slice(0, 80) });
    }
    return result;
  });

  return books;
}

async function findVolumeTrigger(page) {
  const candidates = page.locator(
    '[role="combobox"], .chapter-select .serial-select, .chapter-select .byte-select-view-value'
  );
  const count = await candidates.count().catch(() => 0);
  let fallback = null;
  for (let i = 0; i < count; i += 1) {
    const locator = candidates.nth(i);
    try {
      if (!(await locator.isVisible())) continue;
      const text = (await locator.innerText({ timeout: 500 }).catch(() => '')) || '';
      if (/分卷|第.卷|卷/.test(text)) return locator;
      if (!fallback) fallback = locator;
    } catch (err) {
      // 继续检查下一个候选
    }
  }
  return fallback;
}

async function readVolumeOptions(page) {
  const trigger = await findVolumeTrigger(page);
  if (!trigger) throw new Error('未找到分卷下拉框');

  const activeText = (await trigger.innerText({ timeout: 1000 }).catch(() => '')) || '';
  await trigger.click({ timeout: 3000 }).catch(() => {});
  await page.waitForTimeout(600);

  const options = [];
  const optionSelectors = config.SELECTORS.volumeOption.join(', ');
  const locator = page.locator(optionSelectors);
  const count = await locator.count().catch(() => 0);
  for (let i = 0; i < count; i += 1) {
    const item = locator.nth(i);
    try {
      if (!(await item.isVisible())) continue;
      const text = ((await item.innerText({ timeout: 500 }).catch(() => '')) || '').trim();
      if (text && text.length <= 40) options.push(text);
    } catch (err) {
      // 继续
    }
  }
  await page.keyboard.press('Escape').catch(() => {});
  await page.waitForTimeout(300);

  return { volumes: [...new Set(options)], active: activeText.trim() };
}

async function selectVolume(page, volumeName) {
  if (!volumeName) return false;
  const trigger = await findVolumeTrigger(page);
  if (!trigger) throw new Error('未找到分卷下拉框');
  await trigger.click({ timeout: 3000 });
  await page.waitForTimeout(600);

  const optionSelectors = config.SELECTORS.volumeOption.join(', ');
  const options = page.locator(optionSelectors);
  const count = await options.count();
  for (let i = 0; i < count; i += 1) {
    const item = options.nth(i);
    try {
      if (!(await item.isVisible())) continue;
      const text = ((await item.innerText({ timeout: 500 }).catch(() => '')) || '').trim();
      if (text === volumeName || norm(text).includes(norm(volumeName))) {
        await item.click({ timeout: 3000 });
        await page.waitForTimeout(500);
        config.log(`已切换分卷：${volumeName}`);
        return true;
      }
    } catch (err) {
      // 继续匹配
    }
  }
  await page.keyboard.press('Escape').catch(() => {});
  throw new Error(`未找到目标分卷：${volumeName}`);
}

// 编辑器顶栏的分卷入口（书名 - 卷名）才决定新章节归属到哪个分卷；
// 点击后弹出分卷模态框（.editor-volume-list-item 选项 + 确定），章节管理页的下拉只是列表筛选器
async function selectEditorVolume(editorPage, volumeName) {
  if (!volumeName) return false;
  const trigger = editorPage.locator('.publish-maintain-volume, .publish-header-volume-wrap').first();
  if (!(await trigger.isVisible().catch(() => false))) {
    throw new Error('编辑器顶栏未找到分卷入口，无法选择分卷');
  }

  const currentText = ((await trigger.innerText({ timeout: 1000 }).catch(() => '')) || '').replace(/\s+/g, '');
  if (currentText.includes(norm(volumeName))) {
    config.log(`编辑器分卷已是目标分卷：${volumeName}`);
    return true;
  }

  await trigger.click({ timeout: 3000 });
  // 等分卷模态框出现
  const modal = editorPage.locator('.serial-modal.editor-volume, [class*="editor-volume"]').first();
  await modal.waitFor({ state: 'visible', timeout: 5000 }).catch(() => {});
  if (!(await modal.isVisible().catch(() => false))) {
    throw new Error('点击分卷入口后未弹出分卷选择框');
  }

  const items = modal.locator('.editor-volume-list-item');
  const count = await items.count();
  let matched = false;
  for (let i = 0; i < count; i += 1) {
    const item = items.nth(i);
    const text = ((await item.innerText({ timeout: 500 }).catch(() => '')) || '').trim();
    if (text === volumeName || norm(text).includes(norm(volumeName))) {
      await item.click({ timeout: 3000 });
      matched = true;
      break;
    }
  }
  if (!matched) {
    await editorPage.keyboard.press('Escape').catch(() => {});
    throw new Error(`分卷选择框中未找到：${volumeName}`);
  }

  await editorPage.waitForTimeout(300);
  // 点确定保存选择
  const okBtn = modal.locator('button:has-text("确定")').first();
  if (!(await okBtn.isVisible().catch(() => false))) {
    throw new Error('分卷选择框未找到确定按钮');
  }
  await okBtn.click({ timeout: 3000 });
  await editorPage.waitForTimeout(600);
  config.log(`编辑器已选择分卷：${volumeName}`);
  return true;
}

// 打开章节管理页右上角的「编辑分卷」弹窗
async function openVolumeModal(page, bookId) {
  await gotoChapterManage(page, bookId);
  await dismissMarketingModals(page);
  const trigger = page.locator(config.SELECTORS.editVolumeButton.join(', ')).first();
  await trigger.waitFor({ state: 'visible', timeout: 10000 });
  await trigger.click({ timeout: 5000 });
  const modal = page.locator(config.SELECTORS.volumeModal.join(', ')).first();
  await modal.waitFor({ state: 'visible', timeout: 10000 });
  await page.waitForTimeout(500);
  return modal;
}

// 统计指定分卷下的章节行数，删除前用于确认是空分卷
async function countChaptersInVolume(page, bookId, volumeName) {
  await gotoChapterManage(page, bookId);
  await selectVolume(page, volumeName);
  await page.waitForTimeout(1200);
  const rows = page.locator(config.SELECTORS.chapterRow.join(', '));
  const count = await rows.count().catch(() => 0);
  let chapters = 0;
  for (let i = 0; i < count; i += 1) {
    const text = ((await rows.nth(i).innerText({ timeout: 500 }).catch(() => '')) || '');
    if (/第\s*\d+\s*章/.test(text)) chapters += 1;
  }
  return chapters;
}

async function collectVolumeNames(modal) {
  const items = modal.locator(config.SELECTORS.volumeRow.join(', '));
  const count = await items.count().catch(() => 0);
  const names = [];
  for (let i = 0; i < count; i += 1) {
    const text = ((await items.nth(i).innerText({ timeout: 500 }).catch(() => '')) || '').trim();
    if (text) names.push(text);
  }
  return names;
}

// 新建分卷：卷号由番茄自动递增，用户只需填卷名
async function createVolume(page, params) {
  const bookId = String((params && params.bookId) || '');
  const name = String((params && params.name) || '').trim();
  if (!/^\d+$/.test(bookId)) throw new Error('bookId 无效');
  if (!name) throw new Error('分卷名称不能为空');
  if (name.length > 16) throw new Error('分卷名称最多 16 个字');

  const modal = await openVolumeModal(page, bookId);
  const addButton = modal.locator(config.SELECTORS.volumeAddButton.join(', ')).first();
  await addButton.click({ timeout: 5000 });

  const editorRow = modal.locator('.chapter-volume-list-item-edit').first();
  const input = editorRow.locator(config.SELECTORS.volumeNameInput.join(', ')).first();
  await input.waitFor({ state: 'visible', timeout: 8000 });
  await input.fill(name);
  await page.waitForTimeout(300);
  await editorRow.locator(config.SELECTORS.volumeConfirmIcon.join(', ')).first().click({ timeout: 5000 });
  await page.waitForTimeout(900);

  // 番茄有「暂不支持创建多个无章节的分卷」等限制，确认后行还在就是被拒了
  if (await editorRow.isVisible().catch(() => false)) {
    const notices = await collectNotices(page);
    throw new Error(
      `番茄拒绝新建分卷${notices.length ? `：${notices[0]}` : '（未出现可读提示，可能是已有空分卷或卷名重复）'}`
    );
  }

  const okButton = modal.locator('.byte-modal-footer button:has-text("确定")').first();
  await okButton.click({ timeout: 8000 });
  await page.waitForTimeout(1500);

  const result = await readVolumeOptions(page);
  if (!result.volumes.some((item) => norm(item).includes(norm(name)))) {
    throw new Error(`新建分卷后未在列表中找到「${name}」，请到番茄后台核对`);
  }
  config.log(`已新建分卷：${name}`);
  return result;
}

// 删除分卷：先查卷内章节数，非空直接拒绝，避免误删已发布章节
async function deleteVolume(page, params) {
  const bookId = String((params && params.bookId) || '');
  const volumeName = String((params && params.volume) || '').trim();
  if (!/^\d+$/.test(bookId)) throw new Error('bookId 无效');
  if (!volumeName) throw new Error('请先选择要删除的分卷');

  const chapters = await countChaptersInVolume(page, bookId, volumeName);
  if (chapters > 0) {
    throw new Error(`「${volumeName}」下还有 ${chapters} 个章节，只允许删除空分卷`);
  }

  const modal = await openVolumeModal(page, bookId);
  const names = await collectVolumeNames(modal);
  const index = names.findIndex((item) => norm(item) === norm(volumeName));
  if (index < 0) throw new Error(`分卷列表中未找到「${volumeName}」`);

  const row = modal.locator(config.SELECTORS.volumeRow.join(', ')).nth(index);
  await row.locator(config.SELECTORS.volumeDeleteIcon.join(', ')).first().click({ timeout: 5000 });
  await page.waitForTimeout(800);

  // 删除确认是嵌在分卷弹窗里的内联面板：取消 / 确认删除
  const confirmDelete = modal.locator('button:has-text("确认删除")').first();
  if (!(await confirmDelete.isVisible().catch(() => false))) {
    throw new Error('点击删除后未出现「确认删除」按钮，请到番茄后台人工删除');
  }
  await confirmDelete.click({ timeout: 5000 });
  await page.waitForTimeout(1000);

  // 关闭「编辑分卷」弹窗才算提交删除
  const okButton = modal.locator('.byte-modal-footer button:has-text("确定")').first();
  if (!(await okButton.isEnabled().catch(() => false))) {
    throw new Error('删除未提交：分卷弹窗的确定按钮不可用');
  }
  await okButton.click({ timeout: 5000 });
  await page.waitForTimeout(1800);

  const result = await readVolumeOptions(page);
  if (result.volumes.some((item) => norm(item) === norm(volumeName))) {
    throw new Error(`删除分卷未生效，「${volumeName}」仍在列表中`);
  }
  config.log(`已删除分卷：${volumeName}`);
  return result;
}

async function chapterExists(page, serial, title) {
  try {
    const text = await page.evaluate(() => (document.body && document.body.innerText) || '');
    return norm(text).includes(norm(`第${serial}章`)) && norm(text).includes(norm(title));
  } catch (err) {
    return false;
  }
}

async function readFirstChapterRow(page) {
  const rows = page.locator(config.SELECTORS.chapterRow.join(', '));
  const count = await rows.count().catch(() => 0);
  for (let i = 0; i < count; i += 1) {
    const text = ((await rows.nth(i).innerText({ timeout: 500 }).catch(() => '')) || '')
      .replace(/\s+/g, ' ')
      .trim();
    if (/第\s*\d+\s*章/.test(text)) {
      return { index: i, text };
    }
  }
  return null;
}

// 删除作品下所有章节：逐卷把每一行点「删除」并确认，直到该卷与其它卷都清空
async function deleteAllChapters(page, params) {
  const bookId = String((params && params.bookId) || '');
  if (!/^\d+$/.test(bookId)) throw new Error('bookId 无效');

  await gotoChapterManage(page, bookId);
  await dismissMarketingModals(page);
  const options = await readVolumeOptions(page);
  const volumes = options.volumes.slice();
  let deleted = 0;

  for (const volume of volumes) {
    await selectVolume(page, volume);
    await page.waitForTimeout(1200);
    let guard = 0;
    while (guard < 400) {
      guard += 1;
      const first = await readFirstChapterRow(page);
      if (!first) break;

      const row = page.locator(config.SELECTORS.chapterRow.join(', ')).nth(first.index);
      await row.locator(config.SELECTORS.chapterDeleteIcon.join(', ')).first().click({ timeout: 5000 });
      await page.waitForTimeout(700);

      const confirm = page.locator('.arco-modal button', { hasText: /^删除$/ }).last();
      await confirm.waitFor({ state: 'visible', timeout: 5000 });
      await confirm.click({ timeout: 5000 });

      // 等列表刷新，首行没变说明删除没生效，直接中止避免反复点同一行
      let changed = false;
      for (let i = 0; i < 4; i += 1) {
        await page.waitForTimeout(700);
        const now = await readFirstChapterRow(page);
        if (!now || now.text !== first.text) {
          changed = true;
          break;
        }
      }
      if (!changed) throw new Error(`删除「${first.text}」未生效，已中止，请到番茄后台人工清理`);
      deleted += 1;
      if (deleted % 10 === 0) config.log(`已删除章节 ${deleted} 个，继续清理...`);
    }
    config.log(`分卷「${volume}」下的章节已清空`);
  }

  // 全部卷清完后再复核一次，避免分页/缓存漏掉残留章节
  await gotoChapterManage(page, bookId);
  await page.waitForTimeout(1500);
  const leftover = await readFirstChapterRow(page);
  if (leftover) throw new Error(`仍检测到未删除章节「${leftover.text}」，请重试或人工清理`);

  config.log(`作品全部章节已删除，共 ${deleted} 个`);
  return { deleted, volumes };
}

async function locateBodyEditor(page, timeoutMs = 15000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    const editors = page.locator('[contenteditable="true"]');
    const count = await editors.count().catch(() => 0);
    let best = null;
    let bestScore = 0;
    for (let i = 0; i < count; i += 1) {
      const editor = editors.nth(i);
      try {
        if (!(await editor.isVisible())) continue;
        const box = await editor.boundingBox();
        if (!box || box.width < 300 || box.height < 100) continue;
        const className = ((await editor.getAttribute('class')) || '').toString();
        const score = box.width * box.height + (/ProseMirror/i.test(className) ? 1e9 : 0);
        if (score > bestScore) {
          bestScore = score;
          best = editor;
        }
      } catch (err) {
        // 继续
      }
    }
    if (best) return best;
    await page.waitForTimeout(300);
  }
  throw new Error('未找到正文编辑器');
}

async function dismissGuideDialogs(page) {
  for (let i = 0; i < 6; i += 1) {
    const dialogs = await browser.visibleDialogs(page);
    if (!dialogs.length) return;
    let acted = false;
    for (const dialog of dialogs) {
      if (/错别字|风险|确认发布|确认提交|内容检测方式/.test(dialog.text)) continue;
      for (const word of ['知道了', '我知道了', '完成', '跳过', '关闭', '下一步']) {
        const btn = dialog.locator.locator(`button:has-text("${word}")`).first();
        try {
          if (await btn.isVisible()) {
            await btn.click({ timeout: 2000 });
            acted = true;
            break;
          }
        } catch (err) {
          // 继续
        }
      }
      if (acted) break;
      for (const selector of ['button[aria-label="Close"]', '[aria-label="关闭"]', '.reactour__close-button']) {
        const btn = dialog.locator.locator(selector).first();
        try {
          if (await btn.isVisible()) {
            await btn.click({ timeout: 2000 });
            acted = true;
            break;
          }
        } catch (err) {
          // 继续
        }
      }
      if (acted) break;
    }
    if (!acted) return;
    await page.waitForTimeout(500);
  }
}

async function fillSection(page, selectors, value, label) {
  const input = await browser.firstVisible(page, selectors, 8000);
  if (!input) throw new Error(`未找到${label}输入框`);
  await input.click({ timeout: 3000 });
  await input.fill('');
  await input.fill(String(value));
  const actual = await input.inputValue().catch(() => '');
  if (actual !== String(value)) throw new Error(`${label}写入失败：期望 ${value}，实际 ${actual}`);
}

async function fillBody(page, text) {
  const editor = await locateBodyEditor(page);
  await editor.click({ timeout: 5000 });
  let focused = await page.evaluate(() => {
    const active = document.activeElement;
    return !!(active && active.getAttribute && active.getAttribute('contenteditable') === 'true');
  });
  if (!focused) {
    await editor.click({ timeout: 5000 });
    focused = await page.evaluate(() => {
      const active = document.activeElement;
      return !!(active && active.getAttribute && active.getAttribute('contenteditable') === 'true');
    });
  }
  if (!focused) throw new Error('无法聚焦正文编辑器，已停止以避免误输入');

  await page.keyboard.press('Control+A');
  await page.keyboard.press('Backspace');

  const paragraphs = String(text).split(/\r?\n/);
  for (let i = 0; i < paragraphs.length; i += 1) {
    const paragraph = paragraphs[i];
    if (paragraph) {
      const chunks = paragraph.match(/[\s\S]{1,800}/g) || [];
      for (const chunk of chunks) await page.keyboard.insertText(chunk);
    }
    if (i < paragraphs.length - 1) await page.keyboard.press('Enter');
  }

  const expected = norm(text);
  for (let attempt = 0; attempt < 2; attempt += 1) {
    const actual = norm(await editor.innerText().catch(() => ''));
    if (actual === expected) return true;
    config.log(`正文回读不一致（第 ${attempt + 1} 次），期望 ${expected.length} 字，实际 ${actual.length} 字`);
    await editor.click({ timeout: 5000 });
    await page.keyboard.press('Control+A');
    await page.keyboard.press('Backspace');
    for (let i = 0; i < paragraphs.length; i += 1) {
      const paragraph = paragraphs[i];
      if (paragraph) {
        const chunks = paragraph.match(/[\s\S]{1,800}/g) || [];
        for (const chunk of chunks) await page.keyboard.insertText(chunk);
      }
      if (i < paragraphs.length - 1) await page.keyboard.press('Enter');
    }
  }

  const finalText = norm(await editor.innerText().catch(() => ''));
  if (finalText !== expected) {
    throw new Error(`input-validation-failed：正文回读校验失败（期望 ${expected.length} 字，实际 ${finalText.length} 字）`);
  }
  return true;
}

async function saveDraft(page) {
  const saved = await browser.clickFirst(page, config.SELECTORS.saveDraft, {
    timeoutMs: 5000,
    label: '存草稿',
  }).catch(() => null);
  if (!saved) {
    config.log('未找到“存草稿”按钮，可能已自动保存，继续下一步');
    return false;
  }
  await page.waitForTimeout(1500);
  return true;
}

async function clickInDialog(dialog, words) {
  for (const word of words) {
    const button = dialog.locator(`button:has-text("${word}")`).first();
    try {
      if (await button.isVisible()) {
        await button.click({ timeout: 3000 });
        config.log(`弹窗内点击：${word}`);
        return true;
      }
    } catch (err) {
      // 继续尝试
    }
  }
  return false;
}

async function goNext(page, options) {
  await browser.clickFirst(page, config.SELECTORS.next, { timeoutMs: 15000, label: '下一步' });

  const deadline = Date.now() + Math.max(15000, options.stepTimeoutMs);
  let idle = 0;
  while (Date.now() < deadline) {
    await page.waitForTimeout(700);
    const dialogs = await browser.visibleDialogs(page);
    if (!dialogs.length) {
      idle += 1;
      if (idle >= 3) break;
      continue;
    }
    idle = 0;
    const finalDialog = dialogs.find((dialog) => /确认发布|确认提交/.test(dialog.text));
    if (finalDialog) return finalDialog;

    let handled = false;
    for (const dialog of dialogs) {
      if (/内容检测方式/.test(dialog.text)) {
        // 基础检测不限次数，批量发布时优先使用，避免耗尽全面检测配额
        handled = await clickInDialog(dialog.locator, ['仅基础检测', '全面检测']);
        if (handled) break;
      }
      if (/错别字/.test(dialog.text)) {
        handled = await clickInDialog(dialog.locator, ['提交', '继续提交', '确定']);
        if (handled) break;
      }
      if (/风险/.test(dialog.text)) {
        handled = await clickInDialog(dialog.locator, ['确定', '继续', '提交']);
        if (handled) break;
      }
      handled = await clickInDialog(dialog.locator, ['知道了', '我知道了', '确定', '继续', '跳过', '完成', '关闭']);
      if (handled) break;
    }
    if (!handled) {
      const shot = await browser.screenshot(page, 'publish-dialog-unhandled');
      throw new Error(`出现未识别的拦路弹窗（截图：${shot || '无'}）`);
    }
  }

  const shot = await browser.screenshot(page, 'no-final-dialog');
  const toast = await page
    .evaluate(() => {
      const nodes = Array.from(
        document.querySelectorAll('.arco-message, .byte-message, [role="alert"], [class*="error-message"]')
      );
      return nodes
        .map((n) => (n.innerText || '').trim())
        .filter(Boolean)
        .slice(0, 3)
        .join('；');
    })
    .catch(() => '');
  throw new Error(`未进入最终发布弹窗${toast ? `：${toast}` : ''}（截图：${shot || '无'}）`);
}

async function selectNoAi(page, dialog) {
  const selectorList = ['[role="radio"]', 'label', '.byte-radio', 'input[type="radio"]'];
  for (const selector of selectorList) {
    const nodes = dialog.locator(selector);
    const count = await nodes.count().catch(() => 0);
    for (let i = 0; i < count; i += 1) {
      const node = nodes.nth(i);
      try {
        if (!(await node.isVisible())) continue;
        const text = (await node.innerText({ timeout: 500 }).catch(() => '')) || '';
        const aria = (await node.getAttribute('aria-label')) || '';
        if (!/否/.test(text) && !/否/.test(aria)) continue;
        await node.click({ timeout: 3000 });
        await page.waitForTimeout(500);
        config.log('已选择：是否使用AI → 否');
        return true;
      } catch (err) {
        // 继续
      }
    }
  }
  return false;
}

async function ensureNoSchedule(page, dialog) {
  try {
    const switches = dialog.locator('button[role="switch"], .byte-switch');
    const count = await switches.count();
    for (let i = 0; i < count; i += 1) {
      const item = switches.nth(i);
      if (!(await item.isVisible())) continue;
      const checked =
        (await item.getAttribute('aria-checked')) === 'true' ||
        /checked|open/i.test((await item.getAttribute('class')) || '');
      if (checked) {
        await item.click({ timeout: 3000 });
        config.log('已关闭定时发布开关');
        await page.waitForTimeout(500);
      }
    }
  } catch (err) {
    config.log(`检查定时发布开关失败：${err.message}`);
  }
}

// 番茄的拦截提示多数是 3 秒即消失的 toast，截图往往抓不到；这里持续收集页面提示文字
async function collectNotices(page) {
  return page
    .evaluate(() => {
      const nodes = Array.from(
        document.querySelectorAll('.arco-message, .byte-message, [role="alert"], [class*="message-content"], [class*="toast"]')
      );
      return nodes
        .map((node) => (node.innerText || '').trim())
        .filter((text) => text && text.length <= 120)
        .slice(0, 3);
    })
    .catch(() => []);
}

// 从接口响应 JSON 里挑出提示类字段，避免把整章正文写进日志
function summarizeResponse(body) {
  let json;
  try {
    json = JSON.parse(body);
  } catch (err) {
    return '';
  }
  const found = [];
  const walk = (node, depth) => {
    if (!node || depth > 3 || found.length >= 5) return;
    if (Array.isArray(node)) {
      node.forEach((item) => walk(item, depth + 1));
      return;
    }
    if (typeof node !== 'object') return;
    for (const [key, value] of Object.entries(node)) {
      if (typeof value === 'string' && value.trim()) {
        if (/message|msg|error|err|tip|notice|reason|toast/i.test(key)) {
          found.push(`${key}=${value.trim().slice(0, 100)}`);
        } else if (/^code$/.test(key) && !/^0$/i.test(value.trim())) {
          found.push(`code=${value.trim()}`);
        }
      } else if (typeof value === 'number' && /^code$/i.test(key) && value !== 0) {
        found.push(`code=${value}`);
      } else if (typeof value === 'object') {
        walk(value, depth + 1);
      }
    }
  };
  walk(json, 0);
  return found.slice(0, 5).join(' ');
}

// 监听点击「确认提交」后的发布接口响应，把站点的拒稿原因带回日志
function watchPublishResponses(page) {
  const records = [];
  const pending = [];
  const handler = (response) => {
    try {
      if (response.request().method() !== 'POST') return;
      const url = response.url();
      if (!url.includes('fanqienovel.com')) return;
      if (/\/(collect|monitor|report|track|log)\b|mon\.zijie|volc|sentry/i.test(url)) return;
      pending.push(
        response
          .text()
          .then((body) => {
            const summary = summarizeResponse(body);
            if (response.status() >= 400 || summary) {
              const line = `${response.status()} ${url.split('?')[0].slice(-70)}${summary ? ` ${summary}` : ''}`;
              records.push(line);
              config.log(`发布接口响应：${line}`);
            }
          })
          .catch(() => {})
      );
    } catch (err) {
      // 忽略已销毁的响应
    }
  };
  page.on('response', handler);
  return async () => {
    try {
      page.off('response', handler);
    } catch (err) {
      // 忽略
    }
    await Promise.allSettled(pending);
    return Array.from(new Set(records));
  };
}

// 站点拒绝发布时的措辞（额度、频率等），这类错误重试没有意义
const PUBLISH_LIMIT_RE = /额度|上限|已达|超出|超过|受限|限制|频繁|稍后再试/;

async function finalizePublish(page, chapter, options) {
  const finalDialog = await goNext(page, options);
  const dialog = finalDialog.locator;
  const text = finalDialog.text;
  const titleFlat = norm(`第${chapter.serial}章${chapter.title}`);

  if (!norm(text).includes(norm(chapter.title))) {
    const shot = await browser.screenshot(page, `final-dialog-title-mismatch-${chapter.serial}`);
    throw new Error(`最终弹窗未出现目标章节标题（截图：${shot || '无'}）`);
  }
  if (options.volume && !norm(text).includes(norm(options.volume))) {
    config.log(`警告：最终弹窗未出现分卷名“${options.volume}”，请人工确认`);
  }
  config.log(`最终发布弹窗已确认：${titleFlat}`);

  const aiSelected = await selectNoAi(page, dialog);
  if (!aiSelected) {
    const shot = await browser.screenshot(page, `ai-radio-missing-${chapter.serial}`);
    throw new Error(`最终弹窗未能选择“是否使用AI → 否”（截图：${shot || '无'}）`);
  }

  await ensureNoSchedule(page, dialog);

  if (options.dryRun) {
    await browser.screenshot(page, `dryrun-final-${chapter.serial}`);
    config.log('安全模式：已到达最终发布弹窗，不点击确认发布');
    return { status: 'filled', stage: 'final-modal' };
  }

  const confirmButton = dialog
    .locator('button:has-text("确认发布"), button:has-text("确认提交"), button[aria-label="确认发布"]')
    .first();
  if (!(await confirmButton.isVisible())) {
    const shot = await browser.screenshot(page, `confirm-button-missing-${chapter.serial}`);
    throw new Error(`未找到“确认发布/确认提交”按钮（截图：${shot || '无'}）`);
  }
  const stopWatch = watchPublishResponses(page);
  await confirmButton.click({ timeout: 5000 });
  config.log('已点击确认发布');

  const notices = [];
  const goneDeadline = Date.now() + 20000;
  let stillOpen = true;
  while (Date.now() < goneDeadline) {
    await page.waitForTimeout(500);
    for (const notice of await collectNotices(page)) {
      if (!notices.includes(notice)) {
        notices.push(notice);
        config.log(`页面提示：${notice}`);
      }
    }
    const dialogs = await browser.visibleDialogs(page);
    stillOpen = dialogs.some((item) => /确认发布|确认提交/.test(item.text));
    if (!stillOpen) break;
  }

  const responses = await stopWatch();
  if (stillOpen) {
    const shot = await browser.screenshot(page, `publish-submit-stuck-${chapter.serial}`);
    const reasons = Array.from(new Set([...notices, ...responses])).slice(0, 4).join('；');
    const detail = reasons || '无可见提示，可能是网络或站点校验阻塞';
    const prefix = PUBLISH_LIMIT_RE.test(reasons) ? '发布额度已受限：' : '';
    throw new Error(`${prefix}点击确认发布后弹窗未关闭：${detail}（截图：${shot || '无'}）`);
  }

  return { status: 'submitted', stage: 'submitted' };
}

async function verifyChapter(page, bookId, chapter) {
  await gotoChapterManage(page, bookId);
  await page.waitForTimeout(1500);

  const result = await page.evaluate(
    ({ serial, title }) => {
      const flat = (s) => String(s || '').replace(/\s+/g, '');
      const content = (document.body && document.body.innerText) || '';
      const lines = content.split('\n').map((line) => line.trim()).filter(Boolean);
      const serialTag = flat(`第${serial}章`);
      const titleTag = flat(title);
      const index = lines.findIndex(
        (line) => flat(line).includes(serialTag) && flat(line).includes(titleTag)
      );
      if (index < 0) {
        return { found: flat(content).includes(serialTag) && flat(content).includes(titleTag), status: '未确认' };
      }
      const windowText = lines.slice(index, index + 6).join(' ');
      let status = '未知';
      if (/审核中|待审核/.test(windowText)) status = '审核中';
      else if (/已发布/.test(windowText)) status = '已发布';
      else if (/草稿/.test(windowText)) status = '草稿';
      return { found: true, status, matchedLine: lines[index].slice(0, 80) };
    },
    { serial: chapter.serial, title: chapter.title }
  );

  return result;
}

async function dismissNoticePopovers(page) {
  // 章节管理页可能有「读者纠错」等新功能提示浮层，会挡住新建章节按钮
  for (const word of ['我知道了', '知道了']) {
    const btn = page.locator(`button:has-text("${word}")`).first();
    try {
      if (await btn.isVisible()) {
        await btn.click({ timeout: 2000 });
        config.log(`已关闭提示浮层：${word}`);
        await page.waitForTimeout(300);
      }
    } catch (err) {
      // 没有提示，忽略
    }
  }
}

function findOpenEditorPage(context, bookId) {
  const pages = context.pages().filter((p) => !p.isClosed());
  return (
    pages.find((p) => p.url().includes(`/${bookId}/publish/`) && p.url().includes('enter_from=newchapter')) || null
  );
}

async function openEditorPage(page, bookId) {
  const context = page.context();
  const existing = findOpenEditorPage(context, bookId);
  if (existing) {
    // 旧编辑器页带有上次任务的状态（残留弹窗、已填字段、校验横幅），复用会污染本次填写，一律关闭重开
    config.log('发现旧编辑器标签页，关闭后开新页，避免残留状态污染');
    await existing.close().catch(() => {});
  }

  await dismissNoticePopovers(page);
  await dismissMarketingModals(page);
  const newPagePromise = context.waitForEvent('page', { timeout: 15000 }).catch(() => null);
  await browser.clickFirst(page, config.SELECTORS.newChapter, {
    timeoutMs: 20000,
    label: '新建章节',
  });
  // 番茄的「新建章节」是 target=_blank，编辑器在新标签页打开
  const editorPage = await newPagePromise;
  if (editorPage) {
    await editorPage.waitForLoadState('domcontentloaded', { timeout: 20000 }).catch(() => {});
    config.log(`编辑器已打开：${editorPage.url()}`);
    return editorPage;
  }
  // 兜底：同页跳转的情况
  try {
    await page.waitForURL(/\/publish\//, { timeout: 8000 });
    return page;
  } catch (err) {
    throw new Error('点击新建章节后未进入编辑器页面');
  }
}

function bodyToHtml(body) {
  const escape = (line) =>
    line.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  return String(body || '')
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean)
    .map((line) => `<p>${escape(line)}</p>`)
    .join('');
}

// 页面同源 fetch 调番茄作家后台接口，Cookie 自动带上，无需额外鉴权头
async function postWriterForm(page, path, fields) {
  return page.evaluate(
    async ({ requestPath, formFields }) => {
      const response = await fetch(requestPath, {
        method: 'POST',
        headers: { 'content-type': 'application/x-www-form-urlencoded;charset=UTF-8' },
        body: new URLSearchParams(formFields).toString(),
        credentials: 'include',
      });
      const text = await response.text();
      let json = null;
      try {
        json = JSON.parse(text);
      } catch (err) {
        json = null;
      }
      return { status: response.status, text: text.slice(0, 500), json };
    },
    { requestPath: path, formFields: fields }
  );
}

// 同一任务内章节列表只加载一次，避免每章都重开章节管理页（这是接口模式下最大的耗时项）
let existingCache = { key: '', text: '' };

// 接口直连发布：new_article → cover_article → publish_article，单章通常 1-2 秒
async function publishChapterByApi(page, params) {
  const { bookId, volume, chapter, options, onLog } = params;
  const log = onLog || config.log;
  const cacheKey = `${options.jobId || ''}|${bookId}`;

  if (!/fanqienovel\.com/.test(page.url())) {
    await gotoChapterManage(page, bookId);
  }
  if (options.skipExisting) {
    if (existingCache.key !== cacheKey) {
      await gotoChapterManage(page, bookId);
      const text = await page.evaluate(() => (document.body && document.body.innerText) || '');
      existingCache = { key: cacheKey, text: norm(text) };
    }
    const serialTag = norm(`第${chapter.serial}章`);
    const titleTag = norm(chapter.title);
    if (existingCache.text.includes(serialTag) && existingCache.text.includes(titleTag)) {
      log(`跳过：已存在章节「第${chapter.serial}章 ${chapter.title}」`);
      return { status: 'skipped', stage: 'exists' };
    }
  }

  const bodyChars = String(chapter.body || '').replace(/\s/g, '').length;
  if (bodyChars < 1000) {
    throw new Error(`正文字数不足：番茄要求至少 1000 字，当前 ${bodyChars} 字（第${chapter.serial}章 ${chapter.title}）`);
  }

  const content = bodyToHtml(chapter.body);
  const base = { aid: '2503', app_name: 'muye_novel', book_id: bookId };

  const created = await postWriterForm(page, '/api/author/article/new_article/v0/', {
    ...base,
    need_reuse: '1',
  });
  const createdJson = created.json || {};
  if (createdJson.code !== 0 || !createdJson.data || !createdJson.data.item_id) {
    throw new Error(`接口创建章节失败：${createdJson.message || `HTTP ${created.status}`}`);
  }
  const itemId = String(createdJson.data.item_id);
  const volumeList = Array.isArray(createdJson.data.volume_data) ? createdJson.data.volume_data : [];
  let volumeId = String(createdJson.data.volume_id || '');
  let volumeName = String((volumeList.find((item) => item.volume_id === volumeId) || {}).volume_name || '');
  if (volume) {
    const matched = volumeList.find((item) => item.volume_name === volume);
    if (!matched) throw new Error(`接口发布找不到分卷「${volume}」`);
    volumeId = String(matched.volume_id || '');
    volumeName = String(matched.volume_name || '');
  }

  const title = `第${chapter.serial}章 ${chapter.title}`;
  const covered = await postWriterForm(page, '/api/author/article/cover_article/v0/', {
    ...base,
    item_id: itemId,
    title,
    content,
  });
  const coveredJson = covered.json || {};
  if (coveredJson.code !== 0) {
    throw new Error(`接口保存标题失败：${coveredJson.message || `HTTP ${covered.status}`}`);
  }

  const published = await postWriterForm(page, '/api/author/publish_article/v0/', {
    ...base,
    item_id: itemId,
    volume_id: volumeId,
    volume_name: volumeName,
    title,
    content,
    timer_status: '0',
    timer_time: '',
    need_pay: '0',
    publish_status: '1',
    device_platform: 'pc',
    speak_type: '0',
    use_ai: '2',
    timer_chapter_preview: '[]',
    has_chapter_ad: 'false',
    chapter_ad_types: '',
  });
  const publishedJson = published.json || {};
  if (publishedJson.code !== 0) {
    throw new Error(`接口发布失败：${publishedJson.message || `HTTP ${published.status}`}`);
  }

  log(`接口发布完成：第${chapter.serial}章 ${chapter.title}`);
  // 把刚发的章节补进缓存，后续章节查重不需要再刷新页面
  if (existingCache.key === cacheKey) {
    existingCache.text += norm(`第${chapter.serial}章 ${chapter.title}`);
  }
  return { status: 'published', stage: 'api', itemId };
}

async function publishChapter(page, params) {
  const { bookId, volume, chapter, options, onLog } = params;
  const log = onLog || config.log;

  await gotoChapterManage(page, bookId);
  if (volume) await selectVolume(page, volume);

  if (options.skipExisting && (await chapterExists(page, chapter.serial, chapter.title))) {
    log(`跳过：已存在章节「第${chapter.serial}章 ${chapter.title}」`);
    return { status: 'skipped', stage: 'exists' };
  }

  // 番茄要求正文至少 1000 字，提前拦截，避免白开一个草稿
  const bodyChars = String(chapter.body || '').replace(/\s/g, '').length;
  if (bodyChars < 1000) {
    throw new Error(`正文字数不足：番茄要求至少 1000 字，当前 ${bodyChars} 字（第${chapter.serial}章 ${chapter.title}）`);
  }

  const editorPage = await openEditorPage(page, bookId);
  await editorPage.waitForTimeout(1200);
  await dismissGuideDialogs(editorPage);
  await dismissMarketingModals(editorPage);
  // 新章节归属哪个分卷由编辑器顶栏的分卷下拉决定，必须在填写前选好
  if (volume) await selectEditorVolume(editorPage, volume);

  await fillSection(editorPage, config.SELECTORS.serialInput, chapter.serial, '章节号');
  await fillSection(editorPage, config.SELECTORS.titleInput, chapter.title, '标题');
  await fillBody(editorPage, chapter.body);
  await saveDraft(editorPage);

  const finalized = await finalizePublish(editorPage, chapter, { ...options, volume });
  if (finalized.status === 'filled') {
    // 安全模式：保留编辑器标签页，方便切到浏览器人工检查最终弹窗
    await gotoChapterManage(page, bookId);
    return { status: 'filled', stage: 'final-modal' };
  }

  const verify = await verifyChapter(page, bookId, chapter);
  // 发布完成后关闭编辑器标签页，避免章节多了标签页堆积
  if (editorPage !== page && !editorPage.isClosed()) {
    try {
      await editorPage.close();
    } catch (err) {
      // 关闭失败不影响结果
    }
  }
  if (!verify.found) {
    return { status: 'submitted-unverified', stage: 'submitted-unverified', verify };
  }
  if (verify.status === '已发布' || verify.status === '审核中') {
    return { status: 'published', stage: 'verified', verify };
  }
  return { status: 'submitted-unverified', stage: 'submitted-unverified', verify };
}

module.exports = {
  resolveBookUrl,
  gotoChapterManage,
  fetchBooks,
  readVolumeOptions,
  selectVolume,
  selectEditorVolume,
  createVolume,
  deleteVolume,
  deleteAllChapters,
  openEditorPage,
  chapterExists,
  publishChapter,
  publishChapterByApi,
  verifyChapter,
};
