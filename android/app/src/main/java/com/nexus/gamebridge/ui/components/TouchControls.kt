package com.nexus.gamebridge.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nexus.gamebridge.nativebridge.ProtocolConstants
import com.nexus.gamebridge.ui.theme.SkinPalette
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.roundToInt
import kotlin.math.sin

@Composable
fun AnalogStickControl(
    label: String,
    palette: SkinPalette,
    size: Dp = 148.dp,
    onMove: (xNorm: Float, yNorm: Float) -> Unit
) {
    var knobX by remember { mutableFloatStateOf(0f) }
    var knobY by remember { mutableFloatStateOf(0f) }
    var active by remember { mutableStateOf(false) }

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(size)
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    active = true
                    val cx = this.size.width / 2f
                    val cy = this.size.height / 2f
                    val maxR = (this.size.width * 0.36f).coerceAtLeast(16f)

                    fun update(pos: Offset) {
                        val dx = pos.x - cx
                        val dy = pos.y - cy
                        val dist = hypot(dx, dy)
                        val clamped = dist.coerceAtMost(maxR)
                        val nx = if (dist > 1e-3f) (dx / dist) * (clamped / maxR) else 0f
                        val ny = if (dist > 1e-3f) (dy / dist) * (clamped / maxR) else 0f
                        knobX = nx
                        knobY = ny
                        onMove(nx, -ny) // +Y is up in controller model
                    }

                    update(down.position)
                    do {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id }
                        if (change == null || !change.pressed) break
                        update(change.position)
                        change.consume()
                    } while (true)

                    active = false
                    knobX = 0f
                    knobY = 0f
                    onMove(0f, 0f)
                }
            }
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val r = this.size.minDimension / 2f
            val center = Offset(r, r)
            drawCircle(color = palette.surface, radius = r - 2f, center = center)
            drawCircle(
                color = if (active) palette.primaryAccent else palette.border,
                radius = r - 2f,
                center = center,
                style = Stroke(width = if (active) 3.5f else 2f)
            )
            // Inner deadzone guide ring
            drawCircle(
                color = palette.border.copy(alpha = 0.45f),
                radius = r * 0.25f,
                center = center,
                style = Stroke(width = 1.5f)
            )
            val travel = r * 0.62f
            val thumbCenter = Offset(center.x + knobX * travel, center.y + knobY * travel)
            drawCircle(
                color = if (active) palette.primaryAccent else palette.card,
                radius = r * 0.34f,
                center = thumbCenter
            )
            drawCircle(
                color = palette.primaryAccent,
                radius = r * 0.34f,
                center = thumbCenter,
                style = Stroke(width = 2.5f)
            )
        }
        Text(
            text = label,
            color = palette.textMuted.copy(alpha = 0.7f),
            fontSize = 10.sp,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 6.dp)
        )
    }
}

@Composable
fun TactileButtonControl(
    label: String,
    accentColor: Color,
    palette: SkinPalette,
    width: Dp = 58.dp,
    height: Dp = 58.dp,
    circular: Boolean = true,
    isLatched: Boolean = false,
    onPressChanged: (Boolean) -> Unit
) {
    var pressed by remember { mutableStateOf(false) }
    val shape = if (circular) CircleShape else RoundedCornerShape(12.dp)
    val lit = pressed || isLatched

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(width = width, height = height)
            .clip(shape)
            .background(if (lit) accentColor.copy(alpha = 0.28f) else palette.card)
            .border(if (lit) 2.2.dp else 1.2.dp, if (lit) accentColor else palette.border, shape)
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    pressed = true
                    onPressChanged(true)
                    do {
                        val event = awaitPointerEvent()
                        val ch = event.changes.firstOrNull { it.id == down.id }
                        if (ch == null || !ch.pressed) break
                        ch.consume()
                    } while (true)
                    pressed = false
                    onPressChanged(false)
                }
            }
    ) {
        Text(
            text = label,
            color = if (lit) accentColor else palette.textPrimary,
            fontSize = if (label.length <= 2) 18.sp else 11.sp,
            fontWeight = FontWeight.Bold
        )
    }
}

