// JWT decoder: reads the header and payload of a JSON Web Token in the page, explains the claims,
// and can check the signature with a secret or public key using the browser's Web Crypto.
import { $, esc, debounce, relative, localString } from './devtool.js';

const tokenEl = $('#token'), status = $('#status'), parts = $('#parts');
const headerEl = $('#header'), payloadEl = $('#payload'), claimsEl = $('#claims');
const keyEl = $('#key'), b64El = $('#b64'), vRes = $('#v-result');
let current = null;

const te = new TextEncoder();
function b64urlBytes(s) {
  s = s.replace(/-/g, '+').replace(/_/g, '/');
  if (/[^A-Za-z0-9+/=]/.test(s)) throw new Error('bad base64');
  while (s.length % 4) s += '=';
  const bin = atob(s);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}
const b64urlText = (s) => new TextDecoder('utf-8', { fatal: false }).decode(b64urlBytes(s));
const b64url = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

// Pretty JSON with light syntax colouring.
function pretty(obj) {
  return esc(JSON.stringify(obj, null, 2)).replace(/(&quot;(?:[^&]|&(?!quot;))*?&quot;)(\s*:)?|\b(true|false|null)\b|(-?\d+(?:\.\d+)?(?:e[+-]?\d+)?)/gi,
    (m, str, colon, lit, num) => (str ? `<span class="${colon ? 'jk' : 'js'}">${str}</span>${colon || ''}` : lit ? `<span class="jl">${lit}</span>` : `<span class="jn">${num}</span>`));
}

const CLAIMS = {
  iss: 'Issuer: who made the token', sub: 'Subject: who the token is about', aud: 'Audience: who the token is for',
  exp: 'Expires', nbf: 'Not valid before', iat: 'Issued at', jti: 'Token ID', azp: 'Authorised party',
  scope: 'Scopes', scp: 'Scopes', auth_time: 'Signed in at', nonce: 'Nonce', sid: 'Session ID', client_id: 'Client ID',
  email: 'Email', email_verified: 'Email verified', name: 'Name', roles: 'Roles', groups: 'Groups', tid: 'Tenant ID', updated_at: 'Profile updated',
};
const TIME_CLAIMS = new Set(['exp', 'nbf', 'iat', 'auth_time', 'updated_at']);
const HEADER_NOTES = { alg: 'Signing algorithm', typ: 'Type', kid: 'Key ID', cty: 'Content type', jku: 'Key set URL', x5t: 'Certificate thumbprint' };

function claimRow(k, v, labels) {
  let shown;
  if (TIME_CLAIMS.has(k) && typeof v === 'number') {
    const ms = v * 1000;
    shown = `<code>${esc(v)}</code><br><span>${esc(localString(new Date(ms)))}</span> <small>(${esc(relative(ms))})</small>`;
  } else {
    shown = `<code>${esc(typeof v === 'string' ? v : JSON.stringify(v))}</code>`;
  }
  return `<tr><th scope="row"><code>${esc(k)}</code>${labels[k] ? `<small>${esc(labels[k])}</small>` : ''}</th><td colspan="2">${shown}</td></tr>`;
}

