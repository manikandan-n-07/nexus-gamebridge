package com.nexus.gamebridge.data

import android.content.Context
import android.util.Base64
import com.nexus.gamebridge.model.ControlElementLayout
import com.nexus.gamebridge.model.ControllerProfile
import com.nexus.gamebridge.model.ControllerSkin
import com.nexus.gamebridge.model.ProfileMode
import org.json.JSONArray
import org.json.JSONObject

/**
 * Pure offline local persistence using Android SharedPreferences + org.json.
 * Stores unlimited user profiles, button assignments, layout coordinates, and paired PC keys locally.
 */
class OfflineRepository(context: Context) {
    private val prefs = context.getSharedPreferences("nexus_gamebridge_offline_v1", Context.MODE_PRIVATE)

    fun loadProfiles(): List<ControllerProfile> {
        val raw = prefs.getString(KEY_PROFILES_JSON, null)
        if (raw.isNullOrBlank()) {
            val defaults = ControllerProfile.defaultPresets()
            saveProfiles(defaults)
            return defaults
        }
        return parseProfilesJson(raw).ifEmpty {
            val defaults = ControllerProfile.defaultPresets()
            saveProfiles(defaults)
            defaults
        }
    }

    fun saveProfiles(profiles: List<ControllerProfile>) {
        prefs.edit().putString(KEY_PROFILES_JSON, serializeProfilesJson(profiles)).apply()
    }

    fun getActiveProfileId(): String =
        prefs.getString(KEY_ACTIVE_PROFILE_ID, "ps5-default") ?: "ps5-default"

    fun setActiveProfileId(id: String) {
        prefs.edit().putString(KEY_ACTIVE_PROFILE_ID, id).apply()
    }

    fun getLastManualIp(): String =
        prefs.getString(KEY_LAST_IP, "192.168.1.100") ?: "192.168.1.100"

    fun setLastManualIp(ip: String) {
        prefs.edit().putString(KEY_LAST_IP, ip).apply()
    }

    fun getLastPin(): String = prefs.getString(KEY_LAST_PIN, "") ?: ""

    fun setLastPin(pin: String) {
        prefs.edit().putString(KEY_LAST_PIN, pin).apply()
    }

    fun savePairedKey(hostKey: String, keyBytes: ByteArray, epoch: Int) {
        val b64 = Base64.encodeToString(keyBytes, Base64.NO_WRAP)
        prefs.edit()
            .putString("psk_$hostKey", b64)
            .putInt("epoch_$hostKey", epoch)
            .apply()
    }

    fun loadPairedKey(hostKey: String): Pair<ByteArray, Int>? {
        val b64 = prefs.getString("psk_$hostKey", null) ?: return null
        val epoch = prefs.getInt("epoch_$hostKey", 0)
        if (epoch <= 0) return null
        val bytes = try {
            Base64.decode(b64, Base64.NO_WRAP)
        } catch (_: IllegalArgumentException) {
            return null
        }
        return if (bytes.size == 32) bytes to epoch else null
    }

    fun isKeepScreenOn(): Boolean = prefs.getBoolean(KEY_KEEP_SCREEN_ON, true)
    fun setKeepScreenOn(v: Boolean) = prefs.edit().putBoolean(KEY_KEEP_SCREEN_ON, v).apply()

    fun isImmersiveFullscreen(): Boolean = prefs.getBoolean(KEY_IMMERSIVE, true)
    fun setImmersiveFullscreen(v: Boolean) = prefs.edit().putBoolean(KEY_IMMERSIVE, v).apply()

