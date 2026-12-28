# Dot Remote for iPhone

A native SwiftUI/CoreBluetooth app for the Timemore DOT TES017. One screen shows weight, flow, shot time, scale battery, and connection state. Controls include tare, manual timer start/pause/reset, optional preparation-gated automatic scale timing, saved vessel weights, and native Settings for DOT name/units. Successful commands stay silent; failed or timed-out controls still show recovery messages. The main screen does not scroll at normal text sizes unless the measured viewport is below 200 points; accessibility sizes retain an overflow fallback. Ordinary controls remain pinned; accessibility sizes use one native scroll view for all readouts and controls. A sage-and-charcoal appearance follows the device light/dark setting and keeps the screen calm, with an optional brew-ratio readout. There are no third-party dependencies, accounts, cloud services, analytics, bundled fonts, or shot-history features.

It uses Timemore's published protocol, checked against recordings from a real TES017 scale. It is an independent app, not affiliated with or endorsed by TIMEMORE.

## Open and run on your iPhone

1. Open **DotRemote.xcodeproj** in Xcode.
2. In **Signing & Capabilities**, select your own team and a bundle identifier you own. The checked-in values belong to the published app.
3. Select your iPhone as the run destination and Run. The deployment target is iOS 17.0; this source was built with Xcode 27.2 / Swift 6.4.
4. Turn on the DOT. Disconnect the official Timemore app and any other scale app first.
5. Tap **Connect**, allow Bluetooth access, and select your DOT. The app verifies model TES017 before subscribing or sending any protocol requests.
6. Place a cup, pour, and check the live values. Tare and timer controls wait for protocol acknowledgements. The timer is the scale's timer, not a separate phone stopwatch.

Only sign and run on the iPhone you intend to test.

## Brew ratio

The only ratio UI on the main screen is **1 : —** (or the live ratio) directly under the weight. Tap anywhere in that area to open **Coffee dose**. Enter the dry coffee weight and tap **Use dose**. There are no separate modes, ratio captions, edit icons, or target controls.

For automatic dose capture:

1. Tap **Weigh from scale**, place an empty dosing container on the DOT, and tap **Tare empty dosing cup**.
2. Wait for a settled zero, then add the dry grounds and keep still.
3. The app fills the dose after at least 1.5 seconds and ten stable readings, within a 0.2 g range and low reported flow. Tap **Use dose**.
4. Replace the dosing container with the intended brewing setup and tare for the next brew. The app tracks acknowledged tare/zero even before coffee dose is configured.

Live ratio is beverage yield ÷ dry coffee dose. The published command table has no ratio command; calculation is local. Manual doses accept 0.1–1,000 g, captured doses 0.5–100 g. Dose state stays in memory for this app session. The current interface does not show or edit a target yield or target ratio.

Dose edits preserve the current net-yield baseline; if needed they adopt a fresh nonnegative gram reading. Editing dose midshot never tares or writes timer state. Ordinary cup-removal, >2 g yield decline, unit-change, interrupted-read, or disconnect invalidation still applies. Auto completion retains peak yield for final ratio after removal while current gram data stays valid. Capture is unavailable while the timer runs. Thresholds are software choices; physical iPhone/DOT validation remains pending.

## Saved vessel weights

The top-left cup toolbar button and Settings **Saved weights** link open a native library. Add, edit, or delete named vessel masses; names are trimmed, 1–40 characters, without control characters, and masses must be finite 0.1–2,000 g. Enter a known mass or capture a fresh positive gross gram snapshot from the scale. Capture uses the scale reading before the app offset, not net yield, and is unavailable while Auto is selected. Records persist as JSON in app-owned UserDefaults. Editing or deleting the record used for an active tare leaves the applied value snapshot unchanged.

Zero the empty DOT before applying a saved weight, then place the vessel/setup. Applying requires fresh valid grams, a known nonrunning timer, and no busy command or active dose capture. Application replaces the previous offset rather than stacking it. The offset subtracts from the app's main gram weight, ratio yield, and automatic detection only; it sends no arbitrary BLE tare value. The DOT has no display. Saved-baseline automatic arming waits for settled net zero.

The library persists, but the applied offset is transient and is not restored on launch. Clear saved tare removes it explicitly. Disconnect, background, unit change, successful hardware tare, or unknown tare outcome clears it. Pending hardware tare suppresses net readings; a confirmed tare failure preserves the preceding offset. Dose edits use net yield and never tare/reset the scale or interrupt a running timer.

## Main controls

At ordinary portrait text sizes, Tare takes roughly half the control row; the play/pause and reset SF Symbol buttons each take a quarter. Their spoken labels identify Start/Pause timer and Reset timer.

