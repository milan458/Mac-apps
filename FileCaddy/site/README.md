# filecaddy.app

Static site on **Cloudflare Pages**, plus one Pages Function for the launch waitlist.

```
public/                 the site (index.html, _headers, free tool pages: see TOOLS.md)
functions/api/waitlist.js   POST /api/waitlist → WAITLIST KV namespace
wrangler.toml           project name and output folder
```

## Option A: connect the GitHub repo (redeploys on every push to main)

Cloudflare dashboard › Workers & Pages › Create › Pages › Connect to Git › `milan458/Mac-apps`, then:

- Production branch: `main`
- Framework preset: None, build command: *(empty)*
- Build output directory: `public`
- Root directory (Advanced): `FileCaddy/site`

## Option B: deploy from your Mac

```bash
cd FileCaddy/site
```

```bash
npx wrangler login
```

```bash
npx wrangler pages deploy
```

## After the first deploy

1. **Waitlist storage:** Workers & Pages › KV › Create namespace `WAITLIST`, then the Pages project ›
   Settings › Bindings › Add › KV namespace, variable name `WAITLIST`. Redeploy. Until then the form
   answers "The launch list isn't set up yet".
2. **Domain:** the Pages project › Custom domains › Set up a domain › `filecaddy.app` (and `www.filecaddy.app`).
   If the domain's DNS is on Cloudflare this is one click; otherwise add the CNAME it shows at your registrar.
3. **Reading sign-ups:** Workers & Pages › KV › `WAITLIST` lists one key per email.
