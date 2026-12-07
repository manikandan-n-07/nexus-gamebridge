package com.nexus.gamebridge

import com.nexus.gamebridge.model.ControllerProfile
import com.nexus.gamebridge.model.ControllerSkin
import com.nexus.gamebridge.model.ProfileMode
import com.nexus.gamebridge.nativebridge.ProtocolConstants
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ProtocolAndProfileTest {
    @Test
    fun defaultPresetsCoverAllFourRequiredModes() {
        val presets = ControllerProfile.defaultPresets()
        assertEquals(4, presets.size)
        assertTrue(presets.any { it.mode == ProfileMode.PS5_GAMEPAD })
        assertTrue(presets.any { it.mode == ProfileMode.TRUCK_SIMULATOR })
        assertTrue(presets.any { it.mode == ProfileMode.RACING })
        assertTrue(presets.any { it.mode == ProfileMode.CUSTOM })
    }

    @Test
    fun ps5LayoutContainsAllEssentialControls() {
        val ps5 = ControllerProfile.defaultPresets().first { it.mode == ProfileMode.PS5_GAMEPAD }
        val ids = ps5.elements.map { it.id }.toSet()
        assertTrue(ids.containsAll(listOf("l1", "r1", "l2", "r2", "l3", "r3", "dpad", "face", "left_stick", "right_stick", "create", "options", "ps")))
        assertEquals(ProtocolConstants.BTN_CROSS_A, ps5.buttonAssignments["cross"])
        assertEquals(ProtocolConstants.BTN_TRIANGLE_Y, ps5.buttonAssignments["triangle"])
    }

    @Test
    fun truckSimulatorPresetHas360SteeringAndPedals() {
        val truck = ControllerProfile.defaultPresets().first { it.mode == ProfileMode.TRUCK_SIMULATOR }
        assertEquals(360f, truck.steeringRangeDeg, 0.01f)
        val ids = truck.elements.map { it.id }.toSet()
        assertTrue(ids.containsAll(listOf("wheel", "clutch", "brake", "throttle")))
    }

    @Test
    fun controllerSkinsAndModesRoundtrip() {
        for (skin in ControllerSkin.entries) {
            assertEquals(skin, ControllerSkin.fromName(skin.name))
        }
        for (mode in ProfileMode.entries) {
            assertEquals(mode, ProfileMode.fromCode(mode.code))
        }
    }

    @Test
    fun qrPairingUriParsingFormatMatchesSpec() {
        val sample = "nxgb://pair?host=192.168.1.42&udp=48720&usb=48722&pin=482915&name=NEXUS_PC"
        val query = sample.substringAfter('?')
        val map = query.split('&').associate {
            val eq = it.indexOf('=')
            it.substring(0, eq) to it.substring(eq + 1)
        }
        assertEquals("192.168.1.42", map["host"])
        assertEquals("48720", map["udp"])
        assertEquals("482915", map["pin"])
        assertFalse(sample.contains("http://"))
        assertNotNull(map["usb"])
    }
}