Orientation is derived from the full navigation viewport, before the footer reduces the readout area. Ordinary landscape places weight/ratio on the left and flow/time on the right. Its single horizontal pinned footer contains the main controls and, when enabled, a divider plus a 220-point Auto picker region. Landscape weight is capped at 80 points, or 52 when readout height is below 250 points. Portrait keeps its existing readout and lower Auto row. Ordinary readout scrolling remains disabled except below 200 points of measured readout height.

Accessibility Dynamic Type uses one native ScrollView containing all readouts and controls, with Tare above the timer/reset pair. It has no pinned footer competing for the short landscape viewport. Scrolling exposes the complete weight and the controls. Production follows device appearance and orientation; it does not force orientation. DEBUG simulated preview requests real UIWindowScene orientation with `--landscape` / `--landscape-right`, otherwise portrait. DEBUG `--weight-focus` uses ScrollViewReader to scroll to the weight rather than altering its layout.

## Connection and data behavior

- The first connection is selected explicitly. Subsequent launches reconnect to the remembered peripheral. Explicit Disconnect turns off automatic connection until another scale is selected.
- Reconnection scans for that same peripheral, with delays capped at 15 seconds. Commands are discarded on disconnect and are never replayed.
- A sample older than two seconds is unavailable. It does not remain on screen as if live.
- Settings can change the DOT between grams and ounces. A pending unit write invalidates old measurements and suppresses weight/flow until unit readback, avoiding optimistic relabeling. Ratio and automatic timing require grams.
- Weight counts divide by ten, physically verified with a 319.9–320.0 g reference cup on TES017 v1.0.4.
- The selected scale's battery is shown, not the iPhone's battery.
- The typed command API allows state queries, tare, timer start/pause/reset, validated name writes, and unit writes. There is no raw opcode API, power-off, factory-reset, pairing-reset, or undocumented auto-off command. Settings writes require ACK/readback and never replay/retry.
- A control that receives no reply times out without retry. Its outcome is unknown; inspect the readings before issuing another control. Read-only state queries can retry twice; Scale → Refresh state offers explicit recovery after that budget is exhausted.
- In the background the iPhone app stays connected only while its Live Activity is showing, and otherwise disconnects. It never scans or reconnects from the background. Opening the app reconnects if a connection is still wanted. The screen stays awake while connected and active.

### Firmware checksum behavior

Real firmware v1.0.4 packets use a reserved zero checksum. This app enables that compatibility behavior only after reading the matching firmware identity. It still validates framing, lengths, signed fields, and documented ranges. Other firmware uses strict CRC checking. Connection details disclose checksum availability. Do not interpret a zero checksum as verified integrity.

## Live Activity

While a scale is connected, the iPhone app shows weight, ratio and shot time on the Lock Screen and in the Dynamic Island. On iOS 18 and watchOS 11 or later the same activity appears in the Smart Stack of a paired Apple Watch. The shot time counts on its own between updates; weight updates at most once a second, and the watch may show it later.

The connection is released after five minutes without a change in weight or timer, or thirty minutes while the timer runs. Dismissing the activity or turning off **stay connected in background** in settings also releases it.

## Apple Watch app

`DotWatch` is an independent watch app (watchOS 10 or later). It talks to the scale directly and does not need the iPhone. It has weight, ratio, shot time, tare and timer controls, and a dose and target ratio set with the Digital Crown. The watch taps your wrist once when the yield reaches dose times ratio. Placing a cup does not trigger it.

The scale accepts one connection. When the watch app opens, an iPhone app in the background lets go of the scale; an iPhone app on screen keeps it. The same applies the other way round.

With the wrist down, watchOS keeps the app in front for about two minutes by default (Settings > General > Return to Clock on the watch), then suspends it and the scale disconnects. The scale runs its own timer, so shot time is not lost. After reconnecting, the app continues the ratio unless the cup was removed or the timer was reset.

None of this has been tested on a physical watch or with a physical scale yet.

## Settings and automatic timing

The gear beside connectivity opens native Settings. Brewing contains only the Auto brew switch; detector details remain in this README, with no mode footer or brewing-guidance block in Settings. DOT names accept 1–16 UTF-8 bytes without control characters or all-whitespace content. Name and unit are saved on the DOT, with ACK followed by state readback and expected-versus-actual comparison; mismatch shows an error. Writes are disabled while the timer runs, auto/capture is active, the link is busy, or readings are invalid. A write timeout checks state rather than replaying the write. No auto-off timeout is documented or implemented.

Settings Brewing contains only the native Auto brew visibility switch, off by default. Enabling it reveals a main-screen row (below portrait controls, alongside landscape controls) with plain **Auto** text on the left and a native menu Picker on the right: **Off / Pour-over / Espresso**. There is no Auto button or blue/white selected treatment. Off is always selectable; selecting a mode enables Auto, and the mode can change while selected. Selection is separate from detector phase and is not persisted as an armed brew. Espresso quiet wait is fixed internally at five seconds.

