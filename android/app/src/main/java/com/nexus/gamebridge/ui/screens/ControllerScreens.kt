package com.nexus.gamebridge.ui.screens

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nexus.gamebridge.input.ControllerInputEngine
import com.nexus.gamebridge.model.BluetoothDeviceSummary
import com.nexus.gamebridge.model.ConnectionMode
import com.nexus.gamebridge.model.ControllerProfile
import com.nexus.gamebridge.model.ControllerSkin
import com.nexus.gamebridge.model.DiscoveredHost
import com.nexus.gamebridge.model.LiveControllerVisualState
import com.nexus.gamebridge.model.ProfileMode
import com.nexus.gamebridge.model.TelemetrySnapshot
import com.nexus.gamebridge.nativebridge.ProtocolConstants
import com.nexus.gamebridge.ui.components.AnalogPedalOrTriggerControl
import com.nexus.gamebridge.ui.components.AnalogStickControl
import com.nexus.gamebridge.ui.components.DpadControl
import com.nexus.gamebridge.ui.components.EditableControlWrapper
import com.nexus.gamebridge.ui.components.HShifterOverlay
import com.nexus.gamebridge.ui.components.SteeringWheelControl
import com.nexus.gamebridge.ui.components.TactileButtonControl
import com.nexus.gamebridge.ui.theme.SkinPalette
import kotlin.math.roundToInt

@Composable
fun ControllerSurfaceScreen(
    profile: ControllerProfile,
    visual: LiveControllerVisualState,
    telemetry: TelemetrySnapshot,
    palette: SkinPalette,
    editLayoutMode: Boolean,
    inputEngine: ControllerInputEngine,
    onToggleEditMode: () -> Unit,
    onUpdateProfile: (ControllerProfile) -> Unit,
    onOpenMenu: () -> Unit
) {
    var showHShifter by remember { mutableStateOf(false) }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(palette.background)
    ) {
        // Slim top telemetry bar
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
            modifier = Modifier
                .fillMaxWidth()
                .background(palette.surface)
                .padding(horizontal = 12.dp, vertical = 6.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                val dotColor = if (telemetry.connectionMode != ConnectionMode.DISCONNECTED) palette.success else palette.danger
                Box(modifier = Modifier.size(10.dp).clip(RoundedCornerShape(5.dp)).background(dotColor))
                Text(
                    text = "${profile.name} • ${telemetry.connectionMode.label}",
                    color = palette.textPrimary,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold
                )
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = "%.1f ms | Q:%d%%".format(telemetry.rttMs, telemetry.qualityScore),
                    color = palette.primaryAccent,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold
                )
                Text(
                    text = if (editLayoutMode) "DONE" else "EDIT",
                    color = if (editLayoutMode) palette.success else palette.secondaryAccent,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .border(1.dp, palette.border, RoundedCornerShape(6.dp))
                        .clickable { onToggleEditMode() }
                        .padding(horizontal = 8.dp, vertical = 3.dp)
                )
                Text(
                    text = "MENU",
                    color = palette.primaryAccent,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .border(1.dp, palette.primaryAccent, RoundedCornerShape(6.dp))
                        .clickable { onOpenMenu() }
                        .padding(horizontal = 8.dp, vertical = 3.dp)
                )
            }
        }

        // Main Controller Canvas
        when (profile.mode) {
            ProfileMode.PS5_GAMEPAD, ProfileMode.CUSTOM -> {
                Ps5AndCustomLayout(
                    profile = profile,
                    palette = palette,
                    editMode = editLayoutMode,
                    inputEngine = inputEngine,
                    onUpdateProfile = onUpdateProfile
                )
            }
            ProfileMode.TRUCK_SIMULATOR -> {
                TruckSimulatorLayout(
                    profile = profile,
                    visual = visual,
                    palette = palette,
                    showHShifter = showHShifter,
                    onToggleHShifter = { showHShifter = !showHShifter },
                    inputEngine = inputEngine
                )
            }
            ProfileMode.RACING -> {
                RacingLayout(
                    profile = profile,
                    visual = visual,
                    palette = palette,
                    inputEngine = inputEngine
                )
            }
        }
    }
}

