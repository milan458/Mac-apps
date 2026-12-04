// Text compare: a line diff (Myers' algorithm) with word-level highlights inside changed lines.
import { $, esc, debounce, radio, acceptTextFiles, download, copyText, flash } from './devtool.js';

const A = $('#a'), B = $('#b'), out = $('#out'), stats = $('#stats');
const CTX = 3;           // unchanged lines kept around each change
const MAX_D = 3000;      // edit distance cap; beyond it the middle is shown as replaced
const MAX_ROWS = 8000;   // rows rendered before we stop and say so
let expanded = new Set();
let last = null;

// Shortest edit script between two arrays of keys. Returns [['=',i,j] | ['-',i] | ['+',j]], or null past the cap.
export function diffSeq(a, b, limit = MAX_D) {
  const n = a.length, m = b.length;
  let pre = 0;
  while (pre < n && pre < m && a[pre] === b[pre]) pre++;
  let suf = 0;
  while (suf < n - pre && suf < m - pre && a[n - 1 - suf] === b[m - 1 - suf]) suf++;
  const ops = [];
  for (let i = 0; i < pre; i++) ops.push(['=', i, i]);
  const mid = core(a.slice(pre, n - suf), b.slice(pre, m - suf), limit);
  if (!mid) return null;
  for (const o of mid) ops.push(o[0] === '=' ? ['=', o[1] + pre, o[2] + pre] : [o[0], o[1] + pre]);
  for (let s = suf; s > 0; s--) ops.push(['=', n - s, m - s]);
  return ops;
}

function core(a, b, limit) {
  const n = a.length, m = b.length, max = n + m;
  if (!n) return b.map((_, j) => ['+', j]);
  if (!m) return a.map((_, i) => ['-', i]);
  const off = max + 1, v = new Int32Array(2 * max + 3), trace = [];
  let found = -1;
  outer: for (let d = 0; d <= max; d++) {
    if (d > limit) return null;
    trace.push(v.slice(off - d - 1, off + d + 2));
    for (let k = -d; k <= d; k += 2) {
      let x = k === -d || (k !== d && v[off + k - 1] < v[off + k + 1]) ? v[off + k + 1] : v[off + k - 1] + 1;
      let y = x - k;
      while (x < n && y < m && a[x] === b[y]) { x++; y++; }
      v[off + k] = x;
      if (x >= n && y >= m) { found = d; break outer; }
    }
  }
  const ops = [];
  let x = n, y = m;
  for (let d = found; d > 0; d--) {
    const t = trace[d], g = (k) => t[k + d + 1];
    const k = x - y;
    const down = k === -d || (k !== d && g(k - 1) < g(k + 1));
    const pk = down ? k + 1 : k - 1;
    const px = g(pk);
    const sx = down ? px : px + 1;
    while (x > sx) { x--; y--; ops.push(['=', x, y]); }
    if (down) { y--; ops.push(['+', y]); } else { x--; ops.push(['-', x]); }
  }
  while (x > 0 && y > 0) { x--; y--; ops.push(['=', x, y]); }
  return ops.reverse();
}

const lines = (t) => {
  if (!t) return [];
  const l = t.split(/\r\n|\r|\n/);
  if (l.length > 1 && l[l.length - 1] === '') l.pop();
  return l;
};

function keyFn() {
  const ws = $('#ws').checked, ci = $('#case').checked;
  return (s) => {
    if (ws) s = s.replace(/\s+/g, ' ').trim();
    if (ci) s = s.toLowerCase();
    return s;
  };
}

// Word-level highlight of one changed line pair. Returns [oldHtml, newHtml] or null when the
// lines share too little for highlights to help.
const TOKEN = /\s+|[\p{L}\p{N}_]+|[^\s\p{L}\p{N}_]/gu;
function inline(oldLine, newLine, key) {
  if (oldLine.length + newLine.length > 4000) return null;
  const ta = oldLine.match(TOKEN) || [], tb = newLine.match(TOKEN) || [];
  const ops = diffSeq(ta.map(key), tb.map(key), 400);
  if (!ops) return null;
  let same = 0;
  for (const o of ops) if (o[0] === '=') same += ta[o[1]].length;
  if (same < 0.3 * Math.max(oldLine.length, newLine.length)) return null;
  let l = '', r = '';
  for (const o of ops) {
    if (o[0] === '=') { l += esc(ta[o[1]]); r += esc(tb[o[2]]); }
    else if (o[0] === '-') l += `<del>${esc(ta[o[1]])}</del>`;
    else r += `<ins>${esc(tb[o[1]])}</ins>`;
  }
  return [l, r];
}

