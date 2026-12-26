"""NEXUS GAMEBRIDGE — Headless Background PC Controller Host (Zero .exe).

Runs silently in the background on Windows using Python + ViGEmBus IOCTLs to expose
a native Xbox 360 (XInput) or DualShock 4 virtual controller for American Truck
Simulator (ATS), ETS2, Forza, and all XInput/Steam games over Wi-Fi UDP or USB.
"""

from __future__ import annotations

import argparse
import ctypes
import ctypes.wintypes as wintypes
import json
import logging
from logging.handlers import RotatingFileHandler
import os
import select
import shutil
import socket
import struct
import subprocess
import sys
import threading
import time
from pathlib import Path
from typing import Dict, List, Optional, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from controller_mapper import ControllerMapper, MappingConfig
from keyboard_win32 import AtsKeyboardBridge
from nxgb_protocol import (
    ControllerInputState,
    DEFAULT_DISCOVERY_PORT,
    DEFAULT_UDP_PORT,
    DEFAULT_USB_TCP_PORT,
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
    PKT_RUMBLE_FEEDBACK,
    PairingManager,
    ReplayWindow,
    SessionCipher,
    decode_frame,
    encode_frame,
    fnv1a_32,
    pack_discovery_reply,
    pack_pong,
    pack_rumble,
)
from vigem_ctypes import (
    TARGET_DS4,
    TARGET_XBOX360,
    VigemVirtualController,
    probe_vigem_installed,
)

HOST_REVISION = "2026-12-09-r4"
_MUTEX_NAME = "Local\\NexusGameBridgeBgHostMutex"
_STOP_EVENT_NAME = "Local\\NexusGameBridgeBgHostStop"
_ERROR_ALREADY_EXISTS = 183
_CREATE_NO_WINDOW = 0x08000000
_EVENT_MODIFY_STATE = 0x0002
_SYNCHRONIZE = 0x00100000

_kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
_kernel32.CreateMutexW.argtypes = [ctypes.c_void_p, wintypes.BOOL, wintypes.LPCWSTR]
_kernel32.CreateMutexW.restype = wintypes.HANDLE
_kernel32.CreateEventW.argtypes = [ctypes.c_void_p, wintypes.BOOL, wintypes.BOOL, wintypes.LPCWSTR]
_kernel32.CreateEventW.restype = wintypes.HANDLE
_kernel32.OpenEventW.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.LPCWSTR]
_kernel32.OpenEventW.restype = wintypes.HANDLE
_kernel32.SetEvent.argtypes = [wintypes.HANDLE]
_kernel32.SetEvent.restype = wintypes.BOOL
_kernel32.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
_kernel32.WaitForSingleObject.restype = wintypes.DWORD
_kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
_kernel32.CloseHandle.restype = wintypes.BOOL


DEFAULT_CONFIG: Dict[str, object] = {
    "config_version": 2,
    "target": "xbox360",
    "require_encryption": False,
    "pin": "123456",
    "udp_port": DEFAULT_UDP_PORT,
    "discovery_port": DEFAULT_DISCOVERY_PORT,
    "usb_tcp_port": DEFAULT_USB_TCP_PORT,
    "rumble_enabled": True,
    "adb_auto_reverse": True,
    "ats_keyboard_assist": True,
    "watchdog_timeout_ms": 450,
    "steering_deadzone": 0.01,
    "steering_sensitivity": 1.0,
    "steering_gamma": 1.0,
    "steering_smoothing": 1.0,
    "stick_inner_deadzone": 0.06,
    "stick_smoothing": 1.0,
}


def get_data_dir() -> Path:
    appdata = os.environ.get("APPDATA")
    base = Path(appdata) / "NexusGameBridge" if appdata else (SCRIPT_DIR / ".state")
    base.mkdir(parents=True, exist_ok=True)
    return base


