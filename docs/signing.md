# Signing and shipping (team CLFMJM5GY3)

The paid Apple Developer Program team signs every app. One-time steps only you can do (they involve your Apple ID,
certificates or passwords) are marked **you**.

## iPhone, Watch and Apple TV on your devices

`JuiceTrackerTV/project.yml` sets the team for every target. Device builds now have the App Group (live widgets and
Top Shelf) and, on iPhone, Enhanced Security (`iOS/JuiceTracker.entitlements`). Installs last a year, not 7 days.

## TestFlight

`scripts/testflight.sh` archives the iPhone app (with the Watch app and widgets) and the Apple TV app and uploads them,
internal testing only (no Beta App Review, never public).

1. **You:** Xcode > Settings > Accounts: sign in again with your Apple ID (the command line can't use the saved sign-in
   until you do).
2. **You:** in [App Store Connect](https://appstoreconnect.apple.com) > Apps > +, create two apps, bundle IDs
   `com.hb4delirious.JuiceTrackerMobile` (iOS) and `com.hb4delirious.JuiceTrackerTV` (tvOS). The names must be unique on
   the store; any name works since they're never released.
3. Run `scripts/testflight.sh` (or `ios` / `tv`), then add yourself as an internal tester in each app's TestFlight tab.

## Mac app: Developer ID and notarization

`scripts/make-dmg.sh` signs with your Developer ID, notarizes and staples the DMG when it finds the certificate, so it
opens without the Gatekeeper warning. Without one it builds ad-hoc as before. Tag builds in CI (releases) fail without it.
Once you run a signed copy, its updater only installs updates signed by this team.

1. **You:** Xcode > Settings > Accounts > Manage Certificates > + > Developer ID Application.
2. **You, for this Mac:** an [app-specific password](https://account.apple.com) for notarization, saved with
   `xcrun notarytool store-credentials juicetracker-notary --apple-id <your Apple ID> --team-id CLFMJM5GY3`.
3. **You, for GitHub releases:** add these repository secrets (Settings > Secrets and variables > Actions):
   - `MAC_CERT_P12`: the certificate exported from Keychain Access as .p12, then `base64 -i cert.p12 | pbcopy`
   - `MAC_CERT_PASSWORD`: the password you gave the .p12
   - `NOTARY_KEY`, `NOTARY_KEY_ID`, `NOTARY_ISSUER`: an App Store Connect API key (Users and Access > Integrations >
     Team Keys, role Developer): the .p8 file's text, its Key ID and the Issuer ID

## CarPlay

Apple grants `com.apple.developer.carplay-audio` on request: **you** fill in the form at
<https://developer.apple.com/contact/carplay/> (category: audio). Once approved, add the key to
`JuiceTrackerTV/iOS/JuiceTracker.entitlements` and remove the simulator-only `CODE_SIGN_ENTITLEMENTS` line in `project.yml`.
