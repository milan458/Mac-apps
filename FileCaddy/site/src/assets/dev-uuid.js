// UUID / GUID generator (v4 random, v7 time-ordered) and checker, using the browser's crypto RNG.
import { $, esc, debounce, radio, download, localString } from './devtool.js';

const hex = (bytes) => [...bytes].map((b) => b.toString(16).padStart(2, '0')).join('');
const fmt = (h) => `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;

export function v4() {
  if (crypto.randomUUID) return crypto.randomUUID();
  const b = crypto.getRandomValues(new Uint8Array(16));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  return fmt(hex(b));
}

// RFC 9562 UUIDv7: 48-bit Unix ms, then a 12-bit counter (rand_a) so a batch made in the same
// millisecond still sorts in the order it was made, then 62 random bits.
let lastMs = -1, counter = 0;
export function v7() {
  let ms = Date.now();
  if (ms <= lastMs) {
    counter++;
    if (counter > 0xfff) { lastMs++; counter = 0; }
    ms = lastMs;
  } else {
    lastMs = ms;
    counter = crypto.getRandomValues(new Uint16Array(1))[0] & 0x7ff; // random start, room to count up
  }
  const b = crypto.getRandomValues(new Uint8Array(16));
  for (let i = 5; i >= 0; i--) { b[i] = ms % 256; ms = Math.floor(ms / 256); }
  b[6] = 0x70 | (counter >> 8);
  b[7] = counter & 0xff;
  b[8] = (b[8] & 0x3f) | 0x80;
  return fmt(hex(b));
}

const out = $('#out'), count = $('#count'), note = $('#gen-note');
function style(u) {
  if ($('#upper').checked) u = u.toUpperCase();
  if ($('#nohyphen').checked) u = u.replace(/-/g, '');
  if ($('#braces').checked) u = `{${u}}`;
  return u;
}
function generate() {
  let n = Math.floor(Number(count.value));
  if (!(n >= 1)) n = 1;
  if (n > 10000) { n = 10000; count.value = '10000'; }
  const make = radio('ver') === '7' ? v7 : v4;
  const list = [];
  for (let i = 0; i < n; i++) list.push(style(make()));
  out.value = list.join('\n');
  out.rows = Math.min(12, Math.max(2, n));
  note.textContent = n === 1 ? '' : `${n.toLocaleString()} UUIDs, one per line.`;
}
$('#gen').addEventListener('click', generate);
for (const el of document.querySelectorAll('input[name="ver"],#upper,#nohyphen,#braces')) el.addEventListener('change', generate);
count.addEventListener('change', generate);
$('#save').addEventListener('click', () => download(`uuids-${radio('ver') === '7' ? 'v7' : 'v4'}.txt`, out.value + '\n'));

// ---------- checker ----------
const VARIANT = (n) => (n < 8 ? 'NCS (reserved, old)' : n < 12 ? 'RFC 9562 / RFC 4122 (standard)' : n < 14 ? 'Microsoft (reserved)' : 'Future (reserved)');
const VERSION = { 1: 'v1: time and MAC address', 2: 'v2: DCE security', 3: 'v3: MD5 name hash', 4: 'v4: random', 5: 'v5: SHA-1 name hash', 6: 'v6: reordered time', 7: 'v7: Unix time plus random', 8: 'v8: custom' };
const checkIn = $('#check'), checkOut = $('#check-out');
function check() {
  const raw = checkIn.value.trim();
  if (!raw) { checkOut.innerHTML = ''; checkOut.className = 'kv'; return; }
  const h = raw.replace(/^urn:uuid:/i, '').replace(/^\{|\}$/g, '').replace(/-/g, '').toLowerCase();
  const shaped = /^[0-9a-f]{8}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{12}$/i.test(raw.replace(/^urn:uuid:/i, '').replace(/^\{|\}$/g, ''));
  const row = (k, v) => `<tr><th scope="row">${esc(k)}</th><td colspan="2">${v}</td></tr>`;
  if (!shaped || h.length !== 32) {
    checkOut.className = 'kv bad';
    checkOut.innerHTML = row('Valid', "No. A UUID is 32 hex digits, usually grouped 8-4-4-4-12, like 550e8400-e29b-41d4-a716-446655440000.");
    return;
  }
  const rows = [row('Valid', 'Yes'), row('Standard form', `<code>${esc(fmt(h))}</code>`)];
  if (/^0+$/.test(h)) rows.push(row('Kind', 'The nil UUID (all zeros)'));
  else if (/^f+$/.test(h)) rows.push(row('Kind', 'The max UUID (all ones)'));
  else {
    const ver = parseInt(h[12], 16), varNib = parseInt(h[16], 16);
    rows.push(row('Version', esc(VERSION[ver] || `${ver} (not a defined version)`)), row('Variant', esc(VARIANT(varNib))));
    if (ver === 7) {
      const ms = parseInt(h.slice(0, 12), 16);
      rows.push(row('Made at', `${esc(localString(new Date(ms)))} <small>(${esc(new Date(ms).toISOString())})</small>`));
    } else if (ver === 1 || ver === 6) {
      // 60-bit count of 100 ns intervals since 15 Oct 1582
      const t = ver === 1 ? h.slice(13, 16) + h.slice(8, 12) + h.slice(0, 8) : h.slice(0, 8) + h.slice(8, 12) + h.slice(13, 16);
      const ms = Number(BigInt('0x' + t) / 10000n) - 12219292800000;
      rows.push(row('Made at', `${esc(localString(new Date(ms)))} <small>(${esc(new Date(ms).toISOString())})</small>`));
      if (ver === 1) rows.push(row('Node', `<code>${esc(h.slice(20).match(/../g).join(':'))}</code> <small>(often a MAC address)</small>`));
    }
  }
  checkOut.className = 'kv';
  checkOut.innerHTML = rows.join('');
}
checkIn.addEventListener('input', debounce(check, 120));

generate();
