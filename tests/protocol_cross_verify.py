#!/usr/bin/env python3
"""
NEXUS GAMEBRIDGE Automated Protocol, Crypto, Calibration & Artifact Verification Suite.
"""
import json
import math
import os
import struct
import sys
import unittest
import zipfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
CI_MODE = "--ci" in sys.argv
if CI_MODE:
    sys.argv.remove("--ci")


def crc32c(data: bytes) -> int:
    crc = 0xFFFFFFFF
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = (crc >> 1) ^ 0x82F63B78 if (crc & 1) else (crc >> 1)
    return (~crc) & 0xFFFFFFFF


def encode_input_frame(seq: int, ts_us: int, buttons: int, lx: int, ly: int, rx: int, ry: int,
                       lt: int, rt: int, wheel: int, clutch: int, gear: int, mode: int, aux: int) -> bytes:
    header = struct.pack("<HBBII", 0x4E58, (1 << 4) | 0x02, 0x01, seq, ts_us)
    payload = struct.pack("<IhhhhHHhHbBH", buttons, lx, ly, rx, ry, lt, rt, wheel, clutch, gear, mode, aux)
    body = header + payload
    assert len(body) == 36
    return body + struct.pack("<I", crc32c(body))


def apply_radial_deadzone(raw_x: int, raw_y: int, inner=0.06, outer=0.03, sens=1.0, gamma=1.15):
    nx = max(-1.0, min(1.0, raw_x / 32767.0))
    ny = max(-1.0, min(1.0, raw_y / 32767.0))
    mag = math.hypot(nx, ny)
    if mag <= inner or mag < 1e-6:
        return (0, 0)
    span = max(0.05, 1.0 - inner - outer)
    rescaled = max(0.0, min(1.0, (mag - inner) / span))
    curved = (rescaled ** gamma) * sens
    scaled = max(0.0, min(1.0, curved))
    return (round((nx / mag) * scaled * 32767.0), round((ny / mag) * scaled * 32767.0))


class NexusProtocolVerificationTests(unittest.TestCase):
    def test_protocol_vectors_json(self):
        vec_path = os.path.join(ROOT, "protocol", "test_vectors.json")
        with open(vec_path, "r", encoding="utf-8") as f:
            vec = json.load(f)
        self.assertEqual(crc32c(vec["crc32c_check_input"].encode("ascii")), int(vec["crc32c_check_expected"], 16))
        self.assertEqual(vec["plaintext_frame_bytes"], 40)
        self.assertEqual(vec["encrypted_frame_bytes"], 56)

    def test_fixed_40_byte_input_frame_codec(self):
        pkt = encode_input_frame(
            seq=42, ts_us=123456789, buttons=(1 << 0) | (1 << 9) | (1 << 20),
            lx=-16384, ly=28000, rx=5120, ry=-9000,
            lt=12000, rt=65535, wheel=-24576, clutch=32768, gear=4, mode=1, aux=0x48
        )
        self.assertEqual(len(pkt), 40)
        magic, ver_flags, ptype, seq, _ = struct.unpack("<HBBII", pkt[:12])
        self.assertEqual(magic, 0x4E58)
        self.assertEqual(ver_flags >> 4, 1)
        self.assertEqual(ptype, 0x01)
        self.assertEqual(seq, 42)
        expected_crc = struct.unpack("<I", pkt[36:40])[0]
        self.assertEqual(crc32c(pkt[:36]), expected_crc)

    def test_radial_deadzone_math(self):
        self.assertEqual(apply_radial_deadzone(1000, -1000), (0, 0))
        rx, ry = apply_radial_deadzone(32767, 0)
        self.assertEqual(rx, 32767)
        self.assertEqual(ry, 0)

    def test_windows_and_rust_artifacts_exist_and_valid(self):
        exe_main = os.path.join(ROOT, "windows", "build", "nexus-gamebridge.exe")
        if not os.path.exists(exe_main):
            exe_main = os.path.join(ROOT, "windows", "build", "Release", "nexus-gamebridge.exe")
        exe_test = os.path.join(ROOT, "windows", "build", "nexus-controller-tester.exe")
        if not os.path.exists(exe_test):
            exe_test = os.path.join(ROOT, "windows", "build", "Release", "nexus-controller-tester.exe")

        cpp_lib = os.path.join(ROOT, "native-cpp", "build", "libnexus_win_native.a")
        if not os.path.exists(cpp_lib):
            cpp_lib = os.path.join(ROOT, "native-cpp", "build", "Release", "nexus_win_native.lib")
        rust_lib = os.path.join(ROOT, "core-rust", "target", "release", "libnexus_engine.a")
        if not os.path.exists(rust_lib):
            rust_lib = os.path.join(ROOT, "core-rust", "target", "release", "nexus_engine.lib")

        for path in [exe_main, exe_test]:
            self.assertTrue(os.path.exists(path), f"Missing {path}")
            with open(path, "rb") as f:
                data = f.read()
            self.assertEqual(data[:2], b"MZ")
            self.assertNotIn(b"libwinpthread-1.dll", data, f"Dynamic libwinpthread dependency found in {path}")
            self.assertNotIn(b"libstdc++-6.dll", data, f"Dynamic libstdc++ dependency found in {path}")
        self.assertTrue(os.path.exists(cpp_lib))
        self.assertTrue(os.path.exists(rust_lib))

    def test_android_apks_and_jni_abis_valid(self):
        for abi in ["arm64-v8a", "armeabi-v7a", "x86_64"]:
            so = os.path.join(ROOT, "android", "app", "src", "main", "jniLibs", abi, "libnexus_android_jni.so")
            self.assertTrue(os.path.exists(so), f"Missing {so}")
            with open(so, "rb") as f:
                self.assertEqual(f.read(4), b"\x7fELF")

        if CI_MODE:
            return
        for apk_name in ["NexusGameBridge-debug.apk", "NexusGameBridge-release.apk"]:
            apk_path = os.path.join(ROOT, "releases", apk_name)
            self.assertTrue(os.path.exists(apk_path), f"Missing {apk_path}")
            with zipfile.ZipFile(apk_path, "r") as z:
                names = set(z.namelist())
                self.assertIn("AndroidManifest.xml", names)
                self.assertIn("classes.dex", names)
                self.assertIn("lib/arm64-v8a/libnexus_android_jni.so", names)
                self.assertIn("lib/armeabi-v7a/libnexus_android_jni.so", names)

    def test_releases_installer_and_offline_bundle_present(self):
        drv = os.path.join(ROOT, "drivers", "vigembus", "ViGEmBus_1.22.0_x64_x86_arm64.exe")
        lic = os.path.join(ROOT, "drivers", "vigembus", "LICENSE")
        self.assertTrue(os.path.exists(drv))
        self.assertTrue(os.path.exists(lic))
        with open(lic, "r", encoding="utf-8") as f:
            self.assertIn("BSD 3-Clause License", f.read())
        if CI_MODE:
            return
        setup_exe = os.path.join(ROOT, "releases", "NexusGameBridge-Setup-1.0.0.exe")
        bundle_zip = os.path.join(ROOT, "releases", "NexusGameBridge-Offline-Portable-1.0.0.zip")
        for p in [setup_exe, bundle_zip]:
            self.assertTrue(os.path.exists(p), f"Missing {p}")
        with open(setup_exe, "rb") as f:
            self.assertEqual(f.read(2), b"MZ")


if __name__ == "__main__":
    unittest.main(verbosity=2)
