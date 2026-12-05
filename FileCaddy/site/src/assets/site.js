// FileCaddy site script: theme switch, ⌘K search, the home fit-under gauge, and the waitlist form.
{
const $ = (s, el = document) => el.querySelector(s);
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

// ---- Theme: system / light / dark, remembered per viewer ----
const themeBtn = $("#themeBtn");
const themes = ["system", "light", "dark"];
const labels = { system: "Theme: system", light: "Theme: light", dark: "Theme: dark" };
const applyTheme = (t) => {
  if (t === "system") document.documentElement.removeAttribute("data-theme");
  else document.documentElement.setAttribute("data-theme", t);
  if (themeBtn) {
    themeBtn.setAttribute("aria-label", labels[t] + " (change)");
    themeBtn.dataset.theme = t;
    const l = themeBtn.querySelector(".lbl"); if (l) l.textContent = t[0].toUpperCase() + t.slice(1);
  }
};
let theme = "system";
try { theme = localStorage.getItem("fc-theme") || "system"; } catch {}
applyTheme(theme);
themeBtn?.addEventListener("click", () => {
  theme = themes[(themes.indexOf(theme) + 1) % themes.length];
  applyTheme(theme);
  try { localStorage.setItem("fc-theme", theme); } catch {}
});

// ---- Search dialog ----
const dlg = $("#searchDialog");
const input = $("#searchInput");
const list = $("#searchResults");
let index = null, hits = [], sel = 0;
const loadIndex = async () => {
  if (index) return index;
  try {
    const base = document.documentElement.dataset.root || "/";
    const res = await fetch(base + "search-index.json");
    index = await res.json();
  } catch { index = []; }
  return index;
};
const score = (q, item) => {
  const t = item.title.toLowerCase(), s = (item.summary || "").toLowerCase(), k = (item.keywords || "").toLowerCase();
  if (t.startsWith(q)) return 100;
  if (t.split(/\s+/).some((w) => w.startsWith(q))) return 80;
  if (t.includes(q)) return 60;
  if (k.includes(q)) return 50;
  if (s.includes(q)) return 30;
  return 0;
};
const render = () => {
  if (!hits.length) { list.innerHTML = `<li><p class="empty">Nothing matches. Try “compress”, “pdf” or “heic”.</p></li>`; return; }
  list.innerHTML = hits.map((h, i) => `<li role="option" id="sr-${i}" aria-selected="${i === sel}"><a href="${esc(h.url)}">${esc(h.title)}<span>${esc(h.kind)} · ${esc(h.summary || "")}</span></a></li>`).join("");
  input.setAttribute("aria-activedescendant", "sr-" + sel);
  list.children[sel]?.scrollIntoView({ block: "nearest" });
};
const runSearch = async () => {
  const items = await loadIndex();
  const q = input.value.trim().toLowerCase();
  hits = q ? items.map((it) => [it, q.split(/\s+/).reduce((a, w) => a + score(w, it), 0)]).filter((x) => x[1] > 0).sort((a, b) => b[1] - a[1]).map((x) => x[0]).slice(0, 12)
           : items.filter((it) => it.kind === "Tool").slice(0, 8);
  sel = 0; render();
};
const openSearch = () => { if (!dlg) return; if (!dlg.open) dlg.showModal(); input.value = ""; runSearch(); input.focus(); };
document.querySelectorAll("[data-open-search]").forEach((b) => b.addEventListener("click", openSearch));
document.addEventListener("keydown", (e) => {
  if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") { e.preventDefault(); openSearch(); }
});
input?.addEventListener("input", runSearch);
input?.addEventListener("keydown", (e) => {
  if (e.key === "ArrowDown") { e.preventDefault(); sel = Math.min(sel + 1, hits.length - 1); render(); }
  else if (e.key === "ArrowUp") { e.preventDefault(); sel = Math.max(sel - 1, 0); render(); }
  else if (e.key === "Enter" && hits[sel]) { e.preventDefault(); location.href = hits[sel].url; }
});
dlg?.addEventListener("click", (e) => { if (e.target === dlg) dlg.close(); });

// ---- Fit-under gauge (home only) ----
const fig = $("#fig");
if (fig) {
  const files = [
    { name: "standup.mov", mb: 412 }, { name: "lease.pdf", mb: 48.3 }, { name: "demo.mov", mb: 58.2 },
    { name: "bug.mp4", mb: 31.5 }, { name: "spinner.mp4", mb: 6.1 },
  ];
  const targets = [
    { id: "whatsapp", label: "WhatsApp · 16 MB", mb: 16 }, { id: "discord", label: "Discord · 20 MB", mb: 20 },
    { id: "email", label: "Email · 25 MB", mb: 25 }, { id: "claude", label: "Claude upload · 30 MB", mb: 30 },
  ];
  let pick = "discord";
  const fmt = (mb) => mb >= 100 ? Math.round(mb) + " MB" : mb.toFixed(1).replace(/\.0$/, "") + " MB";
  const chips = $("#chips");
  chips.innerHTML = targets.map((t) => `<button type="button" class="chip" data-id="${t.id}" aria-pressed="${t.id === pick}">${t.label}</button>`).join("");
  const draw = () => {
    const t = targets.find((x) => x.id === pick);
    const W = fig.clientWidth, H = fig.clientHeight;
    const narrow = W < 520;
    const gutter = narrow ? 92 : 112, right = narrow ? 64 : 84, top = 34, bottom = 30;
    const lo = Math.log10(3), hi = Math.log10(600);
    const x = (mb) => gutter + (Math.log10(mb) - lo) / (hi - lo) * (W - gutter - right);
    const rowH = (H - top - bottom) / files.length;
    let saved = 0;
    const rows = files.map((f, i) => {
      const fits = f.mb <= t.mb;
      const out = fits ? f.mb : Math.min(f.mb * 0.9, t.mb * 0.96);
      if (!fits) saved += f.mb - out;
      const y = top + rowH * i + rowH * 0.6;
      return `<g><text x="0" y="${y + 5}">${f.name}</text>
        <line class="seg" x1="${x(out)}" x2="${x(f.mb)}" y1="${y}" y2="${y}" stroke="var(--track)" stroke-width="6" stroke-linecap="round"/>
        <circle cx="${x(f.mb)}" cy="${y}" r="6" fill="var(--track)"/>
        <text x="${x(f.mb) + 12}" y="${y + 5}" fill-opacity="${fits ? 1 : .7}">${fmt(f.mb)}${fits ? " · fits" : ""}</text>
        <circle class="dot" cx="${x(out)}" cy="${y}" r="8" fill="${fits ? "var(--track)" : "var(--green)"}"/>
        ${fits ? "" : `<text x="${x(out) - 6}" y="${y - 13}" text-anchor="end" font-weight="700">${fmt(out)}</text>`}</g>`;
    }).join("");
    const lx = x(t.mb);
    const ticks = [10, 100, 500].map((v) => `<text x="${x(v)}" y="${H - 8}" text-anchor="middle" fill-opacity=".55" style="font-size:12px">${v} MB</text>`).join("");
    fig.innerHTML = `<svg viewBox="0 0 ${W} ${H}" aria-hidden="true">
      <rect x="${gutter}" y="${top - 24}" width="${Math.max(0, lx - gutter)}" height="${H - top - bottom + 24}" fill="var(--green)" fill-opacity=".07" rx="6"/>
      <line x1="${lx}" x2="${lx}" y1="${top - 24}" y2="${H - bottom}" stroke="var(--green)" stroke-width="2.5" stroke-dasharray="6 5"/>
      <text x="${lx + 8}" y="${top - 10}" fill="var(--green)" font-weight="700">${t.label.split(" · ")[1]} limit</text>
      ${rows}${ticks}</svg>`;
    $("#saved").textContent = fmt(saved);
  };
  chips.addEventListener("click", (e) => {
    const b = e.target.closest("button"); if (!b) return;
    pick = b.dataset.id;
    chips.querySelectorAll("button").forEach((x) => x.setAttribute("aria-pressed", String(x.dataset.id === pick)));
    draw();
  });
  const ro = new ResizeObserver(draw); ro.observe(fig);
}

// ---- Waitlist (Netlify Forms, posted in the background) ----
// Which page or link brought the sign-up: ?ct=<token> from /go/download links, else this page's own token.
let ct = "";
try { ct = new URLSearchParams(location.search).get("ct") || ""; } catch {}
ct = (ct || document.documentElement.dataset.ct || "").replace(/[^\w-]/g, "").slice(0, 80);
document.querySelectorAll("form.waitlist").forEach((form) => {
  const msg = form.querySelector(".formMsg");
  const src = form.querySelector('input[name="source"]');
  if (src) src.value = ct;
  form.addEventListener("submit", async (e) => {
    e.preventDefault();
    const h = location.hostname;
    if (!location.protocol.startsWith("http") || h.endsWith("claude.ai") || h.includes("claudeusercontent") || h === "localhost" || h === "127.0.0.1") {
      msg.textContent = "This is a preview, so nothing was sent. On the live site this adds you to the launch list.";
      return;
    }
    const button = form.querySelector("button");
    button.disabled = true;
    msg.textContent = "Adding you…";
    try {
      // Cloudflare Pages: the /api/waitlist function. Netlify has no such route (404), so fall back to Netlify Forms.
      let res = await fetch("/api/waitlist", { method: "POST", body: new FormData(form), headers: { Accept: "application/json" } });
      if (res.status === 404 || res.status === 405) {
        res = await fetch("/", { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
                                 body: new URLSearchParams(new FormData(form)).toString() });
      }
      const data = await res.json().catch(() => ({}));
      msg.textContent = res.ok ? "You're on the list: the launch link first, then one short email per weekly drop."
                               : (data.error || "That didn't work. Please try again in a minute.");
      if (res.ok) form.reset();
    } catch {
      msg.textContent = "Couldn't reach the server. Check your connection and try again.";
    } finally {
      button.disabled = false;
    }
  });
});

// Pack grid filter tabs (home): All, each category, Coming next.
const packTabs = document.querySelectorAll(".packTabs [data-filter]");
const packTiles = document.querySelectorAll("#packGrid .tile");
packTabs.forEach((tab) => tab.addEventListener("click", () => {
  const f = tab.dataset.filter;
  packTabs.forEach((t) => t.setAttribute("aria-selected", String(t === tab)));
  packTiles.forEach((tile) => {
    const coming = tile.hasAttribute("data-coming");
    tile.hidden = f === "all" ? coming : f === "coming" ? !coming : coming || tile.dataset.cat !== f;
  });
}));
packTiles.forEach((tile) => { if (tile.hasAttribute("data-coming")) tile.hidden = true; });
}