For automatic start, prepare the complete brewing setup with acknowledged tare and settled zero, or a settled saved-weight net-zero baseline, and reset the actual scale timer. Fresh grams, verified preparation, and an actually reset timer are required before the selected detector can arm. Adopting current net weight during dose editing does not establish tare provenance. A completed or interrupted brew requires new explicit preparation/reset; selection alone never fabricates a ready baseline.

Manual Start retains Auto selection and, after ACK/readback, waits for a real qualifying weight rise before any automatic end detection. Selecting Auto while a timer already runs attaches the same waiting-for-flow gate without sending another start. Manual Pause suspends detection while retaining selection; resume preserves previously observed-flow history. Reset/tare clears the detector, and new ready-zero/reset preparation permits the next brew. Choosing Off cancels detection and queued automatic controls while leaving a running manual timer alone.

A rise of at least 0.3 g across three samples spanning 0.3 seconds qualifies flow. Abrupt cup placement/removal is preparation, not first drops. Espresso pauses after at least 10 seconds of qualified flow, at least 2 g peak yield, and the fixed five-second quiet interval, or sustained removal. Pour-over keeps timing through bloom/pour gaps and uses a sustained loss of at least max(10 g, 10% of peak), across three samples spanning 0.4 seconds, as its removal heuristic. This is not object recognition. Automatic commands emit once and require ACK plus correlated timer readback. Disconnect, background, unit changes, stale/invalid data, and faults cancel detection and stale queued controls, with authorization checked before write. Transmitted writes finish without retry and never replay. The app controls the scale timer, never a pump. No undocumented auto-off timeout is implemented.

Ounce weight uses counts ÷100 as an **engineering inference, not physical verification**. The published 0.01 flow step does not establish the weight divisor. Validate against a known reference before relying on ounces.

## Build and tests

Run these commands from this app folder.

```sh
swift test --package-path ScaleCore

xcodebuild -project DotRemote.xcodeproj -scheme DotRemote \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath work/ios-build CODE_SIGNING_ALLOWED=NO build
```

The local ScaleCore package has Swift Testing coverage for real device captures, signed numbers, packet fragmentation/coalescing, CRCs, malformed lengths/ranges, allowed commands, acknowledgement correlation, gram conversion, overloads, stale data, dose stability/capture, tare prerequisites, ratio continuity, settings validation/write frames, unit display gating, automatic-brew modes/thresholds, correlated ACK/readback, and interruption/baseline invalidation. It does not import SwiftUI or CoreBluetooth.

`generate_project.py` creates the checked-in Xcode project without XcodeGen, CocoaPods, or any other project generator dependency. Team, bundle identifier and version are constants in that script. Change them there, then run it again.

## Development preview

Build the native Mac development preview from this app folder.

```sh
xcodebuild -project DotRemote.xcodeproj -scheme DotRemote \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath work/mac-preview CODE_SIGNING_ALLOWED=NO build

open -n work/mac-preview/Build/Products/Debug/DotRemote.app --args --preview --ratio
```

Debug-only `--preview` uses simulated data, visibly labeled in the screen, and does not initialize Bluetooth. `--ratio` seeds an 18 g / 1:2 recipe; `--large-text` selects accessibility-sized text. The app follows system appearance. Debug-only simulated previews accept `--light` or `--dark`; production has no appearance override. Release builds cannot enter preview through those flags. A Mac preview is not an iPhone screenshot or proof of iPhone BLE operation.

## Size and privacy

The unsigned arm64 iPhone Release app bundle contained **1,109,486 bytes (1.109 MB)** of files with an earlier sage-theme/inline-ratio build. This is an engineering footprint measurement, not an App Store download/install estimate. Rebuilds and signing can change it. [Apple recommends an app-thinning size report or App Store Connect](https://developer.apple.com/documentation/xcode/reducing-your-app-s-size) for distribution measurements.

The app stores selected peripheral identity, automatic-connection preference, app auto-enable/mode preferences, and named saved-weight JSON in its own UserDefaults. Dose and the applied vessel offset are in memory for this session; the offset is not restored on launch. It does not record shots or raw BLE sessions to disk, make network requests, or transmit measurements. Its privacy manifest declares UserDefaults access for app-owned preferences and monotonic-clock access for stale-reading checks and protocol timeouts. The Bluetooth background mode keeps an existing scale connection alive while the Live Activity is showing.

## Not yet verified on a physical scale

Name and unit writes, automatic timing thresholds, saved cup weights, ounce calibration, VoiceOver, keyboard use and landscape have only been checked in tests or with simulated readings. Ounce conversion is an engineering inference.

## License

[MIT](LICENSE)
