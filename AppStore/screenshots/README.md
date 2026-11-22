# Dot Remote — App Store screenshots

All images are opaque sRGB PNGs (no alpha) at the exact pixel size of their
App Store Connect slot. Each set has a `plain/` folder (the app screen only)
and a `captioned/` folder (short caption above the screen, in the app's sage
colours). Upload either style, not both, in the numbered order.

## What to upload (iPhone-only app)

| Slot in App Store Connect | Folder | Size | Status |
| --- | --- | --- | --- |
| **iPhone 6.9" Display** (required; Apple scales it down for smaller iPhones) | `iphone-6.9/` | 1320×2868 (screen 7: 2868×1320 landscape) | **Done**, screens 1–7 |
| iPhone Duo, outer screen (optional for now) | `iphone-duo-outer/` | 1398×2034 | Done, screens 1–6 |
| iPad | — | — | Not needed: the app is iPhone only |

Screen 7 is landscape. App Store Connect accepts a landscape image in the
same slot; leave it out if you prefer an all-portrait row.

## Screens

1. `01-live` — a shot in progress: 38.6 g, 1 : 2.14, 2.1 g/s, 00:29, Auto Espresso
2. `02-dark` — finished shot in dark mode
3. `03-auto` — Auto timing set to Pour-over
4. `04-saved-weights` — saved cup and server weights
5. `05-dose` — entering the coffee dose
6. `06-settings` — Settings (name, units, Auto brew)
7. `07-landscape` — landscape layout (iPhone set only; the Duo outer screen does not rotate)

## About the demo data

Captures use the app's built-in demo mode (Debug builds only): made-up readings
(18 g dose, 36.5 g yield, 00:28) and the scale name "TIMEMORE_Dot". No personal
data appears. Demo mode shows a small line "Preview · simulated readings" on
the main screen; it is the app's own honest label and was not edited out.

## How they were made

- **iPhone 6.9" (2026-11-21):** Debug build of the current source on the
  iPhone 18 Pro Max simulator (iOS 27.2, build 24B8117), status bar set to
  9:41 / full battery, launched with the app's demo options (`--preview --ratio`
  plus `--running --auto --auto-on`, `--auto --pourover --auto-on`, `--weights`,
  `--dose`, `--settings`, `--landscape`), captured with `simctl io screenshot`.
- **iPhone Duo outer (2026-11-19):** same method on the iPhone Duo simulator
  (since removed to free space). The small black circle top-right on some
  screens is the Duo's camera cut-out.
- Both processed by `tools/make_shots.py` (captions in `tools/captions.json`).
  Nothing was edited by hand.

To redo a set from new raw captures named `NN-name.png`:

```sh
python3 AppStore/screenshots/tools/make_shots.py <raw-folder> AppStore/screenshots/iphone-6.9 1320x2868
```
