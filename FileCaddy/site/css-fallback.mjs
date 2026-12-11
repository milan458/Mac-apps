// light-dark() fallback for older Safari (iOS / iPadOS before 17.5) and other browsers without it.
// Browsers that don't know light-dark() drop every declaration that uses it, so the site loses its
// backgrounds, text colours, buttons and borders. This rewrites a stylesheet at build time:
//   - a normal property gets its light value just before it (`color:#111;color:light-dark(#111,#eee)`),
//     so old browsers keep the light value in the same cascade position and new ones ignore it;
//   - a custom property (--x), or a value that also uses var(), can't be done that way (old browsers
//     accept it when parsing and only fail later), so its light value goes in an end block only they apply;
//   - every dark value goes in that end block too, for the dark system setting and for data-theme=dark.
// Browsers that support light-dark() skip the end block (@supports not), so they render exactly as before.

const LD = "light-dark(";

// Index of the parenthesis that closes the one opened just before `from`.
const closeParen = (s, from) => {
  let depth = 1;
  for (let i = from; i < s.length; i++) {
    if (s[i] === "(") depth++;
    else if (s[i] === ")" && --depth === 0) return i;
  }
  return -1;
};

// Split on commas that aren't inside parentheses.
const splitTop = (s) => {
  const out = []; let depth = 0, start = 0;
  for (let i = 0; i < s.length; i++) {
    if (s[i] === "(") depth++;
    else if (s[i] === ")") depth--;
    else if (s[i] === "," && depth === 0) { out.push(s.slice(start, i)); start = i + 1; }
  }
  out.push(s.slice(start));
  return out;
};

// Replace every light-dark(a, b) in a value with a (which = 0) or b (which = 1).
export const pick = (value, which) => {
  let s = value, i;
  while ((i = s.indexOf(LD)) !== -1) {
    const end = closeParen(s, i + LD.length);
    if (end === -1) break;
    const parts = splitTop(s.slice(i + LD.length, end));
    s = s.slice(0, i) + (parts[which] ?? parts[0]).trim() + s.slice(end + 1);
  }
  return s;
};

// Split a declaration block into declarations, ignoring ; inside parentheses or strings.
const splitDecls = (body) => {
  const out = []; let depth = 0, start = 0, q = null;
  for (let i = 0; i < body.length; i++) {
    const c = body[i];
    if (q) { if (c === q && body[i - 1] !== "\\") q = null; continue; }
    if (c === '"' || c === "'") q = c;
    else if (c === "(") depth++;
    else if (c === ")") depth--;
    else if (c === ";" && depth === 0) { out.push(body.slice(start, i)); start = i + 1; }
  }
  if (body.slice(start).trim()) out.push(body.slice(start));
  return out;
};

// Put a theme condition in front of each selector of a list. `cond` is e.g. `:not([data-theme=light])`.
const scope = (selectors, cond) => splitTop(selectors).map((sel) => {
  const s = sel.trim();
  if (/^:root\b/.test(s)) return ":root" + cond + s.slice(5);
  if (/^html\b/.test(s)) return ":root" + cond + s.slice(4);
  return ":root" + cond + " " + s;
}).join(",");

// Parse a list of rules (top level, or the inside of an @media block) and rewrite it.
// Returns { css, light: [[selector, decls]], dark: [[selector, decls]] } for the end block.
const walk = (css) => {
  let out = "", i = 0;
  const light = [], dark = [];
  while (i < css.length) {
    // comments pass through
    if (css.startsWith("/*", i)) { const e = css.indexOf("*/", i + 2); const end = e === -1 ? css.length : e + 2; out += css.slice(i, end); i = end; continue; }
    const open = css.indexOf("{", i);
    if (open === -1) { out += css.slice(i); break; }
    // a comment between rules can sit before the selector
    const cmt = css.indexOf("/*", i);
    if (cmt !== -1 && cmt < open) { out += css.slice(i, cmt); i = cmt; continue; }
    const head = css.slice(i, open);
    const end = (() => { let d = 1; for (let k = open + 1; k < css.length; k++) { if (css[k] === "{") d++; else if (css[k] === "}" && --d === 0) return k; } return css.length; })();
    const body = css.slice(open + 1, end);
    const h = head.trim();
    if (h.startsWith("@")) {
      if (/^@(media|supports|layer)\b/.test(h) && body.includes(LD)) {
        const inner = walk(body);
        out += head + "{" + inner.css + "}";
        if (inner.light.length) light.push([h, inner.light]);
        if (inner.dark.length) dark.push([h, inner.dark]);
      } else out += css.slice(i, end + 1);
    } else if (body.includes(LD)) {
      const decls = splitDecls(body);
      const lightDecls = [], darkDecls = [];
      const rewritten = decls.map((d) => {
        if (!d.includes(LD)) return d;
        const c = d.indexOf(":");
        const prop = d.slice(0, c).trim(), val = d.slice(c + 1).trim();
        darkDecls.push(`${prop}:${pick(val, 1)}`);
        // A value with var() is accepted when parsed and only fails later, so an inline fallback before it
        // would lose; such values (and custom properties) get their light value in the end block instead.
        if (prop.startsWith("--") || val.includes("var(")) { lightDecls.push(`${prop}:${pick(val, 0)}`); return d; }
        return `${d.slice(0, c + 1)}${pick(val, 0)};${d.trim()}`;
      });
      out += head + "{" + rewritten.join(";") + "}";
      if (lightDecls.length) light.push([h, lightDecls]);
      dark.push([h, darkDecls]);
    } else out += css.slice(i, end + 1);
    i = end + 1;
  }
  return { css: out, light, dark };
};

// Print collected rules; nested @media groups keep their wrapper. `cond` scopes selectors (or null).
const print = (rules, cond) => rules.map(([sel, decls]) => {
  if (sel.startsWith("@")) return `${sel}{${print(decls, cond)}}`;
  return `${cond ? scope(sel, cond) : sel}{${decls.join(";")}}`;
}).join("\n");

export const lightDarkFallback = (css) => {
  if (!css.includes(LD)) return css;
  const { css: body, light, dark } = walk(css);
  return `${body}
/* Fallback for browsers without light-dark() (Safari before 17.5), added by css-fallback.mjs at build time. */
@supports not (color:light-dark(#000,#fff)){
${print(light, null)}
@media (prefers-color-scheme:dark){
${print(dark, ":not([data-theme=light])")}
}
${print(dark, "[data-theme=dark]")}
}
`;
};