// "Share to my Mac…" on phones: the share sheet offers AirDrop, Messages, Mail and Notes.
(function(){if(!navigator.share)return;document.querySelectorAll("[data-share]").forEach(function(b){b.hidden=false;b.addEventListener("click",function(){navigator.share({title:"FileCaddy for Mac",text:"Open this on your Mac:",url:location.origin+"/"}).catch(function(){})})})})();

// "Email me the link" (phones): POST /api/send-link sends one email. If sending isn't set up (or fails),
// open the visitor's mail app with the link filled in instead.
document.querySelectorAll("form.sendLink").forEach(function (form) {
  var msg = form.querySelector(".formMsg"), input = form.querySelector("input[type=email]"), btn = form.querySelector("button[type=submit]");
  // Cloudflare Turnstile (only when the form has a site key): load it the first time the field is used.
  var key = form.getAttribute("data-turnstile"), box = form.querySelector(".tsBox"), token = "", wid = null;
  var loadTs = function () {
    if (!key || !box || loadTs.done) return; loadTs.done = true;
    var go = function () { wid = window.turnstile.render(box, { sitekey: key, appearance: "interaction-only", size: "flexible", "response-field": false,
      callback: function (t) { token = t; }, "expired-callback": function () { token = ""; }, "error-callback": function () { token = ""; } }); };
    if (window.turnstile) return go();
    var sc = document.createElement("script"); sc.src = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit"; sc.async = true; sc.onload = go;
    document.head.appendChild(sc);
  };
  var waitToken = function (ms) { return new Promise(function (ok) { var t0 = Date.now(); (function poll() { if (token || Date.now() - t0 > ms) ok(token); else setTimeout(poll, 150); })(); }); };
  form.addEventListener("focusin", loadTs);
  var mailto = function (to) { location.href = "mailto:" + encodeURIComponent(to) + "?subject=" + encodeURIComponent("FileCaddy for your Mac") + "&body=" + encodeURIComponent("Open this on your Mac: https://filecaddy.app/"); };
  form.addEventListener("submit", async function (e) {
    e.preventDefault();
    var to = input.value.trim();
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(to)) { msg.textContent = "Enter your email address."; input.focus(); return; }
    var h = location.hostname;
    if (!location.protocol.startsWith("http") || h === "localhost" || h === "127.0.0.1" || h.endsWith("claude.ai") || h.includes("claudeusercontent")) { msg.textContent = "This is a preview, so nothing was sent."; return; }
    btn.disabled = true; msg.textContent = "Sending…";
    try {
      var body = new FormData(form);
      var tok = null;
      if (key) { loadTs(); if (!token) msg.textContent = "Checking you're not a bot…"; tok = await waitToken(window.turnstile ? 15000 : 6000); body.set("cf-turnstile-response", tok); }
      var res = await fetch("/api/send-link", { method: "POST", body: body, headers: { Accept: "application/json" } });
      var data = await res.json().catch(function () { return {}; });
      if (res.ok) { msg.textContent = "Sent. Check your inbox on your Mac (and spam, just in case)."; form.reset(); }
      // No check token at all (Turnstile blocked by a content blocker, or not on this page yet): use the mail app.
      else if (data.fallback === "mailto" || (data.retry && !tok)) { msg.textContent = "Opening your mail app…"; mailto(to); }
      else msg.textContent = data.error || "That didn't work. Please try again in a minute.";
    } catch (err) { msg.textContent = "Couldn't reach the server. Check your connection and try again."; }
    finally { btn.disabled = false; if (key && wid !== null && window.turnstile) { token = ""; window.turnstile.reset(wid); } }
  });
});

