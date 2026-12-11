// Hex to RGB colour converter: hex, RGB, HSL, HSB, CMYK, and Swift / UIKit / AppKit code,
// plus WCAG contrast against white and black text.
import { $, esc, debounce } from './devtool.js';

const input = $('#color'), picker = $('#picker'), swatch = $('#swatch'), outEl = $('#c-out'), note = $('#c-note'), contrastEl = $('#contrast');
const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
const r2 = (v, d = 3) => String(Math.round(v * 10 ** d) / 10 ** d);

function hslToRgb(h, s, l) {
  h = ((h % 360) + 360) % 360; s /= 100; l /= 100;
  const k = (n) => (n + h / 30) % 12, a = s * Math.min(l, 1 - l);
  const f = (n) => l - a * Math.max(-1, Math.min(k(n) - 3, Math.min(9 - k(n), 1)));
  return [f(0) * 255, f(8) * 255, f(4) * 255];
}

const num = (s, max) => (s.endsWith('%') ? (parseFloat(s) / 100) * max : parseFloat(s));
const alphaOf = (s) => (s == null ? 1 : clamp(s.endsWith('%') ? parseFloat(s) / 100 : parseFloat(s), 0, 1));

// Returns {r,g,b,a} with r,g,b in 0..255 or null.
export function parse(str) {
  let s = str.trim().toLowerCase().replace(/;$/, '');
  if (!s) return null;
  let m = s.match(/^(?:#|0x)?([0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})$/);
  if (m) {
    let h = m[1];
    if (h.length <= 4) h = [...h].map((c) => c + c).join('');
    return { r: parseInt(h.slice(0, 2), 16), g: parseInt(h.slice(2, 4), 16), b: parseInt(h.slice(4, 6), 16), a: h.length === 8 ? parseInt(h.slice(6, 8), 16) / 255 : 1 };
  }
  const parts = (inner) => inner.split(/[\s,\/]+/).filter(Boolean);
  m = s.match(/^rgba?\((.*)\)$/) || s.match(/^(\d{1,3}%?(?:[\s,]+\d{1,3}%?){2}(?:[\s,\/]+[\d.]+%?)?)$/);
  if (m) {
    const p = parts(m[1]);
    if (p.length < 3 || p.slice(0, 3).some((x) => isNaN(parseFloat(x)))) return null;
    const [r, g, b] = p.slice(0, 3).map((x) => clamp(num(x, 255), 0, 255));
    return { r, g, b, a: alphaOf(p[3]) };
  }
  m = s.match(/^hsla?\((.*)\)$/);
  if (m) {
    const p = parts(m[1].replace(/deg/g, ''));
    if (p.length < 3 || p.slice(0, 3).some((x) => isNaN(parseFloat(x)))) return null;
    const [r, g, b] = hslToRgb(parseFloat(p[0]), clamp(parseFloat(p[1]), 0, 100), clamp(parseFloat(p[2]), 0, 100));
    return { r, g, b, a: alphaOf(p[3]) };
  }
  // Colour names and anything else CSS understands: let the browser read it.
  const ctx = document.createElement('canvas').getContext('2d');
  if (!ctx) return null;
  ctx.fillStyle = '#010203';
  ctx.fillStyle = s;
  const got = ctx.fillStyle;
  if (got === '#010203' && s !== '#010203') return null;
  return got.startsWith('#') ? parse(got) : parse(got.replace(/^rgba/, 'rgb'));
}

function toHsl({ r, g, b }) {
  r /= 255; g /= 255; b /= 255;
  const max = Math.max(r, g, b), min = Math.min(r, g, b), l = (max + min) / 2, d = max - min;
  let h = 0, s = 0;
  if (d) {
    s = d / (1 - Math.abs(2 * l - 1));
    h = max === r ? ((g - b) / d) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
    h *= 60;
    if (h < 0) h += 360;
  }
  return [h, s * 100, l * 100];
}
function toHsv({ r, g, b }) {
  r /= 255; g /= 255; b /= 255;
  const max = Math.max(r, g, b), d = max - Math.min(r, g, b);
  const [h] = toHsl({ r: r * 255, g: g * 255, b: b * 255 });
  return [h, max ? (d / max) * 100 : 0, max * 100];
}
function toCmyk({ r, g, b }) {
  const k = 1 - Math.max(r, g, b) / 255;
  if (k >= 1) return [0, 0, 0, 100];
  return [(1 - r / 255 - k) / (1 - k), (1 - g / 255 - k) / (1 - k), (1 - b / 255 - k) / (1 - k), k].map((v) => v * 100);
}
const lum = ({ r, g, b }) => {
  const c = (v) => { v /= 255; return v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; };
  return 0.2126 * c(r) + 0.7152 * c(g) + 0.0722 * c(b);
};
const ratio = (l1, l2) => (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05);
const hex2 = (v) => Math.round(v).toString(16).padStart(2, '0');

function render(c, fromPicker = false) {
  const R = Math.round(c.r), G = Math.round(c.g), B = Math.round(c.b), a = c.a;
  const hex = `#${hex2(R)}${hex2(G)}${hex2(B)}`.toUpperCase();
  const hexA = a < 1 ? hex + hex2(a * 255).toUpperCase() : hex;
  const [h, s, l] = toHsl(c), [hh, sv, v] = toHsv(c), cmyk = toCmyk(c);
  const f = [c.r / 255, c.g / 255, c.b / 255].map((x) => r2(x));
  const A = r2(a, 2);
  const rows = [
    ['HEX', hexA],
    ['RGB', a < 1 ? `rgba(${R}, ${G}, ${B}, ${A})` : `rgb(${R}, ${G}, ${B})`],
    ['RGB (modern CSS)', `rgb(${R} ${G} ${B}${a < 1 ? ` / ${A}` : ''})`],
    ['HSL', a < 1 ? `hsla(${Math.round(h)}, ${Math.round(s)}%, ${Math.round(l)}%, ${A})` : `hsl(${Math.round(h)}, ${Math.round(s)}%, ${Math.round(l)}%)`],
    ['HSB / HSV', `${Math.round(hh)}°, ${Math.round(sv)}%, ${Math.round(v)}%`],
    ['CMYK', cmyk.map((x) => `${Math.round(x)}%`).join(', ')],
    ['0 to 1 values', `${f.join(', ')}${a < 1 ? `, ${A}` : ''}`],
    ['SwiftUI', `Color(red: ${f[0]}, green: ${f[1]}, blue: ${f[2]}${a < 1 ? `, opacity: ${A}` : ''})`],
    ['UIKit', `UIColor(red: ${f[0]}, green: ${f[1]}, blue: ${f[2]}, alpha: ${A})`],
    ['AppKit', `NSColor(srgbRed: ${f[0]}, green: ${f[1]}, blue: ${f[2]}, alpha: ${A})`],
  ];
  outEl.innerHTML = rows.map(([k, val]) => `<tr><th scope="row">${esc(k)}</th><td><code>${esc(val)}</code></td><td><button type="button" class="mini" data-copy-value="${esc(val)}">Copy</button></td></tr>`).join('');
  swatch.style.background = a < 1 ? `rgba(${R}, ${G}, ${B}, ${a})` : hex;
  if (!fromPicker) picker.value = hex.toLowerCase();
  // Contrast is for the solid colour.
  const L = lum(c), cw = ratio(L, 1), cb = ratio(L, 0);
  const grade = (x) => (x >= 7 ? 'AAA' : x >= 4.5 ? 'AA' : x >= 3 ? 'AA large text only' : 'Fails');
  const box = (fg, label, x) => `<div class="cBox" style="background:${hex};color:${fg}"><b>${label} text</b><span>${r2(x, 2)}:1 · ${grade(x)}</span></div>`;
  contrastEl.innerHTML = box('#fff', 'White', cw) + box('#000', 'Black', cb);
  note.className = 'hint';
  note.textContent = a < 1 ? `Includes ${Math.round(a * 100)}% opacity. The contrast check uses the solid colour.` : '';
}

function update() {
  const c = parse(input.value);
  if (!c) {
    note.className = 'hint bad';
    note.textContent = input.value.trim() ? "That isn't a colour we can read. Try #15803D, rgb(21, 128, 61), hsl(142, 72%, 29%) or a name like teal." : 'Type or paste a colour.';
    return;
  }
  render(c);
}
input.addEventListener('input', debounce(update, 100));
picker.addEventListener('input', () => { input.value = picker.value.toUpperCase(); render(parse(picker.value), true); });
update();
