// POST /api/send-link: "On your phone? We'll email you the link to open on your Mac."
// Sends one email with the site link through Resend (https://resend.com) and stores nothing about it:
// the address is used once and dropped. Only short-lived rate-limit counters are kept in KV (keyed
// by a hash, never the address itself).
//
// Setup (Cloudflare dashboard › the filecaddy Worker › Settings › Variables and Secrets):
//   RESEND_API_KEY    (secret)   a Resend API key, with mail.filecaddy.app verified as a sending domain
//   TURNSTILE_SECRET  (secret)   Cloudflare Turnstile secret; with it, every request needs a Turnstile
//                                token (put the matching site key in content/site.json › turnstileSiteKey)
//   SEND_FROM         (optional) defaults to "FileCaddy <hello@mail.filecaddy.app>"
//   SEND_DAILY_MAX    (optional) emails a day for the whole site, default 150
// Without RESEND_API_KEY, or once the daily cap is reached, this answers 503 { fallback: "mailto" } and
// the page opens the visitor's mail app instead, so the form never dead-ends.
//
// Abuse limits, cheapest first: honeypot field; Cloudflare rate limit (SEND_LIMITER, 3 a minute per IP,
// counted at the edge); Turnstile; KV counters (20 attempts an hour per IP, 3 sent a day per address);
// daily cap.
// The email's text is fixed, so the worst anyone can do is send our link to addresses they type.

const EMAIL = /^[^\s@]{1,64}@[^\s@]{1,190}\.[^\s@]{2,24}$/;
const SITE = "https://filecaddy.app";
const SUPPORT = "support@filecaddy.app";
// [max, key lifetime in seconds]. Counters are per clock hour / UTC day (the window is in the key), so
// retrying doesn't push the window back. The IP limit is generous because phone carriers put many
// people behind one IP; the edge limit (3 a minute) and the daily cap bound the total anyway.
const LIMITS = { ip: [20, 3700], email: [3, 90000] };
const FROM = "FileCaddy <hello@mail.filecaddy.app>";

function json(body, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });
}

async function sha(s) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("").slice(0, 32);
}

// Counts one use of `key`; false once it's over the limit. Fails open if KV isn't bound.
async function allow(env, key, [max, ttl]) {
  if (!(await under(env, key, max))) return false;
  await bump(env, key, ttl);
  return true;
}
async function under(env, key, max) {
  if (!env.WAITLIST) return true;
  return parseInt((await env.WAITLIST.get(key)) || "0", 10) < max;
}
async function bump(env, key, ttl) {
  if (!env.WAITLIST) return;
  const n = parseInt((await env.WAITLIST.get(key)) || "0", 10);
  await env.WAITLIST.put(key, String(n + 1), { expirationTtl: ttl });
}

// Cloudflare Turnstile: true when the token is valid (or Turnstile isn't set up).
async function human(env, token, ip) {
  if (!env.TURNSTILE_SECRET) return true;
  if (!token) return false;
  const body = new FormData();
  body.append("secret", env.TURNSTILE_SECRET);
  body.append("response", token);
  if (ip) body.append("remoteip", ip);
  try {
    const r = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", { method: "POST", body });
    return !!(await r.json()).success;
  } catch {
    return false;
  }
}

const esc = (s) => s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);

