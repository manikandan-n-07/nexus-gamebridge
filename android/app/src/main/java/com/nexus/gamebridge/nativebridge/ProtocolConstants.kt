package com.nexus.gamebridge.nativebridge

object ProtocolConstants {
    const val PROTOCOL_MAGIC = 0x4E58
    const val DEFAULT_UDP_PORT = 48720
    const val DEFAULT_DISCOVERY_PORT = 48721
    const val DEFAULT_USB_TCP_PORT = 48722
    const val BLUETOOTH_SPP_UUID = "7a4b9c20-6f3d-4e1a-9b80-4e5847420001"
    const val MAX_FRAME_SIZE = 56

    // Packet kinds returned by nativeDecodeServerPacket
    const val PKT_PONG = 3
    const val PKT_PAIR_CHALLENGE = 5
    const val PKT_RUMBLE_FEEDBACK = 7
    const val PKT_DISCONNECT = 8
    const val PKT_DISCOVERY_REPLY = 10

    // Standard Controller Button Bits (0..15)
    const val BTN_CROSS_A = 1 shl 0
    const val BTN_CIRCLE_B = 1 shl 1
    const val BTN_SQUARE_X = 1 shl 2
    const val BTN_TRIANGLE_Y = 1 shl 3
    const val BTN_DPAD_UP = 1 shl 4
    const val BTN_DPAD_DOWN = 1 shl 5
    const val BTN_DPAD_LEFT = 1 shl 6
    const val BTN_DPAD_RIGHT = 1 shl 7
    const val BTN_L1_LB = 1 shl 8
    const val BTN_R1_RB = 1 shl 9
    const val BTN_L3_LS = 1 shl 10
    const val BTN_R3_RS = 1 shl 11
    const val BTN_OPTIONS_START = 1 shl 12
    const val BTN_CREATE_BACK = 1 shl 13
    const val BTN_PS_GUIDE = 1 shl 14
    const val BTN_TOUCHPAD = 1 shl 15

    // Extended Simulator Digital Bits (16..31)
    const val BTN_SIM_GEAR_UP = 1 shl 16
    const val BTN_SIM_GEAR_DOWN = 1 shl 17
    const val BTN_SIM_CLUTCH_DIG = 1 shl 18
    const val BTN_SIM_HANDBRAKE = 1 shl 19
    const val BTN_SIM_HORN = 1 shl 20
    const val BTN_SIM_ENGINE_START = 1 shl 21
    const val BTN_SIM_PARKING_BRAKE = 1 shl 22
    const val BTN_SIM_HEADLIGHTS = 1 shl 23
    const val BTN_SIM_BLINKER_LEFT = 1 shl 24
    const val BTN_SIM_BLINKER_RIGHT = 1 shl 25
    const val BTN_SIM_CRUISE = 1 shl 26
    const val BTN_SIM_CAMERA = 1 shl 27

    // Auxiliary Simulator Latches
    const val AUX_BLINKER_L = 1 shl 0
    const val AUX_BLINKER_R = 1 shl 1
    const val AUX_HAZARDS = 1 shl 2
    const val AUX_HEADLIGHTS = 1 shl 3
    const val AUX_HIGH_BEAM = 1 shl 4
    const val AUX_PARKING_BRAKE = 1 shl 5
    const val AUX_ENGINE_RUNNING = 1 shl 6
    const val AUX_CRUISE_ACTIVE = 1 shl 7
}
