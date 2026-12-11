// Unix timestamp converter: epoch ⇄ human dates, in seconds, milliseconds, micro- and nanoseconds.
import { $, esc, debounce, radio, relative, localString, zoneName, pad } from './devtool.js';

const ZONE = zoneName();
for (const el of document.querySelectorAll('[data-zone]')) el.textContent = ZONE;

// Live clock
const nowS = $('#now-s'), nowMs = $('#now-ms');
function tick() {
  const ms = Date.now();
  nowS.textContent = String(Math.floor(ms / 1000));
  nowMs.textContent = String(ms);
}
tick();
setInterval(() => { if (!document.hidden) tick(); }, 250);

const row = (label, value, note = '') => `<tr><th scope="row">${esc(label)}</th><td><code>${esc(value)}</code>${note ? ` <small>${esc(note)}</small>` : ''}</td><td><button type="button" class="mini" data-copy-value="${esc(value)}">Copy</button></td></tr>`;

// "2026-12-04T15:30:00+01:00" in the visitor's zone.
function isoLocal(d) {
  const o = -d.getTimezoneOffset(), sign = o >= 0 ? '+' : '-', a = Math.abs(o);
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`
    + `${d.getMilliseconds() ? '.' + pad(d.getMilliseconds(), 3) : ''}${sign}${pad(Math.floor(a / 60))}:${pad(a % 60)}`;
}

function secondsText(ms) {
  return Number.isInteger(ms / 1000) ? String(ms / 1000) : (ms / 1000).toFixed(3).replace(/0+$/, '');
}

function dateRows(d) {
  const ms = d.getTime();
  return [
    row('Unix seconds', secondsText(ms)),
    row('Unix milliseconds', String(ms)),
    row('UTC', d.toUTCString()),
    row(`Your time (${ZONE})`, localString(d)),
    row('ISO 8601 (UTC)', d.toISOString()),
    row('ISO 8601 (your offset)', isoLocal(d)),
    row('Relative', relative(ms)),
  ].join('');
}

const UNIT_MS = { s: 1000, ms: 1, us: 1e-3, ns: 1e-6 };
const UNIT_NAME = { s: 'seconds', ms: 'milliseconds', us: 'microseconds', ns: 'nanoseconds' };

// Decide the unit from the number of digits, like most log tools do.
function guessUnit(abs) {
  if (abs < 1e11) return 's';      // up to the year 5138 in seconds
  if (abs < 1e14) return 'ms';
  if (abs < 1e17) return 'us';
  return 'ns';
}

function toMs(str, unit) {
  // Integers past 2^53 (nanoseconds) lose precision as Numbers, so divide them as BigInt.
  if (/^-?\d+$/.test(str) && (unit === 'us' || unit === 'ns')) {
    const div = unit === 'us' ? 1000n : 1000000n;
    return Number(BigInt(str) / div);
  }
  return Number(str) * UNIT_MS[unit];
}

const ts = $('#ts'), tsOut = $('#ts-out'), tsNote = $('#ts-note');
function convert() {
  const raw = ts.value.trim();
  tsNote.className = 'hint';
  if (!raw) { tsOut.innerHTML = ''; tsNote.textContent = 'Type a Unix timestamp, or a date like 2026-12-04 14:30.'; return; }
  let d, note;
  const num = raw.replace(/[,_\s]/g, '');
  if (/^[-+]?\d+(\.\d+)?$/.test(num)) {
    const chosen = radio('unit');
    const unit = chosen === 'auto' ? guessUnit(Math.abs(Number(num))) : chosen;
    d = new Date(toMs(num.replace(/^\+/, ''), unit));
    note = chosen === 'auto' ? `Read as ${UNIT_NAME[unit]} (${num.replace(/^[-+]/, '').split('.')[0].length} digits).` : `Read as ${UNIT_NAME[unit]}.`;
  } else if (/^now$/i.test(raw)) {
    d = new Date();
    note = 'The current time.';
  } else {
    let s = raw.replace(/^(\d{4}-\d{2}-\d{2})[ ](\d)/, '$1T$2');
    d = new Date(s);
    if (isNaN(d)) d = new Date(raw);
    const explicit = /(Z|[+-]\d{2}:?\d{2}|GMT|UTC)$/i.test(raw.trim());
    const dateOnly = /^\d{4}-\d{2}-\d{2}$/.test(raw);
    note = explicit ? 'Read with the time zone you gave.' : dateOnly ? 'A date on its own is read as midnight UTC.' : `Read as your local time (${ZONE}).`;
  }
  if (isNaN(d)) {
    tsOut.innerHTML = '';
    tsNote.className = 'hint bad';
    tsNote.textContent = "That isn't a timestamp or a date we can read. Try 1767225600, 1767225600000 or 2026-12-04T14:30:00Z.";
    return;
  }
  tsNote.textContent = note;
  tsOut.innerHTML = dateRows(d);
}
ts.addEventListener('input', debounce(convert, 120));
for (const el of document.querySelectorAll('input[name="unit"]')) el.addEventListener('change', convert);
$('#ts-now').addEventListener('click', () => { ts.value = String(Math.floor(Date.now() / 1000)); convert(); });

// Date picker → timestamp
const dt = $('#dt'), dtOut = $('#dt-out');
function fromPicker() {
  const v = dt.value;
  if (!v) { dtOut.innerHTML = ''; return; }
  const m = v.match(/^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2}))?/);
  if (!m) { dtOut.innerHTML = ''; return; }
  const [y, mo, da, h, mi, se] = m.slice(1).map((x) => Number(x || 0));
  const ms = radio('zone') === 'utc' ? Date.UTC(y, mo - 1, da, h, mi, se) : new Date(y, mo - 1, da, h, mi, se).getTime();
  const d = new Date(ms);
  dtOut.innerHTML = [row('Unix seconds', secondsText(ms)), row('Unix milliseconds', String(ms)), row('ISO 8601 (UTC)', d.toISOString()), row('Relative', relative(ms))].join('');
}
function pickerNow() {
  const d = new Date();
  const utc = radio('zone') === 'utc';
  const g = (f) => (utc ? d[`getUTC${f}`]() : d[`get${f}`]());
  dt.value = `${g('FullYear')}-${pad(g('Month') + 1)}-${pad(g('Date'))}T${pad(g('Hours'))}:${pad(g('Minutes'))}:${pad(g('Seconds'))}`;
  fromPicker();
}
dt.addEventListener('input', fromPicker);
for (const el of document.querySelectorAll('input[name="zone"]')) el.addEventListener('change', fromPicker);
$('#dt-now').addEventListener('click', pickerNow);

ts.value = String(Math.floor(Date.now() / 1000));
convert();
pickerNow();
