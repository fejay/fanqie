const fs = require('fs');
const path = require('path');
const iconv = require('iconv-lite');

const SUPPORTED_EXT = new Set(['.txt', '.md']);
const CN_NUM = { 零: 0, 〇: 0, 一: 1, 二: 2, 两: 2, 三: 3, 四: 4, 五: 5, 六: 6, 七: 7, 八: 8, 九: 9 };
const CN_UNIT = { 十: 10, 百: 100, 千: 1000 };
const CN_PATTERN = '([0-9]+|[零〇一二三四五六七八九十百千两]+)';

const CHAPTER_NAME_RE = new RegExp(`^第\\s*${CN_PATTERN}\\s*[章回节]\\s*[\\s_\\-—:：·.]*(.*)$`);
const NUM_PREFIX_RE = /^([0-9]+)\s*[_\-—·.\s]+(.+)$/;

const norm = (s) => String(s || '').replace(/\s+/g, '');

function cnToInt(input) {
  if (/^\d+$/.test(input)) return parseInt(input, 10);
  let section = 0;
  let number = 0;
  let total = 0;
  for (const ch of input) {
    if (ch in CN_NUM) {
      number = CN_NUM[ch];
    } else if (ch in CN_UNIT) {
      const unit = CN_UNIT[ch];
      if (number === 0 && unit === 10) number = 1;
      section += number * unit;
      number = 0;
    }
  }
  total = section + number;
  return total > 0 ? total : null;
}

function cleanTitle(raw) {
  return String(raw || '')
    .replace(/[_]+/g, ' ')
    .replace(/[\s\u3000]+/g, ' ')
    .replace(/^[\s\-—:：·.]+/, '')
    .replace(/[\s\-—:：·.]+$/, '')
    .trim();
}

function decodeText(buffer) {
  if (buffer.length >= 3 && buffer[0] === 0xef && buffer[1] === 0xbb && buffer[2] === 0xbf) {
    return buffer.slice(3).toString('utf8');
  }
  const utf8 = buffer.toString('utf8');
  if (!utf8.includes('\uFFFD')) return utf8;
  return iconv.decode(buffer, 'gb18030');
}

function stripTitleLine(body, serial, title) {
  const lines = body.split(/\r?\n/);
  let i = 0;
  while (i < lines.length && !lines[i].trim()) i += 1;
  if (i >= lines.length) return body.trim();
  const first = lines[i].trim().replace(/^#+\s*/, '').trim();
  const isTitleLine =
    (first.length <= 60 && CHAPTER_NAME_RE.test(first)) ||
    (first.length <= 60 && NUM_PREFIX_RE.test(first)) ||
    norm(first) === norm(title) ||
    norm(first) === norm(`第${serial}章${title}`) ||
    norm(first) === norm(`第${serial}章 ${title}`);
  if (isTitleLine) lines.splice(i, 1);
  return lines.join('\n').trim();
}

function parseFileName(filePath) {
  const base = path.basename(filePath, path.extname(filePath)).replace(/\u3000/g, ' ').trim();

  const chapterMatch = base.match(CHAPTER_NAME_RE);
  if (chapterMatch) {
    const serial = cnToInt(chapterMatch[1]);
    const title = cleanTitle(chapterMatch[2]) || cleanTitle(base);
    if (serial && serial > 0) return { serial, title, matched: true };
  }

  const numMatch = base.match(NUM_PREFIX_RE);
  if (numMatch) {
    const serial = parseInt(numMatch[1], 10);
    const title = cleanTitle(numMatch[2]);
    if (serial > 0 && title) return { serial, title, matched: true };
  }

  return { serial: null, title: cleanTitle(base) || path.basename(filePath), matched: false };
}

function listFiles(inputPath) {
  const stat = fs.statSync(inputPath);
  if (stat.isDirectory()) {
    return fs
      .readdirSync(inputPath, { withFileTypes: true })
      .filter((entry) => entry.isFile() && SUPPORTED_EXT.has(path.extname(entry.name).toLowerCase()))
      .map((entry) => path.join(inputPath, entry.name));
  }
  if (stat.isFile() && SUPPORTED_EXT.has(path.extname(inputPath).toLowerCase())) {
    return [inputPath];
  }
  return [];
}

function parseOne(filePath) {
  const buffer = fs.readFileSync(filePath);
  const raw = decodeText(buffer);
  const { serial: parsedSerial, title: parsedTitle, matched } = parseFileName(filePath);
  const serial = parsedSerial;
  const title = parsedTitle;
  const body = stripTitleLine(raw, serial, title);
  return {
    file: path.resolve(filePath),
    fileName: path.basename(filePath),
    serial,
    title,
    chars: body.replace(/\s+/g, '').length,
    preview: body.replace(/\s+/g, ' ').slice(0, 80),
    autoNumbered: !matched,
    body,
  };
}

function parseChapterFiles(inputPaths) {
  const filePaths = [];
  for (const inputPath of inputPaths || []) {
    try {
      filePaths.push(...listFiles(inputPath));
    } catch (err) {
      // 忽略不存在或无权限的路径
    }
  }

  const unique = [...new Set(filePaths)];
  unique.sort((a, b) => a.localeCompare(b, 'zh-CN', { numeric: true }));

  const parsed = unique.map(parseOne);
  const knownSerials = parsed.map((item) => item.serial).filter((n) => Number.isInteger(n));
  let nextAuto = knownSerials.length ? Math.max(...knownSerials) + 1 : 1;

  for (const item of parsed) {
    if (!item.serial) {
      item.serial = nextAuto;
      item.autoNumbered = true;
      nextAuto += 1;
    }
  }

  const serialCounts = new Map();
  for (const item of parsed) {
    serialCounts.set(item.serial, (serialCounts.get(item.serial) || 0) + 1);
  }

  const chapters = parsed
    .map((item) => {
      const warnings = [];
      if (item.chars === 0) warnings.push('正文为空');
      if (item.autoNumbered) warnings.push('章号按文件名顺序自动编号');
      if (serialCounts.get(item.serial) > 1) warnings.push('章号重复');
      return {
        file: item.file,
        fileName: item.fileName,
        serial: item.serial,
        title: item.title,
        chars: item.chars,
        preview: item.preview,
        warnings,
      };
    })
    .sort((a, b) => a.serial - b.serial || a.file.localeCompare(b.file, 'zh-CN', { numeric: true }));

  return { chapters, totalChars: chapters.reduce((sum, item) => sum + item.chars, 0) };
}

function loadChapterBody(file, serial, title) {
  const raw = decodeText(fs.readFileSync(file));
  return stripTitleLine(raw, serial, title);
}

module.exports = {
  parseChapterFiles,
  loadChapterBody,
  decodeText,
  cnToInt,
  parseFileName,
};