    companion object {
        private const val KEY_PROFILES_JSON = "profiles_json"
        private const val KEY_ACTIVE_PROFILE_ID = "active_profile_id"
        private const val KEY_LAST_IP = "last_manual_ip"
        private const val KEY_LAST_PIN = "last_pin"
        private const val KEY_KEEP_SCREEN_ON = "keep_screen_on"
        private const val KEY_IMMERSIVE = "immersive_fullscreen"

        fun serializeProfilesJson(profiles: List<ControllerProfile>): String {
            val arr = JSONArray()
            for (p in profiles) {
                val obj = JSONObject()
                obj.put("id", p.id)
                obj.put("name", p.name)
                obj.put("mode", p.mode.code)
                obj.put("skin", p.skin.name)
                obj.put("pollingHz", p.pollingHz)
                obj.put("leftStickDeadzone", p.leftStickDeadzone.toDouble())
                obj.put("rightStickDeadzone", p.rightStickDeadzone.toDouble())
                obj.put("stickSensitivity", p.stickSensitivity.toDouble())
                obj.put("steeringRangeDeg", p.steeringRangeDeg.toDouble())
                obj.put("steeringSensitivity", p.steeringSensitivity.toDouble())
                obj.put("steeringCurveGamma", p.steeringCurveGamma.toDouble())
                obj.put("steeringReturnSpeed", p.steeringReturnSpeed.toDouble())
                obj.put("pedalMinThreshold", p.pedalMinThreshold.toDouble())
                obj.put("pedalMaxThreshold", p.pedalMaxThreshold.toDouble())
                obj.put("gyroSteeringEnabled", p.gyroSteeringEnabled)
                obj.put("rumbleEnabled", p.rumbleEnabled)
                obj.put("forceLandscape", p.forceLandscape)

                val assignObj = JSONObject()
                for ((k, v) in p.buttonAssignments) {
                    assignObj.put(k, v)
                }
                obj.put("buttonAssignments", assignObj)

                val elemArr = JSONArray()
                for (el in p.elements) {
                    val eo = JSONObject()
                    eo.put("id", el.id)
                    eo.put("label", el.label)
                    eo.put("x", el.xFraction.toDouble())
                    eo.put("y", el.yFraction.toDouble())
                    eo.put("scale", el.scale.toDouble())
                    eo.put("bitMask", el.bitMask)
                    elemArr.put(eo)
                }
                obj.put("elements", elemArr)
                arr.put(obj)
            }
            return arr.toString()
        }

        fun parseProfilesJson(raw: String): List<ControllerProfile> {
            return try {
                val arr = JSONArray(raw)
                val out = ArrayList<ControllerProfile>(arr.length())
                for (i in 0 until arr.length()) {
                    val obj = arr.getJSONObject(i)
                    val mode = ProfileMode.fromCode(obj.optInt("mode", 0))
                    val assignMap = mutableMapOf<String, Int>()
                    val assignObj = obj.optJSONObject("buttonAssignments")
                    if (assignObj != null) {
                        val keys = assignObj.keys()
                        while (keys.hasNext()) {
                            val k = keys.next()
                            assignMap[k] = assignObj.optInt(k, 0)
                        }
                    }

                    val elems = mutableListOf<ControlElementLayout>()
                    val elemArr = obj.optJSONArray("elements")
                    if (elemArr != null) {
                        for (j in 0 until elemArr.length()) {
                            val eo = elemArr.getJSONObject(j)
                            elems.add(
                                ControlElementLayout(
                                    id = eo.getString("id"),
                                    label = eo.optString("label", eo.getString("id")),
                                    xFraction = eo.optDouble("x", 0.5).toFloat(),
                                    yFraction = eo.optDouble("y", 0.5).toFloat(),
                                    scale = eo.optDouble("scale", 1.0).toFloat(),
                                    bitMask = eo.optInt("bitMask", 0)
                                )
                            )
                        }
                    }

                    out.add(
                        ControllerProfile(
                            id = obj.getString("id"),
                            name = obj.getString("name"),
                            mode = mode,
                            skin = ControllerSkin.fromName(obj.optString("skin", "")),
                            pollingHz = obj.optInt("pollingHz", 120),
                            leftStickDeadzone = obj.optDouble("leftStickDeadzone", 0.06).toFloat(),
                            rightStickDeadzone = obj.optDouble("rightStickDeadzone", 0.06).toFloat(),
                            stickSensitivity = obj.optDouble("stickSensitivity", 1.0).toFloat(),
                            steeringRangeDeg = obj.optDouble("steeringRangeDeg", 360.0).toFloat(),
                            steeringSensitivity = obj.optDouble("steeringSensitivity", 1.0).toFloat(),
                            steeringCurveGamma = obj.optDouble("steeringCurveGamma", 1.3).toFloat(),
                            steeringReturnSpeed = obj.optDouble("steeringReturnSpeed", 3.5).toFloat(),
                            pedalMinThreshold = obj.optDouble("pedalMinThreshold", 0.02).toFloat(),
                            pedalMaxThreshold = obj.optDouble("pedalMaxThreshold", 0.98).toFloat(),
                            gyroSteeringEnabled = obj.optBoolean("gyroSteeringEnabled", false),
                            rumbleEnabled = obj.optBoolean("rumbleEnabled", true),
                            forceLandscape = obj.optBoolean("forceLandscape", true),
                            buttonAssignments = assignMap.ifEmpty { ControllerProfile.defaultButtonAssignments() },
                            elements = elems.ifEmpty { ControllerProfile.defaultLayoutFor(mode) }
                        )
                    )
                }
                out
            } catch (_: Exception) {
                emptyList()
            }
        }
    }
}