// Group the edit script into rows: equal rows, and change blocks (dels paired with adds).
function toBlocks(ops) {
  const blocks = [];
  let i = 0;
  while (i < ops.length) {
    if (ops[i][0] === '=') {
      const eq = [];
      while (i < ops.length && ops[i][0] === '=') eq.push(ops[i++]);
      blocks.push({ eq });
    } else {
      const del = [], add = [];
      while (i < ops.length && ops[i][0] !== '=') (ops[i][0] === '-' ? del : add).push(ops[i++][1]);
      blocks.push({ del, add });
    }
  }
  return blocks;
}

function render() {
  const ta = A.value, tb = B.value;
  if (!ta && !tb) { out.innerHTML = ''; stats.textContent = 'Paste or drop text into both boxes to compare them.'; stats.className = 'stats'; last = null; return; }
  const la = lines(ta), lb = lines(tb), key = keyFn();
  let ops = diffSeq(la.map(key), lb.map(key));
  let capped = false;
  if (!ops) { // too different to diff line by line in reasonable time: show as one replacement
    capped = true;
    ops = [...la.map((_, i) => ['-', i]), ...lb.map((_, j) => ['+', j])];
  }
  last = { ops, la, lb };
  const blocks = toBlocks(ops);
  let dels = 0, adds = 0;
  for (const b of blocks) if (!b.eq) { dels += b.del.length; adds += b.add.length; }
  if (!dels && !adds) {
    stats.className = 'stats same';
    stats.textContent = ta === tb ? 'The two texts are identical.' : 'No differences, given the options you picked.';
    out.innerHTML = '';
    $('#patch').disabled = true;
    return;
  }
  $('#patch').disabled = false;
  stats.className = 'stats';
  stats.innerHTML = `<span class="sDel">${dels.toLocaleString()} line${dels === 1 ? '' : 's'} removed</span><span class="sAdd">${adds.toLocaleString()} line${adds === 1 ? '' : 's'} added</span>`
    + `<span>${(ops.length - dels - adds).toLocaleString()} unchanged</span>${capped ? '<span>Texts are very different, so the changed part is shown as a whole.</span>' : ''}`;

  const split = radio('view') !== 'unified';
  const rows = [];
  const num = (n) => `<td class="n">${n}</td>`;
  const eqRow = (o) => split
    ? `<tr class="eq">${num(o[1] + 1)}<td class="c">${esc(la[o[1]])}</td>${num(o[2] + 1)}<td class="c">${esc(lb[o[2]])}</td></tr>`
    : `<tr class="eq">${num(o[1] + 1)}${num(o[2] + 1)}<td class="s"></td><td class="c">${esc(lb[o[2]])}</td></tr>`;
  const fold = (id, count) => `<tr class="fold"><td colspan="4"><button type="button" data-fold="${id}">Show ${count.toLocaleString()} unchanged line${count === 1 ? '' : 's'}</button></td></tr>`;

  blocks.forEach((b, bi) => {
    if (b.eq) {
      const e = b.eq, first = bi === 0, lastB = bi === blocks.length - 1;
      const keepHead = first ? 0 : CTX, keepTail = lastB ? 0 : CTX;
      if (expanded.has(bi) || e.length <= keepHead + keepTail + 2) { e.forEach((o) => rows.push(eqRow(o))); return; }
      e.slice(0, keepHead).forEach((o) => rows.push(eqRow(o)));
      rows.push(fold(bi, e.length - keepHead - keepTail));
      e.slice(e.length - keepTail).forEach((o) => rows.push(eqRow(o)));
      return;
    }
    const pairs = Math.max(b.del.length, b.add.length);
    if (split) {
      for (let p = 0; p < pairs; p++) {
        const i = b.del[p], j = b.add[p];
        const hl = i != null && j != null ? inline(la[i], lb[j], key) : null;
        const left = i != null ? `${num(i + 1)}<td class="c del">${hl ? hl[0] : esc(la[i])}</td>` : '<td class="n"></td><td class="c none"></td>';
        const right = j != null ? `${num(j + 1)}<td class="c add">${hl ? hl[1] : esc(lb[j])}</td>` : '<td class="n"></td><td class="c none"></td>';
        rows.push(`<tr>${left}${right}</tr>`);
      }
    } else {
      const hls = b.del.map((i, p) => (b.add[p] != null ? inline(la[i], lb[b.add[p]], key) : null));
      b.del.forEach((i, p) => rows.push(`<tr>${num(i + 1)}<td class="n"></td><td class="s del">−</td><td class="c del">${hls[p] ? hls[p][0] : esc(la[i])}</td></tr>`));
      b.add.forEach((j, p) => rows.push(`<tr><td class="n"></td>${num(j + 1)}<td class="s add">+</td><td class="c add">${hls[p] ? hls[p][1] : esc(lb[j])}</td></tr>`));
    }
  });
  const more = rows.length > MAX_ROWS ? `<p class="note">Showing the first ${MAX_ROWS.toLocaleString()} rows. Use "Copy as patch" for the full difference.</p>` : '';
  const cols = split ? '<colgroup><col class="cn"><col><col class="cn"><col></colgroup>' : '<colgroup><col class="cn"><col class="cn"><col class="cs"><col></colgroup>';
  const head = split ? '<thead><tr><th colspan="2">Original</th><th colspan="2">Changed</th></tr></thead>' : '';
  out.innerHTML = `<div class="diffScroll"><table class="diffT ${split ? 'sbs' : 'uni'}">${cols}${head}<tbody>${rows.slice(0, MAX_ROWS).join('')}</tbody></table></div>${more}`;
}

