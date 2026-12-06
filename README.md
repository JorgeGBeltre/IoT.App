# IoT.App — Unified Cross-Platform Mobile Application (Flutter / Dart 3)

**Commercial Flutter 3 / Dart 3 Mobile Application in Clean Architecture with 2-Stage Multi-Transport Device Onboarding (BLE GATT, ESP-Touch SmartConfig, SoftAP, mDNS LAN, QR/NFC & Cellular IMEI), Offline-First `AES-128-CBC` Local LAN Control (`/zeroconf/*`), Real-Time SignalR Synchronization, Clustered GPS Fleet Map, and 3-Tier Liquid Crystal UI**

[![Flutter 3](https://img.shields.io/badge/Flutter-3.x-02569B)](https://flutter.dev/)
[![Dart 3](https://img.shields.io/badge/Dart-3.3%2B-0175C2)](https://dart.dev/)
[![Platforms](https://img.shields.io/badge/Platforms-Android%20%7C%20iOS-3DDC84)](#step-by-step-build--execution-instructions)
[![BLE GATT](https://img.shields.io/badge/Bluetooth-Multi--Schema%20BLE%20GATT-blueviolet)](#hardware-self-identification--ble-manufacturer-data-matrix)
[![LAN](https://img.shields.io/badge/LAN-mDNS%20%2B%20AES--128--CBC-teal)](#step-4-offline-first-local-lan-control-zeroconf)
[![Realtime](https://img.shields.io/badge/Realtime-SignalR-00A4EF)](#step-3-cloud-synchronization--capability-driven-control)
[![Architecture](https://img.shields.io/badge/Architecture-Clean%20Architecture-purple)](#architecture)

---

**IoT.App** (`iot_app` / `com.iotplatform.iot_app`) is the unified cross-platform mobile client of the **VESIS IoT Platform** for **Android** and **iOS**. Engineered in **Flutter 3 / Dart 3** following strict **Clean Architecture** boundaries (`Core`, `Domain`, `Application`, `Infrastructure`, `Presentation`), the app unifies smart-home / industrial relay control, field sensor provisioning, LPG tank monitoring, transit validator onboarding, and live vehicular GPS fleet tracking into a single commercial mobile experience.

It connects in real time to **[IoT.Api](https://github.com/JorgeGBeltre/IoT.Api)** (REST `/api/v1` + SignalR `/hubs/fleet` + embedded MQTT 5.0 broker) while maintaining direct **Offline-First Local LAN (`/zeroconf/*`)** actuation over Wi-Fi when internet connectivity is unavailable, and shares its **`IotAppPalette` Light/Dark tokens + 3-Tier Liquid Crystal** visual design system with **[IoT.Front](https://github.com/JorgeGBeltre/IoT.Front)**.

---

## Table of Contents

- [Platform Ecosystem](#platform-ecosystem)
- [Features](#features)
- [Compatible Devices & Hardware Identification Matrix](#compatible-devices--hardware-identification-matrix)
  - [Hardware Self-Identification & BLE Manufacturer Data Matrix](#hardware-self-identification--ble-manufacturer-data-matrix)
  - [Commercial Cellular GPS & Telematics Trackers](#commercial-cellular-gps--telematics-trackers)
- [Architecture](#architecture)
  - [Mobile Architecture & Data Flow](#mobile-architecture--data-flow)
  - [Layer Separation](#layer-separation)
  - [Directory Tree](#directory-tree)
- [Step-by-Step Onboarding, LAN & Cloud Synchronization Workflows](#step-by-step-onboarding-lan--cloud-synchronization-workflows)
  - [Step 1: Secure Authentication & Account-Namespaced Vault](#step-1-secure-authentication--account-namespaced-vault)
  - [Step 2: 11-State Standardized Device Onboarding](#step-2-11-state-standardized-device-onboarding)
  - [Step 3: Cloud Synchronization & Capability-Driven Control](#step-3-cloud-synchronization--capability-driven-control)
  - [Step 4: Offline-First Local LAN Control (`/zeroconf/*`)](#step-4-offline-first-local-lan-control-zeroconf)
  - [Step 5: Interactive Real-Time Fleet Map](#step-5-interactive-real-time-fleet-map)
- [Prerequisites & Mobile Permissions](#prerequisites--mobile-permissions)
- [Compile-Time Configuration (`--dart-define`)](#compile-time-configuration---dart-define)
- [Step-by-Step Build & Execution Instructions](#step-by-step-build--execution-instructions)
- [Static Analysis & Automated Testing](#static-analysis--automated-testing)
- [License](#license)
- [Contact](#contact)
- [Support](#support)

---

## Platform Ecosystem

| Component | Repository | Stack | Role |
|---|---|---|---|
| **Cross-Platform Mobile App** | **[IoT.App](https://github.com/JorgeGBeltre/IoT.App)** *(this repo)* | Flutter 3, Dart 3 (`Android` / `iOS`) | 2-stage Quick Pairing (`BLE GATT` + `SmartConfig` + `SoftAP` + `QR/NFC`), `AES-128-CBC` offline-first local LAN (`/zeroconf/*`) control, SignalR streaming, and mobile GPS fleet map |
| **Backend, Broker & Gateways** | **[IoT.Api](https://github.com/JorgeGBeltre/IoT.Api)** | .NET 8, PostgreSQL 16 + PostGIS 3.4, Redis 7, MQTTnet 5, SignalR | REST API (`/api/v1`), embedded MQTT 3.1.1/5.0 broker (`:1883`/`:8883`), multi-port TCP tracker gateways (`:5001..:5027`), RLS multi-tenancy, and signed chunked OTA |
| **Web Administration Console** | **[IoT.Front](https://github.com/JorgeGBeltre/IoT.Front)** | React 18, TypeScript, Vite 6, Zustand, Tailwind CSS v4, SignalR | Multi-tenant web operations console, Web Bluetooth / USB Serial onboarding, live PostGIS fleet maps & geofences, telemetry charts, and OTA rollouts |

---

## Features

| Feature | Description |
|---|---|
| **Clean Architecture** | Pure Dart 3 `Domain` entities and port contracts (`IProvisioningStrategy`), decoupled `Application` controllers/use cases, isolated `Infrastructure` hardware/network adapters, and localized `Presentation` screens |
| **Unified `IotAppPalette` + 3-Tier Liquid Crystal UI** | Coherent Light (`#F6F7FB`) and Dark (`#0D0D0D`) design tokens (`app_tokens.dart`) automatically synchronized with the phone's OS appearance (`ThemeMode.system`), `liquid_crystal_surface.dart` (`LiquidCrystalAmbientBackground`, `LiquidCrystalChrome`, `LiquidCrystalSheet`, `LiquidCrystalCard`, `LiquidCrystalPill`), scroll-safe zero per-card `BackdropFilter` rendering, and `MediaQuery.disableAnimationsOf` accessibility |
| **11-State `ProvisioningManager` Engine** | Standardized commercial onboarding flow (`Searching` → `Found` → `Connecting` → `Configuring Wi-Fi` → `Sending Credentials` → `Waiting Connection` → `Registering` → `Added` / `Failed` / `Timed Out` / `Already Bound`) across 6 hardware transports |
| **Multi-Schema BLE GATT Quick Pairing** | Automatic discovery and chunked JSON/characteristic framing across VESIS Smart Switch/Sensor/GPS GATT (`12345678-1234-1234-1234-123456789abc`), Transit Validator GATT (`4fafc201-1fb5-459e-8fcc-c5c9c331914b`), Queclink `GV50CG` GATT (`0xFFF0`), and Bluetooth SIG DIS (`0x180A`) |
| **7-Byte BLE Manufacturer Data & `adopt_only` Mode** | Decodes `0xFFFF` `'V','S'` BLE advertisements (`device_code = 0x01..0x06`, `config_state`, `credential_mode`, `account_bound`, `channel_count`) and supports 1-tap `adopt_only` account binding without overwriting existing Wi-Fi or auto-resolved cellular APN settings |
| **ESP-Touch SmartConfig, SoftAP, LAN, QR & NFC** | Broadcasts 2.4 GHz `ESP-Touch` frames (listening for UDP `:18266` ACKs), connects to Stage 2 SoftAP portals (`GET /device`, `POST /ap`), adopts mDNS/UDP LAN devices, scans QR/NFC tags, and claims cellular `IMEI` trackers |
| **Offline-First Encrypted Local LAN (`/zeroconf/*`)** | Discovers `_iot._tcp.local` mDNS and UDP `:48899` (`IOT_DISCOVER`) peers, verifies `lan_proof = SHA256(deviceKey:chipId:localIp)[0..31]`, and dispatches sub-50 ms `AES-128-CBC` (`PKCS#7`, `MD5(deviceKey)`) commands on `:8081` even when internet/cloud links are down |
| **Encrypted Account-Namespaced Vault** | Persists JWT tokens, refresh tokens, and per-device LAN `deviceKey` secrets inside `FlutterSecureStorage` (`EncryptedSharedPreferences` on Android / `Keychain` on iOS) strictly partitioned by authenticated `userId` / `tenantId` |
| **Real-Time SignalR Fleet & Switch Sync** | `FleetSignalRService` streams live `DevicePositionUpdated`, `TelemetryReceived`, `DeviceStatusChanged`, and correlated `CommandAckReceived` updates from **[IoT.Api](https://github.com/JorgeGBeltre/IoT.Api)** |
| **Clustered Interactive Fleet Map (`FleetMapScreen`)** | Zoom-adaptive spatial marker clustering, category/connectivity filters, live speed/heading telemetry bottom sheets, and Mapbox / OpenStreetMap tile rendering |
| **Capability-Driven Device Control** | Dedicated tactile `1..4` channel switch controls (`SwitchDetailScreen`), `StartupMode` (`Off`/`On`/`Stay`), `Pulse` inching (`500 ms` steps), `8` UTC timers (`Once`/`Repeat`/`Duration`), `CSE7766` power gauges (`W`/`V`/`A`/`kWh`), 2D EKF LPG tank metrics, and vehicle immobilizer controls |
| **Bilingual Commercial UX (EN Default / ES)** | Full English (`EN`, default) and Spanish (`ES`) localization (`app_strings.dart`, `presentation_labels.dart`) presenting clean commercial terminology with zero raw firmware/protocol leaks |

---

## Compatible Devices & Hardware Identification Matrix

### Hardware Self-Identification & BLE Manufacturer Data Matrix

**IoT.App** automatically identifies nearby VESIS hardware via 7-byte BLE Manufacturer Specific Data (`Company ID 0xFFFF`, header `'V','S'`), BLE advertising prefixes, GATT service UUIDs, SoftAP SSIDs, and local `:8081/zeroconf/*` discovery:

| Device Project | Hardware | BLE Code | BLE Name / GATT Service | Stage 2 SoftAP SSID | Supported Mobile App Capabilities |
|---|---|---|---|---|---|
| **[Relay-Wifi (`Relay_Wifi_Esp32`)](https://github.com/JorgeGBeltre/Relay_Wifi_Esp32)** | ESP32 / ESP32-S3 (`1..4` CH Smart Switch) | `0x01` (`relay_wifi`) | `VESIS-<ChipID>` / `12345678-...9abc` | `VESIS-<ChipID>` | BLE + SmartConfig + SoftAP + LAN onboarding, cloud & offline `AES-128-CBC` LAN `1..4` CH control, `StartupMode`, `Pulse`, 8 UTC timers, SLED, and unlink |
| **Smart Wi-Fi Power-Metering Switch (`PSC-B67-GL` + VESIS)** | ESP32 / ESP8266 + `CSE7766` | `0x01` | `VESIS-<ChipID>` / BLE + mDNS | `VESIS-<ChipID>` / Compatible AP | Cloud & LAN relay control, `StartupMode`, `Pulse`, timers, and real-time `V`, `A`, `W`, `kWh` energy metering |
| **[VESIS GPS-ESP32 (`GPS-ESP32`)](https://github.com/JorgeGBeltre/GPS-ESP32)** | ESP32 + SIM7000G + NEO-6M/8M + MPU6050 + Relay | `0x02` (`gps_esp32`) | `GPS-<ChipID>` / `12345678-...9abc` | `GPS-<ChipID>` | BLE Wi-Fi + cellular APN (`adopt_only` supported) + SoftAP onboarding, live `FleetMapScreen` tracking, LBS fallback, crash alerts, and immobilizer relay |
| **[GPS Accident Detection System (`GPS`)](https://github.com/JorgeGBeltre/GPS)** | ESP8266 + SIM800L + NEO-6M + MPU6050 | `0x03` (`gps_esp8266`) | SoftAP HTTP (`GET /device`, `POST /ap`) | `GPS-ESP8266-<ChipID>` | SoftAP Wi-Fi + broker onboarding, live GPS + SIM800L LBS tracking, impact/rollover alerts, and remote commands |
| **[LPG IoT Measurement System (`GLP_Presure`)](https://github.com/JorgeGBeltre/GLP_Presure)** | ESP32-S3 + SIM7600 + Ultrasonic + Pt1000 + Pressure | `0x04` (`glp_pressure`) | `GLP-<DeviceID>` / `12345678-...9abc` | `GLP-CONFIG-<DeviceID>` | BLE + SmartConfig + SoftAP + LAN onboarding, tank radius/length calibration, live 2D EKF level, `15 °C` liters, autonomy days, and tamper alerts |
| **[Toour IoT (`Toour_IoT`)](https://github.com/ProjectToour/Toour_IoT)** | ESP32 + W5500 + SIM7670C 4G + PN532 NFC + GNSS | `0x05` (`toour_iot`) | `TOOUR-<ChipID>` / `4fafc201-...914b` | `TOOUR-<ChipID>` | BLE + SmartConfig + SoftAP onboarding (including `transport_code`, `driver_dni`, `placa`, `modelo`, `marca`), live transit fleet map, and diagnostics |
| **Fligo IoT (`FligoV0.0.1`)** | ESP32 + W5500 + SIM7670C 4G + NFC/QR + GNSS | `0x06` (`fligo_iot`) | `FLIGO-<ChipID>` / `4fafc201-...914b` | `FLIGO-<ChipID>` | BLE + SmartConfig + SoftAP onboarding with vehicle/driver metadata, live GNSS + LBS map tracking, and alarm monitoring |
| **Queclink GV50CG Clean Architecture (`GPS_GV50CG`)** | ESP32 / ASR1603 (`@Track v3.03`) | `@Track` / BLE | `GV50CG-<Name>` / Service `0xFFF0` | `GV50CG-<ChipID>` | BLE `0xFFF0` + SoftAP + LAN `/zeroconf/*` + IMEI claim, live fleet map, ignition/VIN voltage, and speed-safe immobilizer (`OUT`) |
| **Embedded SDKs: [ESP32_MQTTv5](https://github.com/JorgeGBeltre/ESP32_MQTTv5) (`v1.0.10`), [MQTTOTAv5](https://github.com/JorgeGBeltre/MQTTOTAv5) (`v1.0.6`), [MQTTOTA](https://github.com/JorgeGBeltre/MQTTOTA) (`v1.2.3`)** | Custom ESP32 / ESP8266 Nodes | Custom / `mqtt-v5-json` | BLE / SoftAP / QR / Manual Claim | Custom SoftAP | Cloud claiming, live SignalR sensor cards, and remote command execution via **[IoT.Api](https://github.com/JorgeGBeltre/IoT.Api)** |

### Commercial Cellular GPS & Telematics Trackers

Claim and track commercial cellular GPS hardware directly from **Add Device → Link by Device Code / IMEI** (ingested via **[IoT.Api](https://github.com/JorgeGBeltre/IoT.Api)** TCP gateways):
- **Queclink (`:5027`)**: `GV50CG`, `GV55`, `GV55W`, `GV300`, `GV300W`, `GL300`, `Garmin-FMI`
- **SEEWORLD / Concox / Benway / X3Tech (`:5023`)**: `R12L-F`, `R11`, `GT06N`, `TR06`, `BW02`, `BW08`, `BW09`, `ET300`, `NT20`
- **Mictrack (`:5024`)**: `M558G-V2`
- **Coban (`:5013`)**: `TK103`, `TK303G`
- **iStartek (`:5001`)**: `VT100`, `VT100-L`, `VT200`, `VT200-L`, `VT900`, `PT60`
- **Jointech (`:5002`)**: `JT701D`

---

## Architecture

### Mobile Architecture & Data Flow

```mermaid
flowchart TD
    subgraph Presentation["Presentation Layer (lib/presentation)"]
        THEME["IotAppPalette + AppTheme + LiquidCrystalSurface\n(Light / Dark 3-Tier Visual System)"]
        SCREENS["Home, AddDevice (11-State Wizard), SwitchDetail,\nPlatformDeviceDetail, FleetMap, Settings"]
    end

    subgraph Application["Application Layer (lib/application)"]
        CTRL["AuthController, PlatformFleetController,\nSwitchFleetController, ProvisioningSessionController"]
        UC["Use Cases & Diagnostics"]
    end

    subgraph Domain["Domain Layer (lib/domain & lib/core)"]
        ENT["Entities: UserSession, PlatformDevice,\nSwitchDevice, ProvisioningState"]
        PORTS["Ports & Repositories:\nIProvisioningStrategy, IDeviceVault, IIotApiRepository"]
    end

    subgraph Infrastructure["Infrastructure Layer (lib/infrastructure)"]
        API["IotApiClient (REST /api/v1 + Auto Refresh)\n& FleetSignalRService (/hubs/fleet)"]
        PM["ProvisioningManager\n(BLE, SoftAP, SmartConfig, LAN, QR/NFC, Manual Claim)"]
        LAN["MdnsZeroconfLanAdapter\n(mDNS _iot._tcp + UDP :48899 + AES-128-CBC :8081)"]
        VAULT["SecureDeviceVaultAdapter\n(FlutterSecureStorage Account-Namespaced)"]
    end

    SCREENS --> THEME
    SCREENS <--> CTRL
    CTRL --> UC
    CTRL --> ENT
    UC --> PORTS
    API -. implements .-> PORTS
    PM -. implements .-> PORTS
    LAN -. implements .-> PORTS
    VAULT -. implements .-> PORTS
```

### Layer Separation

1. **`lib/core/`**:
   - Cross-cutting primitives with zero UI or SDK coupling: `Result<T>` monad, typed `AppFailure` hierarchy, input/network validators, and pure Dart `AES-128-CBC` (`PKCS#7`), `MD5`, and `SHA-256` cryptographic utilities matching firmware `CryptoUtils`.
2. **`lib/domain/`**:
   - Pure business entities (`UserSession`, `PlatformDevice`, `SwitchDevice`, `ScheduledTimer`, `ProvisioningStep`) and abstract port interfaces (`IProvisioningStrategy`, repository contracts).
3. **`lib/application/`**:
   - State controllers (`AuthController`, `PlatformFleetController`, `SwitchFleetController`, `ProvisioningSessionController`), LAN-vs-Cloud command routing use cases, and pairing diagnostics.
4. **`lib/infrastructure/`**:
   - Concrete adapters: `IotApiClient` (REST `/api/v1` with automatic `401` refresh-token rotation), `FleetSignalRService` (WebSocket `/hubs/fleet`), `ProvisioningManager`, `BleGattProvisioningAdapter` (`flutter_blue_plus`), `CompatibleSoftApHttpAdapter`, `EsptouchSmartConfigAdapter`, `MdnsZeroconfLanAdapter` (`multicast_dns` + `:8081`), QR/NFC onboarding scanners (`mobile_scanner`, `nfc_manager`), and `SecureDeviceVaultAdapter` (`flutter_secure_storage`).
5. **`lib/presentation/`**:
   - Unified `IotAppPalette` tokens (`app_tokens.dart`), `AppTheme` (`app_theme.dart`), `LiquidCrystalSurface` (`liquid_crystal_surface.dart`), bilingual strings (`app_strings.dart`, `presentation_labels.dart`), and responsive screens (`screens/`).

### Directory Tree

```text
IoT.App/
├── pubspec.yaml                          # Dart 3 / Flutter dependencies & bundled assets
├── analysis_options.yaml                 # Strict flutter_lints static analysis rules
├── README.md
├── android/                              # Android Gradle (com.iotplatform.iot_app) & BLE/Wi-Fi/NFC permissions
├── ios/                                  # iOS Runner project & Info.plist usage descriptions
├── assets/
│   ├── fonts/
│   │   └── roboto_medium_numbers.ttf     # Tabular numeric font for live gauges & timers
│   └── images/                           # Category, pairing, shell & switch vector/raster assets
├── lib/
│   ├── main.dart                         # Composition root wiring Auth, Fleet, SignalR & ProvisioningManager
│   ├── core/
│   │   ├── crypto/                       # AES-128-CBC PKCS#7, MD5(deviceKey) & SHA-256 proof helpers
│   │   ├── errors/                       # Typed AppFailure definitions
│   │   ├── result/                       # Functional Result<T> wrapper
│   │   └── validators/                   # Credentials, SSID, APN, URL & IMEI validators
│   ├── domain/
│   │   ├── entities/                     # UserSession, PlatformDevice, SwitchDevice, ScheduledTimer
│   │   ├── ports/                        # IProvisioningStrategy & hardware transport abstractions
│   │   └── repositories/                 # Cloud & local vault repository interfaces
│   ├── application/
│   │   ├── controllers/                  # Auth, PlatformFleet, SwitchFleet & ProvisioningSession controllers
│   │   ├── diagnostics/                  # Onboarding & connectivity troubleshooting engine
│   │   └── use_cases/                    # Claim, toggle, timer sync & unlink use cases
│   ├── infrastructure/
│   │   ├── acoustic/                     # Audio feedback adapter
│   │   ├── api/                          # IotApiClient (REST v1 + token refresh)
│   │   ├── ble/                          # Multi-schema BLE GATT scanner & frame/char writer
│   │   ├── lan/                          # mDNS + UDP :48899 + HTTP :8081 AES-128-CBC adapter
│   │   ├── onboarding/                   # QR & NFC tag parsers
│   │   ├── provisioning/                 # 11-state ProvisioningManager & strategy implementations
│   │   ├── realtime/                     # FleetSignalRService (/hubs/fleet)
│   │   ├── smartconfig/                  # ESP-Touch 2.4 GHz broadcast & UDP :18266 ACK listener
│   │   ├── softap/                       # Stage 2 SoftAP HTTP (GET /device, POST /ap) adapter
│   │   ├── storage/                      # Account-namespaced FlutterSecureStorage vault
│   │   └── wifi/                         # Wi-Fi SSID & network info inspector
│   └── presentation/
│       ├── l10n/                         # EN (default) / ES commercial localization & PresentationLabels
│       ├── screens/                      # Auth, Home, Onboarding, SwitchDetail, PlatformDeviceDetail, FleetMap, Settings
│       ├── theme/                        # IotAppPalette & Light/Dark Material 3 theme
│       └── widgets/                      # LiquidCrystalSurface, tactile buttons, gauges & cards
└── test/                                 # 40+ unit, widget, theme & provisioning integration tests
```

---

## Step-by-Step Onboarding, LAN & Cloud Synchronization Workflows

### Step 1: Secure Authentication & Account-Namespaced Vault
1. Sign in (`POST /api/v1/auth/login`) or register (`POST /api/v1/auth/register`) against **[IoT.Api](https://github.com/JorgeGBeltre/IoT.Api)**.
2. `SecureDeviceVaultAdapter` stores the session JWT, rotating refresh token, and cached device keys inside encrypted OS storage (`EncryptedSharedPreferences` / `Keychain`) isolated under the active account keyspace so switching accounts never leaks cached LAN devices.

### Step 2: 11-State Standardized Device Onboarding
Tap **Add Device (`+`)** to launch `ProvisioningSessionController`, which drives all onboarding strategies through the unified 11-state lifecycle:
1. **Quick Proximity Pairing (`BleProvisioningStrategy`)**:
   - Put the ESP32 device into Stage 1 Quick Pairing (`5.0 s` button hold → double-blink LED).
   - The app scans `0xFFFF` `'V','S'` manufacturer advertisements and GATT services, reads the live JSON self-identification frame (`device_family`, `credential_mode`, `device_key`), requests a claim bundle from **[IoT.Api](https://github.com/JorgeGBeltre/IoT.Api)**, injects Wi-Fi/APN + broker + `bind_token` (or skips network credentials automatically when `credential_mode == "adopt_only"`), waits for `"OK"` BLE notification, and completes `POST /api/v1/devices/claim`.
2. **Wi-Fi Access Point Mode (`SoftApProvisioningStrategy`)**:
   - Trigger Stage 2 SoftAP (`2nd 5.0 s` button hold on ESP32 or initial boot on ESP8266 → fast `5 Hz` blink).
   - Connect to `VESIS-*`, `GPS-*`, `GLP-CONFIG-*`, `TOOUR-*`, `FLIGO-*`, or `GV50CG-*`, query `GET /device`, submit `POST /ap`, return to the home network, and claim the device in the cloud.
3. **Wireless Network Broadcast (`SmartConfigProvisioningStrategy`)**:
   - Broadcasts encrypted 2.4 GHz `ESP-Touch` packets to listening devices and captures UDP `:18266` confirmation frames (`chip_id`, `ip`, `port: 8081`).
4. **Local Network Discovery (`LanSyncProvisioningStrategy`)**:
   - Discovers unbound devices already on the local Wi-Fi via mDNS (`_iot._tcp.local`) or UDP `:48899` (`IOT_DISCOVER`) and adopts them into the user's cloud account.
5. **QR / NFC & Device Code Claim (`ManualClaimProvisioningStrategy`)**:
   - Scans hardware QR labels / NFC tags or registers cellular trackers directly by `IMEI` / claim code.

### Step 3: Cloud Synchronization & Capability-Driven Control
1. Once paired, `PlatformFleetController` loads the device inventory (`GET /api/v1/devices`) and attaches `FleetSignalRService` (`/hubs/fleet`).
2. Tapping a device opens its capability-matched detail screen:
   - **Smart Switches (`SwitchDetailScreen`)**: Tactile `1..4` channel toggle stage, `StartupMode` (`Off`, `On`, `Stay`), `Pulse` auto-off width, `8` UTC timers, status LED (`SLED`) toggle, and live `CSE7766` power gauges (`W`, `V`, `A`, `kWh`).
   - **LPG Tank & Industrial Sensors (`PlatformDeviceDetailScreen`)**: 2D EKF liquid level, `15 °C` compensated liters, mass, pressure/temperature health, and remaining autonomy days.
   - **GPS & Transit Units**: Live coordinates, speed, ignition, LBS fallback indicator, immobilizer relay control, space assignment (`PATCH /api/v1/devices/{id}`), and authoritative cryptographic unlinking (`DELETE /api/v1/devices/{id}`).

### Step 4: Offline-First Local LAN Control (`/zeroconf/*`)
1. `MdnsZeroconfLanAdapter` continuously tracks reachable devices on the same Wi-Fi subnet (`:8081`) and validates `lan_proof = SHA256(deviceKey:chipId:localIp)[0..31]`.
2. When a switch is reachable on LAN, `SwitchFleetController` can execute `/zeroconf/switch`, `/zeroconf/switches`, `/zeroconf/startup`, `/zeroconf/pulse`, `/zeroconf/sled`, and `/zeroconf/timers` directly using `AES-128-CBC` (`Key = MD5(deviceKey)`), ensuring instant actuation even during ISP or cloud outages.

### Step 5: Interactive Real-Time Fleet Map
1. Open the **Fleet Map** tab (`FleetMapScreen`) to view all GPS and cellular-LBS devices in real time.
2. Markers cluster dynamically by zoom level, filter by device category and online/offline state, update live on SignalR `DevicePositionUpdated` frames, and open a quick-action telemetry sheet on tap.

---

## Prerequisites & Mobile Permissions

- **Flutter SDK**: `>= 3.22.0` (Dart SDK `>= 3.3.0 < 4.0.0`)
- **Android Studio / SDK** (`API 24+` recommended) or **Xcode 15+** (`iOS 14.0+`)
- **Required OS Runtime Permissions** *(declared in `android/app/src/main/AndroidManifest.xml` and `ios/Runner/Info.plist`)*:
  - `BLUETOOTH_SCAN` & `BLUETOOTH_CONNECT` (BLE GATT Quick Pairing)
  - `ACCESS_FINE_LOCATION` / `NSLocationWhenInUseUsageDescription` (required by Android/iOS to read current 2.4 GHz Wi-Fi SSID for SmartConfig & SoftAP)
  - Local Network / Multicast DNS (`CHANGE_WIFI_MULTICAST_STATE` / `NSLocalNetworkUsageDescription` for `_iot._tcp` `/zeroconf/*`)
  - Camera & NFC (`CAMERA` / `NFC` for QR & NFC onboarding)

---

## Compile-Time Configuration (`--dart-define`)

Configure endpoints and public map tokens at build or run time via `--dart-define` (never hardcode secrets in Dart source files):

| `--dart-define` Key | Description | Example Value |
|---|---|---|
| `IOT_API_BASE_URL` | Base REST v1 URL of **[IoT.Api](https://github.com/JorgeGBeltre/IoT.Api)** (`10.0.2.2` maps to host `localhost` on Android Emulator) | `http://10.0.2.2:5000/api/v1` or `https://api.example.com/api/v1` |
| `IOT_SIGNALR_URL` | Optional explicit SignalR hub URL (derived automatically from `IOT_API_BASE_URL` when omitted) | `https://api.example.com/hubs/fleet` |
| `MAPBOX_ACCESS_TOKEN` | Optional public Mapbox tile token (`pk.*`); falls back cleanly to standard tiles when empty | `pk.your_public_mapbox_token` |

---

## Step-by-Step Build & Execution Instructions

1. **Fetch Dart & Flutter packages**:
   ```bash
   flutter pub get
   ```

2. **Run in debug/profile mode connected to `IoT.Api`**:
   ```bash
   flutter run \
     --dart-define=IOT_API_BASE_URL=http://10.0.2.2:5000/api/v1 \
     --dart-define=MAPBOX_ACCESS_TOKEN=pk.your_public_token
   ```

3. **Build a release Android APK / App Bundle**:
   ```bash
   flutter build apk --release \
     --dart-define=IOT_API_BASE_URL=https://api.example.com/api/v1 \
     --dart-define=MAPBOX_ACCESS_TOKEN=pk.your_public_token
   ```

4. **Build a release iOS archive (macOS)**:
   ```bash
   flutter build ipa --release \
     --dart-define=IOT_API_BASE_URL=https://api.example.com/api/v1 \
     --dart-define=MAPBOX_ACCESS_TOKEN=pk.your_public_token
   ```

---

## Static Analysis & Automated Testing

Verify zero lint issues and run the complete unit, widget, Liquid Crystal theme, and 11-state provisioning test suites:

```bash
flutter analyze
flutter test
```

---

## License

This project is licensed under the **MIT License**.

---

## Contact

Author: **Jorge Gaspar Beltre Rivera**  
Project: **IoT.App — Unified Cross-Platform Mobile Application**

<p align="center">
  <a href="https://www.linkedin.com/in/jorge-gaspar-beltre-rivera/" target="_blank"><img src="https://user-images.githubusercontent.com/74038190/235294012-0a55e343-37ad-4b0f-924f-c8431d9d2483.gif" alt="LinkedIn" width="100"></a>
  <a href="https://github.com/JorgeGBeltre" target="_blank"><img src="https://user-images.githubusercontent.com/74038190/212257468-1e9a91f1-b626-4baa-b15d-5c385dfa7ed2.gif" alt="GitHub" width="100"></a>
  <a href="mailto:Jorgegaspar3021@gmail.com"><img src="https://user-images.githubusercontent.com/74038190/216122065-2f028bae-25d6-4a3c-bc9f-175394ed5011.png" alt="E-Mail" width="100"></a>
</p>

## Support

This project is developed independently. Even a small contribution helps me dedicate more time to development, testing, and releasing new features.

<p align="center">
  <a href="https://www.paypal.com/donate/?hosted_button_id=2VLA8BWT967LU">
    <img src="https://www.paypalobjects.com/webstatic/icon/pp258.png"
         alt="Donate with PayPal"
         height="60">
  </a>
</p>