def load_or_create_config(data_dir: Path) -> Dict[str, object]:
    cfg_path = data_dir / "bg_config.json"
    cfg = dict(DEFAULT_CONFIG)
    if cfg_path.exists():
        try:
            loaded = json.loads(cfg_path.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                cfg.update(loaded)
                if int(loaded.get("config_version", 1)) < 2:
                    cfg["config_version"] = 2
                    cfg["ats_keyboard_assist"] = True
                    cfg["steering_deadzone"] = 0.01
                    cfg["steering_gamma"] = 1.0
                    cfg["steering_smoothing"] = 1.0
                    cfg["stick_smoothing"] = 1.0
                    cfg_path.write_text(json.dumps(cfg, indent=2), encoding="utf-8")
        except Exception:
            pass
    else:
        try:
            cfg_path.write_text(json.dumps(cfg, indent=2), encoding="utf-8")
        except Exception:
            pass
    return cfg


def setup_logger(data_dir: Path, console: bool = False) -> logging.Logger:
    logger = logging.getLogger("nexus_bg_host")
    logger.setLevel(logging.INFO)
    logger.handlers.clear()
    fmt = logging.Formatter("%(asctime)s [%(levelname)s] %(message)s", "%Y-%m-%d %H:%M:%S")
    log_path = data_dir / "bg_host.log"
    fh = RotatingFileHandler(log_path, maxBytes=512 * 1024, backupCount=2, encoding="utf-8")
    fh.setFormatter(fmt)
    logger.addHandler(fh)
    if console:
        sh = logging.StreamHandler(sys.stdout)
        sh.setFormatter(fmt)
        logger.addHandler(sh)
    return logger


def find_adb_executable() -> Optional[str]:
    candidates = []
    local_app = os.environ.get("LOCALAPPDATA")
    if local_app:
        candidates.append(Path(local_app) / "Android" / "Sdk" / "platform-tools" / "adb.exe")
    candidates.append(SCRIPT_DIR / "tools" / "adb.exe")
    candidates.append(SCRIPT_DIR.parent / "tools" / "adb.exe")
    for cand in candidates:
        if cand.exists():
            return str(cand)
    return shutil.which("adb")


def get_local_ipv4_list() -> List[str]:
    ips: List[str] = []
    try:
        hostname = socket.gethostname()
        for info in socket.getaddrinfo(hostname, None, socket.AF_INET):
            ip = info[4][0]
            if not ip.startswith("127.") and not ip.startswith("169.254.") and ip not in ips:
                ips.append(ip)
    except OSError:
        pass
    return ips


class _TransportSessionState:
    def __init__(self, label: str) -> None:
        self.label = label
        self.replay = ReplayWindow()
        self.cipher: Optional[SessionCipher] = None
        self.last_rx_monotonic = 0.0
        self.connected = False


class NexusBackgroundHost:
    """Headless NXGB v1 background host driving ViGEmBus from Wi-Fi UDP and USB ADB."""

    def __init__(
        self,
        config: Optional[Dict[str, object]] = None,
        logger: Optional[logging.Logger] = None,
        enable_adb_monitor: bool = True,
    ) -> None:
        self.config = dict(DEFAULT_CONFIG)
        if config:
            self.config.update(config)
        self.logger = logger or logging.getLogger("nexus_bg_host")
        self.enable_adb_monitor = enable_adb_monitor

        self.host_name = os.environ.get("COMPUTERNAME") or socket.gethostname() or "NEXUS-PC"
        self.require_encryption = bool(self.config.get("require_encryption", False))
        self.pin = str(self.config.get("pin", "123456")).strip()
        self.udp_port = int(self.config.get("udp_port", DEFAULT_UDP_PORT))
        self.discovery_port = int(self.config.get("discovery_port", DEFAULT_DISCOVERY_PORT))
        self.usb_tcp_port = int(self.config.get("usb_tcp_port", DEFAULT_USB_TCP_PORT))
        self.rumble_enabled = bool(self.config.get("rumble_enabled", True))
        self.watchdog_timeout_s = max(0.15, int(self.config.get("watchdog_timeout_ms", 450)) / 1000.0)

        target_str = str(self.config.get("target", "xbox360")).lower()
        self.target_kind = TARGET_DS4 if target_str in ("ds4", "dualshock4") else TARGET_XBOX360

        ats_kbd = bool(self.config.get("ats_keyboard_assist", True))
        map_cfg = MappingConfig(
            stick_inner_deadzone=float(self.config.get("stick_inner_deadzone", 0.06)),
            stick_smoothing=float(self.config.get("stick_smoothing", 1.0)),
            steering_deadzone=float(self.config.get("steering_deadzone", 0.01)),
            steering_sensitivity=float(self.config.get("steering_sensitivity", 1.0)),
            steering_gamma=float(self.config.get("steering_gamma", 1.0)),
            steering_smoothing=float(self.config.get("steering_smoothing", 1.0)),
            ats_keyboard_assist=ats_kbd,
        )
        self._mapper = ControllerMapper(map_cfg)
        self._mapper_lock = threading.Lock()
        self._ats_kbd = AtsKeyboardBridge(
            enabled=ats_kbd,
            min_hold_s=0.045,
            detect_uipi=True,
            on_uipi_blocked=lambda: self.logger.warning(
                "Foreground game is running as Administrator (UIPI); switching ATS gear/blinkers to ViGEmBus kernel XInput fallback. "
                "Run start-background.ps1 -Elevated if you also want keyboard 1-9 views inside elevated ATS."
            ),
        )
        self._pairing = PairingManager(self.pin)
        self._pairing_lock = threading.Lock()

        self._vigem: Optional[VigemVirtualController] = None
        self._running = threading.Event()
        self._threads: List[threading.Thread] = []
        self._timer_1ms_active = False

        self._peer_lock = threading.Lock()
        self._udp_peer: Optional[Tuple[socket.socket, Tuple[str, int]]] = None
        self._tcp_peer: Optional[Tuple[socket.socket, threading.Lock]] = None
        self._active_transport: Optional[str] = None
        self._rumble_seq = 1
        self._last_rumble = (0, 0)
        self._udp_session = _TransportSessionState("Wi-Fi UDP")
        self._tcp_session = _TransportSessionState("USB Wired")

        self.vigem_active = False
        self.adb_device_serial: Optional[str] = None

    def _set_high_res_timer(self, enable: bool) -> None:
        try:
            winmm = ctypes.WinDLL("winmm")
            if enable and not self._timer_1ms_active:
                winmm.timeBeginPeriod(1)
                self._timer_1ms_active = True
            elif not enable and self._timer_1ms_active:
                winmm.timeEndPeriod(1)
                self._timer_1ms_active = False
        except Exception:
            pass

    def start(self) -> None:
        if self._running.is_set():
            return
        self._set_high_res_timer(True)
        self._running.set()

        try:
            vigem = VigemVirtualController(
                target_type=self.target_kind,
                on_rumble=self._handle_rumble if self.rumble_enabled else None,
            )
            vigem.open()
            self._vigem = vigem
            self.vigem_active = True
            target_label = "DualShock 4" if self.target_kind == TARGET_DS4 else "Xbox 360 (XInput)"
            self.logger.info(
                "ViGEmBus virtual %s controller plugged (slot=%s).",
                target_label,
                vigem.get_user_index(),
            )
        except Exception as exc:
            self.vigem_active = False
            self.logger.error("ViGEmBus unavailable: %s", exc)

        workers = [
            threading.Thread(target=self._discovery_worker, daemon=True, name="NxgbDiscovery"),
            threading.Thread(target=self._udp_worker, daemon=True, name="NxgbUdp"),
            threading.Thread(target=self._usb_tcp_worker, daemon=True, name="NxgbUsbTcp"),
        ]
        if self.enable_adb_monitor and bool(self.config.get("adb_auto_reverse", True)):
            workers.append(
                threading.Thread(target=self._adb_monitor_worker, daemon=True, name="NxgbAdbMon")
            )

        for t in workers:
            t.start()
        self._threads = workers
        self.logger.info(
            "Background host listening on UDP :%d (data), UDP :%d (discovery), TCP 127.0.0.1:%d (USB ADB).",
            self.udp_port,
            self.discovery_port,
            self.usb_tcp_port,
        )

    def stop(self) -> None:
        if not self._running.is_set():
            self._set_high_res_timer(False)
            return
        self._running.clear()
        for t in self._threads:
            t.join(timeout=1.5)
        self._threads.clear()
        self._ats_kbd.release_all()

        if self._vigem is not None:
            self._vigem.close()
            self._vigem = None
        self.vigem_active = False
        self._set_high_res_timer(False)
        self.logger.info("Background host stopped cleanly; virtual controller unplugged.")

    def _neutralize(self) -> None:
        with self._mapper_lock:
            self._mapper.reset_filters()
            self._ats_kbd.release_all()
        if self._vigem is not None:
            self._vigem.neutralize()

    def _submit_input(self, state: ControllerInputState) -> None:
        with self._mapper_lock:
            self._ats_kbd.sync_buttons(state.buttons, state.profile_mode, state.aux_flags)
            xbox = self._mapper.map_to_xbox360(
                state,
                use_ats_xinput_fallback=self._ats_kbd.sendinput_blocked,
            )
        if self._vigem is None:
            return
        if self.target_kind == TARGET_DS4:
            self._vigem.submit_ds4(ControllerMapper.to_ds4_report(xbox))
        else:
            self._vigem.submit_xbox360(xbox)

    def _handle_rumble(self, low_freq: int, high_freq: int) -> None:
        if not self.rumble_enabled:
            return
        cur = (low_freq & 0xFF, high_freq & 0xFF)
        if cur == (0, 0) and self._last_rumble == (0, 0):
            return
        self._last_rumble = cur

        with self._peer_lock:
            transport = self._active_transport
            udp_peer = self._udp_peer
            tcp_peer = self._tcp_peer

        if transport is None:
            return

        payload = pack_rumble(cur[0], cur[1], 150)
        seq = self._rumble_seq
        self._rumble_seq = (seq + 1) & 0xFFFFFFFF or 1

        if transport == "tcp" and tcp_peer is not None and self._tcp_session.connected:
            sock, lock = tcp_peer
            frame = encode_frame(
                PKT_RUMBLE_FEEDBACK, seq, 0, payload, self._tcp_session.cipher, DIR_SERVER_TO_CLIENT
            )
            try:
                with lock:
                    sock.sendall(struct.pack("<H", len(frame)) + frame)
            except OSError:
                pass
        elif transport == "udp" and udp_peer is not None and self._udp_session.connected:
            sock, addr = udp_peer
            frame = encode_frame(
                PKT_RUMBLE_FEEDBACK, seq, 0, payload, self._udp_session.cipher, DIR_SERVER_TO_CLIENT
            )
            try:
                sock.sendto(frame, addr)
            except OSError:
                pass

    def _process_packet(
        self,
        raw: bytes,
        session: _TransportSessionState,
        transport_tag: str,
        peer_label: str,
    ) -> Optional[bytes]:
        frame, err = decode_frame(raw, session.cipher, DIR_CLIENT_TO_SERVER)
        if frame is None:
            # Allow unencrypted control/pairing frames even if an older session cipher existed,
            # or allow plaintext transition when `require_encryption` is False.
            plain, plain_err = decode_frame(raw, None, DIR_CLIENT_TO_SERVER)
            if plain is None:
                return None
            if plain.packet_type in (PKT_PAIR_REQUEST, PKT_PAIR_CONFIRM, PKT_PING, PKT_DISCONNECT):
                frame = plain
                if plain.packet_type == PKT_PING and not self.require_encryption:
                    session.cipher = None
                    session.replay.reset()
            elif not self.require_encryption and plain.packet_type == PKT_INPUT_STATE:
                session.cipher = None
                session.replay.reset()
                frame = plain
            else:
                return None
        elif self.require_encryption and session.cipher is None and frame.packet_type == PKT_INPUT_STATE:
            return None

        session.last_rx_monotonic = time.monotonic()

        if frame.packet_type == PKT_PAIR_REQUEST:
            client_nonce, client_id_hash = frame.payload  # type: ignore[misc]
            with self._pairing_lock:
                chal_payload = self._pairing.handle_pair_request(client_nonce, client_id_hash)
            self.logger.info("Pairing challenge sent to %s.", peer_label)
            return encode_frame(
                PKT_PAIR_CHALLENGE, frame.sequence, frame.timestamp_us, chal_payload, None, DIR_SERVER_TO_CLIENT
            )

        if frame.packet_type == PKT_PAIR_CONFIRM:
            client_proof, epoch = frame.payload  # type: ignore[misc]
            with self._pairing_lock:
                cipher = self._pairing.handle_pair_confirm(client_proof, epoch)
            if cipher is None:
                self.logger.warning("Rejected invalid pairing PIN from %s.", peer_label)
                return None
            session.cipher = cipher
            session.replay.reset()
            session.connected = True
            self.logger.info("Encrypted session paired with %s.", peer_label)
            pong = pack_pong(frame.timestamp_us, 0)
            return encode_frame(
                PKT_PONG, frame.sequence, frame.timestamp_us, pong, cipher, DIR_SERVER_TO_CLIENT
            )

        if frame.packet_type == PKT_PING:
            origin_ts, delay_us = frame.payload  # type: ignore[misc]
            if not session.connected:
                session.connected = True
                self.logger.info("Connected %s (%s).", session.label, peer_label)
            with self._peer_lock:
                self._active_transport = transport_tag
            pong = pack_pong(origin_ts, delay_us)
            return encode_frame(
                PKT_PONG, frame.sequence, frame.timestamp_us, pong, session.cipher, DIR_SERVER_TO_CLIENT
            )

        if frame.packet_type == PKT_INPUT_STATE:
            if not session.replay.accept(frame.sequence):
                return None
            if not session.connected:
                session.connected = True
                self.logger.info("Receiving %s controller input from %s.", session.label, peer_label)
            with self._peer_lock:
                self._active_transport = transport_tag
            self._submit_input(frame.payload)  # type: ignore[arg-type]
            return None

        if frame.packet_type == PKT_DISCONNECT:
            self._neutralize()
            session.cipher = None
            session.replay.reset()
            session.connected = False
            self.logger.info("%s disconnected cleanly (%s).", peer_label, session.label)
            return None

        return None

    def _discovery_worker(self) -> None:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
            sock.bind(("0.0.0.0", self.discovery_port))
            sock.settimeout(0.25)
        except OSError as exc:
            self.logger.warning("UDP discovery bind on :%d failed: %s", self.discovery_port, exc)
            sock.close()
            return

        host_bytes = self.host_name.encode("utf-8", errors="replace")[:48]
        host_id = fnv1a_32(host_bytes)
        seq = 1
        try:
            while self._running.is_set():
                try:
                    data, addr = sock.recvfrom(256)
                except socket.timeout:
                    continue
                except OSError:
                    break
                frame, _ = decode_frame(data, None, DIR_CLIENT_TO_SERVER)
                if frame is not None and frame.packet_type == PKT_DISCOVERY_QUERY:
                    flags = 1 if self.require_encryption else 0
                    payload = pack_discovery_reply(self.udp_port, flags, host_id)
                    reply = encode_frame(
                        PKT_DISCOVERY_REPLY, seq, frame.timestamp_us, payload, None, DIR_SERVER_TO_CLIENT
                    )
                    seq = (seq + 1) & 0xFFFFFFFF or 1
                    try:
                        sock.sendto(reply + host_bytes, addr)
                    except OSError:
                        pass
        finally:
            sock.close()

    def _udp_worker(self) -> None:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            sock.bind(("0.0.0.0", self.udp_port))
            sock.setblocking(False)
        except OSError as exc:
            self.logger.error("Failed to bind UDP data port :%d: %s", self.udp_port, exc)
            sock.close()
            return

        last_addr: Optional[Tuple[str, int]] = None
        try:
            while self._running.is_set():
                try:
                    readable, _, _ = select.select([sock], [], [], 0.02)
                except OSError:
                    break

                if not readable:
                    if (
                        self._udp_session.connected
                        and (time.monotonic() - self._udp_session.last_rx_monotonic) > self.watchdog_timeout_s
                    ):
                        self._neutralize()
                        self._udp_session.connected = False
                        self._udp_session.cipher = None
                        self._udp_session.replay.reset()
                        self.logger.info("Wi-Fi UDP watchdog timeout -> virtual controller released.")
                    continue

                while self._running.is_set():
                    try:
                        data, addr = sock.recvfrom(256)
                    except BlockingIOError:
                        break
                    except OSError:
                        return

                    if last_addr != addr:
                        last_addr = addr
                        if not self.require_encryption:
                            self._udp_session.replay.reset()

                    with self._peer_lock:
                        self._udp_peer = (sock, addr)

                    reply = self._process_packet(data, self._udp_session, "udp", f"Android @ {addr[0]}")
                    if reply is not None:
                        try:
                            sock.sendto(reply, addr)
                        except OSError:
                            pass
        finally:
            sock.close()

    def _usb_tcp_worker(self) -> None:
        listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        try:
            listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            listener.bind(("127.0.0.1", self.usb_tcp_port))
            listener.listen(2)
            listener.settimeout(0.2)
        except OSError as exc:
            self.logger.warning("USB TCP listener bind on 127.0.0.1:%d failed: %s", self.usb_tcp_port, exc)
            listener.close()
            return

        try:
            while self._running.is_set():
                try:
                    conn, addr = listener.accept()
                except socket.timeout:
                    continue
                except OSError:
                    break

                self.logger.info("USB wired TCP client connected (%s:%d).", addr[0], addr[1])
                conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                conn.settimeout(0.2)
                write_lock = threading.Lock()
                with self._peer_lock:
                    self._tcp_peer = (conn, write_lock)
                    self._active_transport = "tcp"
                self._tcp_session = _TransportSessionState("USB Wired (ADB)")
                self._tcp_session.last_rx_monotonic = time.monotonic()

                try:
                    while self._running.is_set():
                        hdr = self._recv_exact(conn, 2)
                        if hdr is None:
                            break
                        if hdr == b"":
                            if (time.monotonic() - self._tcp_session.last_rx_monotonic) > max(
                                0.6, self.watchdog_timeout_s
                            ):
                                self._neutralize()
                            continue
                        frame_len = struct.unpack("<H", hdr)[0]
                        if frame_len == 0 or frame_len > 128:
                            break
                        payload = self._recv_exact(conn, frame_len, wait_full=True)
                        if not payload:
                            break
                        reply = self._process_packet(payload, self._tcp_session, "tcp", "Android (USB Wired)")
                        if reply is not None:
                            try:
                                with write_lock:
                                    conn.sendall(struct.pack("<H", len(reply)) + reply)
                            except OSError:
                                break
                finally:
                    self._neutralize()
                    with self._peer_lock:
                        self._tcp_peer = None
                        if self._active_transport == "tcp":
                            self._active_transport = "udp" if self._udp_session.connected else None
                    self._tcp_session.connected = False
                    self._tcp_session.cipher = None
                    try:
                        conn.close()
                    except OSError:
                        pass
                    self.logger.info("USB wired TCP client disconnected; inputs neutralized.")
        finally:
            listener.close()

    def _recv_exact(self, conn: socket.socket, n: int, wait_full: bool = False) -> Optional[bytes]:
        buf = bytearray()
        while len(buf) < n and self._running.is_set():
            try:
                chunk = conn.recv(n - len(buf))
                if not chunk:
                    return None
                buf.extend(chunk)
            except socket.timeout:
                if not buf and not wait_full:
                    return b""
                if not wait_full:
                    return None
                continue
            except OSError:
                return None
        return bytes(buf) if len(buf) == n else None

    def _adb_monitor_worker(self) -> None:
        last_serial: Optional[str] = None
        last_refresh = 0.0
        while self._running.is_set():
            adb = find_adb_executable()
            if adb:
                serial = self._detect_first_adb_device(adb)
                now = time.monotonic()
                if serial != last_serial or (serial is not None and (now - last_refresh) > 15.0):
                    if serial is not None:
                        ok = self._setup_adb_reverse(adb, serial, self.usb_tcp_port)
                        if serial != last_serial:
                            self.logger.info(
                                "USB ADB device %s detected -> reverse tcp:%d %s.",
                                serial,
                                self.usb_tcp_port,
                                "ready" if ok else "failed",
                            )
                        last_refresh = now
                    elif last_serial is not None:
                        self.logger.info("USB ADB device %s unplugged.", last_serial)
                    self.adb_device_serial = serial
                    last_serial = serial
            for _ in range(20):
                if not self._running.is_set():
                    return
                time.sleep(0.1)

    @staticmethod
    def _detect_first_adb_device(adb_path: str) -> Optional[str]:
        try:
            proc = subprocess.run(
                [adb_path, "devices"],
                capture_output=True,
                text=True,
                timeout=3,
                creationflags=_CREATE_NO_WINDOW,
            )
            for line in proc.stdout.splitlines()[1:]:
                parts = line.split()
                if len(parts) >= 2 and parts[1] == "device":
                    return parts[0]
        except Exception:
            pass
        return None

    @staticmethod
    def _setup_adb_reverse(adb_path: str, serial: str, port: int) -> bool:
        try:
            proc = subprocess.run(
                [adb_path, "-s", serial, "reverse", f"tcp:{port}", f"tcp:{port}"],
                capture_output=True,
                timeout=3,
                creationflags=_CREATE_NO_WINDOW,
            )
            return proc.returncode == 0
        except Exception:
            return False


def _stop_running_instance(data_dir: Path) -> int:
    ev = _kernel32.OpenEventW(_EVENT_MODIFY_STATE | _SYNCHRONIZE, False, _STOP_EVENT_NAME)
    if ev:
        _kernel32.SetEvent(ev)
        _kernel32.CloseHandle(ev)
        for _ in range(30):
            check = _kernel32.OpenEventW(_SYNCHRONIZE, False, _STOP_EVENT_NAME)
            if not check:
                print("NEXUS GAMEBRIDGE background host stopped cleanly.")
                return 0
            _kernel32.CloseHandle(check)
            time.sleep(0.1)
        print("Stop signal sent to NEXUS GAMEBRIDGE background host.")
        return 0
    pid_file = data_dir / "bg_host.pid"
    if pid_file.exists():
        try:
            pid_file.unlink()
        except OSError:
            pass
    print("NEXUS GAMEBRIDGE background host is not currently running.")
    return 0


def _print_status(data_dir: Path) -> int:
    ev = _kernel32.OpenEventW(_SYNCHRONIZE, False, _STOP_EVENT_NAME)
    running = bool(ev)
    if ev:
        _kernel32.CloseHandle(ev)

    pid_file = data_dir / "bg_host.pid"
    pid_str = pid_file.read_text(encoding="utf-8").strip() if pid_file.exists() else "N/A"
    rev_file = data_dir / "bg_host.rev"
    running_rev = rev_file.read_text(encoding="utf-8").strip() if rev_file.exists() else "legacy"
    vigem_ok = probe_vigem_installed()
    adb_path = find_adb_executable()
    adb_dev = NexusBackgroundHost._detect_first_adb_device(adb_path) if adb_path else None
    ips = get_local_ipv4_list()

    rev_note = "" if (not running or running_rev == HOST_REVISION) else f" [OUTDATED: {running_rev} -> restart to load {HOST_REVISION}]"
    print(f"Background Host : {'RUNNING (PID ' + pid_str + rev_note + ')' if running else 'STOPPED'}")
    print(f"ViGEmBus Driver : {'INSTALLED & ACTIVE' if vigem_ok else 'NOT DETECTED'}")
    print(f"Wi-Fi / LAN IPs : {', '.join(ips) if ips else 'None detected'}")
    print(f"ADB Executable  : {adb_path or 'Not found'}")
    print(f"USB ADB Device  : {adb_dev or 'None attached'}")
    print(f"Config File     : {data_dir / 'bg_config.json'}")
    print(f"Log File        : {data_dir / 'bg_host.log'}")

    log_file = data_dir / "bg_host.log"
    if log_file.exists():
        lines = log_file.read_text(encoding="utf-8", errors="replace").splitlines()[-8:]
        if lines:
            print("\nRecent Log:")
            for line in lines:
                print("  " + line)
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="NEXUS GAMEBRIDGE Headless PC Controller Host")
    parser.add_argument("--console", action="store_true", help="Log output to stdout in addition to log file")
    parser.add_argument("--stop", action="store_true", help="Stop a running background host instance")
    parser.add_argument("--status", action="store_true", help="Show background host and ViGEmBus status")
    parser.add_argument("--revision", action="store_true", help="Print host code revision and exit")
    parser.add_argument("--ensure", action="store_true", help="Exit 0 silently if already running")
    parser.add_argument("--pin", type=str, default=None, help="Override pairing PIN")
    parser.add_argument("--require-encryption", action="store_true", help="Require PIN pairing for all clients")
    args = parser.parse_args()

    if args.revision:
        print(HOST_REVISION)
        return 0

    data_dir = get_data_dir()
    if args.stop:
        return _stop_running_instance(data_dir)
    if args.status:
        return _print_status(data_dir)

    mutex = _kernel32.CreateMutexW(None, False, _MUTEX_NAME)
    if not mutex or ctypes.get_last_error() == _ERROR_ALREADY_EXISTS:
        if mutex:
            _kernel32.CloseHandle(mutex)
        if args.console:
            print("NEXUS GAMEBRIDGE background host is already running.")
        return 0 if args.ensure else 1

    stop_event = _kernel32.CreateEventW(None, True, False, _STOP_EVENT_NAME)
    pid_file = data_dir / "bg_host.pid"
    pid_file.write_text(str(os.getpid()), encoding="utf-8")
    rev_file = data_dir / "bg_host.rev"
    rev_file.write_text(HOST_REVISION, encoding="utf-8")

    cfg = load_or_create_config(data_dir)
    if args.pin is not None:
        cfg["pin"] = args.pin
    if args.require_encryption:
        cfg["require_encryption"] = True

    logger = setup_logger(data_dir, console=args.console)
    host = NexusBackgroundHost(config=cfg, logger=logger)
    host.start()

    try:
        while True:
            res = _kernel32.WaitForSingleObject(stop_event, 250)
            if res == 0:
                break
    except KeyboardInterrupt:
        pass
    finally:
        host.stop()
        for f in (pid_file, rev_file):
            try:
                f.unlink()
            except OSError:
                pass
        if stop_event:
            _kernel32.CloseHandle(stop_event)
        _kernel32.CloseHandle(mutex)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
