# Releasing, payments, licences and updates

FileCaddy is sold on filecaddy.app through **Dodo Payments**, unlocked with **licence keys** that Dodo
issues, and updated with **Sparkle**. It is not on the Mac App Store, so it is not sandboxed; it is
signed with Developer ID and notarized.

```
Buy:      filecaddy.app/pricing → /buy/<plan>/ → Dodo checkout → /thanks/?license_key=… (+ receipt email)
Activate: "Activate in FileCaddy" (filecaddy://activate?key=…, the app asks first) or Settings › Licence
Download: filecaddy.app/go/download → github.com/<releases repo>/releases/latest/download/FileCaddy.dmg
Update:   the app reads filecaddy.app/appcast.xml → redirects to the latest release's appcast.xml
```

The source repo is private. Releases go to a small **public releases repo** that only holds DMGs and
the appcast (default `milan458/filecaddy-releases`; change it with the `RELEASES_REPO` variable and
`releasesRepo` in `site/content/site.json`).

## One-time setup

### 1. Dodo Payments (dashboard, test mode first)

1. **Entitlements › + › License Keys**, three times, all with *Fulfillment: Automatic* and *License
   Length: No expiration*:
   - "FileCaddy · 1 Mac", Activations limit **1**
   - "FileCaddy · 3 Macs", Activations limit **3**
   - "FileCaddy · 5 Macs", Activations limit **5**

   Activation message (shown in the receipt email):
   `Open FileCaddy › Settings › Licence and paste this key, or use the Activate button on the page you saw after paying.`
2. **Products › +**, three one-time products: FileCaddy, 1 Mac ($19), 3 Macs ($29), 5 Macs ($39).
   Attach the matching entitlement to each.
3. Copy each product's **payment link** (`https://checkout.dodopayments.com/buy/pdt_…`) into
   `site/content/site.json` › `plans[].checkout`. The site adds `quantity=1` and
   `redirect_url=https://filecaddy.app/thanks/`, and `/buy/<plan>/` starts redirecting there.
4. Launch discount: **Discounts › +**, code `LAUNCH`, 20% off, all three products, expires at the end
   of 31 December 2026. It must match `launchOffer` in `site.json`, which shows the code and the
   discounted prices on the pricing card until that date.
5. Test end to end in test mode: buy with a test card, land on /thanks/ with the key, then in Terminal
   `defaults write app.filecaddy.mac LicenseServer test`, reopen FileCaddy and click *Activate in
   FileCaddy*. Afterwards `defaults delete app.filecaddy.mac LicenseServer`. Then copy the products to
   live mode and swap in the live payment links.

**Test-mode catalog** (created 2 December 2026 through the API; script:
`create_catalog.py`-style POST /entitlements then POST /products):

| Plan | Product | Entitlement (licence key, no expiry) |
|---|---|---|
| 1 Mac, $19 | `pdt_0NtCK90moBxIR8oEDOmZh` | `ent_0NtCK8wOnt48Z6HYqmmS4`, 1 activation |
| 3 Macs, $29 | `pdt_0NtCK9ADXyjdjZrqNdoOD` | `ent_0NtCK95EWqr6WZvo510re`, 3 activations |
| 5 Macs, $39 | `pdt_0NtCK9L6BAcGtsVI9AfDv` | `ent_0NtCK9G1u3TKFqAhp7MJs`, 5 activations |

**Live-mode catalog** (created 5 December 2026 in the dashboard, same settings as test; these
payment links are in `site.json`):

| Plan | Product |
|---|---|
| 1 Mac, $19 | `pdt_0NtQJW7hlqoQLnfBoGckU` |
| 3 Macs, $29 | `pdt_0NtQJW46s4JBb4J084Ys5` |
| 5 Macs, $39 | `pdt_0NtQJVzuEtMPOMMIZLNJf` |

Test links never go on the public site.

The app talks to Dodo's public licence endpoints (`POST /licenses/activate`, `/validate`,
`/deactivate` on live.dodopayments.com); no API key is in the app.

### 2. Sparkle update keys (on your Mac, once)

1. Download the latest Sparkle release (`Sparkle-2.x.tar.xz`) from github.com/sparkle-project/Sparkle,
   unpack it, and in Terminal in that folder run:
   ```bash
   ./bin/generate_keys
   ```
   It saves the private key in your login keychain and prints the **public key**.
2. Export the private key for CI:
   ```bash
   ./bin/generate_keys -x sparkle_private_key.txt
   ```