function clean(raw) {
  return raw.trim().replace(/^(bearer|authorization:\s*bearer)\s+/i, '').replace(/^["']|["']$/g, '').replace(/\s+/g, '');
}

function setStatus(kind, text) {
  status.className = `jwtStatus ${kind}`;
  status.textContent = text;
}

function decode() {
  const t = clean(tokenEl.value);
  current = null;
  vRes.textContent = '';
  if (!t) { parts.hidden = true; status.className = 'hint'; status.textContent = 'Paste a token above. It is decoded in this tab and never sent anywhere.'; return; }
  const segs = t.split('.');
  if (segs.length === 5) {
    try {
      const h = JSON.parse(b64urlText(segs[0]));
      parts.hidden = false;
      headerEl.innerHTML = pretty(h);
      payloadEl.textContent = 'Encrypted. A JWE payload can only be read with the private key.';
      claimsEl.innerHTML = '';
      $('#verify').hidden = true;
      setStatus('warn', `This is an encrypted token (JWE, ${h.enc || 'unknown encryption'}). Only its header can be read without the key.`);
    } catch { parts.hidden = true; setStatus('bad', "This doesn't look like a JWT."); }
    return;
  }
  if (segs.length !== 3) {
    parts.hidden = true;
    setStatus('bad', `A JWT has three parts separated by dots; this has ${segs.length}. Check that the whole token was copied.`);
    return;
  }
  let header, payload, payloadText;
  try { header = JSON.parse(b64urlText(segs[0])); } catch {
    parts.hidden = true;
    setStatus('bad', "The first part (the header) isn't valid base64url JSON, so this isn't a JWT, or it was cut short.");
    return;
  }
  try { payloadText = b64urlText(segs[1]); } catch {
    parts.hidden = true;
    setStatus('bad', "The middle part (the payload) isn't valid base64url. Check that the whole token was copied.");
    return;
  }
  try { payload = JSON.parse(payloadText); } catch { payload = null; }
  current = { segs, header, payload };
  parts.hidden = false;
  $('#verify').hidden = false;
  headerEl.innerHTML = pretty(header);
  if (payload && typeof payload === 'object') {
    payloadEl.innerHTML = pretty(payload);
    claimsEl.innerHTML = Object.entries(payload).map(([k, v]) => claimRow(k, v, CLAIMS)).join('')
      + Object.entries(header).map(([k, v]) => claimRow(k, v, HEADER_NOTES)).join('').replace(/<tr>/g, '<tr class="hdr">');
  } else {
    payloadEl.textContent = payloadText;
    claimsEl.innerHTML = '';
  }
  const now = Date.now() / 1000;
  const alg = String(header.alg || '');
  if (alg.toLowerCase() === 'none') setStatus('bad', 'Unsigned token (alg: none). Anyone could have written it; never accept one like this.');
  else if (!payload || typeof payload !== 'object') setStatus('info', 'Decoded. The payload is not JSON, so it is shown as text.');
  else if (typeof payload.exp === 'number' && payload.exp < now) setStatus('bad', `Expired ${relative(payload.exp * 1000)}.`);
  else if (typeof payload.nbf === 'number' && payload.nbf > now) setStatus('warn', `Not valid yet: starts ${relative(payload.nbf * 1000)}.`);
  else if (typeof payload.exp === 'number') setStatus('ok', `Not expired: expires ${relative(payload.exp * 1000)}. Signed with ${alg || 'an unknown algorithm'}.`);
  else setStatus('info', `Decoded. It has no expiry time (exp). Signed with ${alg || 'an unknown algorithm'}.`);
  setupVerify(alg);
}

// ---------- signature check ----------
const HASH = { 256: 'SHA-256', 384: 'SHA-384', 512: 'SHA-512' };
function algParams(alg) {
  const m = alg.match(/^(HS|RS|PS|ES)(256|384|512)$/);
  if (m) {
    const hash = HASH[m[2]];
    if (m[1] === 'HS') return { kind: 'secret', imp: { name: 'HMAC', hash }, ver: { name: 'HMAC' } };
    if (m[1] === 'RS') return { kind: 'public', imp: { name: 'RSASSA-PKCS1-v1_5', hash }, ver: { name: 'RSASSA-PKCS1-v1_5' } };
    if (m[1] === 'PS') return { kind: 'public', imp: { name: 'RSA-PSS', hash }, ver: { name: 'RSA-PSS', saltLength: Number(m[2]) / 8 } };
    const curve = { 256: 'P-256', 384: 'P-384', 512: 'P-521' }[m[2]];
    return { kind: 'public', imp: { name: 'ECDSA', namedCurve: curve }, ver: { name: 'ECDSA', hash } };
  }
  if (alg === 'EdDSA' || alg === 'Ed25519') return { kind: 'public', imp: { name: 'Ed25519' }, ver: { name: 'Ed25519' } };
  return null;
}

function setupVerify(alg) {
  const p = algParams(alg);
  const help = $('#v-help');
  keyEl.disabled = !p;
  if (!p) { help.textContent = `Checking ${alg || 'this'} signatures isn't supported here.`; $('#b64-row').hidden = true; return; }
  const secret = p.kind === 'secret';
  $('#key-label').textContent = secret ? 'Secret' : 'Public key (PEM or JWK)';
  keyEl.placeholder = secret ? 'The shared secret the token was signed with' : '-----BEGIN PUBLIC KEY-----\n…\n-----END PUBLIC KEY-----';
  $('#b64-row').hidden = !secret;
  help.textContent = secret
    ? `This token uses ${alg}, signed with a shared secret. Paste the secret to check the signature. It stays in this tab.`
    : `This token uses ${alg}, signed with a private key. Paste the matching public key (PEM, a JWK, or a JWKS from the issuer) to check it.`;
  verify();
}

function pemBytes(pem) {
  const body = pem.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  return b64urlBytes(body.replace(/\+/g, '-').replace(/\//g, '_'));
}

async function importKey(p, text, kid) {
  if (p.kind === 'secret') {
    const raw = b64El.checked ? b64urlBytes(text.trim().replace(/\+/g, '-').replace(/\//g, '_')) : te.encode(text);
    return crypto.subtle.importKey('raw', raw, p.imp, false, ['verify']);
  }
  const t = text.trim();
  if (t.startsWith('{')) {
    let jwk = JSON.parse(t);
    if (Array.isArray(jwk.keys)) jwk = jwk.keys.find((k) => k.kid === kid) || jwk.keys[0];
    if (!jwk) throw new Error('The key set is empty.');
    const { alg, use, key_ops, ...bare } = jwk;
    return crypto.subtle.importKey('jwk', bare, p.imp, false, ['verify']);
  }
  if (/BEGIN CERTIFICATE/.test(t)) throw new Error('That is a certificate. Paste the public key (BEGIN PUBLIC KEY) or a JWK instead.');
  if (/BEGIN RSA PUBLIC KEY/.test(t)) throw new Error('That is a PKCS#1 key. Convert it with: openssl rsa -RSAPublicKey_in -in key.pem -pubout');
  if (/PRIVATE KEY/.test(t)) throw new Error("That is a private key. Paste the public key instead, and don't share the private one anywhere.");
  return crypto.subtle.importKey('spki', pemBytes(t), p.imp, false, ['verify']);
}

let seq = 0;
async function verify() {
  const my = ++seq;
  vRes.className = 'vres';
  vRes.textContent = '';
  if (!current || !keyEl.value.trim()) return;
  const p = algParams(String(current.header.alg || ''));
  if (!p) return;
  if (!crypto.subtle) { vRes.textContent = 'This browser can only check signatures on a secure (https) page.'; return; }
  try {
    const key = await importKey(p, keyEl.value, current.header.kid);
    const sig = b64urlBytes(current.segs[2]);
    const ok = await crypto.subtle.verify(p.ver, key, sig, te.encode(`${current.segs[0]}.${current.segs[1]}`));
    if (my !== seq) return;
    vRes.className = `vres ${ok ? 'ok' : 'bad'}`;
    vRes.textContent = ok ? 'Signature verified: this key signed the token, and it has not been changed.' : "Invalid signature: this key didn't sign the token, or the token was changed.";
  } catch (e) {
    if (my !== seq) return;
    vRes.className = 'vres bad';
    // Our own messages are plain Errors; the browser's are DOMExceptions (DataError and so on).
    vRes.textContent = e && e.name === 'Error' && e.message ? e.message
      : e && e.name === 'NotSupportedError' ? "This browser can't check that algorithm." : "That key couldn't be read. Check it's the whole key, in PEM or JWK form.";
  }
}

// An example token, signed here with a made-up secret so the check can be tried.
async function sample() {
  const secret = 'filecaddy-example-secret';
  const now = Math.floor(Date.now() / 1000);
  const h = b64url(te.encode(JSON.stringify({ alg: 'HS256', typ: 'JWT' })));
  const p = b64url(te.encode(JSON.stringify({ iss: 'https://auth.example.com', sub: 'user_8f2c', aud: 'api.example.com', name: 'Ada Lovelace', scope: 'read:files write:files', iat: now - 300, exp: now + 3300 })));
  let sig = 'c2lnbmF0dXJl';
  if (crypto.subtle) {
    const key = await crypto.subtle.importKey('raw', te.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
    sig = b64url(await crypto.subtle.sign('HMAC', key, te.encode(`${h}.${p}`)));
  }
  tokenEl.value = `${h}.${p}.${sig}`;
  keyEl.value = secret;
  b64El.checked = false;
  decode();
}

tokenEl.addEventListener('input', debounce(decode, 120));
keyEl.addEventListener('input', debounce(verify, 200));
b64El.addEventListener('change', verify);
$('#sample').addEventListener('click', sample);
$('#clear').addEventListener('click', () => { tokenEl.value = ''; keyEl.value = ''; decode(); tokenEl.focus(); });
decode();