// Tool pictures. Safari's native lazy loading can leave images unloaded or blank, above all in the
// side-scrolling rails (home collections and slideshow), so this loads them itself: once a rail or picture
// comes near the screen (or its tab is shown), its pictures for the current theme load. The other theme's
// copies stay lazy until the theme changes.
(function () {
  var rails = [].slice.call(document.querySelectorAll(".jRail, .scRail")).concat(
    [].slice.call(document.querySelectorAll(".ill")).filter(function (el) { return !el.closest(".jRail, .scRail"); }));
  if (!rails.length) return;
  var wake = function (r) {
    r.setAttribute("data-awake", "");
    r.querySelectorAll("img[loading=lazy]").forEach(function (img) {
      if (getComputedStyle(img).display === "none") return;
      var src = img.getAttribute("src");
      img.removeAttribute("loading");
      img.setAttribute("src", src);
    });
  };
  var rewake = function () { document.querySelectorAll("[data-awake]").forEach(wake); };
  if ("IntersectionObserver" in window) {
    var io = new IntersectionObserver(function (es) {
      es.forEach(function (e) { if (e.isIntersecting) { io.unobserve(e.target); wake(e.target); } });
    }, { rootMargin: "800px 0px" });
    rails.forEach(function (r) { io.observe(r); });
  } else rails.forEach(wake);
  // A theme change shows the other set of pictures.
  new MutationObserver(rewake).observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme"] });
  var mq = window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)");
  if (mq) { if (mq.addEventListener) mq.addEventListener("change", rewake); else if (mq.addListener) mq.addListener(rewake); }
})();

