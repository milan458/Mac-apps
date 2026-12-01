// Cloudflare Pages Function: POST /api/waitlist
// Saves launch-list sign-ups to the WAITLIST KV namespace (bind it in the Pages project:
// Settings › Functions › KV namespace bindings › Variable name WAITLIST).
// Key = lower-cased email, value = JSON with the sign-up time and the page token. Nothing else is stored.

const EMAIL = /^[^\s@]{1,64}@[^\s@]{1,190}\.[^\s@]{2,24}$/;

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });
}

export async function onRequestPost({ request, env }) {
  if (!env.WAITLIST) {
    return json({ error: "The launch list isn't set up yet. Please try again later." }, 503);
  }
  let form;
  try {
    form = await request.formData();
  } catch {
    return json({ error: "That didn't look like a sign-up." }, 400);
  }
  // Honeypot: real people never fill this hidden field.
  if ((form.get("company") || "").toString().trim() !== "") return json({ ok: true });

  const email = (form.get("email") || "").toString().trim().toLowerCase();
  if (!EMAIL.test(email) || email.length > 254) {
    return json({ error: "That email address doesn't look right." }, 400);
  }
  // Which page brought the sign-up (campaign token like web_t_compress-video-mac), kept short.
  const source = (form.get("source") || "").toString().replace(/[^\w.-]/g, "").slice(0, 80);
  const existing = await env.WAITLIST.get(email);
  if (!existing) {
    await env.WAITLIST.put(email, JSON.stringify({ at: new Date().toISOString(), source }));
  }
  return json({ ok: true });
}

export function onRequest() {
  return json({ error: "Use POST." }, 405);
}
