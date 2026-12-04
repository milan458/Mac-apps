// YAML ⇄ JSON converter using js-yaml (MIT), all in the page.
import { $, debounce, radio, download, acceptTextFiles } from './devtool.js';
import yaml from '../vendor/js-yaml-4.1.0/js-yaml.min.mjs';

const inEl = $('#in'), outEl = $('#out'), msg = $('#msg'), indentEl = $('#indent');
const dir = () => radio('dir') || 'y2j';

const SAMPLE_YAML = `# A typical config file
name: filecaddy-site
version: 1.4.0
private: true
build:
  command: node build.mjs
  output: public
deploy:
  regions: [iad, lhr, sin]
  env:
    NODE_ENV: production
    WORKERS: 4
features:
  - name: search
    enabled: true
  - name: dark-mode
    enabled: false
notes: |
  Multi-line text keeps
  its line breaks.
`;

function where(text, line, col) {
  const lines = text.split('\n');
  const src = lines[line - 1];
  return src == null ? '' : `\n\n${line} | ${src}\n${' '.repeat(String(line).length + 3 + Math.max(0, col - 1))}^`;
}

// Line and column of a JSON.parse error, across Chrome, Firefox and Safari messages.
function jsonErrorAt(text, err) {
  const m = String(err.message);
  let lc = m.match(/line (\d+) column (\d+)/i);
  if (lc) return [Number(lc[1]), Number(lc[2])];
  const p = m.match(/position (\d+)/i);
  if (p) {
    const before = text.slice(0, Number(p[1])).split('\n');
    return [before.length, before[before.length - 1].length + 1];
  }
  return null;
}

function labels() {
  const y2j = dir() === 'y2j';
  $('#in-label').textContent = y2j ? 'YAML' : 'JSON';
  $('#out-label').textContent = y2j ? 'JSON' : 'YAML';
  inEl.placeholder = y2j ? 'Paste YAML here, or drop a .yaml file' : 'Paste JSON here, or drop a .json file';
  $('#save').textContent = y2j ? 'Download .json' : 'Download .yaml';
  indentEl.querySelector('option[value="0"]').disabled = !y2j;
  if (!y2j && indentEl.value === '0') indentEl.value = '2';
}

function convert() {
  const text = inEl.value;
  msg.className = 'hint';
  if (!text.trim()) { outEl.value = ''; msg.textContent = ''; return; }
  const ind = Number(indentEl.value);
  if (dir() === 'y2j') {
    try {
      const docs = yaml.loadAll(text);
      const data = docs.length === 1 ? docs[0] : docs;
      outEl.value = JSON.stringify(data === undefined ? null : data, null, ind || undefined);
      msg.textContent = docs.length > 1 ? `This file holds ${docs.length} YAML documents (split by ---), so the JSON is an array of them.` : '';
    } catch (e) {
      outEl.value = '';
      msg.className = 'hint bad pre';
      const mk = e.mark;
      msg.textContent = mk ? `YAML error on line ${mk.line + 1}, column ${mk.column + 1}: ${e.reason}.${where(text, mk.line + 1, mk.column + 1)}` : `YAML error: ${e.message}`;
    }
  } else {
    try {
      const data = JSON.parse(text);
      outEl.value = yaml.dump(data, { indent: ind || 2, lineWidth: -1, noRefs: true });
      msg.textContent = '';
    } catch (e) {
      outEl.value = '';
      msg.className = 'hint bad pre';
      const at = jsonErrorAt(text, e);
      msg.textContent = at ? `JSON error on line ${at[0]}, column ${at[1]}: ${String(e.message).replace(/^JSON\.parse: |^JSON Parse error: /, '').replace(/ in JSON at position \d+.*$| at line \d+ column \d+.*$/, '')}.${where(text, at[0], at[1])}`
        : `JSON error: ${String(e.message).replace(/^JSON Parse error: /, '')}. Check for a missing comma, quote or bracket.`;
    }
  }
}

const run = debounce(convert, 150);
inEl.addEventListener('input', run);
indentEl.addEventListener('change', convert);
for (const el of document.querySelectorAll('input[name="dir"]')) el.addEventListener('change', () => { labels(); convert(); });
$('#swap').addEventListener('click', () => {
  const out = outEl.value;
  const other = document.querySelector(`input[name="dir"][value="${dir() === 'y2j' ? 'j2y' : 'y2j'}"]`);
  other.checked = true;
  labels();
  if (out) inEl.value = out;
  convert();
});
$('#sample').addEventListener('click', () => {
  if (dir() === 'y2j') inEl.value = SAMPLE_YAML;
  else inEl.value = JSON.stringify(yaml.load(SAMPLE_YAML), null, 2);
  convert();
});
$('#clear').addEventListener('click', () => { inEl.value = ''; convert(); inEl.focus(); });
$('#save').addEventListener('click', () => {
  if (!outEl.value) return;
  if (dir() === 'y2j') download('converted.json', outEl.value + '\n', 'application/json');
  else download('converted.yaml', outEl.value, 'application/yaml');
});
acceptTextFiles(inEl, (text, err, name) => {
  if (err) { msg.className = 'hint bad'; msg.textContent = err; return; }
  if (name) {
    const isJson = /\.json$/i.test(name), isYaml = /\.ya?ml$/i.test(name);
    const want = isJson ? 'j2y' : isYaml ? 'y2j' : null;
    if (want && want !== dir()) { document.querySelector(`input[name="dir"][value="${want}"]`).checked = true; labels(); }
  }
  inEl.value = text;
  convert();
}, $('#file'));
labels();
convert();