@Composable
private fun Ps5AndCustomLayout(
    profile: ControllerProfile,
    palette: SkinPalette,
    editMode: Boolean,
    inputEngine: ControllerInputEngine,
    onUpdateProfile: (ControllerProfile) -> Unit
) {
    val density = LocalDensity.current
    BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
        val widthPx = with(density) { maxWidth.toPx() }
        val heightPx = with(density) { maxHeight.toPx() }
        val isPortrait = maxHeight > maxWidth

        if (isPortrait && !editMode) {
            // Responsive portrait arrangement for one-handed or vertical gaming
            Column(
                verticalArrangement = Arrangement.SpaceBetween,
                modifier = Modifier.fillMaxSize().padding(14.dp)
            ) {
                Row(horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                    TactileButtonControl("L1", palette.primaryAccent, palette, 76.dp, 42.dp, false) {
                        inputEngine.setButtonBit(profile.buttonAssignments["l1"] ?: ProtocolConstants.BTN_L1_LB, it)
                    }
                    AnalogPedalOrTriggerControl("L2", palette.primaryAccent, palette, 66.dp, 82.dp) {
                        inputEngine.setLeftTrigger(it)
                    }
                    AnalogPedalOrTriggerControl("R2", palette.secondaryAccent, palette, 66.dp, 82.dp) {
                        inputEngine.setRightTrigger(it)
                    }
                    TactileButtonControl("R1", palette.primaryAccent, palette, 76.dp, 42.dp, false) {
                        inputEngine.setButtonBit(profile.buttonAssignments["r1"] ?: ProtocolConstants.BTN_R1_RB, it)
                    }
                }
                Row(horizontalArrangement = Arrangement.SpaceEvenly, verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    DpadControl(palette, 128.dp) { u, d, l, r ->
                        inputEngine.setButtonBit(ProtocolConstants.BTN_DPAD_UP, u)
                        inputEngine.setButtonBit(ProtocolConstants.BTN_DPAD_DOWN, d)
                        inputEngine.setButtonBit(ProtocolConstants.BTN_DPAD_LEFT, l)
                        inputEngine.setButtonBit(ProtocolConstants.BTN_DPAD_RIGHT, r)
                    }
                    Ps5FaceDiamond(profile, palette, inputEngine)
                }
                Row(horizontalArrangement = Arrangement.SpaceEvenly, modifier = Modifier.fillMaxWidth()) {
                    AnalogStickControl("L-STICK", palette, 134.dp) { x, y -> inputEngine.setLeftStick(x, y) }
                    AnalogStickControl("R-STICK", palette, 134.dp) { x, y -> inputEngine.setRightStick(x, y) }
                }
                Row(horizontalArrangement = Arrangement.SpaceEvenly, modifier = Modifier.fillMaxWidth()) {
                    TactileButtonControl("CREATE", palette.textMuted, palette, 68.dp, 36.dp, false) {
                        inputEngine.setButtonBit(ProtocolConstants.BTN_CREATE_BACK, it)
                    }
                    TactileButtonControl("PS", palette.primaryAccent, palette, 54.dp, 40.dp, true) {
                        inputEngine.setButtonBit(ProtocolConstants.BTN_PS_GUIDE, it)
                    }
                    TactileButtonControl("OPT", palette.textMuted, palette, 68.dp, 36.dp, false) {
                        inputEngine.setButtonBit(ProtocolConstants.BTN_OPTIONS_START, it)
                    }
                }
            }
        } else {
            // Landscape / Customizable Drag-and-Drop Positions
            for (elem in profile.elements) {
                val cx = (elem.xFraction * widthPx).roundToInt()
                val cy = (elem.yFraction * heightPx).roundToInt()
                val approxHalfW = with(density) { 64.dp.toPx() }.roundToInt()
                val approxHalfH = with(density) { 42.dp.toPx() }.roundToInt()

                Box(
                    modifier = Modifier.offset {
                        IntOffset((cx - approxHalfW).coerceAtLeast(0), (cy - approxHalfH).coerceAtLeast(0))
                    }
                ) {
                    EditableControlWrapper(
                        editMode = editMode,
                        label = elem.label,
                        palette = palette,
                        onDragDeltaFraction = { dx, dy ->
                            val updated = profile.elements.map {
                                if (it.id == elem.id) {
                                    it.copy(
                                        xFraction = (it.xFraction + dx / widthPx).coerceIn(0.05f, 0.95f),
                                        yFraction = (it.yFraction + dy / heightPx).coerceIn(0.08f, 0.92f)
                                    )
                                } else it
                            }
                            onUpdateProfile(profile.copy(elements = updated))
                        }
                    ) {
                        when (elem.id) {
                            "l1" -> TactileButtonControl("L1", palette.primaryAccent, palette, 86.dp, 40.dp, false) {
                                inputEngine.setButtonBit(profile.buttonAssignments["l1"] ?: ProtocolConstants.BTN_L1_LB, it)
                            }
                            "r1" -> TactileButtonControl("R1", palette.primaryAccent, palette, 86.dp, 40.dp, false) {
                                inputEngine.setButtonBit(profile.buttonAssignments["r1"] ?: ProtocolConstants.BTN_R1_RB, it)
                            }
                            "l2" -> AnalogPedalOrTriggerControl("L2", palette.primaryAccent, palette, 82.dp, 76.dp) {
                                inputEngine.setLeftTrigger(it)
                            }
                            "r2" -> AnalogPedalOrTriggerControl("R2", palette.secondaryAccent, palette, 82.dp, 76.dp) {
                                inputEngine.setRightTrigger(it)
                            }
                            "dpad" -> DpadControl(palette, 134.dp) { u, d, l, r ->
                                inputEngine.setButtonBit(ProtocolConstants.BTN_DPAD_UP, u)
                                inputEngine.setButtonBit(ProtocolConstants.BTN_DPAD_DOWN, d)
                                inputEngine.setButtonBit(ProtocolConstants.BTN_DPAD_LEFT, l)
                                inputEngine.setButtonBit(ProtocolConstants.BTN_DPAD_RIGHT, r)
                            }
                            "left_stick" -> AnalogStickControl("L", palette, 138.dp) { x, y ->
                                inputEngine.setLeftStick(x, y)
                            }
                            "right_stick" -> AnalogStickControl("R", palette, 138.dp) { x, y ->
                                inputEngine.setRightStick(x, y)
                            }
                            "face" -> Ps5FaceDiamond(profile, palette, inputEngine)
                            "create" -> TactileButtonControl("CREATE", palette.textMuted, palette, 68.dp, 34.dp, false) {
                                inputEngine.setButtonBit(profile.buttonAssignments["create"] ?: ProtocolConstants.BTN_CREATE_BACK, it)
                            }
                            "ps" -> TactileButtonControl("PS", palette.primaryAccent, palette, 48.dp, 40.dp, true) {
                                inputEngine.setButtonBit(profile.buttonAssignments["ps"] ?: ProtocolConstants.BTN_PS_GUIDE, it)
                            }
                            "options" -> TactileButtonControl("OPT", palette.textMuted, palette, 68.dp, 34.dp, false) {
                                inputEngine.setButtonBit(profile.buttonAssignments["options"] ?: ProtocolConstants.BTN_OPTIONS_START, it)
                            }
                            "l3" -> TactileButtonControl("L3", palette.textMuted, palette, 46.dp, 32.dp, false) {
                                inputEngine.setButtonBit(profile.buttonAssignments["l3"] ?: ProtocolConstants.BTN_L3_LS, it)
                            }
                            "r3" -> TactileButtonControl("R3", palette.textMuted, palette, 46.dp, 32.dp, false) {
                                inputEngine.setButtonBit(profile.buttonAssignments["r3"] ?: ProtocolConstants.BTN_R3_RS, it)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Ps5FaceDiamond(
    profile: ControllerProfile,
    palette: SkinPalette,
    inputEngine: ControllerInputEngine
) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        TactileButtonControl("△", Color(0xFF00E676), palette, 48.dp, 48.dp) {
            inputEngine.setButtonBit(profile.buttonAssignments["triangle"] ?: ProtocolConstants.BTN_TRIANGLE_Y, it)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(34.dp)) {
            TactileButtonControl("□", Color(0xFFE066FF), palette, 48.dp, 48.dp) {
                inputEngine.setButtonBit(profile.buttonAssignments["square"] ?: ProtocolConstants.BTN_SQUARE_X, it)
            }
            TactileButtonControl("○", Color(0xFFFF3B5C), palette, 48.dp, 48.dp) {
                inputEngine.setButtonBit(profile.buttonAssignments["circle"] ?: ProtocolConstants.BTN_CIRCLE_B, it)
            }
        }
        TactileButtonControl("✕", Color(0xFF4CC9F0), palette, 48.dp, 48.dp) {
            inputEngine.setButtonBit(profile.buttonAssignments["cross"] ?: ProtocolConstants.BTN_CROSS_A, it)
        }
    }
}

@Composable
private fun TruckSimulatorLayout(
    profile: ControllerProfile,
    visual: LiveControllerVisualState,
    palette: SkinPalette,
    showHShifter: Boolean,
    onToggleHShifter: () -> Unit,
    inputEngine: ControllerInputEngine
) {
    Box(modifier = Modifier.fillMaxSize().padding(10.dp)) {
        // Dashboard Status Strip
        Row(
            horizontalArrangement = Arrangement.SpaceEvenly,
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .fillMaxWidth()
                .align(Alignment.TopCenter)
                .clip(RoundedCornerShape(10.dp))
                .background(palette.surface)
                .border(1.dp, palette.border, RoundedCornerShape(10.dp))
                .padding(vertical = 6.dp, horizontal = 10.dp)
        ) {
            Text(
                text = if (visual.leftBlinkerOn) "◀ TURN L" else "◁",
                color = if (visual.leftBlinkerOn) palette.success else palette.textMuted,
                fontWeight = FontWeight.Bold, fontSize = 12.sp
            )
            val gearStr = when {
                visual.gear < 0 -> "REV"
                visual.gear == 0 -> "NEUTRAL"
                else -> "GEAR ${visual.gear}"
            }
            Text(text = gearStr, color = palette.secondaryAccent, fontWeight = FontWeight.Bold, fontSize = 14.sp)
            Text(
                text = "ENG:${if (visual.engineOn) "ON" else "OFF"}",
                color = if (visual.engineOn) palette.success else palette.textMuted,
                fontWeight = FontWeight.Bold, fontSize = 11.sp
            )
            Text(
                text = "PARK:${if (visual.parkingBrakeOn) "LOCK" else "FREE"}",
                color = if (visual.parkingBrakeOn) palette.danger else palette.textMuted,
                fontWeight = FontWeight.Bold, fontSize = 11.sp
            )
            Text(
                text = "LIGHTS:${if (visual.headlightsOn) "ON" else "OFF"}",
                color = if (visual.headlightsOn) palette.primaryAccent else palette.textMuted,
                fontWeight = FontWeight.Bold, fontSize = 11.sp
            )
            Text(
                text = if (visual.rightBlinkerOn) "TURN R ▶" else "▷",
                color = if (visual.rightBlinkerOn) palette.success else palette.textMuted,
                fontWeight = FontWeight.Bold, fontSize = 12.sp
            )
        }

        // Main Truck Controls Row
        Row(
            verticalAlignment = Alignment.Bottom,
            horizontalArrangement = Arrangement.SpaceBetween,
            modifier = Modifier.fillMaxSize().padding(top = 46.dp)
        ) {
            // Left: 360-900 deg Steering Wheel
            SteeringWheelControl(
                wheelDegrees = visual.wheelDegrees,
                rangeDegrees = profile.steeringRangeDeg,
                palette = palette,
                size = 212.dp
            ) { active, delta ->
                inputEngine.setSteeringWheelTouch(active, delta)
            }

            // Center: Truck Console Buttons + Shifter
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.padding(horizontal = 6.dp)
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    TactileButtonControl("◀", palette.success, palette, 46.dp, 40.dp, false, visual.leftBlinkerOn) { down ->
                        inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_BLINKER_LEFT, down)
                        if (down) inputEngine.toggleAuxLatch(ProtocolConstants.AUX_BLINKER_L)
                    }
                    TactileButtonControl("ENG", palette.success, palette, 54.dp, 40.dp, false, visual.engineOn) { down ->
                        inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_ENGINE_START, down)
                        if (down) inputEngine.toggleAuxLatch(ProtocolConstants.AUX_ENGINE_RUNNING)
                    }
                    TactileButtonControl("PARK", palette.danger, palette, 56.dp, 40.dp, false, visual.parkingBrakeOn) { down ->
                        inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_PARKING_BRAKE, down)
                        if (down) inputEngine.toggleAuxLatch(ProtocolConstants.AUX_PARKING_BRAKE)
                    }
                    TactileButtonControl("▶", palette.success, palette, 46.dp, 40.dp, false, visual.rightBlinkerOn) { down ->
                        inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_BLINKER_RIGHT, down)
                        if (down) inputEngine.toggleAuxLatch(ProtocolConstants.AUX_BLINKER_R)
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    TactileButtonControl("LIGHT", palette.primaryAccent, palette, 56.dp, 40.dp, false, visual.headlightsOn) { down ->
                        inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_HEADLIGHTS, down)
                        if (down) inputEngine.toggleAuxLatch(ProtocolConstants.AUX_HEADLIGHTS)
                    }
                    TactileButtonControl("HORN", palette.secondaryAccent, palette, 56.dp, 40.dp, false) { down ->
                        inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_HORN, down)
                    }
                    TactileButtonControl("CRUISE", palette.primaryAccent, palette, 58.dp, 40.dp, false, visual.cruiseOn) { down ->
                        inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_CRUISE, down)
                        if (down) inputEngine.toggleAuxLatch(ProtocolConstants.AUX_CRUISE_ACTIVE)
                    }
                    TactileButtonControl("CAM", palette.textPrimary, palette, 48.dp, 40.dp, false) { down ->
                        inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_CAMERA, down)
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    TactileButtonControl("GEAR -", palette.danger, palette, 76.dp, 44.dp, false) { down ->
                        inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_GEAR_DOWN, down)
                        if (down) inputEngine.shiftGear(-1)
                    }
                    TactileButtonControl("H-GATE", palette.primaryAccent, palette, 66.dp, 44.dp, false, showHShifter) { down ->
                        if (down) onToggleHShifter()
                    }
                    TactileButtonControl("GEAR +", palette.success, palette, 76.dp, 44.dp, false) { down ->
                        inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_GEAR_UP, down)
                        if (down) inputEngine.shiftGear(+1)
                    }
                }
            }

            // Right: Clutch, Brake, Accelerator Pedals
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                AnalogPedalOrTriggerControl("CLUTCH", palette.secondaryAccent, palette, 62.dp, 180.dp) {
                    inputEngine.setClutch(it)
                }
                AnalogPedalOrTriggerControl("BRAKE", palette.danger, palette, 68.dp, 180.dp) {
                    inputEngine.setLeftTrigger(it)
                }
                AnalogPedalOrTriggerControl("GAS", palette.success, palette, 74.dp, 180.dp) {
                    inputEngine.setRightTrigger(it)
                }
            }
        }

        if (showHShifter) {
            Box(modifier = Modifier.align(Alignment.Center)) {
                HShifterOverlay(visual.gear, palette) { g ->
                    inputEngine.setGearExact(g)
                    onToggleHShifter()
                }
            }
        }
    }
}

