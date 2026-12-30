const fs = require('fs');
const { EventEmitter } = require('events');
const config = require('./config');
const browser = require('./browser');
const fanqie = require('./fanqie');
const { loadChapterBody } = require('./chapters');

const bus = new EventEmitter();
bus.setMaxListeners(50);

let currentJob = null;

function makeJobId() {
  const d = new Date();
  const pad = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}${pad(d.getMonth() + 1)}${pad(d.getDate())}-${pad(d.getHours())}${pad(d.getMinutes())}${pad(d.getSeconds())}`;
}

// playwright 错误消息带 ANSI 色码，推到桌面端日志前剥掉
const ANSI_RE = /\[[0-9;]*m/g;
function cleanText(text) {
  return String(text).replace(ANSI_RE, '');
}

function emit(type, payload = {}) {
  const event = { type, ts: Date.now(), jobId: currentJob ? currentJob.id : null, ...payload };
  if (typeof event.message === 'string') event.message = cleanText(event.message);
  bus.emit('event', event);
  return event;
}

function isBusy() {
  return !!(currentJob && (currentJob.state === 'running' || currentJob.state === 'paused'));
}

function getStatus() {
  if (!currentJob) return { active: false, state: 'idle' };
  return {
    active: currentJob.state === 'running' || currentJob.state === 'paused',
    jobId: currentJob.id,
    state: currentJob.state,
    bookId: currentJob.bookId,
    volume: currentJob.volume,
    total: currentJob.chapters.length,
    currentIndex: currentJob.currentIndex,
    successCount: currentJob.successCount,
    failCount: currentJob.failCount,
    skipCount: currentJob.skipCount,
    results: currentJob.results,
    options: currentJob.options,
  };
}

async function waitWhilePaused() {
  while (currentJob && currentJob.state === 'paused') {
    await sleep(500);
  }
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function sleepWithControl(ms) {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    if (!currentJob || currentJob.state === 'stopped') return;
    await waitWhilePaused();
    await sleep(Math.min(500, end - Date.now()));
  }
}

async function processOne(page, chapter, options) {
  const meta = chapter.meta;
  const body = loadChapterBody(meta.file, meta.serial, meta.title);
  const fullChapter = { ...meta, body };
  const payload = {
    bookId: options.bookId,
    volume: options.volume,
    chapter: fullChapter,
    options,
    onLog: (message) => emit('log', { message }),
  };
  // 默认走接口直连（快很多）；安全模式仍用页面流程，保留编辑器和最终弹窗供人工检查
  const useApi = options.useApiPublish !== false && !options.dryRun;
  return useApi
    ? fanqie.publishChapterByApi(page, payload)
    : fanqie.publishChapter(page, payload);
}

async function runJob() {
  const job = currentJob;
  const options = job.options;

  try {
    const page = await browser.getPage();

    for (let index = 0; index < job.chapters.length; index += 1) {
      if (job.state === 'stopped') break;
      await waitWhilePaused();
      if (job.state === 'stopped') break;

      job.currentIndex = index;
      const meta = job.chapters[index];
      emit('chapter-start', {
        index,
        total: job.chapters.length,
        serial: meta.serial,
        title: meta.title,
        chars: meta.chars,
      });

      const attempts = 1 + Math.max(0, Number(options.retries) || 0);
      let result = null;
      let lastError = '';

      for (let attempt = 1; attempt <= attempts; attempt += 1) {
        if (job.state === 'stopped') break;
        try {
          result = await processOne(
            page,
            { meta },
            { ...options, jobId: job.id, bookId: job.bookId, volume: job.volume }
          );
          break;
        } catch (err) {
          lastError = err.message;
          emit('log', { message: `「第${meta.serial}章 ${meta.title}」第 ${attempt}/${attempts} 次失败：${err.message}` });
          const shot = await browser.screenshot(page, `fail-${job.id}-${meta.serial}-${attempt}`).catch(() => null);
          if (shot) emit('log', { message: `失败截图：${shot}` });

          // 弹窗没关不等于没发出去：先在章节管理页核对，避免重复提交同一章
          const verified = await fanqie.verifyChapter(page, job.bookId, meta).catch(() => null);
          if (verified && verified.found && (verified.status === '已发布' || verified.status === '审核中')) {
            emit('log', {
              message: `「第${meta.serial}章 ${meta.title}」虽然报错，但章节已在列表中（${verified.status}），按发布成功处理`,
            });
            result = { status: 'published', stage: 'verified-after-error', verify: verified };
            break;
          }

          // 额度/频率类限制重试也不会成功，省掉剩余重试次数
          if (/发布额度已受限/.test(lastError)) {
            emit('log', { message: '番茄侧发布额度或频率受限，重试无效，跳过本章剩余重试' });
            break;
          }
          if (attempt < attempts) await sleepWithControl(1500);
        }
      }

      if (!result) {
        job.failCount += 1;
        job.results.push({
          index,
          serial: meta.serial,
          title: meta.title,
          status: 'failed',
          message: lastError || '未知错误',
        });
        emit('chapter-failed', {
          index,
          total: job.chapters.length,
          serial: meta.serial,
          title: meta.title,
          message: lastError || '未知错误',
        });
        // 任一章发布失败立即中断，后续章节一律不再尝试，避免带着异常状态继续发
        job.state = 'stopped';
        emit('job-state', { state: job.state });
        emit('log', {
          message: `「第${meta.serial}章 ${meta.title}」发布失败，任务已中断，后续章节未执行，请排查后重新上传剩余章节`,
        });
        break;
      } else {
        const record = {
          index,
          serial: meta.serial,
          title: meta.title,
          status: result.status,
          detail: result.stage,
        };
        if (result.status === 'skipped') job.skipCount += 1;
        else if (result.status === 'filled') job.filledCount += 1;
        else job.successCount += 1;
        job.results.push(record);

        const eventType = result.status === 'filled' ? 'chapter-filled' : 'chapter-published';
        emit(eventType, {
          index,
          total: job.chapters.length,
          serial: meta.serial,
          title: meta.title,
          status: result.status,
          message:
            result.status === 'submitted-unverified'
              ? '已提交但未在章节列表确认，请稍后人工核对'
              : result.status === 'filled'
                ? '已填入并保存在最终发布弹窗（未发布）'
                : result.status === 'skipped'
                  ? '章节已存在，已跳过'
                  : '发布成功',
        });
      }

      if (options.dryRun) {
        emit('log', { message: '安全模式只执行首章，任务结束' });
        break;
      }

      if (index < job.chapters.length - 1) await sleepWithControl(options.intervalMs);
    }

    job.state = job.state === 'stopped' ? 'stopped' : 'done';
  } catch (err) {
    job.state = 'error';
    job.error = err.message;
    emit('log', { message: `任务异常终止：${err.message}` });
  } finally {
    emit('job-done', {
      jobId: job.id,
      state: job.state,
      total: job.chapters.length,
      successCount: job.successCount,
      failCount: job.failCount,
      skipCount: job.skipCount,
      filledCount: job.filledCount,
      error: job.error || null,
    });
    try {
      fs.writeFileSync(config.LAST_JOB_FILE, JSON.stringify(getStatus(), null, 2));
    } catch (err) {
      config.log(`保存任务记录失败：${err.message}`);
    }
    emit('job-state', { state: job.state });
  }
}

function startJob(payload) {
  if (isBusy()) throw new Error('已有任务在执行，请先停止或等待完成');
  if (!browser.isRunning()) throw new Error('浏览器尚未启动，请先登录');

  const chapters = (payload.chapters || []).map((item, order) => ({
    file: item.file,
    serial: Number(item.serial),
    title: String(item.title || '').trim(),
    chars: Number(item.chars) || 0,
    order,
  }));

  if (!chapters.length) throw new Error('没有待上传章节');

  const invalid = chapters.find((item) => !Number.isInteger(item.serial) || item.serial <= 0 || !item.title);
  if (invalid) throw new Error(`章节信息不完整：${invalid.file || '未知文件'}`);

  const options = {
    ...config.DEFAULTS,
    ...(payload.options || {}),
  };
  options.intervalMs = Math.max(3000, Number(options.intervalMs) || config.DEFAULTS.intervalMs);
  options.retries = Math.max(0, Math.min(5, Number(options.retries) || 0));

  const jobId = makeJobId();
  currentJob = {
    id: jobId,
    state: 'running',
    bookId: payload.bookId,
    volume: payload.volume || '',
    chapters,
    options,
    currentIndex: -1,
    successCount: 0,
    failCount: 0,
    skipCount: 0,
    filledCount: 0,
    results: [],
  };

  const totalChars = chapters.reduce((sum, item) => sum + item.chars, 0);
  emit('job-start', {
    jobId,
    total: chapters.length,
    bookId: payload.bookId,
    volume: payload.volume || '',
    totalChars,
    dryRun: options.dryRun,
  });
  if (options.useApiPublish !== false && !options.dryRun) {
    emit('log', { message: '本次任务走接口直连发布，单章通常 1-2 秒，速度比页面流程快很多' });
  }
  if (totalChars > options.dailyCharWarn) {
    emit('log', {
      message: `注意：本次计划上传约 ${totalChars} 字，超过建议的每日 ${options.dailyCharWarn} 字，请自行评估账号风险`,
    });
  }

  runJob().catch((err) => {
    config.log(`任务线程异常：${err.stack || err.message}`);
  });

  return { jobId, total: chapters.length };
}

function pauseJob() {
  if (!currentJob || currentJob.state !== 'running') return false;
  currentJob.state = 'paused';
  emit('job-state', { state: 'paused' });
  emit('log', { message: '任务已暂停，当前章节执行完后停止后续操作' });
  return true;
}

function resumeJob() {
  if (!currentJob || currentJob.state !== 'paused') return false;
  currentJob.state = 'running';
  emit('job-state', { state: 'running' });
  emit('log', { message: '任务已继续' });
  return true;
}

function stopJob() {
  if (!currentJob) return false;
  currentJob.state = 'stopped';
  emit('job-state', { state: 'stopped' });
  emit('log', { message: '任务停止指令已发送，当前章节结束后终止' });
  return true;
}

module.exports = {
  bus,
  startJob,
  pauseJob,
  resumeJob,
  stopJob,
  getStatus,
  isBusy,
};
