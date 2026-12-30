const express = require('express');
const fs = require('fs');
const config = require('./config');
const browser = require('./browser');
const fanqie = require('./fanqie');
const job = require('./job');
const { parseChapterFiles } = require('./chapters');

const app = express();
app.use(express.json({ limit: '20mb' }));

// 致命异常兜底：写入引擎日志，避免进程无声消失、桌面端任务卡死无从排查
process.on('unhandledRejection', (reason) => {
  const text = reason && reason.stack ? reason.stack : String(reason);
  config.log(`未处理的 Promise 异常：${text}`);
});

process.on('uncaughtException', (err) => {
  config.log(`引擎致命异常：${err.stack || err.message}`);
  setTimeout(() => process.exit(1), 200);
});

// 父进程（桌面应用）被杀后 stdout/stderr 管道断开，写入会触发异步 EPIPE 错误事件，吞掉它
process.stdout.on('error', () => {});
process.stderr.on('error', () => {});

// 桌面应用看门狗：应用退出后引擎不应作为孤儿残留（孤儿引擎的 stdout 管道已死，随时可能崩）。
// 进程链路是 app → cmd → node，ppid 不可靠，直接检测应用进程是否存在。
// 仅由桌面端以 --watchdog-app 启动时启用，手动 node server.js 调试不受影响。
if (process.argv.includes('--watchdog-app')) {
  const { execSync } = require('child_process');
  setInterval(() => {
    try {
      const out = execSync('tasklist /FI "IMAGENAME eq fanqie_uploader.exe" /NH', {
        encoding: 'utf8',
        timeout: 5000,
      });
      if (!out.includes('fanqie_uploader.exe')) {
        config.log('桌面应用已退出，引擎自动关闭');
        process.exit(0);
      }
    } catch (err) {
      // 查询失败（如超时）时保持运行，下轮再查
    }
  }, 5000).unref();
}

const sseClients = new Set();

function asyncRoute(handler) {
  return (req, res, next) => {
    Promise.resolve(handler(req, res, next)).catch(next);
  };
}

function requirePage() {
  if (!browser.isRunning()) throw new Error('浏览器尚未启动，请先点击“打开登录窗口”并扫码登录');
}

app.get('/api/health', (req, res) => {
  res.json({
    ok: true,
    playwrightReady: true,
    browserRunning: browser.isRunning(),
    port: process.env.PORT || config.DEFAULT_PORT,
  });
});

app.post('/api/browser/start', asyncRoute(async (req, res) => {
  const body = req.body || {};
  await browser.startBrowser({ headless: !!body.headless });
  const state = await browser.getLoginState();
  res.json({ running: true, loggedIn: state.loggedIn, currentUrl: state.currentUrl, loginUrl: config.WRITER_HOME });
}));

app.post('/api/browser/close', asyncRoute(async (req, res) => {
  await browser.closeBrowser();
  res.json({ running: false });
}));

app.get('/api/login/status', asyncRoute(async (req, res) => {
  const state = await browser.getLoginState();
  res.json(state);
}));

app.get('/api/login/qr', asyncRoute(async (req, res) => {
  const result = await browser.getLoginQr();
  res.json(result);
}));

app.post('/api/logout', asyncRoute(async (req, res) => {
  const result = await browser.logout();
  res.json(result);
}));

app.post('/api/books/resolve', asyncRoute(async (req, res) => {
  const result = fanqie.resolveBookUrl(req.body && req.body.url);
  res.json(result);
}));

app.get('/api/books', asyncRoute(async (req, res) => {
  requirePage();
  const page = await browser.getPage();
  const books = await fanqie.fetchBooks(page);
  res.json({ books });
}));

app.post('/api/volumes', asyncRoute(async (req, res) => {
  requirePage();
  const bookId = String((req.body && req.body.bookId) || '');
  if (!/^\d+$/.test(bookId)) throw new Error('bookId 无效');
  const page = await browser.getPage();
  await fanqie.gotoChapterManage(page, bookId);
  const result = await fanqie.readVolumeOptions(page);
  res.json(result);
}));

