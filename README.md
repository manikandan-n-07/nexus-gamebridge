# NEXUS GAMEBRIDGE

**NEXUS GAMEBRIDGE** is an offline-first, low-latency Android-to-Windows virtual game controller system powered by a pure **Flutter** Android APK (black & white monochrome, auto-responsive across all mobile screen sizes) and a zero-`.exe` **Python + ViGEmBus** background host on Windows.

## Key Capabilities

- **Zero-`.exe` Windows Background Host (`pc-background/`)**: Uses Windows Python 3 (`pythonw.exe`) + `ViGEmBus` `DeviceIoControl` directly in the background with zero custom `.exe` binaries.
- **Pure Flutter Mobile APK (`flutter_app/`)**: Pure Dart `NXGB` v1 protocol, `CRC32C`, `ChaCha20-Poly1305` AEAD, multi-touch steering wheel/pedals/buttons, monochrome black & white UI, and `SafeArea` + `LayoutBuilder` auto-responsive sizing for all phones.
- **Connection Modes**:
  - **Wi-Fi / Mobile Hotspot (`UDP :48720`)**: Auto-discovery via `UDP :48721` broadcast or direct PC IPv4 entry.
  - **USB Wired (`TCP 127.0.0.1:48722`)**: Automatic `adb reverse` detection + USB RNDIS tethering support.
- **Controller Modes**:
  1. **ATS / ETS2 Truck Wheel** (default): Steering wheel (touch + optional gyroscope tilt), Clutch/Brake/Gas pedals, Gear +/- & H-Shifter, Blinkers, Engine, Parking Brake, Headlights, Horn, Cruise, Camera, Trailer/A, Wiper/X, Handbrake/B.
  2. **Universal Gamepad**: Dual analog sticks, D-pad, A/B/X/Y, LB/RB, L2/R2 triggers, Back/Home/Start, L3/R3.
  3. **Racing Wheel** & **Custom Gamepad**.

## Repository Structure

```
nexus-gamebridge/
├── flutter_app/      # Pure Flutter Android client (black & white auto-responsive UI)
├── pc-background/    # Zero-.exe Python + ViGEmBus background Windows host & PowerShell scripts
├── protocol/         # Formal NXGB v1 wire protocol specification & test vectors
├── drivers/          # Signed ViGEmBus v1.22.0 kernel driver installer
├── scripts/          # Build & ADB helper scripts
├── tests/            # Cross-protocol & artifact verification tests
├── documentation/    # Architecture, Compatibility, Installation & Troubleshooting
└── releases/         # Compiled Flutter APK (NexusGameBridge-release.apk)
```

## Quick Start

1. On Windows (grant Firewall UDP `48720-48721` for Hotspot/Wi-Fi and start in background):
   ```powershell
   .\pc-background\setup-pc.ps1 -ConfigureFirewall -IncludePublicHotspot -StartNow
   ```
2. On Android: install `releases/NexusGameBridge-release.apk`, open **MENU -> Connect**, and tap **Auto-Discover PC** (or enter your laptop IPv4) or **Connect USB Wired (ADB)**.
