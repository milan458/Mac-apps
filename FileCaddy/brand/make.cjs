// Renders every logo and icon file the site and the Mac app use from the SVG masters in this folder
// (Direction D, "The Buggy", from the FileCaddy logo & icon design canvas).
// Run from anywhere: node FileCaddy/brand/make.cjs   (needs Playwright's Chromium and Python Pillow)
const { chromium } = require("playwright");
const { readFileSync, writeFileSync, mkdirSync, copyFileSync } = require("node:fs");
const { join } = require("node:path");
const { execFileSync } = require("node:child_process");

const here = __dirname;
const site = join(here, "..", "site", "src");
const appIcons = join(here, "..", "App", "Resources", "Assets.xcassets", "AppIcon.appiconset");
const svg = (f) => readFileSync(join(here, f), "utf8");
const dataUrl = (s) => "data:image/svg+xml;base64," + Buffer.from(s).toString("base64");

// The favicon SVG follows the browser's light/dark setting: the glyph's colour and dark tones.
const faviconSvg = svg("glyph-inline.svg")
  .replace('<svg viewBox="0 0 64 64" role="img" aria-label="FileCaddy logo">',
    `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
  <style>
    svg{--gl-cart:#15803d;--gl-bag:#1f2a26;--gl-wheel:#1f2a26;--gl-c1:#ee8b00;--gl-c2:#1f7fe0;--gl-c3:#e8532a;--gl-knock:#ffffff}
    @media (prefers-color-scheme: dark){svg{--gl-cart:#3ccf7a;--gl-bag:#eceeed;--gl-wheel:#eceeed;--gl-c1:#ffc24d;--gl-c2:#5ab8ff;--gl-c3:#ff8a5b;--gl-knock:#0d100f}}
  </style>`);

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ deviceScaleFactor: 1 });
  const png = async (svgText, size, out) => {
    await page.setViewportSize({ width: size, height: size });
    await page.setContent(`<html><body style="margin:0;background:transparent"><img src="${dataUrl(svgText)}" width="${size}" height="${size}" style="display:block"></body></html>`);
    await page.waitForFunction(() => document.images[0].complete);
    writeFileSync(out, await page.screenshot({ omitBackground: true }));
  };

  // ---- website ----
  mkdirSync(join(site, "assets", "brand"), { recursive: true });
  mkdirSync(join(site, "icons"), { recursive: true });
  for (const f of ["icon.svg", "glyph-color.svg", "glyph-dark.svg", "glyph-white.svg", "glyph-mono.svg"]) copyFileSync(join(here, f), join(site, "assets", "brand", f));
  writeFileSync(join(site, "favicon.svg"), faviconSvg);
  const glyph = svg("glyph-color.svg"), icon = svg("icon.svg"), square = svg("icon-square.svg");
  await png(glyph, 32, join(site, "favicon-32.png"));
  const tmp = join(here, ".tmp"); mkdirSync(tmp, { recursive: true });
  for (const s of [16, 32, 48]) await png(glyph, s, join(tmp, `fav-${s}.png`));
  await png(square, 180, join(site, "apple-touch-icon.png"));
  await png(icon, 192, join(site, "icons", "icon-192.png"));
  await png(icon, 512, join(site, "icons", "icon-512.png"));
  await png(square, 512, join(site, "icons", "icon-maskable-512.png"));
  await png(icon, 256, join(tmp, "app-icon-256.png"));
  execFileSync("python3", ["-I", "-c", `
import sys
from PIL import Image
t = sys.argv[1]
ims = [Image.open(f"{t}/fav-{s}.png").convert("RGBA") for s in (48, 32, 16)]
ims[0].save(sys.argv[2], format="ICO", sizes=[(48, 48), (32, 32), (16, 16)], append_images=ims[1:])
Image.open(f"{t}/app-icon-256.png").save(sys.argv[3], "WEBP", quality=90, method=6)
`, tmp, join(site, "favicon.ico"), join(site, "assets", "brand", "app-icon-256.webp")]);

  // Social share image, 1200 × 630.
  const font = readFileSync(join(site, "assets", "fonts", "inter-latin-wght-normal.woff2")).toString("base64");
  await page.setViewportSize({ width: 1200, height: 630 });
  await page.setContent(`<html><head><style>
@font-face{font-family:Inter;font-weight:100 900;src:url(data:font/woff2;base64,${font}) format("woff2")}
body{margin:0;width:1200px;height:630px;font-family:Inter;color:#111;background:
 radial-gradient(520px 420px at 930px 300px,rgba(60,207,122,.28),transparent 70%),
 radial-gradient(420px 320px at 0 640px,rgba(60,207,122,.16),transparent 70%),#f4f7f5;
 display:flex;align-items:center;box-sizing:border-box;padding:0 72px 0 80px;gap:24px}
.l{flex:1;display:flex;flex-direction:column;gap:34px}
.mark{display:flex;align-items:center;gap:16px;font-size:44px;font-weight:800;letter-spacing:-.035em}
h1{margin:0;font-size:76px;line-height:1.04;font-weight:700;letter-spacing:-.035em}
.t{display:flex;gap:24px;font-size:22px;font-weight:500;color:#4b5563;white-space:nowrap}
.t span::before{content:"✓ ";color:#15803d;font-weight:700}
</style></head><body>
<div class="l"><div class="mark"><img src="${dataUrl(glyph)}" width="64" height="64">FileCaddy</div>
<h1>Fit any file<br>under any limit.</h1>
<div class="t"><span>Video, PDF, image, audio</span><span>On-device</span><span>Pay once</span></div></div>
<img src="${dataUrl(icon)}" width="440" height="440">
</body></html>`);
  await page.evaluate(() => document.fonts.ready);
  await page.waitForFunction(() => [...document.images].every((i) => i.complete));
  writeFileSync(join(site, "assets", "og.png"), await page.screenshot());

  // ---- Mac app icon ----
  for (const s of [16, 32, 128, 256, 512]) {
    await png(icon, s, join(appIcons, `icon_${s}x${s}.png`));
    await png(icon, s * 2, join(appIcons, `icon_${s}x${s}@2x.png`));
  }

  await browser.close();
  require("node:fs").rmSync(tmp, { recursive: true, force: true });
  console.log("brand files written");
})();
