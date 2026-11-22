# Dot Remote — what you still do yourself

Prepared 2026-11-19. Nothing has been uploaded, created or submitted.
Text to paste: [listing.md](listing.md). Screenshots: [screenshots/](screenshots/README.md).

## Before you start (blockers)

- [ ] **Turn on GitHub Pages** for the support and privacy pages: on
      github.com/may-blackberryn/dot-remote → Settings → Pages → Deploy from a
      branch → `main` / `/docs` → Save. URLs are in listing.md.
- [ ] **Try this build with your DOT once.** Connect, tare, start/stop the timer,
      a saved cup weight, and one Auto espresso and pour-over. Tests and
      simulator runs do not prove the real scale behaviour.
- [ ] **Record a 30–60 s screen video** on your iPhone with the scale connected.
      App Review cannot test without the scale and usually asks for one.
- [ ] Optional: in Xcode, change the version from **0.1.0** to **1.0**
      (target DotRemote → General → Version).

## In Xcode

- [ ] Open `DotRemote.xcodeproj`, choose **Any iOS Device (arm64)** as the
      destination (not "My Mac").
- [ ] **Product → Archive**, then **Distribute App → App Store Connect → Upload**.
      Automatic signing with your team (U2WQ5695SA) creates the distribution
      certificate and registers the bundle ID `com.matiasmoran.DotRemote` if needed.

## In App Store Connect

1. [ ] **Apps → + → New App**: platform iOS, name **Dot Remote**, language
       English (U.S.), bundle ID `com.matiasmoran.DotRemote`, any SKU
       (e.g. `dotremote-ios`). If the name is taken, see listing.md for backups.
2. [ ] **App Information**: subtitle, category Food & Drink / Utilities,
       content rights (no third-party content), age rating (all No → 4+).
3. [ ] **App Privacy**: Privacy Policy URL, then "No, we do not collect data".
4. [ ] **Pricing and Availability**: choose the price (free or paid) and countries.
       Consider turning off "Make this app available on Mac" (Apple silicon),
       since the app has only been tested on iPhone.
5. [ ] **iOS App 1.0 (version page)**: paste promotional text, description,
       keywords, support URL (marketing URL optional), copyright
       (e.g. "2026 Matias Moran").
6. [ ] Upload `screenshots/iphone-6.9/plain` or `captioned` (one style) into the
       **iPhone 6.9" Display** slot; optionally `iphone-duo-outer` into the Duo slot.
7. [ ] **Build**: pick the uploaded build; answer export compliance with
       "None of the algorithms mentioned above".
8. [ ] **App Review Information**: sign-in not required, your contact details,
       paste the review notes from listing.md, attach the demo video.
9. [ ] **Version release**: manual or automatic after approval.
10. [ ] **Add for Review → Submit.**

## Worth knowing

- The app name uses "Dot", and the description names Timemore (with a
  "not affiliated" line). Apple can reject a name that suggests an official
  app; if that happens, Brewline or Gramline were earlier backup names.
