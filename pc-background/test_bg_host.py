"""Automated unit and live ViGEmBus XInput E2E tests for pc-background."""

from __future__ import annotations

import logging
import socket
import struct
import sys
import time
import unittest
from pathlib import Path

PC_BG_DIR = Path(__file__).resolve().parent
if str(PC_BG_DIR) not in sys.path:
    sys.path.insert(0, str(PC_BG_DIR))

from controller_mapper import (
    ControllerMapper,
    MODE_TRUCK_SIMULATOR,
    MappingConfig,
    XUSB_A,
    XUSB_B,
    XUSB_DPAD_LEFT,
    XUSB_LEFT_SHOULDER,
    XUSB_RIGHT_SHOULDER,
)
from keyboard_win32 import AtsKeyboardBridge
from nexus_bg_host import NexusBackgroundHost
from nxgb_protocol import (
    ControllerInputState,
    DIR_CLIENT_TO_SERVER,
    DIR_SERVER_TO_CLIENT,
    PKT_DISCONNECT,
    PKT_DISCOVERY_QUERY,
    PKT_DISCOVERY_REPLY,
    PKT_INPUT_STATE,
    PKT_PAIR_CHALLENGE,
    PKT_PAIR_CONFIRM,
    PKT_PAIR_REQUEST,
    PKT_PING,
    PKT_PONG,
    ReplayWindow,
    SessionCipher,
    chacha20_poly1305_decrypt,
    chacha20_poly1305_encrypt,
    compute_pair_proof,
    crc32c,
    decode_frame,
    derive_pairing_key,
    encode_frame,
)
from vigem_ctypes import probe_vigem_installed, read_xinput_state


def _pack_input(state: ControllerInputState) -> bytes:
    return struct.pack(
        "<IhhhhHHhHbBH",
        state.buttons,
        state.lx,
        state.ly,
        state.rx,
        state.ry,
        state.lt,
        state.rt,
        state.wheel_angle,
        state.clutch,
        state.gear,
        state.profile_mode,
        state.aux_flags,
    )