@Composable
private fun RacingLayout(
    profile: ControllerProfile,
    visual: LiveControllerVisualState,
    palette: SkinPalette,
    inputEngine: ControllerInputEngine
) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
        modifier = Modifier.fillMaxSize().padding(14.dp)
    ) {
        SteeringWheelControl(
            wheelDegrees = visual.wheelDegrees,
            rangeDegrees = profile.steeringRangeDeg,
            palette = palette,
            size = 216.dp
        ) { active, delta ->
            inputEngine.setSteeringWheelTouch(active, delta)
        }

        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(
                text = if (visual.gear < 0) "R" else if (visual.gear == 0) "N" else "GEAR ${visual.gear}",
                color = palette.primaryAccent,
                fontSize = 20.sp,
                fontWeight = FontWeight.Bold
            )
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                TactileButtonControl("SHIFT -", palette.danger, palette, 78.dp, 48.dp, false) { down ->
                    inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_GEAR_DOWN, down)
                    if (down) inputEngine.shiftGear(-1)
                }
                TactileButtonControl("SHIFT +", palette.success, palette, 78.dp, 48.dp, false) { down ->
                    inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_GEAR_UP, down)
                    if (down) inputEngine.shiftGear(+1)
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                TactileButtonControl("HANDBRAKE", palette.secondaryAccent, palette, 100.dp, 50.dp, false) { down ->
                    inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_HANDBRAKE, down)
                }
                TactileButtonControl("CAM", palette.primaryAccent, palette, 56.dp, 50.dp, false) { down ->
                    inputEngine.setButtonBit(ProtocolConstants.BTN_SIM_CAMERA, down)
                }
            }
        }

        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            AnalogPedalOrTriggerControl("BRAKE", palette.danger, palette, 78.dp, 196.dp) {
                inputEngine.setLeftTrigger(it)
            }
            AnalogPedalOrTriggerControl("THROTTLE", palette.success, palette, 84.dp, 196.dp) {
                inputEngine.setRightTrigger(it)
            }
        }
    }
}

