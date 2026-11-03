# eWeLink v5.29.1 Decompilation & Flutter Clean Architecture Switch Provisioner

**Complete Protocol Decompilation of `ewelink-5-29-1.apk` (`com.coolkit` v5.29.1) + Idiomatic Dart 3 / Flutter Clean Architecture Application for Multi-Mode Smart Switch Provisioning & Local LAN Control (`PSC-B67-GL` / `sonof wifi` UIID 32)**

[![Flutter](https://img.shields.io/badge/Flutter-Dart%203-02569B?logo=flutter)](https://flutter.dev)
[![Architecture](https://img.shields.io/badge/Architecture-Clean%20Architecture-purple)](#clean-architecture-structure)
[![Protocols](https://img.shields.io/badge/Pairing-BLE%20%7C%20ESP--Touch%20%7C%20SoftAP%20%7C%20SoundWave%20%7C%20QR%2FNFC-teal)](#supported-provisioning-mechanisms)
[![LAN Crypto](https://img.shields.io/badge/LAN%20Zeroconf-AES--128--CBC%20%2B%20MD5-orange)](#post-provisioning-local-lan-control-zeroconf)

---

## Overview

This repository contains two deliverables derived from static analysis of `ewelink-5-29-1.apk` (`SHA-256: c5af7a4a59d87ffb3f792bfb3589a901e13f24b069893255f4a70b3d1f9553a9`) and engineered for 100% wire-level compatibility with the `sonof wifi` smart switch firmware (`PSC-B67-GL`, `DEVICE_ID = 1000ae6123`, UIID `32`):

1. **Reverse-Engineering & Protocol Documentation (`reverse-engineering/`)**:
   - [`01_apk_architecture_and_manifest.md`](reverse-engineering/01_apk_architecture_and_manifest.md) — 3-tier hybrid architecture (`7` DEX shards with `62,445` classes, React Native **Hermes Bytecode v84** `assets/index.android.bundle`, `102` `armeabi-v7a` `.so` libraries, and `52` manifest permissions).
   - [`02_dex_and_hermes_provisioning_modules.md`](reverse-engineering/02_dex_and_hermes_provisioning_modules.md) — Decompiled inventory of `fusePairMode`, `BLEPairModule`, `BLEReactModule`, `MEspTouchManager`, `MultiMEspTouchManager` (`Esptouch v0.3.4.6`), `ApManager`, `IotVoicePairMode`, `CKNFC`, `MatterModule`, and `RNReactNativeCkMdnsModule`.
   - [`03_provisioning_protocols_and_frames.md`](reverse-engineering/03_provisioning_protocols_and_frames.md) — Exact wire payloads for BLE GATT, ESP-Touch / AirKiss UDP length encoding, SoftAP `10.10.7.1:80` (`GET /device` & `POST /ap`), SoundWave FSK WAV synthesis, and Matter `MT:...` Base-38 payloads.
   - [`04_lan_zeroconf_and_crypto.md`](reverse-engineering/04_lan_zeroconf_and_crypto.md) — `_ewelink._tcp.local.` mDNS TXT record layout, `MD5(deviceKey)` + `AES-128-CBC` PKCS#7 cryptography, and all `64` `/zeroconf/*` endpoints extracted from Hermes v84.
   - [`05_ui_design_and_assets.md`](reverse-engineering/05_ui_design_and_assets.md) — Decoded `resources.arsc` (`6,756` shortened resource mappings), Hermes v84 `StyleSheet` Light/Dark color tokens (`#498FFF`, `#2DADFE`, `#F6F7FB`, `#FFFFFF`, `#61B334`, `#EF961D`, `#F1524B`), `RVa.ttf` (`roboto_medium_numbers`) font, EN/ES localization dictionaries (`QC1.json` & `C71.json`), `70` extracted UI assets (`69` PNG/GIF + `1` TTF), and all `27` screen files (`32` distinct views).

2. **Flutter (Dart 3) Clean Architecture Mobile App (`lib/`)**:
   - Full mobile provisioning and local LAN switch controller implementing every onboarding workflow needed to pair and operate `sonof wifi` (`ESP32` & `ESP8266`), `Relay_Wifi_Esp32`, and hybrid IoT nodes.

---

## Supported Provisioning Mechanisms

| Mode | APK Counterpart | Wire Protocol Implemented in `lib/infrastructure/` | Compatibility with `sonof wifi` |
|---|---|---|---|
| **Quick Pairing (Fused)** | `fusePairMode` | Simultaneous **BLE GATT** scan/write + **ESP-Touch v0.3.4.6 / AirKiss** UDP broadcast + **mDNS** verification, with guided `FastToCompatible` SoftAP fallback | **Stage 1** (`1st` 5s button hold — `2 short blinks + pause`) on both ESP32 (BLE + SmartConfig) & ESP8266 (SmartConfig) |
| **Compatible Mode (SoftAP)** | `CompatiblePair` (`ApManager`) | Connects to `ITEAD-<deviceId>` (`12345678`), calls `GET http://10.10.7.1/device`, sends `POST http://10.10.7.1/ap` with `{ssid, password, devicekey, apikey, serverName, port}`, and restores home Wi-Fi | **Stage 2** (`2nd` 5s button hold — `continuous rapid blink`, `ITEAD-1000ae6123` on `10.10.7.1:80`) |
| **BLE GATT Direct** | `BLEPairModule` / `BLEReactModule` | Supports `4fafc201-1fb5-459e-8fcc-c5c9c331914b` (`CHAR_UUID = ...26a8`, `CHAR_TX_UUID = ...26a9`) + CoolKit `0000BBB0`/`0000BBB1` & `0xFE07` | Reads `CHAR_TX_UUID` identity JSON (`PSC-B67-GL` v`3.7.1`) and writes Wi-Fi + `deviceKey` |
| **ESP-Touch / AirKiss** | `MEspTouchManager` / `MultiMEspTouchManager` | Pure-Dart `RawDatagramSocket` sending `[515, 514, 513, 512]` guide codes, CRC-8 (`0x8C`) 9-bit datum triplets (`:7001`), AirKiss frames (`:10000`), and `:18266` 11-byte ACK listener | Works natively with `WiFi.beginSmartConfig()` |
| **SoundWave Acoustic** | `IotVoicePairMode` | Synthesizes `44.1 kHz` 16-bit mono PCM WAV 16-ARY FSK (`17.6–19.85 kHz`, Hanning-windowed, `CRC-16/XMODEM`) | Supported for acoustic/voice-capable hubs & relays |
| **QR / NFC (`CKNFC`) / Matter** | `ScanQrCodeMode` / `CKNFC` / `matterMode` | Parses `PSC-B67-GL` JSON QR labels, `add-ap-device?ssid=ITEAD-...` URLs, `CKNFC` NDEF tags, `WIFI:S:...` QR codes, and 88-bit Matter `MT:...` Base-38 setup payloads | Pre-populates `ITEAD-<id>`, `deviceKey`, and Wi-Fi credentials directly into the wizard |

---

## Post-Provisioning Local LAN Control (`/zeroconf/*`)

During BLE GATT or SoftAP onboarding, the app generates a cryptographically random UUID v4 `deviceKey`, provisions it to the switch's NVS, and stores it locally inside `FlutterSecureStorage` (`EncryptedSharedPreferences` / `Keychain`). Once on the home 2.4 GHz network, the app discovers `_ewelink._tcp.local.` via mDNS and controls `:8081` using `MD5(deviceKey)` + `AES-128-CBC` PKCS#7:

- `POST /zeroconf/info` — Live relay state, firmware version, Wi-Fi RSSI, and CSE7766 power telemetry (`V`, `A`, `W`, `dayKwh`, `monthKwh`).
- `POST /zeroconf/switch` — Sub-20 ms local relay actuation (`on` / `off`).
- `POST /zeroconf/startup` — Power-on restore policy (`off`, `on`, `stay`).
- `POST /zeroconf/pulse` — Inching / auto-off pulse width (`500 ms .. 36,000,000 ms` in `500 ms` steps).
- `POST /zeroconf/sled` — GPIO13 Wi-Fi status LED (`on` / `off`).
- `POST /zeroconf/timers` — Up to `8` autonomous UTC timers (`once`, `repeat` cron, `duration`).
- `POST /zeroconf/wifi` — Local 2.4 GHz Wi-Fi credential rotation.
- `POST /zeroconf/ota_unlock` & `POST /zeroconf/ota_flash` — Verified local HTTP firmware update with mandatory 64-hex `SHA-256` digest check.

---

## Clean Architecture Structure

```text
Ewelink/
├── reverse-engineering/                 # Static analysis, wire specs & extracted UI design of ewelink-5-29-1.apk
├── assets/
│   ├── fonts/roboto_medium_numbers.ttf  # Extracted tabular numeric font (res/RVa.ttf)
│   └── images/{add_device,categories,fuse_pair,settings,shell,uiid32}/ # 69 verified PNG/GIF UI assets
├── lib/
│   ├── main.dart                        # Composition root (Light/Dark theme + ES/EN UiPreferencesScope)
│   ├── core/                            # Result<T>, AppFailure (redacted), Validators, MD5/AES-128-CBC, CRC8/16
│   ├── domain/                          # Pure Dart entities & repository interfaces (zero plugin imports)
│   ├── application/                     # Use cases (fusePairMode, SoftAP, SoundWave, LAN) & ChangeNotifiers
│   ├── infrastructure/                  # BLE GATT, ESP-Touch/AirKiss UDP, SoftAP HTTP, FSK WAV, QR/NFC/Matter, mDNS/Zeroconf, Secure Vault
│   └── presentation/                    # 27 screen files (32 views: 5-tab Shell, 13 Pairing views, 8 UIID 32 Detail/Settings views)
├── test/                                # Crypto, ESP-Touch/AirKiss framing, and Matter/QR parser unit tests
├── android/                             # AndroidManifest.xml + scoped network_security_config.xml
└── ios/                                 # Info.plist (_ewelink._tcp Bonjour, BLE, Local Network, NFC, Camera)
```

---

## Build & Run Instructions

Ensure the Flutter SDK (`>= 3.22` / Dart `>= 3.3.0`) is installed, then from `Ewelink/`:

```bash
# 1. Fetch dependencies (and generate any missing platform runner boilerplate if needed)
flutter create . --platforms=android,ios
flutter pub get

# 2. Run static analyzer & unit test suites
flutter analyze
flutter test

# 3. Run on a physical Android / iOS device (required for BLE GATT, Wi-Fi SoftAP, & UDP SmartConfig)
flutter run --release
```

#   I o T . A p p  
 