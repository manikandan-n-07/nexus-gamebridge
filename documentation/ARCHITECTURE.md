# NEXUS GAMEBRIDGE — System Architecture

## 1. Phase 1 Analysis of Supplied `VirtualGamePad-main.zip`

Inspection of `VirtualGamePad-main.zip` confirmed it contains **only the Hugo static documentation website** (`hugo.toml`, `content/*.md`, `themes/`, `static/assets/`) and **zero application source code**. Based on its published FAQ and Roadmap, VirtualGamePad used WinRT `InputInjector` (which required Developer Mode + Administrator elevation and lacked Bluetooth and wheel/pedal support).

**NEXUS GAMEBRIDGE** was engineered completely independently from scratch to eliminate those limitations using a kernel virtual bus driver (**ViGEmBus**), a shared **Rust** core, **C++20** native Windows integration, and **Kotlin + Jetpack Compose** on Android.

## 2. High-Level Data Flow

```mermaid
flowchart LR
    A["Android Compose Touch & Gyro (60-240 Hz)"] --> B["Rust JNI (libnexus_android_jni.so)"]
    B --> C{"Transport Layer"}
    C -->|Wi-Fi UDP :48720| D["Windows Rust Engine (nexus-engine)"]
    C -->|USB ADB / RNDIS :48722| D
    C -->|Bluetooth RFCOMM SPP| D
    D --> E["Mapper & Calibration (nexus-core)"]
    E --> F["C++20 ViGEmBus IOCTL Bridge (native-cpp)"]
    F --> G["ViGEmBus Kernel Driver (Xbox 360 / DS4)"]
    G --> H["Windows Games (XInput / DirectInput / Steam)"]
    G -->|Rumble Feedback| F --> D --> C --> B --> I["Android Haptics (Vibrator)"]
```

## 3. Component Separation

- **`core-rust/crates/nexus-protocol`**: Zero-allocation `NXGB` v1 codec (`40`-byte plaintext CRC32C / `56`-byte ChaCha20-Poly1305 AEAD frames), Castagnoli CRC32C, FIPS 180-4 SHA-256, RFC 2104 HMAC-SHA256, RFC 5869 HKDF-SHA256, and 64-packet sliding `ReplayWindow`.
- **`core-rust/crates/nexus-core`**: Radial deadzone, Gamma/S-Curve shaping, steering smoothing filter, pedal thresholds, Xbox 360 & DualShock 4 mapping rules, local JSON profile store, `LatencyHistogram`, and `ConnectionWatchdog`.
- **`core-rust/crates/nexus-engine`**: Multi-threaded Windows host engine running UDP data/discovery servers, USB ADB tunnel detector (`adb reverse`), Bluetooth RFCOMM acceptor, pairing PIN/QR manager, and safe C-ABI facade (`capi.rs`).
- **`core-rust/crates/nexus-android-jni`**: Cross-compiled to `arm64-v8a`, `armeabi-v7a`, and `x86_64` `.so` libraries loaded via `NativeBridge.kt`.
- **`native-cpp`**: Pure Win32 C++20 static library (`libnexus_win_native.a`) implementing `SetupAPI`/`DeviceIoControl` ViGEmBus v1 client, Winsock2 `AF_BTH` RFCOMM + SDP server, `XInputGetState` + `GetRawInputDeviceList` hardware probes, `vJoy` probe, and Windows memory/CPU/adapter telemetry.
- **`windows`**: Lightweight double-buffered Win32 + GDI+ + DWM dark GUI (`nexus-gamebridge.exe`) and standalone real-time XInput/HID tester (`nexus-controller-tester.exe`).
- **`android`**: Kotlin + Jetpack Compose Material 3 app optimized for Android 15 (Vivo T2 5G) with multi-touch independent pointer tracking, keep-screen-on, immersive fullscreen, and offline `SharedPreferences` JSON storage.
