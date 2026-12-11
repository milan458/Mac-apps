// Markup for the free developer tools. Each engine's script lives in src/assets/dev-<engine>.js
// and finds its elements by these ids. build.mjs renders the rest of the page (intro, steps,
// FAQ, sources) from content/webtools.json.

const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);

const seg = (name, label, opts, checked) => `<div class="seg" role="radiogroup" aria-label="${esc(label)}">${opts.map(([v, l]) =>
  `<input type="radio" name="${name}" id="${name}-${v}" value="${v}"${v === checked ? " checked" : ""}><label for="${name}-${v}">${esc(l)}</label>`).join("")}</div>`;
const chk = (id, label, on = false) => `<label class="chk"><input type="checkbox" id="${id}"${on ? " checked" : ""}> ${esc(label)}</label>`;
const ta = (id, label, attrs = "") => `<textarea id="${id}" spellcheck="false" autocomplete="off" autocapitalize="off" aria-label="${esc(label)}" ${attrs}></textarea>`;
const noJs = `<noscript><p class="hint bad">This tool runs in your browser and needs JavaScript turned on.</p></noscript>`;

const pane = (id, label, tools, area) => `<div class="pane"><div class="paneHead"><label for="${id}" id="${id}-label">${esc(label)}</label><span>${tools}</span></div>${area}</div>`;

