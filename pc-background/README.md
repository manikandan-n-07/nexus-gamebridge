# NEXUS GAMEBRIDGE — Background PC Controller (Zero `.exe` Mode)

This folder runs the complete Windows virtual Xbox 360 / DualShock 4 controller host silently in the background using **Python 3** (`pythonw.exe`) and the signed **ViGEmBus** kernel driver — **no custom `.exe` file needed**.

## Scripts

- `start-background.ps1` — Starts the controller host silently in the background (`pythonw.exe`) and prints connection info.
- `stop-background.ps1` — Cleanly stops the background controller host and unplugs the virtual gamepad.
- `status-background.ps1` — Displays running state, ViGEmBus status, Wi-Fi IPv4, USB ADB status, and recent logs.
- `setup-pc.ps1` — Checks Python & ViGEmBus, optionally opens Windows Firewall UDP `48720`/`48721`, configures sign-in background auto-start, and installs the Android APK over ADB.

## Configuration

Settings are stored in `%APPDATA%\NexusGameBridge\bg_config.json` (auto-created on first run):
- `"target"`: `"xbox360"` (recommended for American Truck Simulator) or `"ds4"`
- `"require_encryption"`: `false` allows instant zero-PIN connect on trusted Wi-Fi/USB; set `true` to enforce `"pin"` pairing
- `"pin"`: `"123456"` (used if you enter a PIN on the Android app)
- `"steering_gamma"`, `"steering_sensitivity"`, `"steering_deadzone"`: fine-tuned for ATS/ETS2

## American Truck Simulator Setup

1. Launch the background controller (`.\pc-background\start-background.ps1`).
2. On your Android phone, open **NEXUS GAMEBRIDGE**, go to **MENU -> Profiles**, and choose **Truck Sim (ETS2 / ATS)**.
3. Go to **MENU -> Connect** and connect via **Auto-Discover PC** (Wi-Fi / USB Tethering) or **Connect USB Wired (ADB)**.
4. In **American Truck Simulator -> Options -> Controls**:
   - Select **Keyboard + XInput Gamepad** (or **Controller (Xbox 360 For Windows)**).
   - Run the Input Wizard or bind:
     - Steering Axis -> `Joy X` (set in-game Steering non-linearity to `0%`)
     - Acceleration -> `Right Trigger`
     - Brake / Reverse -> `Left Trigger`
     - Shift Up / Down -> `RB` / `LB`
     - Engine, Parking Brake, Lights, Blinkers, Horn, Cruise, Camera, Trailer -> mapped automatically to Xbox buttons/D-Pad.
