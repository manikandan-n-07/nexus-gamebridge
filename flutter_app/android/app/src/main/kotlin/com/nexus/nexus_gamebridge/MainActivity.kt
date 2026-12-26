package com.nexus.nexus_gamebridge

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.WindowManager
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.net.NetworkInterface
import kotlin.math.abs
import kotlin.math.asin

class MainActivity : FlutterActivity(), SensorEventListener {
    private val channelName = "com.nexus.gamebridge/device"
    private val gyroChannelName = "com.nexus.gamebridge/gyro"

    private var gyroSink: EventChannel.EventSink? = null
    private var sensorManager: SensorManager? = null
    private var rotSensor: Sensor? = null
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        rotSensor = sensorManager?.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        runOnUiThread {
                            if (enabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                        }
                        result.success(true)
                    }
                    "setImmersive" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        runOnUiThread {
                            WindowCompat.setDecorFitsSystemWindows(window, false)
                            val ctrl = WindowInsetsControllerCompat(window, window.decorView)
                            if (enabled) {
                                ctrl.hide(WindowInsetsCompat.Type.systemBars())
                                ctrl.systemBarsBehavior =
                                    WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                            } else {
                                ctrl.show(WindowInsetsCompat.Type.systemBars())
                            }
                        }
                        result.success(true)
                    }
                    "vibrate" -> {
                        val low = (call.argument<Int>("low") ?: 0).coerceIn(0, 255)
                        val high = (call.argument<Int>("high") ?: 0).coerceIn(0, 255)
                        val dur = (call.argument<Int>("durationMs") ?: 120).coerceIn(20, 350).toLong()
                        triggerVibration(low, high, dur)
                        result.success(true)
                    }
                    "loadPrefs" -> {
                        val prefs = getSharedPreferences("nexus_flutter_prefs", Context.MODE_PRIVATE)
                        result.success(prefs.getString("state_json", null))
                    }
                    "savePrefs" -> {
                        val json = call.argument<String>("json") ?: ""
                        val prefs = getSharedPreferences("nexus_flutter_prefs", Context.MODE_PRIVATE)
                        prefs.edit().putString("state_json", json).apply()
                        result.success(true)
                    }
                    "acquireMulticastLock" -> {
                        try {
                            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                            if (multicastLock == null) {
                                multicastLock = wifi?.createMulticastLock("nexus_discovery")?.apply {
                                    setReferenceCounted(false)
                                }
                            }
                            if (multicastLock?.isHeld == false) {
                                multicastLock?.acquire()
                            }
                        } catch (_: Exception) {
                        }
                        result.success(true)
                    }
                    "releaseMulticastLock" -> {
                        try {
                            if (multicastLock?.isHeld == true) {
                                multicastLock?.release()
                            }
                        } catch (_: Exception) {
                        }
                        result.success(true)
                    }
                    "getNetworkHints" -> {
                        result.success(collectNetworkHints())
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, gyroChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    gyroSink = events
                    rotSensor?.let {
                        sensorManager?.registerListener(
                            this@MainActivity,
                            it,
                            SensorManager.SENSOR_DELAY_GAME
                        )
                    }
                }

                override fun onCancel(arguments: Any?) {
                    gyroSink = null
                    sensorManager?.unregisterListener(this@MainActivity)
                }
            })
    }

    private fun triggerVibration(low: Int, high: Int, durationMs: Long) {
        val amp = ((low * 0.65) + (high * 0.35)).toInt().coerceIn(0, 255)
        if (amp < 12) return
        val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
            vm?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
        if (vibrator == null || !vibrator.hasVibrator()) return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(VibrationEffect.createOneShot(durationMs, amp))
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(durationMs)
            }
        } catch (_: Exception) {
        }
    }

    private fun collectNetworkHints(): Map<String, List<String>> {
        val broadcasts = linkedSetOf("255.255.255.255")
        val usbGateways = linkedSetOf<String>()
        val localIps = linkedSetOf<String>()
        try {
            val ifaces = NetworkInterface.getNetworkInterfaces()
            while (ifaces != null && ifaces.hasMoreElements()) {
                val nif = ifaces.nextElement()
                val nameLower = nif.name.lowercase()
                for (ia in nif.interfaceAddresses) {
                    val addr = ia.address
                    if (addr is Inet4Address && !addr.isLoopbackAddress) {
                        val ip = addr.hostAddress ?: continue
                        localIps.add("$nameLower=$ip")
                        ia.broadcast?.hostAddress?.let { broadcasts.add(it) }
                        val parts = ip.split(".")
                        if (parts.size == 4) {
                            broadcasts.add("${parts[0]}.${parts[1]}.${parts[2]}.255")
                            if (nameLower.contains("rndis") || nameLower.contains("usb")) {
                                usbGateways.add("${parts[0]}.${parts[1]}.${parts[2]}.1")
                            }
                        }
                    }
                }
            }
        } catch (_: Exception) {
        }
        return mapOf(
            "broadcasts" to broadcasts.toList(),
            "usbGateways" to usbGateways.toList(),
            "localIps" to localIps.toList()
        )
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (event.sensor.type == Sensor.TYPE_GAME_ROTATION_VECTOR && event.values.size >= 4) {
            val rotMat = FloatArray(9)
            SensorManager.getRotationMatrixFromVector(rotMat, event.values)
            val rollDeg = Math.toDegrees(asin(rotMat[7].toDouble().coerceIn(-1.0, 1.0)))
            val clean = if (abs(rollDeg) < 2.2) 0.0 else rollDeg
            gyroSink?.success(clean)
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    override fun onDestroy() {
        sensorManager?.unregisterListener(this)
        try {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        } catch (_: Exception) {
        }
        super.onDestroy()
    }
}
