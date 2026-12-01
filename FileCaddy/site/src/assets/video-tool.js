// UI for the "fit a video under a size" tool pages. The page provides the markup (see
// discord-video-compressor/index.html); targets come from the radio buttons in #targets.

import { ConversionCanceledError, FitError, fitVideoUnder, formatBytes, webCodecsAvailable } from './fit-video.js';

const $ = (sel) => document.querySelector(sel);
const tool = $('#tool');
const fileInput = $('#file');
const drop = $('#drop');
const targets = $('#targets');
const customSize = $('#custom-size');
const startBtn = $('#start');
const cancelBtn = $('#cancel');
const againBtn = $('#again');
const picked = $('#picked');
const progressBar = $('#progress-bar');
const progressText = $('#progress-text');
const resultVideo = $('#result-video');
const resultSummary = $('#result-summary');
const download = $('#download');
const errorTitle = $('#error-title');
const errorHint = $('#error-hint');
const suffix = tool.dataset.suffix || 'small';

let file = null;
let controller = null;
let resultUrl = null;

function setState(state) {
  tool.dataset.state = state;
}

function limitBytes() {
  const chosen = targets.querySelector('input[name="target"]:checked');
  if (!chosen) return null;
  if (chosen.value === 'custom') {
    const mb = parseFloat(customSize.value);
    return mb > 0 ? Math.floor(mb * 1e6) : null;
  }
  return Number(chosen.value);
}

function refreshPicked() {
  if (!file) return;
  const limit = limitBytes();
  const under = limit && file.size <= limit;
  picked.innerHTML = '';
  const name = document.createElement('strong');
  name.textContent = file.name;
  const meta = document.createElement('span');
  meta.textContent = ` · ${formatBytes(file.size)}`;
  picked.append(name, meta);
  if (under) {
    const note = document.createElement('p');
    note.className = 'note';
    note.textContent = `Already under ${formatBytes(limit)}, so it should upload as is. You can still compress it.`;
    picked.append(note);
  }
  startBtn.disabled = !limit;
}

function choose(f) {
  if (!f) return;
  file = f;
  setState('ready');
  refreshPicked();
  startBtn.focus();
}

function showError(e) {
  if (e instanceof FitError) {
    errorTitle.textContent = e.message;
    errorHint.textContent = e.hint;
  } else {
    console.error(e);
    errorTitle.textContent = 'Something went wrong while compressing this video.';
    errorHint.textContent = 'Try again, or try a different browser. FileCaddy for Mac handles every format.';
  }
  setState('error');
}

async function start() {
  const limit = limitBytes();
  if (!file || !limit) return;
  controller = new AbortController();
  setState('working');
  progressBar.value = 0;
  progressText.textContent = 'Reading video…';
  const t0 = performance.now();
  try {
    const { blob, plan, attempts } = await fitVideoUnder(file, limit, {
      signal: controller.signal,
      onProgress: (p, attempt) => {
        progressBar.value = p;
        const pass = attempt > 1 ? ` (pass ${attempt}, squeezing a little more)` : '';
        progressText.textContent = `Compressing… ${Math.round(p * 100)}%${pass}`;
      },
    });
    if (resultUrl) URL.revokeObjectURL(resultUrl);
    resultUrl = URL.createObjectURL(blob);
    resultVideo.src = resultUrl;
    const base = file.name.replace(/\.[^.]+$/, '') || 'video';
    download.href = resultUrl;
    download.download = `${base}-${suffix}.mp4`;
    const saved = file.size > blob.size ? ` (${Math.round((1 - blob.size / file.size) * 100)}% smaller)` : '';
    const secs = ((performance.now() - t0) / 1000).toFixed(0);
    resultSummary.textContent =
      `${formatBytes(file.size)} → ${formatBytes(blob.size)}${saved}. ` +
      `${plan.width}×${plan.height}, ${Math.round(plan.fps)} fps. Fits under ${formatBytes(limit)}. ` +
      `Done in ${secs} s${attempts > 1 ? ` over ${attempts} passes` : ''}.`;
    setState('done');
    download.focus();
  } catch (e) {
    if (e instanceof ConversionCanceledError || controller.signal.aborted) {
      setState('ready');
      refreshPicked();
    } else {
      showError(e);
    }
  } finally {
    controller = null;
  }
}

function reset() {
  file = null;
  fileInput.value = '';
  resultVideo.removeAttribute('src');
  if (resultUrl) URL.revokeObjectURL(resultUrl);
  resultUrl = null;
  setState('idle');
}

// Wiring
fileInput.addEventListener('change', () => choose(fileInput.files[0]));
drop.addEventListener('click', () => fileInput.click());
drop.addEventListener('keydown', (e) => {
  if (e.key === 'Enter' || e.key === ' ') {
    e.preventDefault();
    fileInput.click();
  }
});
for (const type of ['dragenter', 'dragover']) {
  tool.addEventListener(type, (e) => {
    e.preventDefault();
    tool.classList.add('dragging');
  });
}
for (const type of ['dragleave', 'drop']) {
  tool.addEventListener(type, (e) => {
    e.preventDefault();
    if (type === 'dragleave' && tool.contains(e.relatedTarget)) return;
    tool.classList.remove('dragging');
  });
}
tool.addEventListener('drop', (e) => {
  const f = [...(e.dataTransfer?.files || [])].find((x) => x.type.startsWith('video/') || /\.(mkv|mov|mp4|webm|m4v|avi)$/i.test(x.name));
  if (f && tool.dataset.state !== 'working') choose(f);
});
targets.addEventListener('change', () => {
  customSize.disabled = targets.querySelector('input[value="custom"]')?.checked !== true;
  if (!customSize.disabled) customSize.focus();
  refreshPicked();
});
customSize.addEventListener('input', refreshPicked);
startBtn.addEventListener('click', start);
cancelBtn.addEventListener('click', () => controller?.abort());
againBtn.addEventListener('click', reset);
$('#error-reset').addEventListener('click', reset);
$('#choose-another').addEventListener('click', reset);

// Mac visitors see the app pitch; everyone else sees the browser tool only.
const isMac = /Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints <= 1;
document.documentElement.classList.toggle('is-mac', isMac);

if (!webCodecsAvailable()) {
  showError(new FitError("This browser can't compress video yet.", 'Use a recent Chrome, Edge, Safari or Firefox on a computer.'));
} else {
  setState('idle');
}