@Composable
fun ConnectionDashboardScreen(
    telemetry: TelemetrySnapshot,
    discoveredHosts: List<DiscoveredHost>,
    bondedBt: List<BluetoothDeviceSummary>,
    initialIp: String,
    initialPin: String,
    palette: SkinPalette,
    onScanLan: () -> Unit,
    onConnectWifi: (ip: String, pin: String) -> Unit,
    onConnectUsb: (pin: String) -> Unit,
    onRefreshBt: () -> Unit,
    onConnectBtRfcomm: (addr: String, pin: String) -> Unit,
    onConnectBtHid: (addr: String) -> Unit,
    onDisconnect: () -> Unit,
    onParseQr: (qr: String) -> Triple<String, Int, String>?
) {
    var ipText by remember { mutableStateOf(initialIp) }
    var pinText by remember { mutableStateOf(initialPin) }
    var qrText by remember { mutableStateOf("") }

    Column(
        verticalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier
            .fillMaxSize()
            .background(palette.background)
            .verticalScroll(rememberScrollState())
            .padding(16.dp)
    ) {
        // Status Banner
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(palette.card)
                .border(1.2.dp, palette.border, RoundedCornerShape(12.dp))
                .padding(14.dp)
        ) {
            Text("CONNECTION STATUS", color = palette.primaryAccent, fontSize = 12.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(4.dp))
            Text(telemetry.statusText, color = palette.textPrimary, fontSize = 14.sp, fontWeight = FontWeight.Bold)
            Text(
                text = "Mode: ${telemetry.connectionMode.label}  •  Latency: %.2f ms  •  Quality: ${telemetry.qualityScore}%%".format(telemetry.rttMs),
                color = palette.textMuted,
                fontSize = 11.sp
            )
            if (telemetry.connectionMode != ConnectionMode.DISCONNECTED) {
                Spacer(Modifier.height(8.dp))
                Button(
                    onClick = onDisconnect,
                    colors = ButtonDefaults.buttonColors(containerColor = palette.danger)
                ) { Text("Disconnect Safely") }
            }
        }

        // Wi-Fi Section
        Column(
            verticalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(palette.card)
                .border(1.dp, palette.border, RoundedCornerShape(12.dp))
                .padding(14.dp)
        ) {
            Text("1. WI-FI LOW-LATENCY UDP (NO INTERNET REQUIRED)", color = palette.primaryAccent, fontSize = 12.sp, fontWeight = FontWeight.Bold)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                OutlinedTextField(
                    value = ipText,
                    onValueChange = { ipText = it },
                    label = { Text("PC IPv4") },
                    singleLine = true,
                    modifier = Modifier.weight(1.4f)
                )
                OutlinedTextField(
                    value = pinText,
                    onValueChange = { pinText = it },
                    label = { Text("Pair PIN") },
                    singleLine = true,
                    modifier = Modifier.weight(1f)
                )
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = { onConnectWifi(ipText, pinText) }) { Text("Connect Wi-Fi") }
                Button(onClick = onScanLan) { Text("Auto-Discover PC") }
            }
            if (discoveredHosts.isNotEmpty()) {
                Text("Discovered PCs:", color = palette.textMuted, fontSize = 11.sp)
                for (host in discoveredHosts) {
                    Row(
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(8.dp))
                            .background(palette.surface)
                            .clickable {
                                ipText = host.ip
                                onConnectWifi(host.ip, pinText)
                            }
                            .padding(10.dp)
                    ) {
                        Column {
                            Text("${host.name} (${host.source})", color = palette.textPrimary, fontWeight = FontWeight.Bold, fontSize = 12.sp)
                            Text("${host.ip}:${host.port}", color = palette.primaryAccent, fontSize = 11.sp)
                        }
                        Text("TAP TO CONNECT", color = palette.success, fontSize = 10.sp, fontWeight = FontWeight.Bold)
                    }
                }
            }
            OutlinedTextField(
                value = qrText,
                onValueChange = {
                    qrText = it
                    onParseQr(it)?.let { parsed ->
                        ipText = parsed.first
                        pinText = parsed.third
                    }
                },
                label = { Text("Paste nxgb://pair QR Payload (optional)") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        }

        // USB Wired Section
        Column(
            verticalArrangement = Arrangement.spacedBy(6.dp),
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(palette.card)
                .border(1.dp, palette.border, RoundedCornerShape(12.dp))
                .padding(14.dp)
        ) {
            Text("2. USB WIRED CONNECTION (ADB TUNNEL OR USB TETHERING)", color = palette.secondaryAccent, fontSize = 12.sp, fontWeight = FontWeight.Bold)
            Text(
                "Plug USB cable with USB Debugging ON (PC engine auto-runs adb reverse tcp:48722), OR enable USB Tethering and tap Auto-Discover PC above.",
                color = palette.textMuted, fontSize = 11.sp
            )
            Button(onClick = { onConnectUsb(pinText) }) { Text("Connect USB Wired (ADB)") }
        }

        // Bluetooth Section
        Column(
            verticalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(palette.card)
                .border(1.dp, palette.border, RoundedCornerShape(12.dp))
                .padding(14.dp)
        ) {
            Row(horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                Text("3. BLUETOOTH (RFCOMM + HID DEVICE)", color = palette.success, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                Button(onClick = onRefreshBt) { Text("List Paired PCs") }
            }
            Text("HID Status: ${telemetry.btHidStatus}", color = palette.textMuted, fontSize = 11.sp)
            for (dev in bondedBt) {
                Row(
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .background(palette.surface)
                        .padding(10.dp)
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(dev.name, color = palette.textPrimary, fontWeight = FontWeight.Bold, fontSize = 12.sp)
                        Text(dev.address, color = palette.textMuted, fontSize = 10.sp)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Button(onClick = { onConnectBtRfcomm(dev.address, pinText) }) { Text("RFCOMM") }
                        Button(onClick = { onConnectBtHid(dev.address) }) { Text("HID") }
                    }
                }
            }
        }
    }
}