export function message(email) {
  const link = `${SITE}/?utm_source=email&utm_medium=send-to-mac&utm_campaign=mobile-handoff`;
  const text = `Here's the link you asked for. Open it on your Mac:

${link}

FileCaddy is Mac tools for every file in one app: compress, convert and fix video, audio, images and PDFs, all on your Mac. Pay once, no subscription.

You get this email because someone entered ${email} on filecaddy.app. If that wasn't you, you can ignore it; nothing else will be sent. Questions: reply to ${SUPPORT}`;
  const html = `<div style="font:16px/1.5 -apple-system,BlinkMacSystemFont,'Segoe UI',Helvetica,Arial,sans-serif;color:#111;max-width:520px">
<p>Here's the link you asked for. Open it on your Mac:</p>
<p><a href="${link}" style="color:#15803d;font-weight:600">${SITE.replace("https://", "")}</a></p>
<p>FileCaddy is Mac tools for every file in one app: compress, convert and fix video, audio, images and PDFs, all on your Mac. Pay once, no subscription.</p>
<p style="color:#6b7280;font-size:13px">You get this email because someone entered ${esc(email)} on filecaddy.app. If that wasn't you, you can ignore it; nothing else will be sent. Questions: reply to <a href="mailto:${SUPPORT}" style="color:#6b7280">${SUPPORT}</a></p>
</div>`;
  return { subject: "FileCaddy for your Mac", text, html };
}

export async function onRequestPost({ request, env }) {
  // Only from our own pages.
  const origin = request.headers.get("origin") || "";
  if (origin && !/^https:\/\/((www\.)?filecaddy\.app|[a-z0-9-]+(\.[a-z0-9-]+)*\.workers\.dev)$/.test(origin)) {
    return json({ error: "Not allowed." }, 403);
  }
  let form;
  try {
    form = await request.formData();
  } catch {
    return json({ error: "That didn't look right." }, 400);
  }
  if ((form.get("company") || "").toString().trim() !== "") return json({ ok: true }); // honeypot
  const email = (form.get("email") || "").toString().trim().toLowerCase();
  if (!EMAIL.test(email) || email.length > 254) return json({ error: "That email address doesn't look right." }, 400);
  if (!env.RESEND_API_KEY) return json({ fallback: "mailto" }, 503);

  const ip = request.headers.get("cf-connecting-ip") || "unknown";
  if (env.SEND_LIMITER && !(await env.SEND_LIMITER.limit({ key: ip })).success) {
    return json({ error: "Too many tries. Please wait a minute." }, 429);
  }
  if (!(await human(env, (form.get("cf-turnstile-response") || "").toString(), ip))) {
    return json({ error: "Please wait for the check to finish, then try again.", retry: true }, 400);
  }
  // Every attempt counts against the IP; only emails that actually go out count against the address
  // and the site-wide daily cap (so a failed send never locks someone out).
  const now = new Date().toISOString(), day = now.slice(0, 10), hour = now.slice(0, 13);
  if (!(await allow(env, `sl:iph:${await sha(ip)}:${hour}`, LIMITS.ip))) {
    return json({ error: "Too many tries from this connection. Please try again later." }, 429);
  }
  const toKey = `sl:td:${await sha(email)}:${day}`;
  if (!(await under(env, toKey, LIMITS.email[0]))) {
    return json({ error: "We've already sent that link. Check your inbox (and spam), or try again later." }, 429);
  }
  // Site-wide cap per UTC day: past it, nobody gets a server email (the page opens their mail app).
  const dayKey = `sl:day:${day}`;
  if (!(await under(env, dayKey, parseInt(env.SEND_DAILY_MAX || "150", 10)))) {
    return json({ fallback: "mailto" }, 503);
  }

  const m = message(email);
  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { authorization: `Bearer ${env.RESEND_API_KEY}`, "content-type": "application/json" },
    body: JSON.stringify({ from: env.SEND_FROM || FROM, to: [email], reply_to: SUPPORT, subject: m.subject, text: m.text, html: m.html }),
  });
  if (!res.ok) {
    // Shows in Cloudflare › the Worker › Logs (Resend's reason, e.g. an unverified "from" domain; no address).
    console.error("send-link: Resend refused", res.status, (await res.text()).slice(0, 300));
    return json({ fallback: "mailto", error: "We couldn't send it just now." }, 502);
  }
  await bump(env, toKey, LIMITS.email[1]);
  await bump(env, dayKey, 172800);
  return json({ ok: true });
}
