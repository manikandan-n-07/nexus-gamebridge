package com.nexus.gamebridge.model

import com.nexus.gamebridge.nativebridge.ProtocolConstants

enum class ProfileMode(val code: Int, val displayName: String) {
    PS5_GAMEPAD(0, "PS5 DualSense"),
    TRUCK_SIMULATOR(1, "Truck Simulator"),
    RACING(2, "Racing Wheel"),
    CUSTOM(3, "Custom Gamepad");

    companion object {
        fun fromCode(code: Int): ProfileMode = entries.firstOrNull { it.code == code } ?: PS5_GAMEPAD
    }
}

enum class ControllerSkin(val displayName: String) {
    CYBER_OBSIDIAN("Cyber Obsidian"),
    STEALTH_CARBON("Stealth Carbon"),
    RACING_CRIMSON("Racing Crimson"),
    RETRO_NEON("Retro Neon");

    companion object {
        fun fromName(name: String): ControllerSkin =
            entries.firstOrNull { it.name == name } ?: CYBER_OBSIDIAN
    }
}

enum class ConnectionMode(val label: String) {
    DISCONNECTED("Offline / Disconnected"),
    WIFI_UDP("Wi-Fi UDP (Low Latency)"),
    USB_ADB("USB Wired (ADB Tunnel)"),
    USB_TETHER("USB Tethering (RNDIS UDP)"),
    BLUETOOTH_RFCOMM("Bluetooth Classic (RFCOMM)"),
    BLUETOOTH_HID("Bluetooth HID Gamepad (Direct)")
}

enum class AppScreen(val label: String) {
    CONTROLLER("Controller"),
    CONNECTION("Connect"),
    PROFILES("Profiles"),
    CALIBRATION("Calibrate"),
    PERFORMANCE("Monitor")
}

data class ControlElementLayout(
    val id: String,
    val label: String,
    val xFraction: Float,
    val yFraction: Float,
    val scale: Float = 1.0f,
    val bitMask: Int = 0
)