class ProtocolAndMappingTests(unittest.TestCase):
    def test_crc32c_and_rfc8439_chacha20_poly1305_vectors(self) -> None:
        self.assertEqual(crc32c(b"123456789"), 0xE3069283)

        key = bytes(range(0x80, 0xA0))
        nonce = bytes.fromhex("070000004041424344454647")
        aad = bytes.fromhex("50515253c0c1c2c3c4c5c6c7")
        pt = b"Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
        expected_ct = bytes.fromhex(
            "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6"
            "3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36"
            "92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc"
            "3ff4def08e4b7a9de576d26586cec64b6116"
        )
        expected_tag = bytes.fromhex("1ae10b594f09e26a7e902ecbd0600691")

        ct, tag = chacha20_poly1305_encrypt(key, nonce, aad, pt)
        self.assertEqual(ct, expected_ct)
        self.assertEqual(tag, expected_tag)
        self.assertEqual(chacha20_poly1305_decrypt(key, nonce, aad, ct, tag), pt)
        self.assertIsNone(chacha20_poly1305_decrypt(key, nonce, aad, ct, b"\x00" * 16))

    def test_replay_window_behavior(self) -> None:
        rw = ReplayWindow()
        self.assertTrue(rw.accept(1))
        self.assertFalse(rw.accept(1))
        self.assertTrue(rw.accept(3))
        self.assertTrue(rw.accept(2))
        self.assertFalse(rw.accept(2))
        self.assertTrue(rw.accept(100))
        self.assertFalse(rw.accept(10))

    def test_truck_simulator_mapping_and_ats_keyboard_bridge(self) -> None:
        events = []
        bridge = AtsKeyboardBridge(enabled=True, sender=lambda scan, vk, down: events.append((scan, vk, down)) or True)
        bridge.sync_buttons((1 << 16) | (1 << 24), MODE_TRUCK_SIMULATOR)  # Gear+ (LShift) & Left Blinker ([)
        self.assertIn((0x2A, 0xA0, True), events)
        self.assertIn((0x1A, 0xDB, True), events)
        events.clear()
        bridge.sync_buttons((1 << 17) | (1 << 25), MODE_TRUCK_SIMULATOR)  # Gear- (LCtrl) & Right Blinker (])
        self.assertIn((0x2A, 0xA0, False), events)
        self.assertIn((0x1A, 0xDB, False), events)
        self.assertIn((0x1D, 0xA2, True), events)
        self.assertIn((0x1B, 0xDD, True), events)
        events.clear()

        # View changer keys 1..9 carried in (aux_flags >> 8) & 0x0F
        for view_num in range(1, 10):
            events.clear()
            bridge.sync_buttons(0, MODE_TRUCK_SIMULATOR, aux_flags=(view_num << 8))
            expected_scan = 0x01 + view_num
            expected_vk = 0x30 + view_num
            self.assertIn((expected_scan, expected_vk, True), events)
        events.clear()
        bridge.release_all()
        self.assertIn((0x0A, 0x39, False), events)

        # Quick tap protection via min_hold_s
        timed_events = []
        timed = AtsKeyboardBridge(
            enabled=True,
            sender=lambda scan, vk, down: timed_events.append((scan, vk, down)) or True,
            min_hold_s=0.04,
        )
        timed.sync_buttons(1 << 16, MODE_TRUCK_SIMULATOR)
        timed.sync_buttons(0, MODE_TRUCK_SIMULATOR)
        self.assertEqual(timed_events, [(0x2A, 0xA0, True)])
        time.sleep(0.08)
        self.assertEqual(timed_events, [(0x2A, 0xA0, True), (0x2A, 0xA0, False)])

        # Quick tap edge test: rapid double-tap generates two crisp key Down events
        double_tap = []
        dbl = AtsKeyboardBridge(
            enabled=True,
            sender=lambda scan, vk, down: double_tap.append((scan, vk, down)) or True,
            min_hold_s=0.05,
        )
        dbl.sync_buttons(1 << 16, MODE_TRUCK_SIMULATOR)
        dbl.sync_buttons(0, MODE_TRUCK_SIMULATOR)
        dbl.sync_buttons(1 << 16, MODE_TRUCK_SIMULATOR)
        dbl.release_all()
        self.assertEqual(double_tap.count((0x2A, 0xA0, True)), 2)

        # UIPI blocked SendInput detection -> ViGEmBus kernel XInput fallback (LB + RStick Up/Down for ATS gears)
        blocked_notified = []
        blocked_bridge = AtsKeyboardBridge(
            enabled=True,
            sender=lambda scan, vk, down: False,
            on_uipi_blocked=lambda: blocked_notified.append(True),
        )
        blocked_bridge.sync_buttons(1 << 16, MODE_TRUCK_SIMULATOR)
        self.assertTrue(blocked_bridge.sendinput_blocked)
        self.assertEqual(blocked_notified, [True])

        fb_mapper = ControllerMapper(MappingConfig(ats_keyboard_assist=True))
        gear_up = ControllerInputState(buttons=(1 << 16), profile_mode=MODE_TRUCK_SIMULATOR)
        rep0 = fb_mapper.map_to_xbox360(gear_up, use_ats_xinput_fallback=True, now=1.000)
        self.assertTrue(rep0.buttons & XUSB_LEFT_SHOULDER)
        self.assertEqual(rep0.thumb_ry, 0)

        rep1 = fb_mapper.map_to_xbox360(gear_up, use_ats_xinput_fallback=True, now=1.020)
        self.assertTrue(rep1.buttons & XUSB_LEFT_SHOULDER)
        self.assertEqual(rep1.thumb_ry, 32767)

        # Quick release before 65ms still holds until pulse finishes, then clears cleanly
        gear_none = ControllerInputState(buttons=0, profile_mode=MODE_TRUCK_SIMULATOR)
        rep2 = fb_mapper.map_to_xbox360(gear_none, use_ats_xinput_fallback=True, now=1.040)
        self.assertTrue(rep2.buttons & XUSB_LEFT_SHOULDER)
        self.assertEqual(rep2.thumb_ry, 32767)
        rep3 = fb_mapper.map_to_xbox360(gear_none, use_ats_xinput_fallback=True, now=1.080)
        self.assertFalse(rep3.buttons & XUSB_LEFT_SHOULDER)
        self.assertEqual(rep3.thumb_ry, 0)

        # Rapid double-tap restart within previous pulse still triggers fresh LB lead -> RStick Up
        fb_mapper.map_to_xbox360(gear_up, use_ats_xinput_fallback=True, now=1.500)
        fb_mapper.map_to_xbox360(gear_none, use_ats_xinput_fallback=True, now=1.520)
        rep_re_tap = fb_mapper.map_to_xbox360(gear_up, use_ats_xinput_fallback=True, now=1.530)
        self.assertTrue(rep_re_tap.buttons & XUSB_LEFT_SHOULDER)
        self.assertEqual(rep_re_tap.thumb_ry, 0)
        rep_re_up = fb_mapper.map_to_xbox360(gear_up, use_ats_xinput_fallback=True, now=1.545)
        self.assertEqual(rep_re_up.thumb_ry, 32767)

        # Gear Down fallback -> LB + RStick Down
        gear_down = ControllerInputState(buttons=(1 << 17), profile_mode=MODE_TRUCK_SIMULATOR)
        fb_mapper.map_to_xbox360(gear_down, use_ats_xinput_fallback=True, now=2.000)
        rep_dn = fb_mapper.map_to_xbox360(gear_down, use_ats_xinput_fallback=True, now=2.020)
        self.assertTrue(rep_dn.buttons & XUSB_LEFT_SHOULDER)
        self.assertEqual(rep_dn.thumb_ry, -32768)

        mapper = ControllerMapper(MappingConfig(ats_keyboard_assist=False))
        state = ControllerInputState(
            buttons=(1 << 0) | (1 << 16) | (1 << 24),
            rt=65535,
            lt=32768,
            wheel_angle=24000,
            clutch=50000,
            profile_mode=MODE_TRUCK_SIMULATOR,
        )
        rep = mapper.map_to_xbox360(state)
        self.assertTrue(rep.buttons & XUSB_A)
        self.assertTrue(rep.buttons & XUSB_RIGHT_SHOULDER)
        self.assertTrue(rep.buttons & XUSB_DPAD_LEFT)
        self.assertEqual(rep.right_trigger, 255)
        self.assertGreater(rep.left_trigger, 100)
        self.assertGreater(rep.thumb_lx, 18000)
        self.assertGreater(rep.thumb_ry, 10000)


