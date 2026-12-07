# Game Compatibility & Steering Wheel Integration Notes

## Virtual Gamepad Architecture (Xbox 360 XInput & Sony DualShock 4)

NEXUS GAMEBRIDGE uses **ViGEmBus** to emulate standard hardware **Xbox 360 (XInput)** and **DualShock 4 (DirectInput/HID)** controllers. Any Windows game supporting XInput, DirectInput, or Steam Input recognizes the device natively without DLL injection or anti-cheat conflicts.

## Per-Title Configuration Matrix

| Game | Recommended Profile | Target Device | Recommended In-Game Setup |
|------|---------------------|---------------|---------------------------|
| **Euro Truck Simulator 2** | Truck Simulator | Xbox 360 (XInput) | Options -> Controls -> Select `XInput Gamepad`. Set Steering Non-Linearity to `0%` (handled by NEXUS Gamma 1.35 curve). Bind Steering = Joy X, Throttle = Right Trigger, Brake = Left Trigger, Gear Up/Down = RB/LB. |
| **American Truck Simulator** | Truck Simulator | Xbox 360 (XInput) | Same as ETS2; enable Simple Automatic or Sequential shifting for pedal/paddle or H-Shifter overlay. |
| **Bus Simulator / Truck & Logistics Simulator** | Bus Simulator | Xbox 360 (XInput) | 450° virtual wheel range; bind Indicators to D-Pad Left/Right, Headlights to D-Pad Up, Parking Brake to D-Pad Down. |
| **Forza Horizon 4 / 5** | Racing Pro | Xbox 360 (XInput) | Controls -> Advanced: set Steering Axis Deadzone Inside = `0`, Outside = `100` so NEXUS handles curves cleanly. |
| **Asphalt Legends Unite** | Racing Pro | Xbox 360 (XInput) | Select Gamepad controls; 180° agile wheel range + handbrake on Circle/B. |
| **Steam & Action RPGs** | PS5 DualSense / DS4 | Xbox 360 or DualShock 4 | Choose DualShock 4 target in Windows **Profiles & Mapping** for PlayStation button glyphs in supported titles. |

## Note on Force-Feedback Steering Wheels & Multi-Axis Hardware

An Xbox 360 or DualShock 4 virtual gamepad exposes **6 analog axes** (`LX`, `LY`, `RX`, `RY`, `LT`, `RT`) and receives standard dual-motor game rumble (`LargeMotor`, `SmallMotor`) — it is **not** a native 900° DirectInput force-feedback servo wheel (which requires constant-force/spring/damper PID torque descriptors).

- NEXUS GAMEBRIDGE transparently maps wheel rotation (`wheel_angle`), Throttle (`RT`), Brake (`LT`), and Clutch (`RY` secondary axis) cleanly onto XInput/DS4, and translates game rumble into phone vibration.
- `native-cpp/src/xinput_dinput_probe.cpp` also includes `nxgb_probe_vjoy_available()` to detect if the optional **vJoy** 8-axis DirectInput driver is installed on the host for future >6-axis FFB wheel setups, without falsely pretending an XInput pad is a physical servo wheel.