data class ControllerProfile(
    val id: String,
    val name: String,
    val mode: ProfileMode,
    val skin: ControllerSkin = ControllerSkin.CYBER_OBSIDIAN,
    val pollingHz: Int = 120,
    val leftStickDeadzone: Float = 0.06f,
    val rightStickDeadzone: Float = 0.06f,
    val stickSensitivity: Float = 1.0f,
    val steeringRangeDeg: Float = 360f,
    val steeringSensitivity: Float = 1.0f,
    val steeringCurveGamma: Float = 1.3f,
    val steeringReturnSpeed: Float = 3.5f,
    val pedalMinThreshold: Float = 0.02f,
    val pedalMaxThreshold: Float = 0.98f,
    val gyroSteeringEnabled: Boolean = false,
    val rumbleEnabled: Boolean = true,
    val forceLandscape: Boolean = true,
    val buttonAssignments: Map<String, Int> = defaultButtonAssignments(),
    val elements: List<ControlElementLayout> = defaultLayoutFor(mode)
) {
    companion object {
        fun defaultButtonAssignments(): Map<String, Int> = mapOf(
            "cross" to ProtocolConstants.BTN_CROSS_A,
            "circle" to ProtocolConstants.BTN_CIRCLE_B,
            "square" to ProtocolConstants.BTN_SQUARE_X,
            "triangle" to ProtocolConstants.BTN_TRIANGLE_Y,
            "l1" to ProtocolConstants.BTN_L1_LB,
            "r1" to ProtocolConstants.BTN_R1_RB,
            "l3" to ProtocolConstants.BTN_L3_LS,
            "r3" to ProtocolConstants.BTN_R3_RS,
            "create" to ProtocolConstants.BTN_CREATE_BACK,
            "options" to ProtocolConstants.BTN_OPTIONS_START,
            "ps" to ProtocolConstants.BTN_PS_GUIDE
        )

        fun defaultLayoutFor(mode: ProfileMode): List<ControlElementLayout> = when (mode) {
            ProfileMode.PS5_GAMEPAD, ProfileMode.CUSTOM -> listOf(
                ControlElementLayout("l1", "L1", 0.11f, 0.12f, 1.0f, ProtocolConstants.BTN_L1_LB),
                ControlElementLayout("r1", "R1", 0.89f, 0.12f, 1.0f, ProtocolConstants.BTN_R1_RB),
                ControlElementLayout("l2", "L2", 0.11f, 0.28f, 1.0f),
                ControlElementLayout("r2", "R2", 0.89f, 0.28f, 1.0f),
                ControlElementLayout("dpad", "D-PAD", 0.16f, 0.52f, 1.0f),
                ControlElementLayout("left_stick", "L-STICK", 0.30f, 0.77f, 1.0f),
                ControlElementLayout("right_stick", "R-STICK", 0.69f, 0.77f, 1.0f),
                ControlElementLayout("face", "FACE", 0.83f, 0.52f, 1.0f),
                ControlElementLayout("create", "CREATE", 0.40f, 0.24f, 0.9f, ProtocolConstants.BTN_CREATE_BACK),
                ControlElementLayout("ps", "PS", 0.50f, 0.24f, 0.95f, ProtocolConstants.BTN_PS_GUIDE),
                ControlElementLayout("options", "OPTIONS", 0.60f, 0.24f, 0.9f, ProtocolConstants.BTN_OPTIONS_START),
                ControlElementLayout("l3", "L3", 0.30f, 0.55f, 0.85f, ProtocolConstants.BTN_L3_LS),
                ControlElementLayout("r3", "R3", 0.69f, 0.55f, 0.85f, ProtocolConstants.BTN_R3_RS)
            )
            ProfileMode.TRUCK_SIMULATOR -> listOf(
                ControlElementLayout("wheel", "STEERING WHEEL", 0.21f, 0.56f, 1.0f),
                ControlElementLayout("clutch", "CLUTCH", 0.63f, 0.69f, 1.0f),
                ControlElementLayout("brake", "BRAKE", 0.76f, 0.69f, 1.0f),
                ControlElementLayout("throttle", "THROTTLE", 0.89f, 0.69f, 1.0f)
            )
            ProfileMode.RACING -> listOf(
                ControlElementLayout("wheel", "RACING WHEEL", 0.21f, 0.57f, 1.0f),
                ControlElementLayout("brake", "BRAKE", 0.73f, 0.68f, 1.0f),
                ControlElementLayout("throttle", "THROTTLE", 0.88f, 0.68f, 1.0f),
                ControlElementLayout("handbrake", "HANDBRAKE", 0.56f, 0.78f, 1.0f, ProtocolConstants.BTN_SIM_HANDBRAKE)
            )
        }

        fun defaultPresets(): List<ControllerProfile> = listOf(
            ControllerProfile(
                id = "ps5-default",
                name = "PS5 DualSense Pro",
                mode = ProfileMode.PS5_GAMEPAD,
                skin = ControllerSkin.CYBER_OBSIDIAN
            ),
            ControllerProfile(
                id = "truck-ets2",
                name = "Truck Sim (ETS2 / ATS)",
                mode = ProfileMode.TRUCK_SIMULATOR,
                skin = ControllerSkin.STEALTH_CARBON,
                steeringRangeDeg = 360f,
                steeringCurveGamma = 1.35f,
                steeringReturnSpeed = 3.5f
            ),
            ControllerProfile(
                id = "racing-forza",
                name = "Racing Pro (Forza / Asphalt)",
                mode = ProfileMode.RACING,
                skin = ControllerSkin.RACING_CRIMSON,
                steeringRangeDeg = 270f,
                steeringCurveGamma = 1.15f,
                steeringReturnSpeed = 5.5f
            ),
            ControllerProfile(
                id = "custom-starter",
                name = "Custom Layout #1",
                mode = ProfileMode.CUSTOM,
                skin = ControllerSkin.RETRO_NEON
            )
        )
    }
}

data class DiscoveredHost(
    val name: String,
    val ip: String,
    val port: Int,
    val requiresPin: Boolean,
    val source: String
)

data class BluetoothDeviceSummary(
    val name: String,
    val address: String,
    val isBonded: Boolean
)

data class TelemetrySnapshot(
    val connectionMode: ConnectionMode = ConnectionMode.DISCONNECTED,
    val statusText: String = "Ready — Select Wi-Fi, USB, or Bluetooth",
    val peerAddress: String = "",
    val isPairedEncrypted: Boolean = false,
    val rttMs: Float = 0f,
    val jitterMs: Float = 0f,
    val packetLossPct: Float = 0f,
    val txHz: Float = 0f,
    val encodeTimeUs: Float = 0f,
    val qualityScore: Int = 0,
    val packetsSent: Long = 0L,
    val packetsAcked: Long = 0L,
    val lastRumbleLow: Int = 0,
    val lastRumbleHigh: Int = 0,
    val btHidSupported: Boolean = false,
    val btHidStatus: String = "Not initialized",
    val rttHistoryMs: List<Float> = emptyList()
)

data class LiveControllerVisualState(
    val lx: Float = 0f,
    val ly: Float = 0f,
    val rx: Float = 0f,
    val ry: Float = 0f,
    val lt: Float = 0f,
    val rt: Float = 0f,
    val clutch: Float = 0f,
    val wheelDegrees: Float = 0f,
    val gear: Int = 0,
    val engineOn: Boolean = false,
    val parkingBrakeOn: Boolean = true,
    val headlightsOn: Boolean = false,
    val leftBlinkerOn: Boolean = false,
    val rightBlinkerOn: Boolean = false,
    val cruiseOn: Boolean = false,
    val activeButtonsMask: Int = 0
)
