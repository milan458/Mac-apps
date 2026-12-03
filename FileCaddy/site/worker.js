// Cloudflare Worker for filecaddy.app: serves the built site from public/ (static assets,
// including _headers and _redirects), handles the waitlist form at POST /api/waitlist and
// "email me the link" (phones) at POST /api/send-link.
import { onRequestPost } from "./functions/api/waitlist.js";
import { onRequestPost as sendLink } from "./functions/api/send-link.js";

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    // Search Console verification files (google<id>.html) must answer at the exact .html URL with
    // a 200; static assets would redirect them to the extension-less path.
    if (/^\/google[0-9a-f]+\.html$/.test(url.pathname)) {
      const file = await env.ASSETS.fetch(new Request(new URL(url.pathname.replace(/\.html$/, ""), url), request));
      return new Response(await file.text(), { status: file.status, headers: { "content-type": "text/html; charset=utf-8" } });
    }
    if (url.pathname === "/api/send-link") {
      if (request.method === "POST") return sendLink({ request, env });
      return new Response(JSON.stringify({ error: "Use POST." }), { status: 405, headers: { "content-type": "application/json", allow: "POST" } });
    }
    if (url.pathname === "/api/waitlist") {
      if (request.method === "POST") return onRequestPost({ request, env });
      return new Response(JSON.stringify({ error: "Use POST." }), {
        status: 405,
        headers: { "content-type": "application/json", allow: "POST" },
      });
    }
    // Anything that isn't a file in public/ (assets are served before this runs).
    return env.ASSETS.fetch(request);
  },
};
