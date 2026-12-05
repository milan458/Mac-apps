// JSON ⇄ CSV converter. Handles nested objects (as dot columns), quoting per RFC 4180,
// and comma, semicolon or tab separated files. All in the page.
import { $, esc, debounce, radio, download, acceptTextFiles } from './devtool.js';

const inEl = $('#in'), outEl = $('#out'), msg = $('#msg'), preview = $('#preview');
const delimEl = $('#delim'), nestEl = $('#nest'), typesEl = $('#types');
const dir = () => radio('dir') || 'j2c';
const DELIMS = { comma: ',', semicolon: ';', tab: '\t' };

const SAMPLE = [
  { id: 1, name: 'Ada Lovelace', email: 'ada@example.com', address: { city: 'London', country: 'UK' }, tags: ['admin', 'beta'], active: true },
  { id: 2, name: 'Grace Hopper', email: 'grace@example.com', address: { city: 'New York', country: 'US' }, tags: [], active: false },
  { id: 3, name: 'Alan Turing', email: 'alan@example.com', address: { city: 'Manchester', country: 'UK' }, tags: ['beta'], active: true, note: 'Has "quotes", and a comma' },
];

// ---------- JSON → CSV ----------
function flatten(obj, nest, prefix = '', out = {}) {
  for (const [k, v] of Object.entries(obj)) {
    const key = prefix ? `${prefix}.${k}` : k;
    if (nest && v && typeof v === 'object' && !Array.isArray(v) && Object.keys(v).length) flatten(v, nest, key, out);
    else out[key] = v;
  }
  return out;
}
function cell(v, d) {
  let s = v == null ? '' : typeof v === 'object' ? JSON.stringify(v) : String(v);
  if (s.includes(d) || /["\r\n]/.test(s) || /^\s|\s$/.test(s)) s = `"${s.replace(/"/g, '""')}"`;
  return s;
}
function rowsOf(data) {
  if (Array.isArray(data)) return { rows: data };
  if (data && typeof data === 'object') {
    const arrKey = Object.keys(data).find((k) => Array.isArray(data[k]) && data[k].length && data[k].every((x) => x && typeof x === 'object'));
    if (arrKey) return { rows: data[arrKey], note: `Converted the "${arrKey}" array inside the object.` };
    return { rows: [data] };
  }
  return { rows: [data] };
}
export function jsonToCsv(text, d, nest) {
  const { rows, note } = rowsOf(JSON.parse(text));
  const flat = rows.map((r) => (r && typeof r === 'object' && !Array.isArray(r) ? flatten(r, nest) : { value: r }));
  const cols = [];
  const seen = new Set();
  for (const r of flat) for (const k of Object.keys(r)) if (!seen.has(k)) { seen.add(k); cols.push(k); }
  const lines = [cols.map((c) => cell(c, d)).join(d), ...flat.map((r) => cols.map((c) => cell(r[c], d)).join(d))];
  return { csv: lines.join('\n'), cols, count: flat.length, note };
}

// ---------- CSV → JSON ----------
function detect(text) {
  const first = text.split(/\r?\n/).find((l) => l.trim()) || '';
  let best = ',', bestN = 0;
  for (const d of [',', ';', '\t', '|']) {
    let n = 0, q = false;
    for (const ch of first) { if (ch === '"') q = !q; else if (!q && ch === d) n++; }
    if (n > bestN) { best = d; bestN = n; }
  }
  return best;
}
export function parseCsv(text, d) {
  const rows = [];
  let row = [], f = '', q = false, i = 0;
  if (text.charCodeAt(0) === 0xfeff) i = 1;
  for (; i < text.length; i++) {
    const c = text[i];
    if (q) {
      if (c === '"') { if (text[i + 1] === '"') { f += '"'; i++; } else q = false; }
      else f += c;
    } else if (c === '"' && f === '') q = true;
    else if (c === d) { row.push(f); f = ''; }
    else if (c === '\n' || c === '\r') {
      if (c === '\r' && text[i + 1] === '\n') i++;
      row.push(f); f = '';
      if (row.length > 1 || row[0] !== '') rows.push(row);
      row = [];
    } else f += c;
  }
  if (q) throw new Error('A quoted field is never closed. Check for a stray " character.');
  if (f !== '' || row.length) { row.push(f); if (row.length > 1 || row[0] !== '') rows.push(row); }
  return rows;
}
function typed(s) {
  if (s === '') return null;
  if (s === 'true' || s === 'TRUE') return true;
  if (s === 'false' || s === 'FALSE') return false;
  if (/^[\[{]/.test(s)) { try { return JSON.parse(s); } catch { /* not JSON: keep the text */ } }
  if (/^-?(0|[1-9]\d*)(\.\d+)?([eE][+-]?\d+)?$/.test(s)) { const n = Number(s); if (Number.isFinite(n) && (Number.isSafeInteger(n) || !/^-?\d+$/.test(s))) return n; }
  return s;
}
function setPath(obj, key, v) {
  const p = key.split('.');
  let o = obj;
  for (let i = 0; i < p.length - 1; i++) {
    if (o[p[i]] == null || typeof o[p[i]] !== 'object') o[p[i]] = {};
    o = o[p[i]];
  }
  o[p[p.length - 1]] = v;
}
export function csvToJson(text, d, nest, types) {
  const rows = parseCsv(text, d);
  if (!rows.length) return { data: [], cols: [], rows };
  const used = new Map();
  const cols = rows[0].map((h, i) => {
    let k = h.trim() || `column_${i + 1}`;
    const n = used.get(k) || 0;
    used.set(k, n + 1);
    return n ? `${k}_${n + 1}` : k;
  });
  const data = rows.slice(1).map((r) => {
    const o = {};
    cols.forEach((c, i) => {
      const raw = r[i] ?? '';
      const v = types ? typed(raw) : raw;
      if (nest && c.includes('.')) setPath(o, c, v); else o[c] = v;
    });
    return o;
  });
  return { data, cols, rows };
}

// ---------- UI ----------
function table(head, body, total) {
  const max = 50;
  return `<div class="tableScroll"><table class="dataTable"><thead><tr>${head.map((h) => `<th>${esc(h)}</th>`).join('')}</tr></thead><tbody>${body.slice(0, max).map((r) => `<tr>${head.map((_, i) => `<td>${esc(r[i] ?? '')}</td>`).join('')}</tr>`).join('')}</tbody></table></div>`
    + `<p class="note">${total > max ? `Showing ${max} of ${total.toLocaleString()} rows.` : `${total.toLocaleString()} row${total === 1 ? '' : 's'}.`}</p>`;
}

function labels() {
  const j2c = dir() === 'j2c';
  $('#in-label').textContent = j2c ? 'JSON' : 'CSV';
  $('#out-label').textContent = j2c ? 'CSV' : 'JSON';
  inEl.placeholder = j2c ? 'Paste a JSON array of objects, or drop a .json file' : 'Paste CSV with a header row, or drop a .csv file';
  $('#save').textContent = j2c ? 'Download .csv' : 'Download .json';
  delimEl.querySelector('option[value="auto"]').hidden = j2c;
  if (j2c && delimEl.value === 'auto') delimEl.value = 'comma';
  if (!j2c && delimEl.value === 'comma' && !delimEl.dataset.touched) delimEl.value = 'auto';
  typesEl.closest('label').hidden = j2c;
}

function convert() {
  const text = inEl.value;
  msg.className = 'hint';
  preview.innerHTML = '';
  if (!text.trim()) { outEl.value = ''; msg.textContent = ''; return; }
  try {
    if (dir() === 'j2c') {
      const d = DELIMS[delimEl.value] || ',';
      const r = jsonToCsv(text, d, nestEl.checked);
      outEl.value = r.csv;
      msg.textContent = r.note || '';
      preview.innerHTML = table(r.cols, parseCsv(r.csv, d).slice(1), r.count);
    } else {
      const d = delimEl.value === 'auto' ? detect(text) : DELIMS[delimEl.value];
      const r = csvToJson(text, d, nestEl.checked, typesEl.checked);
      outEl.value = JSON.stringify(r.data, null, 2);
      msg.textContent = delimEl.value === 'auto' ? `Separator found: ${({ ',': 'comma', ';': 'semicolon', '\t': 'tab', '|': 'pipe' })[d]}.` : '';
      preview.innerHTML = r.cols.length ? table(r.cols, r.rows.slice(1), r.data.length) : '';
    }
  } catch (e) {
    outEl.value = '';
    msg.className = 'hint bad';
    const m = String(e.message).replace(/^JSON\.parse: |^JSON Parse error: /, '');
    msg.textContent = dir() === 'j2c' ? `That isn't valid JSON: ${m}. Check for a missing comma, quote or bracket.` : m;
  }
}

inEl.addEventListener('input', debounce(convert, 150));
for (const el of [delimEl, nestEl, typesEl]) el.addEventListener('change', () => { if (el === delimEl) delimEl.dataset.touched = '1'; convert(); });
for (const el of document.querySelectorAll('input[name="dir"]')) el.addEventListener('change', () => { labels(); convert(); });
$('#swap').addEventListener('click', () => {
  const out = outEl.value;
  document.querySelector(`input[name="dir"][value="${dir() === 'j2c' ? 'c2j' : 'j2c'}"]`).checked = true;
  labels();
  if (out) inEl.value = out;
  convert();
});
$('#sample').addEventListener('click', () => {
  inEl.value = dir() === 'j2c' ? JSON.stringify(SAMPLE, null, 2) : jsonToCsv(JSON.stringify(SAMPLE), ',', true).csv;
  convert();
});
$('#clear').addEventListener('click', () => { inEl.value = ''; convert(); inEl.focus(); });
$('#save').addEventListener('click', () => {
  if (!outEl.value) return;
  // The byte-order mark lets Excel open UTF-8 accents and emoji correctly.
  if (dir() === 'j2c') download('converted.csv', '﻿' + outEl.value + '\n', 'text/csv');
  else download('converted.json', outEl.value + '\n', 'application/json');
});
acceptTextFiles(inEl, (text, err, name) => {
  if (err) { msg.className = 'hint bad'; msg.textContent = err; return; }
  const want = /\.json$/i.test(name || '') ? 'j2c' : /\.(csv|tsv|txt)$/i.test(name || '') ? 'c2j' : null;
  if (want && want !== dir()) { document.querySelector(`input[name="dir"][value="${want}"]`).checked = true; labels(); }
  inEl.value = text;
  convert();
}, $('#file'));
labels();
convert();
