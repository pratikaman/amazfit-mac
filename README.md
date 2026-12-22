<p align="center">
  <img src="Resources/AppIcon-1024.png" width="128" height="128" alt="Amazfit for Mac Icon" />
</p>

# Amazfit for Mac

A native **SwiftUI macOS app** for connecting directly to **Amazfit / Zepp OS** smartwatches over Bluetooth Low Energy — with no official Mac app required.

Tested live on **Amazfit GTR 4 New** (Firmware `2.0.1.1`).

---

## Features

### Works without an Auth Key
- Auto-scan & connect over CoreBluetooth (`FEE0` / Huami vendor `0x0157`)
- **Battery** (`180F / 2A19`) read + live notifications
- **Device Information** (`180A`): serial, hardware/firmware revisions, System ID, decoded PnP ID
- **Watch Clock & Drift** (`FEE0 / 2A2B`) vs Mac clock
- **Signal Strength (RSSI)** polling, local history charts & CSV export
- **GATT Service Explorer**: inspect every service and characteristic with manual Read / Notify controls

### Unlocked with your Zepp Auth Key (`ECDH-B163 + AES-128-ECB`)
- **Authenticated Zepp OS V2 session** (`0x0082`) with full chunked transfer (`00000016` / `00000017`) and automatic **service discovery** (`0x0000`)
- **Steps & Realtime Step Streaming** (`0x0016`) with hourly and 14-day trend charts
- **All-Day Activity & Sleep Breakdown** (`0x01` 8-byte extended samples)
- **Live Heart Rate & All-Day HR Curve** (`0x001D` + `180D / 2A37`, Start / Stop / One-Shot measurement)
- **Resting Heart Rate** (`0x3A`)
- **Blood Oxygen (SpO₂)** (`0x25`)
- **Stress** (`0x13`)
- **PAI Score** (`0x0D`) with Low / Moderate / High breakdown
- **HRV** (`0x49`) & **Sleep Sessions** (`0x48`) when supported by watch firmware
- **Workouts & GPX Export** (`0x05` summary + `0x06` ASN.1 BER TLV details): GPS route preview with MapKit, HR/lap breakdown, and **GPX 1.1** export (with elevation & HR extensions)
- **Weather & Watch Location Push** (`0x000E`): free city search & live weather preview via Open-Meteo, plus pushing the location straight to your watch
- **Detailed Battery** (`0x0029`) including charging state
- **Watch Alarms Manager** (`0x000F`): read, toggle, create, and delete alarms
- **Find My Watch** (`0x001A`) ring/vibrate toggle & **Time Sync** (`0x0047` / `2A2B`)
- **Non-destructive sync:** always sends **ACK `0x09`** so all data remains on your watch for the official Zepp app
- **Menu Bar Extra** with live battery %, steps, HR, and quick Sync / Find controls

---

## Requirements

- macOS 14.0+ (Sonoma or newer)
- Swift 5.9+ (Xcode or Xcode Command Line Tools)
- An Amazfit / Zepp OS watch (tested on GTR 4 New)
- Your watch's **32-character hex BLE Auth Key** (never committed to this repo)

---

## Quick Start

### 1. Build & Launch

```bash
chmod +x build_app.sh
./build_app.sh debug
open AmazfitMac.app
```

When macOS prompts for **Bluetooth** permission, click **Allow**.

> **Tip:** On iPhone, turn Bluetooth off in **Settings → Bluetooth** (not just Control Center) so the watch becomes connectable to your Mac.

### 2. Get Your Watch's Auth Key

**Option A — Browser Console (works with Google / Apple Sign-In):**
1. Sign into [watchface.zepp.com](https://watchface.zepp.com) with the same account as your Zepp app.
2. Open DevTools Console (`Cmd + Option + I` in Chrome, `Cmd + Option + C` in Safari).
3. Copy and run [tools/get_auth_key.js](tools/get_auth_key.js) (e.g. `pbcopy < tools/get_auth_key.js`).
4. Copy the printed `AUTH_KEY`.

**Option B — `huami-token` (email + password Zepp accounts):**
See [argrento/huami-token](https://codeberg.org/argrento/huami-token) and run:
```bash
huami-token --method amazfit --email YOUR_EMAIL --bt_keys
```

### 3. Add Your Key (Stored Securely in macOS Keychain)

Either:
- Paste it inside the app under **Auth & Services → Save to Keychain**, **or**
- Save it locally at `~/.config/amazfit-mac/auth_key` (mode `600`) — the app imports it into Keychain automatically on launch:

```bash
mkdir -p ~/.config/amazfit-mac && chmod 700 ~/.config/amazfit-mac
read -s -p "Auth key: " K && echo && printf '%s\n' "$K" > ~/.config/amazfit-mac/auth_key && chmod 600 ~/.config/amazfit-mac/auth_key
```

---

## Privacy & Security

- Your BLE auth key is stored **only** in your **macOS Keychain** (`com.pratikaman.amazfit-mac`) — never uploaded anywhere.
- All synced telemetry and health history stay local in:
  - `~/Library/Application Support/AmazfitMac/telemetry.json`
  - `~/Library/Application Support/AmazfitMac/health_data.json`
- Never commit `auth_key`, CSV exports, or local JSON archives. They are excluded via `.gitignore`.

---

## Acknowledgements

Protocol framing, chunked transfer, and authentication flow are informed by the open-source reverse-engineering work of:
- [Gadgetbridge](https://gadgetbridge.org/) (`ZeppOs*` / `Huami2021*` protocol documentation)
- [tiny-ECDH-c](https://github.com/kokke/tiny-ECDH-c) (NIST B-163 curve math)
- [huami-token](https://codeberg.org/argrento/huami-token)

---

## License

MIT — see [LICENSE](LICENSE).