app.post('/api/volumes/create', asyncRoute(async (req, res) => {
  requirePage();
  const body = req.body || {};
  const bookId = String(body.bookId || '');
  if (!/^\d+$/.test(bookId)) throw new Error('bookId 无效');
  const page = await browser.getPage();
  const result = await fanqie.createVolume(page, { bookId, name: body.name });
  res.json(result);
}));

app.post('/api/volumes/delete', asyncRoute(async (req, res) => {
  requirePage();
  const body = req.body || {};
  const bookId = String(body.bookId || '');
  if (!/^\d+$/.test(bookId)) throw new Error('bookId 无效');
  const page = await browser.getPage();
  const result = await fanqie.deleteVolume(page, { bookId, volume: body.volume });
  res.json(result);
}));

app.post('/api/chapters/delete-all', asyncRoute(async (req, res) => {
  requirePage();
  const body = req.body || {};
  const bookId = String(body.bookId || '');
  if (!/^\d+$/.test(bookId)) throw new Error('bookId 无效');
  const page = await browser.getPage();
  const result = await fanqie.deleteAllChapters(page, { bookId });
  res.json(result);
}));

app.post('/api/chapters/parse', asyncRoute(async (req, res) => {
  const files = (req.body && req.body.files) || [];
  if (!Array.isArray(files) || !files.length) throw new Error('请选择章节文件或目录');
  const result = parseChapterFiles(files);
  res.json(result);
}));

app.post('/api/job/start', asyncRoute(async (req, res) => {
  requirePage();
  const body = req.body || {};
  const login = await browser.getLoginState();
  if (!login.loggedIn) throw new Error('尚未登录，请先扫码登录再开始上传');
  if (!/^\d+$/.test(String(body.bookId || ''))) throw new Error('bookId 无效');
  const result = job.startJob(body);
  res.json(result);
}));

app.post('/api/job/pause', (req, res) => {
  res.json({ ok: job.pauseJob() });
});

app.post('/api/job/resume', (req, res) => {
  res.json({ ok: job.resumeJob() });
});

app.post('/api/job/stop', (req, res) => {
  res.json({ ok: job.stopJob() });
});

app.get('/api/job/status', (req, res) => {
  res.json(job.getStatus());
});

// 引擎运行日志（供桌面端展示与排查）
app.get('/api/logs', (req, res) => {
  const tail = Math.max(1, Math.min(500, Number(req.query.tail) || 200));
  let lines = [];
  try {
    const content = fs.readFileSync(config.LOG_FILE, 'utf8').trimEnd();
    lines = content ? content.split('\n').slice(-tail) : [];
  } catch (err) {
    lines = [];
  }
  res.json({ lines });
});

app.get('/api/job/events', (req, res) => {
  res.setHeader('Content-Type', 'text/event-stream');
  res.setHeader('Cache-Control', 'no-cache');
  res.setHeader('Connection', 'keep-alive');
  res.setHeader('X-Accel-Buffering', 'no');
  res.flushHeaders && res.flushHeaders();

  res.write(`data: ${JSON.stringify({ type: 'job-snapshot', ...job.getStatus() })}\n\n`);
  sseClients.add(res);

  const heartbeat = setInterval(() => {
    try {
      res.write(': heartbeat\n\n');
    } catch (err) {
      // 忽略写入失败
    }
  }, 15000);

  req.on('close', () => {
    clearInterval(heartbeat);
    sseClients.delete(res);
  });
});

job.bus.on('event', (event) => {
  const payload = `data: ${JSON.stringify(event)}\n\n`;
  for (const client of sseClients) {
    try {
      client.write(payload);
    } catch (err) {
      sseClients.delete(client);
    }
  }
});

app.use((err, req, res, next) => {
  config.log(`API 错误 ${req.method} ${req.path}：${err.message}`);
  res.status(400).json({ error: err.message });
});

const portArgIndex = process.argv.indexOf('--port');
const port = Number(portArgIndex > -1 ? process.argv[portArgIndex + 1] : process.env.PORT || config.DEFAULT_PORT);

const server = app.listen(port, '127.0.0.1', () => {
  config.log(`番茄上传引擎已启动：http://127.0.0.1:${port}`);
});

async function shutdown() {
  config.log('引擎正在退出...');
  await browser.closeBrowser();
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 3000);
}

process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
