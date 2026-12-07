# Build Guide

## Prerequisites (Windows 11 Build Host)

1. **Rust Toolchain (`1.100+`)** via `rustup` (`x86_64-pc-windows-gnu`) with Android targets:
   ```powershell
   rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
   ```
2. **WinLibs MinGW-w64 UCRT (`GCC 16+`, CMake, Ninja/MinGW Make)**
3. **Android SDK (`compileSdk 35`, `build-tools 36.0.0`, NDK `28.2.13676358`)** + **JDK 17–25** (Android Studio JBR)
4. **Inno Setup 6 (`ISCC.exe`)** for creating the Windows setup executable

## One-Click Full Build

From PowerShell inside `nexus-gamebridge/`:

```powershell
.\scripts\build-all.ps1
```

This builds:
1. `native-cpp/build/libnexus_win_native.a`
2. `core-rust/target/release/libnexus_engine.a` & workspace test executables (`cargo test --no-run --workspace`)
3. Android Rust JNI `.so` libraries for `arm64-v8a`, `armeabi-v7a`, and `x86_64`
4. `windows/build/nexus-gamebridge.exe` and `windows/build/nexus-controller-tester.exe`
5. Android JUnit tests (`testDebugUnitTest`), `NexusGameBridge-debug.apk`, and signed `NexusGameBridge-release.apk`
6. `releases/NexusGameBridge-Setup-1.0.0.exe` and `releases/NexusGameBridge-Offline-Portable-1.0.0.zip`

## Running Tests

- **Android Unit Tests**: `gradle testDebugUnitTest` (inside `android/`)
- **Cross-Language Protocol & Artifact Suite**: `python tests/protocol_cross_verify.py`
- **Rust Workspace Tests**: `cargo test --workspace` (note: on Windows 11 systems with **Smart App Control = On**, unsigned local `.exe` test binaries require code signing or running on a machine where Smart App Control is disabled/evaluation mode).