@Composable
fun ProfileManagerScreen(
    profiles: List<ControllerProfile>,
    activeId: String,
    palette: SkinPalette,
    onSelectProfile: (String) -> Unit,
    onCreateCustomProfile: (String) -> Unit,
    onDeleteProfile: (String) -> Unit,
    onUpdateSkin: (ControllerSkin) -> Unit
) {
    var newName by remember { mutableStateOf("") }
    Column(
        verticalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier
            .fillMaxSize()
            .background(palette.background)
            .verticalScroll(rememberScrollState())
            .padding(16.dp)
    ) {
        Text("CONTROLLER PROFILES (LOCAL OFFLINE)", color = palette.primaryAccent, fontSize = 14.sp, fontWeight = FontWeight.Bold)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = newName,
                onValueChange = { newName = it },
                label = { Text("New Custom Profile Name") },
                singleLine = true,
                modifier = Modifier.weight(1f)
            )
            Button(onClick = {
                if (newName.isNotBlank()) {
                    onCreateCustomProfile(newName.trim())
                    newName = ""
                }
            }) { Text("Create") }
        }

        Text("Controller Skins:", color = palette.textMuted, fontSize = 12.sp)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            ControllerSkin.entries.forEach { skin ->
                Text(
                    text = skin.displayName.substringBefore(' '),
                    color = palette.textPrimary,
                    fontSize = 11.sp,
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .background(palette.card)
                        .border(1.dp, palette.primaryAccent, RoundedCornerShape(8.dp))
                        .clickable { onUpdateSkin(skin) }
                        .padding(horizontal = 10.dp, vertical = 6.dp)
                )
            }
        }

        for (p in profiles) {
            val isSel = p.id == activeId
            Row(
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(palette.card)
                    .border(if (isSel) 2.dp else 1.dp, if (isSel) palette.primaryAccent else palette.border, RoundedCornerShape(10.dp))
                    .clickable { onSelectProfile(p.id) }
                    .padding(12.dp)
            ) {
                Column {
                    Text(p.name, color = palette.textPrimary, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                    Text("${p.mode.displayName} • ${p.pollingHz} Hz • ${p.skin.displayName}", color = palette.textMuted, fontSize = 11.sp)
                }
                if (p.mode == ProfileMode.CUSTOM && profiles.size > 4) {
                    Button(onClick = { onDeleteProfile(p.id) }) { Text("Delete") }
                }
            }
        }
    }
}

