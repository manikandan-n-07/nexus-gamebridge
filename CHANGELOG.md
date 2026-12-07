# Changelog

All notable changes to **NEXUS GAMEBRIDGE** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-07

### Added
- Initial production release of **NEXUS GAMEBRIDGE** monorepo (`android`, `windows`, `core-rust`, `native-cpp`, `protocol`, `drivers`, `installer`, `tests`, `scripts`, `documentation`).
- **NXGB v1 Binary Wire Protocol**: Fixed-size 40-byte stack-allocated input frames with monotonic sequence numbers, CRC32C verification, and ChaCha20-Poly1305 AEAD session encryption with local PIN/PSK pairing.
- **Rust Core Engine (`core-rust`)**: `nexus-protocol`, `nexus-core`, `nexus-engine`, and `nexus-android-jni` cross-compiled for `aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-linux-android`, and `x86_64-pc-windows-gnu`.
- **Native C++ Windows Integration (`native-cpp`)**: Direct Win32 `SetupAPI`/`DeviceIoControl` ViGEmBus client (Xbox 360 & DualShock 4 + force-feedback rumble callbacks), XInput/RawInput/HID controller tester backend, vJoy capability probe, Winsock2 `AF_BTH` Bluetooth RFCOMM server, and Win32 system telemetry.
- **Three Offline Connection Modes**:
  - Wi-Fi UDP low-latency transport (`48720`) + automatic LAN broadcast/multicast discovery (`48721`) + manual IP & QR pairing.
  - USB wired transport via ADB `reverse`/`forward` loopback (`48722`) and USB RNDIS tethering IPv4 auto-detection.
  - Bluetooth Classic RFCOMM binary transport + experimental Android `BluetoothHidDevice` direct HID Gamepad mode.
- **Four Controller Profiles**:
  - Profile 1: PS5-Style Gamepad (sticks, D-pad, Cross/Circle/Square/Triangle, L1/R1, analog L2/R2, L3/R3, Create/Options/PS, layout editor, multiple skins).
  - Profile 2: Truck Simulator Controller (360°–900° steering wheel with return-to-center, Throttle/Brake/Clutch pedals, Gear Up/Down + H-shifter overlay, Engine Start, Parking Brake, Indicators, Headlights, Horn, Cruise Control, Camera, live dashboard).
  - Profile 3: Racing Controller (steering wheel with adjustable curve, Throttle/Brake, Handbrake, paddle shifters, camera controls).
  - Profile 4: Custom Gamepad (unlimited offline saved layouts, drag-and-drop reposition & resize).
- **Windows Desktop Application & Real-Time Controller Tester**: Native Win32/GDI+ double-buffered dark UI displaying connection metrics, QR pairing, live sticks/triggers/wheel/buttons tester, profile mapper, game compatibility presets, and diagnostic logs.
- **Packaging & Offline Deliverables**: Android Debug & Release APKs, Windows executables, ViGEmBus v1.22.0 BSD-3-Clause installer package, Inno Setup 6 Windows installer with uninstaller, and offline dependency bundle.
