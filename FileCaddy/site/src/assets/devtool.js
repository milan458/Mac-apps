// Shared helpers for the free developer tools (text compare, timestamp, JWT, UUID, colour,
// YAML, CSV, cron). Everything runs in the page; nothing is sent anywhere.

export const $ = (sel, el = document) => el.querySelector(sel);
export const $$ = (sel, el = document) => [...el.querySelectorAll(sel)];

export const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

export function debounce(fn, ms = 120) {
  let t;
  return (...a) => { clearTimeout(t); t = setTimeout(() => fn(...a), ms); };
}

// The value of a checked radio in a group, by name.
export const radio = (name) => (document.querySelector(`input[name="${name}"]:checked`) || {}).value;

export async function copyText(text) {
  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    const ta = document.createElement('textarea');
    ta.value = text;
    ta.setAttribute('readonly', '');
    ta.style.cssText = 'position:fixed;opacity:0';
    document.body.append(ta);
    ta.select();
    const ok = document.execCommand('copy');
    ta.remove();
    return ok;
  }
}

// Brief "Copied" feedback on the button itself.
export function flash(btn, label = 'Copied') {
  if (!btn) return;
  const old = btn.dataset.label || btn.textContent;
  btn.dataset.label = old;
  btn.textContent = label;
  btn.classList.add('ok');
  clearTimeout(btn._t);
  btn._t = setTimeout(() => { btn.textContent = old; btn.classList.remove('ok'); }, 1400);
}

// Any button with data-copy="#id" copies that element's value or text. Buttons with
// data-copy-value copy that attribute (set by the tool when it renders a row).
document.addEventListener('click', async (e) => {
  const btn = e.target.closest('[data-copy],[data-copy-value]');
  if (!btn) return;
  let text = btn.dataset.copyValue;
  if (text == null) {
    const el = document.querySelector(btn.dataset.copy);
    if (!el) return;
    text = 'value' in el && el.tagName !== 'BUTTON' ? el.value : el.textContent;
  }
  if (!text) return;
  if (await copyText(text)) flash(btn);
});

export function download(name, text, type = 'text/plain') {
  const url = URL.createObjectURL(new Blob([text], { type: `${type};charset=utf-8` }));
  const a = Object.assign(document.createElement('a'), { href: url, download: name });
  document.body.append(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 2000);
}

// Let a text file be dropped onto a textarea (or opened with a file input). Calls back with the text.
export function acceptTextFiles(target, onText, input) {
  const read = async (file) => {
    if (!file) return;
    if (file.size > 25e6) { onText(null, 'That file is over 25 MB, which is too big to work with in a browser tab.'); return; }
    onText(await file.text(), null, file.name);
  };
  target.addEventListener('dragover', (e) => { if ([...e.dataTransfer.types].includes('Files')) { e.preventDefault(); target.classList.add('dragging'); } });
  target.addEventListener('dragleave', () => target.classList.remove('dragging'));
  target.addEventListener('drop', (e) => {
    if (!e.dataTransfer.files.length) return;
    e.preventDefault();
    target.classList.remove('dragging');
    read(e.dataTransfer.files[0]);
  });
  if (input) input.addEventListener('change', () => { read(input.files[0]); input.value = ''; });
}

// "3 days ago" / "in 2 hours" for a millisecond time, relative to now.
const rtf = typeof Intl !== 'undefined' && Intl.RelativeTimeFormat ? new Intl.RelativeTimeFormat('en', { numeric: 'auto' }) : null;
export function relative(ms, now = Date.now()) {
  const s = (ms - now) / 1000;
  const a = Math.abs(s);
  const [n, unit] = a < 45 ? [s, 'second'] : a < 2700 ? [s / 60, 'minute'] : a < 64800 ? [s / 3600, 'hour']
    : a < 2592000 ? [s / 86400, 'day'] : a < 31536000 ? [s / 2592000, 'month'] : [s / 31536000, 'year'];
  const v = Math.round(n);
  if (!rtf) return `${Math.abs(v)} ${unit}${Math.abs(v) === 1 ? '' : 's'} ${v < 0 ? 'ago' : 'from now'}`;
  return rtf.format(v, unit);
}

export const pad = (n, w = 2) => String(n).padStart(w, '0');

// The visitor's time zone name, e.g. "Europe/London", for labels.
export const zoneName = () => { try { return Intl.DateTimeFormat().resolvedOptions().timeZone || 'your time zone'; } catch { return 'your time zone'; } };

// A readable local date: "Thu, 4 Dec 2026, 14:05:09 GMT+1".
export function localString(d) {
  try {
    return new Intl.DateTimeFormat('en-GB', { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit', second: '2-digit', hour12: false, timeZoneName: 'short' }).format(d);
  } catch { return d.toString(); }
}

// Mark the page so styles can tell JS is running (tool panels hide their no-JS note).
document.documentElement.classList.add('js');
