// Cloudflare Worker for filecaddy.app: serves the built site from public/ (static assets,
// including _headers and _redirects) and handles the waitlist form at POST /api/waitlist.
import { onRequestPost } from "./functions/api/waitlist.js";

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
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