@Composable
fun CalibrationScreen(
    profile: ControllerProfile,
    keepScreenOn: Boolean,
    immersiveMode: Boolean,
    palette: SkinPalette,
    onUpdateProfile: (ControllerProfile) -> Unit,
    onToggleKeepScreenOn: (Boolean) -> Unit,
    onToggleImmersive: (Boolean) -> Unit
) {
    Column(
        verticalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier
            .fillMaxSize()
            .background(palette.background)
            .verticalScroll(rememberScrollState())
            .padding(16.dp)
    ) {
        Text("CALIBRATION & SENSITIVITY (${profile.name})", color = palette.primaryAccent, fontSize = 14.sp, fontWeight = FontWeight.Bold)

        Text("Input Update Rate: ${profile.pollingHz} Hz", color = palette.textPrimary, fontSize = 12.sp)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(60, 120, 240).forEach { hz ->
                Button(onClick = { onUpdateProfile(profile.copy(pollingHz = hz)) }) { Text("${hz} Hz") }
            }
        }

        Text("Left Stick Deadzone: %.2f".format(profile.leftStickDeadzone), color = palette.textPrimary, fontSize = 12.sp)
        Slider(value = profile.leftStickDeadzone, onValueChange = { onUpdateProfile(profile.copy(leftStickDeadzone = it)) }, valueRange = 0f..0.3f)

        Text("Steering Wheel Range: ${profile.steeringRangeDeg.roundToInt()}°", color = palette.textPrimary, fontSize = 12.sp)
        Slider(value = profile.steeringRangeDeg, onValueChange = { onUpdateProfile(profile.copy(steeringRangeDeg = it)) }, valueRange = 180f..900f)

        Text("Steering Sensitivity: %.2fx".format(profile.steeringSensitivity), color = palette.textPrimary, fontSize = 12.sp)
        Slider(value = profile.steeringSensitivity, onValueChange = { onUpdateProfile(profile.copy(steeringSensitivity = it)) }, valueRange = 0.4f..2.2f)

        Text("Steering Return-to-Center Speed: %.1f".format(profile.steeringReturnSpeed), color = palette.textPrimary, fontSize = 12.sp)
        Slider(value = profile.steeringReturnSpeed, onValueChange = { onUpdateProfile(profile.copy(steeringReturnSpeed = it)) }, valueRange = 0.5f..8.0f)

        Row(horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text("Gyroscope Tilt Steering (Truck / Racing)", color = palette.textPrimary, fontSize = 13.sp)
            Switch(checked = profile.gyroSteeringEnabled, onCheckedChange = { onUpdateProfile(profile.copy(gyroSteeringEnabled = it)) })
        }
        Row(horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text("Controller Vibration / Rumble Feedback", color = palette.textPrimary, fontSize = 13.sp)
            Switch(checked = profile.rumbleEnabled, onCheckedChange = { onUpdateProfile(profile.copy(rumbleEnabled = it)) })
        }
        Row(horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text("Lock Landscape in Controller Mode", color = palette.textPrimary, fontSize = 13.sp)
            Switch(checked = profile.forceLandscape, onCheckedChange = { onUpdateProfile(profile.copy(forceLandscape = it)) })
        }
        Row(horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text("Keep Screen Awake", color = palette.textPrimary, fontSize = 13.sp)
            Switch(checked = keepScreenOn, onCheckedChange = onToggleKeepScreenOn)
        }
        Row(horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text("Immersive Fullscreen Bars", color = palette.textPrimary, fontSize = 13.sp)
            Switch(checked = immersiveMode, onCheckedChange = onToggleImmersive)
        }
    }
}

