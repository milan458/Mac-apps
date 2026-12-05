// Cron expression generator and explainer: plain-English description, field editor, presets,
// and the next run times in local time or UTC. Standard 5-field cron (Vixie / crontab), with
// an optional leading seconds field and the @daily-style shortcuts.
import { $, $$, esc, debounce, radio, localString, pad } from './devtool.js';

const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const DAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const SPEC = {
  sec: { label: 'Second', min: 0, max: 59 },
  min: { label: 'Minute', min: 0, max: 59 },
  hour: { label: 'Hour', min: 0, max: 23 },
  dom: { label: 'Day of month', min: 1, max: 31 },
  mon: { label: 'Month', min: 1, max: 12, names: ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'], base: 1 },
  dow: { label: 'Day of week', min: 0, max: 7, names: ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'], base: 0 },
};
const MACROS = { '@yearly': '0 0 1 1 *', '@annually': '0 0 1 1 *', '@monthly': '0 0 1 * *', '@weekly': '0 0 * * 0', '@daily': '0 0 * * *', '@midnight': '0 0 * * *', '@hourly': '0 * * * *' };

class CronError extends Error {}

function value(tok, s) {
  const t = tok.toLowerCase();
  if (s.names) { const i = s.names.indexOf(t); if (i >= 0) return i + s.base; }
  if (!/^\d+$/.test(t)) throw new CronError(`${s.label}: "${tok}" isn't a number${s.names ? ' or a name like ' + s.names.slice(0, 3).map((x) => x.toUpperCase()).join(', ') : ''}.`);
  const n = Number(t);
  if (n < s.min || n > s.max) throw new CronError(`${s.label} must be ${s.min} to ${s.max}${s === SPEC.dow ? ' (0 and 7 are both Sunday)' : ''}; "${tok}" is out of range.`);
  return n;
}

// Parses one field into { set: Set<number>, star: bool, items: [...] } for matching and describing.
function field(src, s) {
  const bare = s.names ? src.replace(new RegExp(s.names.join('|'), 'gi'), '') : src;
  if (/[lw#]/i.test(bare)) throw new CronError(`${s.label}: L, W and # are Quartz (Java) extensions that standard cron doesn't support.`);
  const set = new Set(), items = [];
  const star = src[0] === '*' || src[0] === '?';
  for (const part of src.split(',')) {
    if (!part) throw new CronError(`${s.label}: there's an empty item in the list "${src}".`);
    const [range, stepStr, extra] = part.split('/');
    if (extra != null) throw new CronError(`${s.label}: "${part}" has more than one "/".`);
    let step = 1;
    if (stepStr != null) {
      if (!/^\d+$/.test(stepStr) || Number(stepStr) < 1) throw new CronError(`${s.label}: the step in "${part}" must be a whole number above 0.`);
      step = Number(stepStr);
    }
    let lo, hi, kind;
    if (range === '*' || range === '?') { lo = s.min; hi = s === SPEC.dow ? 6 : s.max; kind = 'all'; }
    else if (range.includes('-')) {
      const [a, b] = range.split('-');
      lo = value(a, s); hi = value(b, s);
      if (s === SPEC.dow && hi === 7) hi = 7;
      if (lo > hi) throw new CronError(`${s.label}: the range "${range}" runs backwards. Write it from low to high, or as two ranges.`);
      kind = 'range';
    } else {
      lo = value(range, s);
      hi = stepStr != null ? (s === SPEC.dow ? 6 : s.max) : lo;
      kind = stepStr != null ? 'from' : 'one';
    }
    for (let v = lo; v <= hi; v += step) set.add(s === SPEC.dow && v === 7 ? 0 : v);
    items.push({ kind, lo, hi: s === SPEC.dow && hi === 7 && kind !== 'range' ? 0 : hi, step });
  }
  return { set, star, items, src };
}

export function parse(expr) {
  let e = expr.trim().replace(/\s+/g, ' ');
  if (!e) throw new CronError('Type a cron expression, like 0 9 * * 1-5.');
  if (e.toLowerCase() === '@reboot') return { reboot: true };
  if (e[0] === '@') {
    const m = MACROS[e.toLowerCase()];
    if (!m) throw new CronError(`"${e}" isn't a cron shortcut. The shortcuts are ${Object.keys(MACROS).join(', ')} and @reboot.`);
    e = m;
  }
  const p = e.split(' ');
  if (p.length === 7) throw new CronError('That has 7 fields, which is Quartz (Java) syntax with a year. Standard cron has 5 fields: minute, hour, day of month, month, day of week.');
  if (p.length !== 5 && p.length !== 6) throw new CronError(`Cron needs 5 fields (minute, hour, day of month, month, day of week); this has ${p.length}.`);
  const withSec = p.length === 6;
  const keys = withSec ? ['sec', 'min', 'hour', 'dom', 'mon', 'dow'] : ['min', 'hour', 'dom', 'mon', 'dow'];
  const f = {};
  keys.forEach((k, i) => { f[k] = field(p[i], SPEC[k]); });
  return { f, withSec, five: withSec ? p.slice(1) : p, secSrc: withSec ? p[0] : null };
}

// ---------- matching ----------
function matcher(c, utc) {
  const g = (d, n) => (utc ? d[`getUTC${n}`]() : d[`get${n}`]());
  const { f } = c;
  const dayOk = (d) => {
    const dm = f.dom.set.has(g(d, 'Date')), dw = f.dow.set.has(g(d, 'Day'));
    // Vixie cron: if either field starts with *, both must match; if both are restricted, either may.
    return f.dom.star || f.dow.star ? dm && dw : dm || dw;
  };
  const mk = (y, mo, d, h = 0, mi = 0, s = 0) => (utc ? new Date(Date.UTC(y, mo, d, h, mi, s)) : new Date(y, mo, d, h, mi, s));
  return function next(from) {
    let t = new Date(from.getTime() + (c.withSec ? 1000 : 60000));
    t = c.withSec ? new Date(Math.floor(t.getTime() / 1000) * 1000) : mk(g(t, 'FullYear'), g(t, 'Month'), g(t, 'Date'), g(t, 'Hours'), g(t, 'Minutes'));
    const limit = from.getTime() + 8 * 366 * 86400000;
    for (let guard = 0; guard < 500000 && t.getTime() < limit; guard++) {
      const y = g(t, 'FullYear'), mo = g(t, 'Month'), d = g(t, 'Date'), h = g(t, 'Hours'), mi = g(t, 'Minutes');
      if (!f.mon.set.has(mo + 1)) { t = mk(y, mo + 1, 1); continue; }
      if (!dayOk(t)) { t = mk(y, mo, d + 1); continue; }
      if (!f.hour.set.has(h)) { t = mk(y, mo, d, h + 1); continue; }
      if (!f.min.set.has(mi)) { t = mk(y, mo, d, h, mi + 1); continue; }
      if (c.withSec && !f.sec.set.has(g(t, 'Seconds'))) { t = new Date(t.getTime() + 1000); continue; }
      return t;
    }
    return null;
  };
}

// ---------- describing ----------
const list = (a) => (a.length <= 1 ? a.join('') : `${a.slice(0, -1).join(', ')} and ${a[a.length - 1]}`);
const ord = (n) => `${n}${[, 'st', 'nd', 'rd'][(n % 100 >> 3 ^ 1) && n % 10] || 'th'}`;
const hhmm = (h, m) => `${pad(h)}:${pad(m)}`;
const name = (k, v) => (k === 'dow' ? DAYS[v % 7] : k === 'mon' ? MONTHS[v - 1] : String(v));
const single = (fl) => fl.items.length === 1 && fl.items[0].kind === 'one';
const singles = (fl) => fl.items.every((i) => i.kind === 'one');
const everyN = (fl) => fl.items.length === 1 && fl.items[0].kind === 'all' && fl.items[0].step > 1 ? fl.items[0].step : 0;
const isAll = (fl) => fl.items.length === 1 && fl.items[0].kind === 'all' && fl.items[0].step === 1;

function itemsText(k, fl, unit) {
  return list(fl.items.map((i) => {
    if (i.kind === 'one') return name(k, i.lo);
    if (i.kind === 'range' && i.step === 1) return `${name(k, i.lo)} through ${name(k, i.hi)}`;
    if (i.kind === 'all') return `every ${i.step} ${unit}s`;
    return `every ${i.step} ${unit}s from ${name(k, i.lo)} through ${name(k, i.hi)}`;
  }));
}

export function describe(c) {
  if (c.reboot) return 'Once, each time the computer starts (@reboot). It has no schedule, so there are no next run times.';
  const { f } = c;
  let time, clock = false;
  const m = f.min, h = f.hour;
  if (single(m) && singles(h) && h.items.length <= 6) { time = `At ${list(h.items.map((i) => hhmm(i.lo, m.items[0].lo)))}`; clock = true; }
  else if (isAll(m) && isAll(h)) time = 'Every minute';
  else if (everyN(m) && isAll(h)) time = `Every ${everyN(m)} minutes`;
  else if (single(m) && isAll(h)) time = m.items[0].lo === 0 ? 'Every hour, on the hour' : `Every hour, at ${m.items[0].lo} minutes past`;
  else if (single(m) && everyN(h)) time = `Every ${everyN(h)} hours, ${m.items[0].lo === 0 ? 'on the hour' : `at ${m.items[0].lo} minutes past`}`;
  else if (single(m) && h.items.length === 1 && h.items[0].kind === 'range') {
    const r = h.items[0];
    time = `${r.step > 1 ? `Every ${r.step} hours` : 'Every hour'} from ${hhmm(r.lo, m.items[0].lo)} through ${hhmm(r.hi, m.items[0].lo)}`;
  } else {
    const mins = isAll(m) ? 'Every minute' : everyN(m) ? `Every ${everyN(m)} minutes` : singles(m) ? `At minute${m.items.length > 1 ? 's' : ''} ${itemsText('min', m, 'minute')}` : `At minutes ${itemsText('min', m, 'minute')}`;
    let hrs = '';
    if (isAll(h)) hrs = singles(m) || !isAll(m) ? ' past every hour' : '';
    else if (everyN(h)) hrs = `, every ${everyN(h)} hours`;
    else if (single(h)) hrs = `, between ${hhmm(h.items[0].lo, 0)} and ${hhmm(h.items[0].lo, 59)}`;
    else if (h.items.length === 1 && h.items[0].kind === 'range' && h.items[0].step === 1) hrs = `, between ${hhmm(h.items[0].lo, 0)} and ${hhmm(h.items[0].hi, 59)}`;
    else hrs = `, during hours ${itemsText('hour', h, 'hour')}`;
    time = mins + hrs;
  }
  if (c.withSec && !(single(f.sec) && f.sec.items[0].lo === 0)) {
    const s = f.sec;
    const secs = isAll(s) ? 'Every second' : everyN(s) ? `Every ${everyN(s)} seconds` : `At second ${itemsText('sec', s, 'second')}`;
    time = time === 'Every minute' ? secs : `${secs}, ${time[0].toLowerCase()}${time.slice(1)}`;
  }
  const dom = f.dom.star && isAll(f.dom) ? '' : everyN(f.dom) ? `every ${everyN(f.dom)} days` : `on ${singles(f.dom) && f.dom.items.length === 1 ? `the ${ord(f.dom.items[0].lo)}` : `days ${itemsText('dom', f.dom, 'day')}`} of the month`;
  const dowItems = f.dow.items;
  const dow = f.dow.star && isAll(f.dow) ? '' : dowItems.length === 1 && dowItems[0].kind === 'range' && dowItems[0].step === 1 ? `${DAYS[dowItems[0].lo % 7]} through ${DAYS[dowItems[0].hi % 7]}` : dowItems.length === 1 && dowItems[0].kind === 'one' ? `every ${DAYS[dowItems[0].lo % 7]}` : `on ${itemsText('dow', f.dow, 'day')}`;
  const dowText = itemsText('dow', f.dow, 'day');
  let day = dom && dow ? (f.dom.star || f.dow.star ? `${dom}, but only on ${dowText}` : `${dom}, or on ${dowText}`) : dom || dow;
  const mon = isAll(f.mon) ? '' : everyN(f.mon) ? `every ${everyN(f.mon)} months` : `in ${itemsText('mon', f.mon, 'month')}`;
  if (!day && !mon && clock) day = 'every day';
  return [time, day, mon].filter(Boolean).join(', ') + '.';
}

// ---------- UI ----------
const exprEl = $('#expr'), human = $('#human'), nextEl = $('#next'), noteEl = $('#cron-note');
const inputs = $$('[data-field]');
let secSrc = null;

function show() {
  const raw = exprEl.value;
  let c;
  try { c = parse(raw); } catch (e) {
    human.className = 'cronHuman bad';
    human.textContent = e instanceof CronError ? e.message : 'That cron expression couldn\'t be read.';
    nextEl.innerHTML = '';
    noteEl.textContent = '';
    for (const i of inputs) i.classList.remove('bad');
    const parts = raw.trim().split(/\s+/);
    if (parts.length === 5) inputs.forEach((inp, i) => { try { field(parts[i], SPEC[inp.dataset.field]); } catch { inp.classList.add('bad'); } });
    return;
  }
  for (const i of inputs) i.classList.remove('bad');
  human.className = 'cronHuman';
  human.textContent = describe(c);
  if (c.reboot) { nextEl.innerHTML = ''; noteEl.textContent = ''; return; }
  secSrc = c.secSrc;
  if (document.activeElement && !document.activeElement.dataset.field) c.five.forEach((v, i) => { inputs[i].value = v; });
  const utc = radio('tz') === 'utc', next = matcher(c, utc);
  const runs = [];
  let t = new Date();
  for (let i = 0; i < 8; i++) { t = next(t); if (!t) break; runs.push(t); }
  const fmt = (d) => utc ? d.toUTCString().replace(' GMT', ' UTC') : localString(d);
  nextEl.innerHTML = runs.map((d) => `<li><span>${esc(fmt(d))}</span></li>`).join('');
  noteEl.textContent = runs.length ? (c.f.dom.star || c.f.dow.star ? '' : 'Both day fields are set, so it runs when either one matches. That is how standard cron works.')
    : 'This never runs: no date matches it in the next 8 years (for example, 30 February).';
}

const update = debounce(show, 120);
exprEl.addEventListener('input', update);
for (const inp of inputs) {
  inp.addEventListener('input', () => {
    const five = inputs.map((i) => i.value.trim() || '*');
    exprEl.value = (secSrc ? secSrc + ' ' : '') + five.join(' ');
    update();
  });
}
for (const el of document.querySelectorAll('input[name="tz"]')) el.addEventListener('change', show);
$('#presets').addEventListener('click', (e) => {
  const b = e.target.closest('[data-cron]');
  if (!b) return;
  exprEl.value = b.dataset.cron;
  secSrc = null;
  exprEl.focus();
  show();
});
show();
