# NEXUS GAMEBRIDGE

**NEXUS GAMEBRIDGE** is an offline-first, low-latency Android-to-Windows universal virtual game controller system built in **Rust**, **C++20**, and **Kotlin / Jetpack Compose**.

## Key Capabilities

- **Zero-Cloud & Offline-First**: Runs entirely over local Wi-Fi, USB (ADB / USB Tethering), or Bluetooth with zero internet connectivity, accounts, telemetry, or subscriptions.
- **Three Connection Modes**:
  - **Wi-Fi UDP (`48720`)**: Auto-discovery via LAN UDP broadcast (`48721`), manual IP entry, and offline QR/PIN pairing with **ChaCha20-Poly1305 AEAD** session encryption.
  - **USB Wired (`48722`)**: Automatic `adb reverse` detection + USB RNDIS tethering IPv4 auto-detection.
  - **Bluetooth**: Dual support for **Bluetooth Classic RFCOMM** (native Win32 `AF_BTH` SDP server on Windows + Android `BluetoothSocket`) and experimental Android **`BluetoothHidDevice`** direct hardware HID Gamepad registration.
- **Four Controller Profiles**:
  1. **PS5-Style Gamepad**: Dual multi-touch analog sticks, D-pad, Cross/Circle/Square/Triangle, L1/R1, analog L2/R2 sliders, L3/R3, Create/Options/PS, multiple skins, landscape & portrait modes, layout editor.
  2. **Truck Simulator Controller**: 360°–900° steering wheel with return-to-center physics, optional gyroscope tilt steering, Clutch/Brake/Gas progressive pedals, Gear +/- & H-Shifter overlay, Engine Start, Parking Brake, Blinkers, Headlights, Horn, Cruise Control, and dashboard status strip.
  3. **Racing Controller**: Racing wheel with adjustable curves, Brake/Throttle pedals, Handbrake, Paddle Shifters, and Camera control.
  4. **Custom Gamepad**: Unlimited locally saved profiles with drag-and-drop control layout editing.
- **Windows Virtual Controller Integration**:
  - Uses signed **ViGEmBus v1.22.0** (BSD 3-Clause) via native C++20 `SetupAPI` / `DeviceIoControl` IOCTL client (`native-cpp/src/vigem_bridge.cpp`) to expose hardware **Xbox 360 (XInput)** and **DualShock 4 (HID/DirectInput)** devices with dual-motor vibration/rumble feedback.
  - Includes a dedicated real-time **XInput & HID Virtual Controller Tester** (`nexus-controller-tester.exe`) and integrated tester tab inside `nexus-gamebridge.exe`.

## Repository Structure

```
nexus-gamebridge/
├── android/          # Kotlin + Jetpack Compose + Rust JNI Android client
├── windows/          # Lightweight native Win32 + GDI+ Desktop App & Controller Tester
├── core-rust/        # Rust engine workspace (nexus-protocol, nexus-core, nexus-engine, nexus-android-jni)
├── native-cpp/       # C++20 Win32 ViGEmBus IOCTL, Bluetooth RFCOMM, XInput/RawInput & telemetry
├── protocol/         # Formal NXGB v1 wire protocol specification
├── drivers/          # ViGEmBus v1.22.0 installer + BSD-3-Clause LICENSE + vJoy notes
├── installer/        # Inno Setup 6 Windows installer & uninstaller script
├── scripts/          # One-click build, driver install, and ADB tunnel scripts
├── tests/            # Cross-language protocol/artifact verification tests
├── documentation/    # Architecture, Build, Installation, Game Compatibility & Troubleshooting
└── releases/         # Compiled APKs, Windows EXEs, Windows Setup installer, & offline bundle
```

## Documentation Index

- [Architecture Guide](documentation/ARCHITECTURE.md)
- [Build Guide](documentation/BUILD.md)
- [Installation Guide](documentation/INSTALLATION.md)
- [Game Compatibility & Wheel API Notes](documentation/GAME_COMPATIBILITY.md)
- [Security Model](documentation/SECURITY.md)
- [Troubleshooting](documentation/TROUBLESHOOTING.md)
