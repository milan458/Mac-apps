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