@Composable
fun DpadControl(
    palette: SkinPalette,
    size: Dp = 142.dp,
    onMaskChanged: (up: Boolean, down: Boolean, left: Boolean, right: Boolean) -> Unit
) {
    var curUp by remember { mutableStateOf(false) }
    var curDown by remember { mutableStateOf(false) }
    var curLeft by remember { mutableStateOf(false) }
    var curRight by remember { mutableStateOf(false) }

    Box(
        modifier = Modifier
            .size(size)
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    fun eval(pos: Offset) {
                        val nx = (pos.x / this.size.width) * 2f - 1f
                        val ny = (pos.y / this.size.height) * 2f - 1f
                        curUp = ny < -0.25f
                        curDown = ny > 0.25f
                        curLeft = nx < -0.25f
                        curRight = nx > 0.25f
                        onMaskChanged(curUp, curDown, curLeft, curRight)
                    }
                    eval(down.position)
                    do {
                        val event = awaitPointerEvent()
                        val ch = event.changes.firstOrNull { it.id == down.id }
                        if (ch == null || !ch.pressed) break
                        eval(ch.position)
                        ch.consume()
                    } while (true)
                    curUp = false; curDown = false; curLeft = false; curRight = false
                    onMaskChanged(false, false, false, false)
                }
            }
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val w = this.size.width
            val h = this.size.height
            val arm = w * 0.34f
            drawCircle(color = palette.surface.copy(alpha = 0.7f), radius = w * 0.48f)
            // Up, Down, Left, Right segments
            drawRoundRect(
                color = if (curUp) palette.primaryAccent else palette.card,
                topLeft = Offset((w - arm) / 2f, 4f),
                size = androidx.compose.ui.geometry.Size(arm, h * 0.36f)
            )
            drawRoundRect(
                color = if (curDown) palette.primaryAccent else palette.card,
                topLeft = Offset((w - arm) / 2f, h * 0.60f),
                size = androidx.compose.ui.geometry.Size(arm, h * 0.36f)
            )
            drawRoundRect(
                color = if (curLeft) palette.primaryAccent else palette.card,
                topLeft = Offset(4f, (h - arm) / 2f),
                size = androidx.compose.ui.geometry.Size(w * 0.36f, arm)
            )
            drawRoundRect(
                color = if (curRight) palette.primaryAccent else palette.card,
                topLeft = Offset(w * 0.60f, (h - arm) / 2f),
                size = androidx.compose.ui.geometry.Size(w * 0.36f, arm)
            )
        }
    }
}

@Composable
fun AnalogPedalOrTriggerControl(
    label: String,
    accentColor: Color,
    palette: SkinPalette,
    width: Dp = 74.dp,
    height: Dp = 156.dp,
    onValueChanged: (Float) -> Unit
) {
    var level by remember { mutableFloatStateOf(0f) }

    Box(
        modifier = Modifier
            .width(width)
            .height(height)
            .clip(RoundedCornerShape(14.dp))
            .background(palette.surface)
            .border(1.5.dp, if (level > 0.02f) accentColor else palette.border, RoundedCornerShape(14.dp))
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    fun eval(pos: Offset) {
                        val norm = (1f - (pos.y / this.size.height)).coerceIn(0f, 1f)
                        level = norm
                        onValueChanged(norm)
                    }
                    eval(down.position)
                    do {
                        val event = awaitPointerEvent()
                        val ch = event.changes.firstOrNull { it.id == down.id }
                        if (ch == null || !ch.pressed) break
                        eval(ch.position)
                        ch.consume()
                    } while (true)
                    level = 0f
                    onValueChanged(0f)
                }
            }
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val fillH = this.size.height * level
            drawRect(
                color = accentColor.copy(alpha = 0.36f),
                topLeft = Offset(0f, this.size.height - fillH),
                size = androidx.compose.ui.geometry.Size(this.size.width, fillH)
            )
        }
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.SpaceBetween,
            modifier = Modifier.fillMaxSize().padding(vertical = 10.dp)
        ) {
            Text(
                text = "${(level * 100f).roundToInt()}%",
                color = accentColor,
                fontSize = 12.sp,
                fontWeight = FontWeight.Bold
            )
            Text(
                text = label,
                color = palette.textPrimary,
                fontSize = 11.sp,
                fontWeight = FontWeight.Bold
            )
        }
    }
}