// Standard unified diff ("patch") text, three lines of context.
function patchText() {
  if (!last) return '';
  const { ops, la, lb } = last;
  const oPos = [], nPos = [];
  let o = 0, n = 0;
  for (const op of ops) { oPos.push(o); nPos.push(n); if (op[0] !== '+') o++; if (op[0] !== '-') n++; }
  const changes = ops.map((op, k) => (op[0] === '=' ? -1 : k)).filter((k) => k >= 0);
  const outL = ['--- original', '+++ changed'];
  let h = 0;
  while (h < changes.length) {
    const start = Math.max(0, changes[h] - CTX);
    let end = changes[h];
    while (h + 1 < changes.length && changes[h + 1] - end <= 2 * CTX) end = changes[++h];
    end = Math.min(ops.length - 1, end + CTX);
    const body = [];
    let ol = 0, nl = 0;
    for (let k = start; k <= end; k++) {
      const op = ops[k];
      if (op[0] === '=') { body.push(' ' + la[op[1]]); ol++; nl++; }
      else if (op[0] === '-') { body.push('-' + la[op[1]]); ol++; }
      else { body.push('+' + lb[op[1]]); nl++; }
    }
    const os = ol ? oPos[start] + 1 : oPos[start], ns = nl ? nPos[start] + 1 : nPos[start];
    outL.push(`@@ -${os}${ol === 1 ? '' : ',' + ol} +${ns}${nl === 1 ? '' : ',' + nl} @@`, ...body);
    h++;
  }
  return outL.join('\n') + '\n';
}

const update = debounce(() => { expanded = new Set(); render(); }, 180);
A.addEventListener('input', update);
B.addEventListener('input', update);
for (const el of document.querySelectorAll('#ws,#case,input[name="view"]')) el.addEventListener('change', () => { expanded = new Set(); render(); });
out.addEventListener('click', (e) => {
  const b = e.target.closest('[data-fold]');
  if (!b) return;
  expanded.add(Number(b.dataset.fold));
  render();
});
$('#swap').addEventListener('click', () => { [A.value, B.value] = [B.value, A.value]; render(); });
$('#clear').addEventListener('click', () => { A.value = ''; B.value = ''; render(); A.focus(); });
$('#patch').addEventListener('click', async (e) => {
  const text = patchText();
  if (!text) return;
  if (await copyText(text)) flash(e.currentTarget);
});
$('#save').addEventListener('click', () => { const t = patchText(); if (t) download('changes.diff', t, 'text/x-diff'); });
const loaded = (box) => (text, err) => { if (err) { stats.textContent = err; return; } box.value = text; render(); };
acceptTextFiles(A, loaded(A), $('#file-a'));
acceptTextFiles(B, loaded(B), $('#file-b'));
render();
