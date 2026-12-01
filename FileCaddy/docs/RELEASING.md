# Releasing (direct download from the website)

FileCaddy is sold on its own website through Dodo Payments and updated with Sparkle. It is not
on the Mac App Store, so it is not sandboxed; it is signed with Developer ID and notarized.

## One-time setup

1. **Apple Developer Program** membership, then in Xcode › Settings › Accounts add your team and
   create a **Developer ID Application** certificate.
2. Put the team ID in `project.yml` (`DEVELOPMENT_TEAM`).
3. **Notarization credentials** (stored in your keychain, never in the repo):
   ```bash
   xcrun notarytool store-credentials filecaddy-notary --apple-id YOU@EXAMPLE.COM --team-id TEAMID
   ```
4. **Sparkle keys**: after the first `xcodegen generate` and package resolve, run Sparkle's
   `generate_keys` (in the resolved Sparkle package's `bin/` folder). It stores the private key in
   your keychain and prints the public key: put that in `SPARKLE_PUBLIC_KEY` in `project.yml`.
   Set `SPARKLE_FEED_URL` to `https://filecaddy.app/appcast.xml`.
5. **Dodo Payments**: create the product(s) ($19 / 1 Mac, $29 / 3 Macs, $39 / 5 Macs) with
   licence keys enabled and the activation limit set to 1, 3 and 5. Test with a test-mode key
   by pointing `DodoLicenseService(baseURL:)` at `https://test.dodopayments.com`.
6. Set the real URLs in `Links` (buy, support, privacy) in `Sources/FitApp/Views`.

## Each release

1. Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`.
2. `xcodegen generate`, then in Xcode: Product › Archive › Distribute App › Developer ID ›
   Upload (Xcode notarizes and staples it). Export the notarized `FileCaddy.app`.
3. Make the DMG (e.g. `hdiutil create -volname FileCaddy -srcfolder FileCaddy.app -ov -format UDZO FileCaddy.dmg`),
   then notarize and staple the DMG too:
   ```bash
   xcrun notarytool submit FileCaddy.dmg --keychain-profile filecaddy-notary --wait
   ```
   ```bash
   xcrun stapler staple FileCaddy.dmg
   ```
4. Upload the DMG (GitHub Releases or Cloudflare R2) and update the appcast with Sparkle's
   `generate_appcast` pointed at the folder of DMGs; upload `appcast.xml` to the website.
5. Smoke test on a clean Mac (or a new macOS user): download from the site, open, drop a video,
   check the Dock progress, the notification, and that "Check for Updates…" finds nothing new.

## Network calls the app makes (keep Settings › Privacy in sync)

| When | Host | Sends |
|---|---|---|
| Licence activate / monthly check / deactivate | live.dodopayments.com | licence key, Mac name, activation id |
| Update check (daily, can be turned off) | your appcast host | app and macOS version (Sparkle) |
| Transcribe, first use only (not built yet) | model host | nothing about the user's audio |

## Signed builds in CI

Every push to `main` builds a **signed, notarized DMG** (job "Signed & notarized DMG", artifact
`FileCaddy-dmg-<commit>`), once these repository secrets exist (GitHub › repo › Settings › Secrets and
variables › Actions › New repository secret). Never paste their values anywhere else.

| Secret | How to get it |
|---|---|
| `APPLE_TEAM_ID` | developer.apple.com › Account › Membership details › Team ID (10 characters) |
| `MACOS_CERTIFICATE_P12_BASE64` | On your Mac: Xcode › Settings › Accounts › your team › Manage Certificates › **+** › *Developer ID Application*. Then Keychain Access › My Certificates › right-click "Developer ID Application: …" › Export › `.p12` with a password. Then `base64 -i DeveloperID.p12 \| pbcopy` and paste as the value. |
| `MACOS_CERTIFICATE_PASSWORD` | The password you chose when exporting the `.p12` |
| `NOTARY_KEY_P8_BASE64` | App Store Connect › Users and Access › Integrations › App Store Connect API › Team Keys › **+** (access: *Developer*). Download the `AuthKey_XXXX.p8` (only downloadable once), then `base64 -i AuthKey_XXXX.p8 \| pbcopy` |
| `NOTARY_KEY_ID` | The key's ID shown next to it (e.g. `ABCD123456`) |
| `NOTARY_ISSUER_ID` | The Issuer ID shown above the keys list |

Delete the local `.p12` and `.p8` copies once the secrets are saved (or keep them in a password manager).
Testers download the DMG artifact, open it and drag FileCaddy to Applications: no warnings, no Terminal.