// Home collections: tab chips switch the shelf; arrows page the rail. Without JS every shelf shows.
(function () {
  var tabs = document.querySelectorAll(".hTabs [role=tab]"), shelves = document.querySelectorAll("[data-shelf]");
  var sync = function (s) {
    var r = s.querySelector(".jRail, .scRail"), b = s.querySelectorAll(".hArr[data-dir]");
    if (!r || b.length < 2) return;
    b[0].disabled = r.scrollLeft < 4; b[1].disabled = r.scrollLeft + r.clientWidth > r.scrollWidth - 4;
  };
  var page = function (s) {
    var r = s.querySelector(".jRail, .scRail");
    s.querySelectorAll(".hArr[data-dir]").forEach(function (b) {
      b.addEventListener("click", function () { r.scrollBy({ left: Number(b.dataset.dir) * r.clientWidth * 0.85, behavior: "smooth" }); });
    });
    r.addEventListener("scroll", function () { sync(s); }, { passive: true });
    sync(s);
  };
  shelves.forEach(page);
  if (tabs.length) {
    var show = function (tab) {
      tabs.forEach(function (t) { t.setAttribute("aria-selected", String(t === tab)); t.tabIndex = t === tab ? 0 : -1; });
      shelves.forEach(function (s) { s.hidden = s.id !== tab.getAttribute("aria-controls"); if (!s.hidden) sync(s); });
    };
    tabs.forEach(function (t, i) {
      t.addEventListener("click", function () { show(t); });
      t.addEventListener("keydown", function (e) {
        var d = e.key === "ArrowRight" ? 1 : e.key === "ArrowLeft" ? -1 : 0; if (!d) return;
        var n = tabs[(i + d + tabs.length) % tabs.length]; n.focus(); show(n);
      });
    });
    show(tabs[0]);
  }

  // Showcase: one slide at a time, a counter and progress bar, autoplay that pauses on hover, focus or the button.
  document.querySelectorAll("[data-showcase]").forEach(function (box) {
    var r = box.querySelector(".scRail"), slides = r.children, n = slides.length;
    var count = box.querySelector(".scCount b"), bar = box.querySelector(".scProg i"), play = box.querySelector("[data-play]");
    var prev = box.querySelector("[data-dir='-1']"), nextB = box.querySelector("[data-dir='1']");
    var step = function () { return slides.length > 1 ? slides[1].offsetLeft - slides[0].offsetLeft : r.clientWidth; };
    var at = function () { return Math.min(n - 1, Math.round(r.scrollLeft / step())); };
    var update = function () {
      var i = r.scrollLeft + r.clientWidth >= r.scrollWidth - 4 ? n - 1 : at();
      count.textContent = String(i + 1).padStart(2, "0"); bar.style.width = ((i + 1) / n * 100) + "%";
      prev.disabled = i === 0; nextB.disabled = i === n - 1;
    };
    var go = function (d) {
      var i = at() + d; if (i >= n || r.scrollLeft + r.clientWidth >= r.scrollWidth - 4 && d > 0) i = 0;
      r.scrollTo({ left: Math.max(0, i) * step(), behavior: "smooth" });
    };
    prev.addEventListener("click", function () { go(-1); }); nextB.addEventListener("click", function () { go(1); });
    r.addEventListener("scroll", update, { passive: true }); update();
    var reduce = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    var paused = reduce, hold = false; setInterval(function () { if (!paused && !hold && !document.hidden) go(1); }, 4000);
    var label = function () { play.setAttribute("aria-pressed", String(paused)); play.setAttribute("aria-label", paused ? "Play the slideshow" : "Pause the slideshow"); };
    play.addEventListener("click", function () { paused = !paused; label(); }); label();
    ["mouseenter", "focusin", "touchstart"].forEach(function (e) { box.addEventListener(e, function () { hold = true; }, { passive: true }); });
    ["mouseleave", "focusout"].forEach(function (e) { box.addEventListener(e, function () { hold = false; }); });
  });
})();

// Launch offer: hide it once its end date has passed, even if the page was built before then.
document.querySelectorAll("[data-until]").forEach(function (el) {
  if (Date.now() >= Date.parse(el.getAttribute("data-until"))) el.hidden = true;
});

// ---- Copy buttons (press kit): <button data-copy="#id"> copies that element's text ----
document.querySelectorAll("[data-copy]").forEach(function (b) {
  b.addEventListener("click", function () {
    var el = document.querySelector(b.getAttribute("data-copy"));
    if (!el) return;
    var text = Array.prototype.map.call(el.querySelectorAll("p"), function (p) { return p.textContent; }).join("\n\n") || el.textContent;
    var done = function (ok) { var t = b.textContent; b.textContent = ok ? "Copied" : "Select and copy"; setTimeout(function () { b.textContent = t; }, 1600); };
    if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(text).then(function () { done(true); }, function () { done(false); });
    else done(false);
  });
});