class LiveBackgroundHostE2ETests(unittest.TestCase):
    def test_live_wifi_udp_discovery_plaintext_encrypted_and_usb_tcp_with_vigem(self) -> None:
        logger = logging.getLogger("nxgb_test")
        logger.addHandler(logging.NullHandler())

        cfg = {
            "target": "xbox360",
            "require_encryption": False,
            "pin": "654321",
            "udp_port": 49720,
            "discovery_port": 49721,
            "usb_tcp_port": 49722,
            "rumble_enabled": True,
            "adb_auto_reverse": False,
            "ats_keyboard_assist": False,
            "watchdog_timeout_ms": 400,
        }
        host = NexusBackgroundHost(config=cfg, logger=logger, enable_adb_monitor=False)
        host.start()
        time.sleep(0.25)

        try:
            # 1. Discovery query
            disc = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            disc.settimeout(1.5)
            q = encode_frame(PKT_DISCOVERY_QUERY, 1, 1000, struct.pack("<I20x", 0x4E584742), None, DIR_CLIENT_TO_SERVER)
            disc.sendto(q, ("127.0.0.1", 49721))
            rep_raw, _ = disc.recvfrom(256)
            disc.close()
            rep_frame, err = decode_frame(rep_raw[:40], None, DIR_SERVER_TO_CLIENT)
            self.assertIsNotNone(rep_frame, err)
            self.assertEqual(rep_frame.packet_type, PKT_DISCOVERY_REPLY)
            self.assertEqual(rep_frame.payload[0], 49720)
            self.assertGreater(len(rep_raw), 40)

            # 2. Plaintext Wi-Fi UDP (no PIN) -> Truck Sim input
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
                udp.settimeout(1.5)
                truck_in = ControllerInputState(
                    buttons=(1 << 0) | (1 << 24),
                    rt=65535,
                    wheel_angle=32767,
                    profile_mode=MODE_TRUCK_SIMULATOR,
                )
                for seq in range(1, 6):
                    pkt = encode_frame(PKT_INPUT_STATE, seq, seq * 1000, _pack_input(truck_in), None, DIR_CLIENT_TO_SERVER)
                    udp.sendto(pkt, ("127.0.0.1", 49720))
                    time.sleep(0.01)

                if probe_vigem_installed():
                    self.assertTrue(host.vigem_active)
                    observed = None
                    for _ in range(10):
                        for slot in range(4):
                            st = read_xinput_state(slot)
                            if st and st.right_trigger == 255 and st.thumb_lx > 20000:
                                observed = (slot, st)
                                break
                        if observed:
                            break
                        time.sleep(0.05)
                    self.assertIsNotNone(observed, "Virtual Xbox 360 controller not observed in OS XInput")
                    self.assertTrue(observed[1].buttons & XUSB_A)
                    self.assertTrue(observed[1].buttons & XUSB_DPAD_LEFT)

                # 3. Encrypted pairing handshake over UDP
                c_nonce = b"\x33" * 16
                preq = encode_frame(PKT_PAIR_REQUEST, 10, 10000, struct.pack("<16sQ", c_nonce, 0xCAFEBABE), None, DIR_CLIENT_TO_SERVER)
                udp.sendto(preq, ("127.0.0.1", 49720))
                chal_raw, _ = udp.recvfrom(256)
                chal_frame, _ = decode_frame(chal_raw, None, DIR_SERVER_TO_CLIENT)
                self.assertEqual(chal_frame.packet_type, PKT_PAIR_CHALLENGE)
                s_nonce, epoch, _ = chal_frame.payload

                key = derive_pairing_key("654321", c_nonce, s_nonce)
                proof = compute_pair_proof(key, b"CLIENT_CONFIRM", c_nonce, s_nonce, epoch)
                cipher = SessionCipher(key, epoch)

                pconf = encode_frame(PKT_PAIR_CONFIRM, 11, 11000, struct.pack("<16sI4x", proof, epoch), None, DIR_CLIENT_TO_SERVER)
                udp.sendto(pconf, ("127.0.0.1", 49720))
                ack_raw, _ = udp.recvfrom(256)
                ack_frame, err = decode_frame(ack_raw, cipher, DIR_SERVER_TO_CLIENT)
                self.assertIsNotNone(ack_frame, err)
                self.assertEqual(ack_frame.packet_type, PKT_PONG)

                # Encrypted Ping -> Pong
                ping_pkt = encode_frame(PKT_PING, 12, 12000, struct.pack("<II16x", 12000, 900), cipher, DIR_CLIENT_TO_SERVER)
                udp.sendto(ping_pkt, ("127.0.0.1", 49720))
                pong_raw, _ = udp.recvfrom(256)
                pong_frame, err = decode_frame(pong_raw, cipher, DIR_SERVER_TO_CLIENT)
                self.assertIsNotNone(pong_frame, err)
                self.assertEqual(pong_frame.packet_type, PKT_PONG)

            # 4. USB TCP loopback (length-prefixed) + Disconnect neutralization
            with socket.create_connection(("127.0.0.1", 49722), timeout=2.0) as tcp:
                tcp.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                usb_in = ControllerInputState(
                    buttons=(1 << 16),  # SIM_GEAR_UP -> RB
                    lt=65535,
                    wheel_angle=-32768,
                    profile_mode=MODE_TRUCK_SIMULATOR,
                )
                for seq in range(1, 5):
                    f = encode_frame(PKT_INPUT_STATE, seq, seq * 1000, _pack_input(usb_in), None, DIR_CLIENT_TO_SERVER)
                    tcp.sendall(struct.pack("<H", len(f)) + f)
                    time.sleep(0.01)

                if probe_vigem_installed():
                    time.sleep(0.08)
                    matched_slot = None
                    for slot in range(4):
                        st = read_xinput_state(slot)
                        if st and st.left_trigger == 255 and st.thumb_lx < -20000 and (st.buttons & XUSB_RIGHT_SHOULDER):
                            matched_slot = slot
                            break
                    self.assertIsNotNone(matched_slot, "USB TCP input not reflected in XInput")

                disc_pkt = encode_frame(PKT_DISCONNECT, 9, 9000, struct.pack("<B23x", 0), None, DIR_CLIENT_TO_SERVER)
                tcp.sendall(struct.pack("<H", len(disc_pkt)) + disc_pkt)
                time.sleep(0.08)

            if probe_vigem_installed() and matched_slot is not None:
                st = read_xinput_state(matched_slot)
                self.assertIsNotNone(st)
                self.assertEqual(st.buttons, 0)
                self.assertEqual(st.left_trigger, 0)
                self.assertEqual(st.right_trigger, 0)
                self.assertEqual(st.thumb_lx, 0)
        finally:
            host.stop()


if __name__ == "__main__":
    unittest.main(verbosity=2)
