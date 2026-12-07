# Troubleshooting Guide

## 1. Windows Smart App Control Blocks Launching Local Unsigned Builds
Windows 11 **Smart App Control (`On`)** blocks executing unsigned `.exe` binaries built locally unless they carry a reputable Authenticode code signature.
- If you built from source yourself on a PC with Smart App Control `On`, sign the release executables with your trusted code-signing certificate before distributing, or run on a development machine with Smart App Control in Off/Evaluation mode. (Never silently modify OS security policies.)

## 2. ViGEmBus Driver Not Detected
- Symptom: Windows Dashboard shows `ViGEmBus driver not detected — running in local telemetry preview mode`.
- Fix: Click **Install ViGEmBus Driver (UAC Prompt)** in the Dashboard or run `scripts/install-vigembus.ps1`, accept the Windows UAC prompt, then click **Refresh HW**.

## 3. Wi-Fi Auto-Discovery Does Not Find PC
- Ensure both PC and Android phone are on the same subnet (or use Mobile Hotspot).
- Ensure Windows Firewall allows inbound UDP ports `48720` and `48721` on Private networks.
- Enter the PC's IPv4 address shown on the Windows Dashboard manually if router AP isolation blocks UDP broadcasts.

## 4. USB Wired Mode Cannot Connect
- Enable **Developer Options -> USB Debugging** on your Android device (Vivo T2 5G: Settings -> About phone -> tap Build number 7 times -> System -> Developer options).
- Accept the *"Allow USB debugging"* prompt on the phone.
- Alternatively, enable **USB Tethering** on Android and tap **Auto-Discover PC** to connect over the USB RNDIS network adapter.

## 5. Bluetooth HID vs Bluetooth RFCOMM
- Android 9–15 supports `BluetoothHidDevice`, though some OEM Bluetooth stacks drop custom HID report descriptors. If **HID** shows unsupported or fails to pair input, use **RFCOMM** mode (which connects reliably over Windows Win32 `AF_BTH` SPP and supports ViGEmBus Xbox 360 / DS4 + vibration feedback).