@Composable
fun SteeringWheelControl(
    wheelDegrees: Float,
    rangeDegrees: Float,
    palette: SkinPalette,
    size: Dp = 200.dp,
    onWheelTouch: (active: Boolean, deltaDeg: Float) -> Unit
) {
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(size)
            .pointerInput(rangeDegrees) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    val cx = this.size.width / 2f
                    val cy = this.size.height / 2f
                    var prevAngle = atan2((down.position.y - cy).toDouble(), (down.position.x - cx).toDouble())
                    onWheelTouch(true, 0f)
                    do {
                        val event = awaitPointerEvent()
                        val ch = event.changes.firstOrNull { it.id == down.id }
                        if (ch == null || !ch.pressed) break
                        val curAngle = atan2((ch.position.y - cy).toDouble(), (ch.position.x - cx).toDouble())
                        var deltaRad = curAngle - prevAngle
                        if (deltaRad > PI) deltaRad -= 2.0 * PI
                        if (deltaRad < -PI) deltaRad += 2.0 * PI
                        prevAngle = curAngle
                        val deltaDeg = Math.toDegrees(deltaRad).toFloat()
                        onWheelTouch(true, deltaDeg)
                        ch.consume()
                    } while (true)
                    onWheelTouch(false, 0f)
                }
            }
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val r = this.size.minDimension / 2f - 10f
            val c = Offset(this.size.width / 2f, this.size.height / 2f)
            // Outer wheel rim
            drawCircle(color = palette.surface, radius = r, center = c)
            drawCircle(color = palette.card, radius = r, center = c, style = Stroke(width = 22f))
            drawCircle(color = palette.primaryAccent, radius = r + 9f, center = c, style = Stroke(width = 2.5f))

            val rad = Math.toRadians((wheelDegrees - 90f).toDouble()).toFloat()
            val spokeLeft = Math.toRadians((wheelDegrees + 160f).toDouble()).toFloat()
            val spokeRight = Math.toRadians((wheelDegrees + 20f).toDouble()).toFloat()
            val spokeDown = Math.toRadians((wheelDegrees + 90f).toDouble()).toFloat()

            // Spokes
            for (a in listOf(spokeLeft, spokeRight, spokeDown)) {
                drawLine(
                    color = palette.border,
                    start = c,
                    end = Offset(c.x + cos(a) * (r - 6f), c.y + sin(a) * (r - 6f)),
                    strokeWidth = 14f,
                    cap = StrokeCap.Round
                )
            }
            // Top center racing stripe marker
            drawLine(
                color = palette.secondaryAccent,
                start = Offset(c.x + cos(rad) * (r - 12f), c.y + sin(rad) * (r - 12f)),
                end = Offset(c.x + cos(rad) * (r + 12f), c.y + sin(rad) * (r + 12f)),
                strokeWidth = 8f,
                cap = StrokeCap.Round
            )
            // Center hub
            drawCircle(color = palette.card, radius = r * 0.27f, center = c)
            drawCircle(color = palette.primaryAccent, radius = r * 0.27f, center = c, style = Stroke(width = 2.5f))
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(
                text = "${wheelDegrees.roundToInt()}°",
                color = palette.primaryAccent,
                fontSize = 15.sp,
                fontWeight = FontWeight.Bold
            )
            Text(
                text = "/${rangeDegrees.roundToInt()}°",
                color = palette.textMuted,
                fontSize = 9.sp
            )
        }
    }
}

@Composable
fun EditableControlWrapper(
    editMode: Boolean,
    label: String,
    palette: SkinPalette,
    onDragDeltaFraction: (dxFrac: Float, dyFrac: Float) -> Unit,
    content: @Composable () -> Unit
) {
    Box(
        modifier = if (editMode) {
            Modifier
                .border(1.5.dp, palette.secondaryAccent, RoundedCornerShape(10.dp))
                .background(palette.secondaryAccent.copy(alpha = 0.08f), RoundedCornerShape(10.dp))
                .pointerInput(label) {
                    detectDragGestures { change, dragAmount ->
                        change.consume()
                        onDragDeltaFraction(dragAmount.x, dragAmount.y)
                    }
                }
        } else {
            Modifier
        }
    ) {
        content()
        if (editMode) {
            Text(
                text = label,
                color = palette.secondaryAccent,
                fontSize = 8.sp,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.align(Alignment.TopCenter)
            )
        }
    }
}

@Composable
fun HShifterOverlay(
    currentGear: Int,
    palette: SkinPalette,
    onSelectGear: (Int) -> Unit
) {
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = Modifier
            .clip(RoundedCornerShape(12.dp))
            .background(palette.surface.copy(alpha = 0.94f))
            .border(1.2.dp, palette.primaryAccent, RoundedCornerShape(12.dp))
            .padding(8.dp)
    ) {
        Text("H-SHIFTER", color = palette.primaryAccent, fontSize = 10.sp, fontWeight = FontWeight.Bold)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.padding(top = 4.dp)) {
            listOf(1 to "1", 3 to "3", 5 to "5", -1 to "R").forEach { (g, lbl) ->
                TactileButtonControl(lbl, palette.secondaryAccent, palette, 38.dp, 38.dp, false, currentGear == g) { down ->
                    if (down) onSelectGear(g)
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.padding(top = 6.dp)) {
            listOf(2 to "2", 4 to "4", 6 to "6", 0 to "N").forEach { (g, lbl) ->
                TactileButtonControl(lbl, palette.primaryAccent, palette, 38.dp, 38.dp, false, currentGear == g) { down ->
                    if (down) onSelectGear(g)
                }
            }
        }
    }
}