@Composable
fun PerformanceMonitorScreen(
    telemetry: TelemetrySnapshot,
    palette: SkinPalette
) {
    Column(
        verticalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier
            .fillMaxSize()
            .background(palette.background)
            .padding(16.dp)
    ) {
        Text("REAL-TIME PERFORMANCE & LATENCY DIAGNOSTICS", color = palette.primaryAccent, fontSize = 14.sp, fontWeight = FontWeight.Bold)
        Text("RTT Latency: %.2f ms  |  Jitter: %.2f ms  |  TX Rate: %.0f Hz".format(telemetry.rttMs, telemetry.jitterMs, telemetry.txHz), color = palette.textPrimary, fontSize = 13.sp)
        Text("Rust JNI Encode Time: %.1f µs  |  Packets Sent: ${telemetry.packetsSent}  |  Acked: ${telemetry.packetsAcked}".format(telemetry.encodeTimeUs), color = palette.secondaryAccent, fontSize = 12.sp)
        Text("Last Rumble Motors -> Low: ${telemetry.lastRumbleLow}  High: ${telemetry.lastRumbleHigh}", color = palette.textMuted, fontSize = 12.sp)

        // Latency Waveform Graph
        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .height(180.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(palette.surface)
                .border(1.dp, palette.border, RoundedCornerShape(12.dp))
                .padding(8.dp)
        ) {
            val samples = telemetry.rttHistoryMs
            if (samples.size >= 2) {
                val maxMs = (samples.maxOrNull() ?: 10f).coerceAtLeast(10f)
                val stepX = this.size.width / (samples.size - 1).coerceAtLeast(1)
                val path = Path()
                samples.forEachIndexed { idx, v ->
                    val x = idx * stepX
                    val y = this.size.height - ((v / maxMs).coerceIn(0f, 1f) * (this.size.height - 8f))
                    if (idx == 0) path.moveTo(x, y) else path.lineTo(x, y)
                }
                drawPath(path, color = palette.primaryAccent, style = Stroke(width = 3f))
            } else {
                drawLine(
                    color = palette.border,
                    start = Offset(0f, this.size.height / 2f),
                    end = Offset(this.size.width, this.size.height / 2f),
                    strokeWidth = 2f
                )
            }
        }
    }
}