export const ENGINES = {
  diff: {
    js: "dev-diff.js",
    html: () => `<div class="pair">
   ${pane("a", "Original text", `<label class="mini" for="file-a">Open file</label><input id="file-a" type="file" accept="text/*,.txt,.md,.json,.csv,.log,.xml,.yaml,.yml,.js,.ts,.py,.swift,.html,.css" hidden>`, ta("a", "Original text", 'placeholder="Paste the original text, or drop a file here"'))}
   ${pane("b", "Changed text", `<label class="mini" for="file-b">Open file</label><input id="file-b" type="file" accept="text/*,.txt,.md,.json,.csv,.log,.xml,.yaml,.yml,.js,.ts,.py,.swift,.html,.css" hidden>`, ta("b", "Changed text", 'placeholder="Paste the changed text, or drop a file here"'))}
  </div>
  <div class="opts">${seg("view", "Layout", [["split", "Side by side"], ["unified", "One column"]], "split")}${chk("ws", "Ignore whitespace")}${chk("case", "Ignore case")}
   <span class="grow"></span><button id="swap" class="btn ghost small" type="button">Swap</button><button id="clear" class="btn ghost small" type="button">Clear</button></div>
  <p id="stats" class="stats" aria-live="polite"></p>
  <div id="out"></div>
  <div class="opts end"><button id="patch" class="btn ghost small" type="button" disabled>Copy as patch</button><button id="save" class="btn ghost small" type="button">Download .diff</button></div>`,
  },

  timestamp: {
    js: "dev-time.js",
    html: () => `<div class="nowCard"><div><span class="lbl">Current Unix time</span><output id="now-s" class="big num">0</output><span class="sub">Milliseconds: <output id="now-ms" class="num">0</output></span></div>
   <div class="nowBtns"><button type="button" class="btn ghost small" data-copy="#now-s">Copy seconds</button><button type="button" class="btn ghost small" data-copy="#now-ms">Copy ms</button></div></div>
  <h2 class="toolH">Timestamp to date</h2>
  <div class="row"><label class="field grow"><span>Unix timestamp or a date</span><input id="ts" class="mono" type="text" inputmode="text" spellcheck="false" autocomplete="off" placeholder="1767225600 or 2026-12-04 14:30"></label><button id="ts-now" class="btn ghost small" type="button">Now</button></div>
  <div class="opts">${seg("unit", "Unit", [["auto", "Auto"], ["s", "Seconds"], ["ms", "Milliseconds"], ["us", "Microseconds"], ["ns", "Nanoseconds"]], "auto")}</div>
  <p id="ts-note" class="hint" aria-live="polite"></p>
  <table class="kv" id="ts-out"></table>
  <h2 class="toolH">Date to timestamp</h2>
  <div class="row"><label class="field grow"><span>Date and time</span><input id="dt" type="datetime-local" step="1"></label><button id="dt-now" class="btn ghost small" type="button">Now</button></div>
  <div class="opts">${seg("zone", "Time zone", [["local", "Your time zone"], ["utc", "UTC"]], "local")}<small class="hint">Your time zone: <span data-zone>local</span></small></div>
  <table class="kv" id="dt-out"></table>`,
  },

  jwt: {
    js: "dev-jwt.js",
    html: () => `<label class="field"><span>Paste a JWT (JSON Web Token)</span>${ta("token", "JWT", 'class="mono" rows="5" placeholder="eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9…"')}</label>
  <div class="opts"><button id="sample" class="btn ghost small" type="button">Try an example</button><button id="clear" class="btn ghost small" type="button">Clear</button></div>
  <p id="status" class="hint" aria-live="polite"></p>
  <div id="parts" hidden>
   <div class="pair">
    <div class="pane"><div class="paneHead"><h3>Header</h3><span><button type="button" class="mini" data-copy="#header">Copy</button></span></div><pre id="header" class="code"></pre></div>
    <div class="pane"><div class="paneHead"><h3>Payload</h3><span><button type="button" class="mini" data-copy="#payload">Copy</button></span></div><pre id="payload" class="code"></pre></div>
   </div>
   <h3 class="toolH3">What the claims mean</h3>
   <table class="kv claims" id="claims"></table>
   <details id="verify" class="verify"><summary>Check the signature</summary>
    <p class="hint" id="v-help"></p>
    <label class="field"><span id="key-label">Secret</span>${ta("key", "Key or secret", 'class="mono" rows="4"')}</label>
    <div id="b64-row">${chk("b64", "The secret is base64 encoded")}</div>
    <p id="v-result" class="vres" aria-live="polite"></p>
   </details>
  </div>`,
  },

  uuid: {
    js: "dev-uuid.js",
    html: () => `<div class="opts">${seg("ver", "Version", [["4", "Version 4 (random)"], ["7", "Version 7 (time-ordered)"]], "4")}</div>
  <div class="opts">${chk("upper", "Uppercase")}${chk("nohyphen", "No hyphens")}${chk("braces", "{Braces} (GUID style)")}
   <label class="num"><span>How many</span><input id="count" type="number" min="1" max="10000" value="1" inputmode="numeric"></label></div>
  <textarea id="out" class="mono outBox" readonly rows="2" aria-label="Generated UUIDs" spellcheck="false"></textarea>
  <p id="gen-note" class="hint" aria-live="polite"></p>
  <div class="opts"><button id="gen" class="btn main small" type="button">Generate</button><button type="button" class="btn ghost small" data-copy="#out">Copy</button><button id="save" class="btn ghost small" type="button">Download .txt</button></div>
  <h2 class="toolH">Check a UUID</h2>
  <label class="field"><span>Paste a UUID or GUID to see its version and when it was made</span><input id="check" class="mono" type="text" spellcheck="false" autocomplete="off" placeholder="0193a1b2-7c4d-7e8f-9a0b-1c2d3e4f5a6b"></label>
  <table class="kv" id="check-out"></table>`,
  },

  color: {
    js: "dev-color.js",
    html: () => `<div class="colorTop"><label class="swatchPick"><input type="color" id="picker" value="#15803d" aria-label="Pick a colour"><span id="swatch" class="swatch" style="background:#15803D"></span></label>
   <label class="field grow"><span>Hex, RGB, HSL or a colour name</span><input id="color" class="mono big" type="text" value="#15803D" spellcheck="false" autocomplete="off"></label></div>
  <p id="c-note" class="hint" aria-live="polite"></p>
  <table class="kv" id="c-out"></table>
  <h2 class="toolH">Contrast with text</h2>
  <div id="contrast" class="contrast"></div>`,
  },

  yaml: {
    js: "dev-yaml.js",
    html: () => `<div class="opts">${seg("dir", "Convert", [["y2j", "YAML to JSON"], ["j2y", "JSON to YAML"]], "y2j")}
   <label class="sel"><span>Indent</span><select id="indent"><option value="2">2 spaces</option><option value="4">4 spaces</option><option value="0">Minified</option></select></label></div>
  <div class="pair">
   ${pane("in", "YAML", `<label class="mini" for="file">Open file</label><input id="file" type="file" accept=".yaml,.yml,.json,text/*" hidden>`, ta("in", "Input", 'class="mono tall"'))}
   ${pane("out", "JSON", `<button type="button" class="mini" data-copy="#out">Copy</button><button type="button" class="mini" id="save">Download</button>`, ta("out", "Output", 'class="mono tall" readonly'))}
  </div>
  <p id="msg" class="hint" aria-live="polite"></p>
  <div class="opts"><button id="swap" class="btn ghost small" type="button">⇄ Swap</button><button id="sample" class="btn ghost small" type="button">Try an example</button><button id="clear" class="btn ghost small" type="button">Clear</button></div>`,
  },

  csv: {
    js: "dev-csv.js",
    html: () => `<div class="opts">${seg("dir", "Convert", [["j2c", "JSON to CSV"], ["c2j", "CSV to JSON"]], "j2c")}
   <label class="sel"><span>Separator</span><select id="delim"><option value="auto">Detect</option><option value="comma" selected>Comma</option><option value="semicolon">Semicolon</option><option value="tab">Tab</option></select></label></div>
  <div class="opts">${chk("nest", "Nested objects as dot columns (address.city)", true)}${chk("types", "Read numbers and true/false", true)}</div>
  <div class="pair">
   ${pane("in", "JSON", `<label class="mini" for="file">Open file</label><input id="file" type="file" accept=".json,.csv,.tsv,.txt,text/*" hidden>`, ta("in", "Input", 'class="mono tall"'))}
   ${pane("out", "CSV", `<button type="button" class="mini" data-copy="#out">Copy</button><button type="button" class="mini" id="save">Download</button>`, ta("out", "Output", 'class="mono tall" readonly'))}
  </div>
  <p id="msg" class="hint" aria-live="polite"></p>
  <div class="opts"><button id="swap" class="btn ghost small" type="button">⇄ Swap</button><button id="sample" class="btn ghost small" type="button">Try an example</button><button id="clear" class="btn ghost small" type="button">Clear</button></div>
  <div id="preview" class="preview"></div>`,
  },

  cron: {
    js: "dev-cron.js",
    html: () => `<label class="field"><span>Cron expression</span><input id="expr" class="mono big" type="text" value="0 9 * * 1-5" spellcheck="false" autocomplete="off" autocapitalize="off"></label>
  <p id="human" class="cronHuman" aria-live="polite"></p>
  <div class="cronFields">${[["min", "Minute", "0–59"], ["hour", "Hour", "0–23"], ["dom", "Day of month", "1–31"], ["mon", "Month", "1–12 or JAN–DEC"], ["dow", "Day of week", "0–6 or SUN–SAT"]].map(([k, l, h]) =>
      `<label><span>${l}</span><input data-field="${k}" class="mono" type="text" spellcheck="false" autocomplete="off" autocapitalize="off"><small>${h}</small></label>`).join("")}</div>
  <div id="presets" class="presets" aria-label="Common schedules">${[["* * * * *", "Every minute"], ["*/5 * * * *", "Every 5 minutes"], ["*/15 * * * *", "Every 15 minutes"], ["0 * * * *", "Every hour"],
      ["0 0 * * *", "Every day at midnight"], ["0 9 * * 1-5", "Weekdays at 9:00"], ["0 0 * * 0", "Every Sunday"], ["0 0 1 * *", "First of the month"], ["0 0 1 1 *", "Once a year"]].map(([c, l]) =>
      `<button type="button" class="chip" data-cron="${c}">${l}</button>`).join("")}</div>
  <div class="opts"><h2 class="toolH inline">Next runs</h2>${seg("tz", "Time zone", [["local", "Your time"], ["utc", "UTC"]], "local")}</div>
  <ol id="next" class="nextRuns"></ol>
  <p id="cron-note" class="hint" aria-live="polite"></p>`,
  },
};

export const devToolHtml = (w) => `<section id="tool" class="webtool glass dev" data-engine="${esc(w.engine)}" aria-label="${esc(w.name)}">${noJs}
  ${ENGINES[w.engine].html(w)}
 </section>`;
