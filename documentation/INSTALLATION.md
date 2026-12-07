# Installation Guide (100% Offline After Download)

## 1. Windows PC Installation

### Option A: Windows Installer (Recommended)
1. Run `releases/NexusGameBridge-Setup-1.0.0.exe`.
2. Choose install directory (defaults to `%LOCALAPPDATA%\Programs\NexusGameBridge`, no admin required for app files).
3. Optional tasks:
   - Check **Install ViGEmBus v1.22.0 virtual gamepad driver** (will prompt Windows UAC for explicit permission).
   - Check **Launch minimized at Windows startup** if desired.
4. Launch **NEXUS GAMEBRIDGE** from the Start Menu.

### Option B: Portable Offline Archive
1. Extract `releases/NexusGameBridge-Offline-Portable-1.0.0.zip`.
2. Run `drivers/vigembus/ViGEmBus_1.22.0_x64_x86_arm64.exe` once (UAC prompt required to install signed kernel bus driver).
3. Run `nexus-gamebridge.exe`.

## 2. Android Phone Installation (Vivo T2 5G / Android 8–15)

### Option A: Offline APK Transfer
1. Copy `releases/NexusGameBridge-release.apk` to your phone via USB or local storage.
2. Open the APK on Android and allow installation from your file manager when prompted.

### Option B: USB ADB Install
```powershell
.\scripts\adb-connect.ps1 -InstallApk
```

## 3. Connecting Offline

- **Wi-Fi (Recommended wireless)**: Connect PC and phone to the same Wi-Fi router or phone hotspot. Open **Connect** tab on Android, tap **Auto-Discover PC** (or enter PC IPv4 + 6-digit PIN shown on Windows).
- **USB Wired (Lowest latency, zero Wi-Fi needed)**: Enable **USB Debugging** on Android, connect USB cable, run `adb-connect.ps1` (or start Windows engine which auto-runs `adb reverse tcp:48722 tcp:48722`), then tap **Connect USB Wired (ADB)** on Android.
- **Bluetooth**: Pair your Android phone with Windows in Windows Settings, open **Connect -> List Paired PCs**, and tap **RFCOMM** (or **HID** to test direct Android Bluetooth HID Gamepad mode).