3. In GitHub (source repo › Settings › Secrets and variables › Actions):
   - **Variables › New repository variable** `SPARKLE_PUBLIC_KEY` = the public key.
   - **Secrets › New repository secret** `SPARKLE_ED_PRIVATE_KEY` = the contents of `sparkle_private_key.txt`.
4. Delete `sparkle_private_key.txt` (the keychain keeps the original). Losing this key means existing
   copies can't take updates, so also keep it in your password manager.

### 3. Releases repo and token

1. Create a **public** repository `filecaddy-releases` (README only).
2. Create a fine-grained personal access token (GitHub › Settings › Developer settings › Fine-grained
   tokens): repository access *Only select repositories* › `filecaddy-releases`, permission
   *Contents: Read and write*. Save it as the secret **`RELEASES_TOKEN`** in the source repo.

### 4. Apple signing (already done)

`APPLE_TEAM_ID`, `MACOS_CERTIFICATE_P12_BASE64`, `MACOS_CERTIFICATE_PASSWORD`, `NOTARY_KEY_P8_BASE64`,
`NOTARY_KEY_ID`, `NOTARY_ISSUER_ID`: see "Apple secrets" below.

## Each release

1. Update `site/content/roadmap.json` / the What's new page if tools were added.
2. Tag and push:
   ```bash
   git tag v1.0.0 && git push origin v1.0.0
   ```
   The **Release** workflow builds, signs, notarizes and staples the DMG, signs it for Sparkle, and
   publishes `FileCaddy-1.0.0.dmg`, `FileCaddy.dmg` (stable name) and `appcast.xml` as release `v1.0.0`
   in the releases repo. The version comes from the tag; the build number from the run number.
3. First release only: set `downloadUrl` in `site.json` to
   `https://github.com/milan458/filecaddy-releases/releases/latest/download/FileCaddy.dmg` and push.
   Every "Get it" button becomes "Download".
4. Smoke test on a clean Mac: download from the site, open, activate with a key, then on an older
   build use FileCaddy › Check for Updates… and see it offer the new version.

**Tester builds** without publishing: Actions › Release › Run workflow (leave *publish* off). The DMG
is attached to the run as an artifact.

## CI and macOS minutes

`ci.yml` runs the tests only when app code changes (Sources, Tests, project files), so website pushes
use no macOS minutes. Signed DMGs are built only by `release.yml` (tags or by hand). On a private
repo, GitHub's free plan includes 2,000 minutes a month and macOS minutes count ten times; a test
run is about 10–15 macOS minutes and a release 15–45, mostly waiting for notarization.

## Network calls the app makes (keep Settings › Privacy in sync)

| When | Host | Sends |
|---|---|---|
| Licence activate / monthly check / deactivate | live.dodopayments.com | licence key, Mac name, activation id |
| Update check (daily, can be turned off) | filecaddy.app → github.com | app and macOS version (Sparkle) |
| Web Page to PDF, Web Clipper | the page you give it (and its pictures) | a normal page load, only when you run it |
| Download Video | the link you give it (via yt-dlp) | what the site needs to play that video; no accounts or cookies |
| Download Video, first use, then weekly while used | github.com (yt-dlp releases) | a plain download of `yt-dlp_macos` and `SHA2-256SUMS` |
| Download Video, first YouTube link on a Mac without Deno or Node.js, then weekly while used | github.com (Deno releases) | a plain download of `deno-<arch>-apple-darwin.zip` and its `.sha256sum` |

## Apple secrets

| Secret | How to get it |
|---|---|
| `APPLE_TEAM_ID` | developer.apple.com › Account › Membership details › Team ID (10 characters) |
| `MACOS_CERTIFICATE_P12_BASE64` | Xcode › Settings › Accounts › your team › Manage Certificates › **+** › *Developer ID Application*. Then Keychain Access › My Certificates › right-click "Developer ID Application: …" › Export › `.p12` with a password. Then `base64 -i DeveloperID.p12 \| pbcopy` and paste as the value. |
| `MACOS_CERTIFICATE_PASSWORD` | The password you chose when exporting the `.p12` |
| `NOTARY_KEY_P8_BASE64` | App Store Connect › Users and Access › Integrations › App Store Connect API › Team Keys › **+** (access: *Developer*). Download the `AuthKey_XXXX.p8` (only downloadable once), then `base64 -i AuthKey_XXXX.p8 \| pbcopy` |
| `NOTARY_KEY_ID` | The key's ID shown next to it (e.g. `ABCD123456`) |
| `NOTARY_ISSUER_ID` | The Issuer ID shown above the keys list |

Never paste secret values anywhere but GitHub's secret form.
