package com.nexus.gamebridge.input

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import com.nexus.gamebridge.model.ControllerProfile
import com.nexus.gamebridge.model.LiveControllerVisualState
import com.nexus.gamebridge.model.ProfileMode
import com.nexus.gamebridge.nativebridge.NativeBridge
import com.nexus.gamebridge.nativebridge.ProtocolConstants
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.roundToInt

/**
 * Lock-free, zero-allocation real-time input state accumulator with gyroscope steering fusion,
 * smooth steering return-to-center spring, and Android haptic vibration feedback.
 */
class ControllerInputEngine(context: Context) : SensorEventListener {
    private val sensorManager = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private val rotSensor = sensorManager?.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
    private val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
        vm?.defaultVibrator
    } else {
        @Suppress("DEPRECATION")
        context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
    }

    private val buttonsMask = AtomicInteger(0)
    private val lxRaw = AtomicInteger(0)
    private val lyRaw = AtomicInteger(0)
    private val rxRaw = AtomicInteger(0)
    private val ryRaw = AtomicInteger(0)
    private val ltRaw = AtomicInteger(0)
    private val rtRaw = AtomicInteger(0)
    private val clutchRaw = AtomicInteger(0)
    private val gearState = AtomicInteger(0)
    private val auxFlags = AtomicInteger(ProtocolConstants.AUX_PARKING_BRAKE)

    private val wheelTouchActive = AtomicBoolean(false)
    @Volatile var wheelAngleDegrees: Float = 0f
        private set
    @Volatile private var wheelFilteredState: Float = 0f
    @Volatile private var gyroAngleDeg: Float = 0f
    @Volatile private var gyroRegistered: Boolean = false
    @Volatile private var lastStepNs: Long = System.nanoTime()

    val currentProfile = AtomicReference(ControllerProfile.defaultPresets().first())

    private val _visualState = MutableStateFlow(LiveControllerVisualState())
    val visualState: StateFlow<LiveControllerVisualState> = _visualState.asStateFlow()

    fun updateProfile(profile: ControllerProfile) {
        currentProfile.set(profile)
        syncGyroRegistration(profile.gyroSteeringEnabled &&
            (profile.mode == ProfileMode.TRUCK_SIMULATOR || profile.mode == ProfileMode.RACING))
    }

    fun shutdown() {
        syncGyroRegistration(false)
        neutralizeAll()
    }

    fun neutralizeAll() {
        buttonsMask.set(0)
        lxRaw.set(0)
        lyRaw.set(0)
        rxRaw.set(0)
        ryRaw.set(0)
        ltRaw.set(0)
        rtRaw.set(0)
        clutchRaw.set(0)
        wheelTouchActive.set(false)
        wheelAngleDegrees = 0f
        wheelFilteredState = 0f
        publishVisualSnapshot()
    }

    private fun syncGyroRegistration(enable: Boolean) {
        if (enable && !gyroRegistered && rotSensor != null) {
            sensorManager?.registerListener(this, rotSensor, SensorManager.SENSOR_DELAY_GAME)
            gyroRegistered = true
        } else if (!enable && gyroRegistered) {
            sensorManager?.unregisterListener(this)
            gyroRegistered = false
        }
    }

    fun setButtonBit(mask: Int, pressed: Boolean) {
        while (true) {
            val prev = buttonsMask.get()
            val next = if (pressed) (prev or mask) else (prev and mask.inv())
            if (buttonsMask.compareAndSet(prev, next)) break
        }
    }

    fun setLeftStick(xNorm: Float, yNorm: Float) {
        lxRaw.set((xNorm.coerceIn(-1f, 1f) * 32767f).roundToInt().coerceIn(-32768, 32767))
        lyRaw.set((yNorm.coerceIn(-1f, 1f) * 32767f).roundToInt().coerceIn(-32768, 32767))
    }

    fun setRightStick(xNorm: Float, yNorm: Float) {
        rxRaw.set((xNorm.coerceIn(-1f, 1f) * 32767f).roundToInt().coerceIn(-32768, 32767))
        ryRaw.set((yNorm.coerceIn(-1f, 1f) * 32767f).roundToInt().coerceIn(-32768, 32767))
    }

    fun setLeftTrigger(norm: Float) {
        ltRaw.set((norm.coerceIn(0f, 1f) * 65535f).roundToInt().coerceIn(0, 65535))
    }

    fun setRightTrigger(norm: Float) {
        rtRaw.set((norm.coerceIn(0f, 1f) * 65535f).roundToInt().coerceIn(0, 65535))
    }

    fun setClutch(norm: Float) {
        clutchRaw.set((norm.coerceIn(0f, 1f) * 65535f).roundToInt().coerceIn(0, 65535))
    }

    fun setSteeringWheelTouch(active: Boolean, deltaDegrees: Float) {
        wheelTouchActive.set(active)
        if (active) {
            val halfRange = (currentProfile.get().steeringRangeDeg * 0.5f).coerceIn(90f, 450f)
            wheelAngleDegrees = (wheelAngleDegrees + deltaDegrees).coerceIn(-halfRange, halfRange)
        }
    }

    fun shiftGear(delta: Int) {
        while (true) {
            val prev = gearState.get()
            val next = (prev + delta).coerceIn(-1, 18)
            if (gearState.compareAndSet(prev, next)) break
        }
    }

    fun setGearExact(gear: Int) {
        gearState.set(gear.coerceIn(-1, 18))
    }

    fun toggleAuxLatch(flag: Int) {
        while (true) {
            val prev = auxFlags.get()
            var next = prev xor flag
            // Turning on left blinker turns off right blinker, and vice-versa
            if (flag == ProtocolConstants.AUX_BLINKER_L && (next and ProtocolConstants.AUX_BLINKER_L) != 0) {
                next = next and ProtocolConstants.AUX_BLINKER_R.inv()
            } else if (flag == ProtocolConstants.AUX_BLINKER_R && (next and ProtocolConstants.AUX_BLINKER_R) != 0) {
                next = next and ProtocolConstants.AUX_BLINKER_L.inv()
            }
            if (auxFlags.compareAndSet(prev, next)) break
        }
    }

    fun triggerRumble(lowFreq: Int, highFreq: Int, durationMs: Int) {
        if (!currentProfile.get().rumbleEnabled) return
        val amp = ((lowFreq.coerceIn(0, 255) * 0.65f) + (highFreq.coerceIn(0, 255) * 0.35f))
            .roundToInt()
            .coerceIn(0, 255)
        if (amp < 12) return
        val vib = vibrator ?: return
        if (!vib.hasVibrator()) return
        val dur = durationMs.coerceIn(25, 350).toLong()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vib.vibrate(VibrationEffect.createOneShot(dur, amp))
        } else {
            @Suppress("DEPRECATION")
            vib.vibrate(dur)
        }
    }

    /**
     * Advances wheel return-to-center physics and encodes the live frame into `outBuf` via Rust JNI.
     */
    fun sampleAndEncodeFrame(ctxPtr: Long, timestampUs: Int, outBuf: ByteArray): Int {
        val nowNs = System.nanoTime()
        val dtSec = ((nowNs - lastStepNs).coerceIn(1_000_000L, 100_000_000L)) / 1_000_000_000f
        lastStepNs = nowNs

        val prof = currentProfile.get()
        val halfRange = (prof.steeringRangeDeg * 0.5f).coerceIn(90f, 450f)

        if (prof.gyroSteeringEnabled && !wheelTouchActive.get()) {
            val targetDeg = (gyroAngleDeg / 55f).coerceIn(-1f, 1f) * halfRange
            wheelAngleDegrees += (targetDeg - wheelAngleDegrees) * 0.35f
        } else if (!wheelTouchActive.get() && abs(wheelAngleDegrees) > 0.25f) {
            val rtcStep = prof.steeringReturnSpeed * halfRange * dtSec * 0.8f
            wheelAngleDegrees = if (abs(wheelAngleDegrees) <= rtcStep) {
                0f
            } else if (wheelAngleDegrees > 0f) {
                wheelAngleDegrees - rtcStep
            } else {
                wheelAngleDegrees + rtcStep
            }
        }

        val rawWheelNorm = (wheelAngleDegrees / halfRange).coerceIn(-1f, 1f)
        val wheelI16 = if (NativeBridge.isLoaded) {
            NativeBridge.nativeApplySteeringMath(
                rawWheelNorm,
                prof.steeringRangeDeg,
                0.015f,
                prof.steeringSensitivity,
                prof.steeringCurveGamma,
                wheelFilteredState,
                0.85f
            )
        } else {
            (rawWheelNorm * 32767f).roundToInt()
        }
        wheelFilteredState = wheelI16 / 32767f

        return NativeBridge.nativeEncodeInputState(
            ctxPtr = ctxPtr,
            buttons = buttonsMask.get(),
            lx = lxRaw.get(),
            ly = lyRaw.get(),
            rx = rxRaw.get(),
            ry = ryRaw.get(),
            lt = ltRaw.get(),
            rt = rtRaw.get(),
            wheelAngle = wheelI16,
            clutch = clutchRaw.get(),
            gear = gearState.get(),
            profileMode = prof.mode.code,
            auxFlags = auxFlags.get(),
            timestampUs = timestampUs,
            outBuf = outBuf
        )
    }

    /** Builds an 11-byte standard HID Gamepad report for BluetoothHidDevice mode. */
    fun buildHidReport(outReport: ByteArray) {
        val b = buttonsMask.get()
        val lxByte = ((lxRaw.get() / 256) and 0xFF).toByte()
        val lyByte = (((-lyRaw.get()) / 256) and 0xFF).toByte()
        val rxByte = ((rxRaw.get() / 256) and 0xFF).toByte()
        val ryByte = (((-ryRaw.get()) / 256) and 0xFF).toByte()
        val halfRange = (currentProfile.get().steeringRangeDeg * 0.5f).coerceIn(90f, 450f)
        val wheelByte = (((wheelAngleDegrees / halfRange).coerceIn(-1f, 1f) * 127f).roundToInt() and 0xFF).toByte()
        val ltByte = ((ltRaw.get() shr 8) and 0xFF).toByte()
        val rtByte = ((rtRaw.get() shr 8) and 0xFF).toByte()

        outReport[0] = (b and 0xFF).toByte()
        outReport[1] = ((b shr 8) and 0xFF).toByte()
        outReport[2] = ((b shr 16) and 0xFF).toByte()
        outReport[3] = lxByte
        outReport[4] = lyByte
        outReport[5] = rxByte
        outReport[6] = ryByte
        outReport[7] = ltByte
        outReport[8] = rtByte
        outReport[9] = wheelByte
        outReport[10] = (gearState.get() and 0xFF).toByte()
    }

    fun publishVisualSnapshot() {
        val aux = auxFlags.get()
        _visualState.value = LiveControllerVisualState(
            lx = lxRaw.get() / 32767f,
            ly = lyRaw.get() / 32767f,
            rx = rxRaw.get() / 32767f,
            ry = ryRaw.get() / 32767f,
            lt = ltRaw.get() / 65535f,
            rt = rtRaw.get() / 65535f,
            clutch = clutchRaw.get() / 65535f,
            wheelDegrees = wheelAngleDegrees,
            gear = gearState.get(),
            engineOn = (aux and ProtocolConstants.AUX_ENGINE_RUNNING) != 0,
            parkingBrakeOn = (aux and ProtocolConstants.AUX_PARKING_BRAKE) != 0,
            headlightsOn = (aux and ProtocolConstants.AUX_HEADLIGHTS) != 0,
            leftBlinkerOn = (aux and ProtocolConstants.AUX_BLINKER_L) != 0,
            rightBlinkerOn = (aux and ProtocolConstants.AUX_BLINKER_R) != 0,
            cruiseOn = (aux and ProtocolConstants.AUX_CRUISE_ACTIVE) != 0,
            activeButtonsMask = buttonsMask.get()
        )
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (event.sensor.type == Sensor.TYPE_GAME_ROTATION_VECTOR && event.values.size >= 4) {
            val rotMat = FloatArray(9)
            val orientation = FloatArray(3)
            SensorManager.getRotationMatrixFromVector(rotMat, event.values)
            SensorManager.getOrientation(rotMat, orientation)
            val rollDeg = Math.toDegrees(asin(rotMat[7].toDouble().coerceIn(-1.0, 1.0))).toFloat()
            val raw = if (abs(rollDeg) < 2.2f) 0f else rollDeg
            gyroAngleDeg = gyroAngleDeg * 0.68f + raw * 0.32f
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
