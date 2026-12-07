# Virtual Controller Drivers (`drivers/`)

## 1. ViGEmBus v1.22.0 (Primary Kernel Driver — Included Offline Installer)

- **Project**: Nefarius Virtual Gamepad Emulation Bus (`ViGEmBus`)
- **Upstream**: https://github.com/nefarius/ViGEmBus
- **License**: **BSD 3-Clause License** (see `drivers/vigembus/LICENSE`). Redistribution in source and binary forms is explicitly permitted when retaining the copyright notice and disclaimer.
- **Role in NEXUS GAMEBRIDGE**:
  - Creates true WHQL-signed kernel virtual **Xbox 360 (XInput)** and **DualShock 4 (HID/DirectInput)** devices on Windows 10/11.
  - Supports **zero-admin runtime operation** once installed.
  - Supports hardware-level **Dual-Motor Rumble / Force Feedback** callbacks back to the Android controller.
- **Explicit Consent Policy**:
  - NEXUS GAMEBRIDGE NEVER silently installs kernel drivers or alters Windows security/Driver Signature Enforcement settings.
  - Driver installation is triggered only via explicit user permission (either during the optional Windows Installer checkbox or via the **Install ViGEmBus Driver** button in the Windows Dashboard / `scripts/install-vigembus.ps1`, which invokes standard Windows UAC elevation).

## 2. Optional Extended Steering Wheel Investigation: vJoy

- **Project**: vJoy Virtual Joystick (`https://github.com/njz3/vJoy`)
- **License**: Custom / MIT-style open-source (`vJoy` SDK + signed driver builds by `njz3/vJoy`).
- **When Needed**:
  - Standard Xbox 360 / DualShock 4 virtual gamepads provide 6 analog axes (`LX`, `LY`, `RX`, `RY`, `LT`, `RT`), which already cover Euro Truck Simulator 2, American Truck Simulator, Forza Horizon, Bus Simulator, and Steam games (see `documentation/GAME_COMPATIBILITY.md`).
  - Games expecting >6 simultaneous independent analog axes (e.g., dedicated Clutch axis + Throttle + Brake + 900-degree Steering + direct wheel torque Force Feedback) can be probed via `native-cpp/src/xinput_dinput_probe.cpp` (`detect_vjoy_driver()`), which checks if vJoy is installed on the host rather than falsely advertising an XInput pad as a native FFB wheel.
