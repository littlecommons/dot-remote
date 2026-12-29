# Dot Remote — App Store listing (English, U.S.)

Prepared 2026-11-19. Nothing has been uploaded or submitted. Copy each block
into App Store Connect as is. Character counts were checked by script.

## Text fields

| Field | Limit | Count |
| --- | --- | --- |
| Name | 30 | 10 |
| Subtitle | 30 | 26 |
| Promotional text | 170 | 151 |
| Keywords | 100 | 98 |
| Description | 4000 | 1704 |
| What's New | 4000 | 120 |

**Name**

```text
Dot Remote
```

If "Dot Remote" is taken or Apple objects to it, earlier backup ideas were
Brewline, Gramline, Pour Signal and Quiet Brew (availability not checked).

**Subtitle**

```text
Weight, ratio & brew timer
```

**Promotional text** (can be changed any time without a new build)

```text
Live weight, flow and shot time from your DOT scale on one calm screen. Brew ratios, saved cup weights and automatic timing for espresso and pour-over.
```

**Keywords** (no words from the name; no brand names, per App Review 2.3.7)

```text
coffee,espresso,pourover,scale,bluetooth,barista,dose,yield,flow,grams,tare,filter,weigh,drip,shot
```

**Description**

```text
A calm, simple companion for your Timemore DOT coffee scale.

Dot Remote puts live weight, flow and shot time on one clear screen. Connect your scale over Bluetooth, tare your setup and brew, without menus getting in the way.

SEE YOUR RATIO AS YOU BREW
Tap the ratio under the weight and enter your coffee dose, or weigh it straight from the scale. The ratio updates live while you pour, and you can change the dose mid-shot without stopping the timer.

REMEMBER YOUR CUPS AND SERVERS
Save the empty weight of the cups, servers and drippers you use every day. Type a weight in or capture it from the scale, then apply it to see just the coffee.

TIME IT YOUR WAY
Start, pause and reset the scale's own timer from your phone. Or turn on Auto and choose Espresso or Pour-over: the timer starts when coffee begins to flow and stops when the shot ends or the dripper comes off.

MADE TO STAY OUT OF THE WAY
• Big, readable numbers in portrait and landscape
• Follows your iPhone's light or dark appearance
• Keeps the screen awake while connected
• Change the scale's name and units in Settings
• Shows the scale's battery level

PRIVATE BY DESIGN
No account, no ads, no analytics and no cloud. Your readings stay on your iPhone, and the app never sends them anywhere.

GOOD TO KNOW
• Requires a Timemore Black Mirror DOT scale (model TES017).
• Stays connected in the background while its Live Activity shows on your Lock Screen, and disconnects after 5 minutes without use. You can turn this off in Settings.
• Close other scale apps before connecting.
• Auto timing controls the scale's timer, not your coffee machine.

Dot Remote is an independent app. It is not affiliated with or endorsed by TIMEMORE.
```

**What's New** (not shown for a first version, keep for later)

```text
First release: live weight, flow and timer, brew ratios, saved cup weights, and automatic espresso and pour-over timing.
```

## URLs

The website is in the project's `docs/` folder (GitHub Pages, branch `main`,
folder `/docs`) of the public repo https://github.com/may-blackberryn/dot-remote.
Once Pages is turned on:

| Field | URL |
| --- | --- |
| Support URL (required) | https://may-blackberryn.github.io/dot-remote/support.html |
| Privacy Policy URL (required) | https://may-blackberryn.github.io/dot-remote/privacy.html |
| Marketing URL (optional) | https://may-blackberryn.github.io/dot-remote/ |

Support is handled through GitHub Issues on the public repo
(https://github.com/may-blackberryn/dot-remote/issues).

## App information

- **Primary category:** Food & Drink
- **Secondary category:** Utilities
- **Content rights:** No third-party content.
- **Bundle ID:** `com.matiasmoran.DotRemote` (team U2WQ5695SA, already in the project)
- **SKU:** any private text, e.g. `dotremote-ios`
- **Platforms:** version 1.0 is iPhone only. This branch also targets iPad, so the
  version that ships it needs iPad screenshots (13-inch), and iPad support
  cannot be removed again in a later update.
- **Version:** the project says **0.1.0** (build 1). Consider changing it to 1.0 in
  Xcode before archiving; App Store Connect shows this number to customers.
- **Price:** not decided; choose in Pricing and Availability.

## Age rating answers

Answer **None / No** to every question: violence, sexual content or nudity,
profanity or crude humor, horror/fear themes, alcohol, tobacco or drug use,
mature/suggestive themes, simulated gambling, contests, medical or treatment
information, health or wellness topics, unrestricted web access, user-generated
content, messaging or chat, advertising, parental controls, age assurance,
loot boxes. Expected result: **4+**.

## App Privacy ("nutrition label")

- **Do you or your third-party partners collect data from this app?** → **No, we do not collect data from this app.**
- Resulting label: **Data Not Collected**. Tracking: **No**.

Why this is accurate (checked in the code on 2026-11-19): the app has no network
code, no third-party libraries, no account, ads or analytics. Readings stay on
the phone. It only saves the remembered scale, Auto settings and saved cup
weights in its own local storage. Its privacy manifest declares no collected
data and no tracking.

## Export compliance (asked when you pick the build)

The app uses no encryption of its own (Bluetooth security is handled by iOS).
Answer **"None of the algorithms mentioned above"** / no non-exempt encryption.

## App Review information

- **Sign-in required:** No.
- **Contact:** your name, phone and email.
- **Notes** (paste):

```text
Dot Remote is an independent companion for the Timemore DOT (TES017) Bluetooth coffee scale. No account is required. Live readings and controls require the scale: turn it on, close other scale apps, tap the connect button and choose the scale. In the background the app stays connected only while its Live Activity is showing (this can be turned off in the app's settings) and releases the scale after 5 minutes without use, or 30 minutes while the timer runs. It never scans or reconnects from the background. Auto timing controls the scale's own timer, never a coffee machine. A short video of the app working with the scale is attached.
```

- **Attachment:** Apple usually asks for a demo video when hardware is needed.
  Record a 30–60 second screen recording on your iPhone with the scale connected
  and attach it (or upload it and link it in the notes).

## Screenshots

See [screenshots/README.md](screenshots/README.md).
