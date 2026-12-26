"""Win32 SendInput hardware scan-code keyboard bridge for American Truck Simulator.

Translates extended simulator button bits (16..31) into instant, zero-delay
Windows keyboard presses (Left Shift = Gear+, Left Ctrl = Gear-, [ / ] = Blinkers,
Space = Parking Brake, E = Engine, L = Lights, etc.) matching ATS default keys.
"""

from __future__ import annotations

import ctypes
import ctypes.wintypes as wintypes
import threading
import time
from typing import Callable, Dict, Optional, Set, Tuple

_INPUT_KEYBOARD = 1
_KEYEVENTF_KEYUP = 0x0002
_KEYEVENTF_SCANCODE = 0x0008

# (button_bit_mask, hardware_scancode, vk_code, label)
ATS_KEY_BINDINGS: Tuple[Tuple[int, int, int, str], ...] = (
    (1 << 16, 0x2A, 0xA0, "LShift (Gear +)"),
    (1 << 17, 0x1D, 0xA2, "LCtrl (Gear -)"),
    (1 << 18, 0x14, 0x54, "T (Trailer)"),
    (1 << 20, 0x23, 0x48, "H (Horn)"),
    (1 << 21, 0x12, 0x45, "E (Engine)"),
    (1 << 22, 0x39, 0x20, "Space (Park)"),
    (1 << 23, 0x26, 0x4C, "L (Lights)"),
    (1 << 24, 0x1A, 0xDB, "[ (Left Blinker)"),
    (1 << 25, 0x1B, 0xDD, "] (Right Blinker)"),
    (1 << 26, 0x2E, 0x43, "C (Cruise)"),
    (1 << 27, 0x0A, 0x39, "9 (Camera)"),
    (1 << 28, 0x25, 0x4B, "K (High Beam)"),
    (1 << 29, 0x21, 0x46, "F (Hazards)"),
    (1 << 30, 0x19, 0x50, "P (Wipers)"),
    (1 << 31, 0x32, 0x4D, "M (Map)"),
)

# Number-row view/camera keys 1..9 encoded in (aux_flags >> 8) & 0x0F
ATS_VIEW_KEYS: Dict[int, Tuple[int, int]] = {
    1: (0x02, 0x31),
    2: (0x03, 0x32),
    3: (0x04, 0x33),
    4: (0x05, 0x34),
    5: (0x06, 0x35),
    6: (0x07, 0x36),
    7: (0x08, 0x37),
    8: (0x09, 0x38),
    9: (0x0A, 0x39),
}


class _MOUSEINPUT(ctypes.Structure):
    _fields_ = [
        ("dx", wintypes.LONG),
        ("dy", wintypes.LONG),
        ("mouseData", wintypes.DWORD),
        ("dwFlags", wintypes.DWORD),
        ("time", wintypes.DWORD),
        ("dwExtraInfo", ctypes.c_size_t),
    ]


class _KEYBDINPUT(ctypes.Structure):
    _fields_ = [
        ("wVk", wintypes.WORD),
        ("wScan", wintypes.WORD),
        ("dwFlags", wintypes.DWORD),
        ("time", wintypes.DWORD),
        ("dwExtraInfo", ctypes.c_size_t),
    ]


class _HARDWAREINPUT(ctypes.Structure):
    _fields_ = [
        ("uMsg", wintypes.DWORD),
        ("wParamL", wintypes.WORD),
        ("wParamH", wintypes.WORD),
    ]


class _INPUT_UNION(ctypes.Union):
    _fields_ = [("mi", _MOUSEINPUT), ("ki", _KEYBDINPUT), ("hi", _HARDWAREINPUT)]


class _INPUT(ctypes.Structure):
    _fields_ = [("type", wintypes.DWORD), ("union", _INPUT_UNION)]


_user32 = ctypes.WinDLL("user32", use_last_error=True)
_user32.SendInput.argtypes = [wintypes.UINT, ctypes.POINTER(_INPUT), ctypes.c_int]
_user32.SendInput.restype = wintypes.UINT
_user32.GetForegroundWindow.restype = wintypes.HWND
_user32.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
_user32.GetWindowThreadProcessId.restype = wintypes.DWORD

_kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
_kernel32.GetCurrentProcess.restype = wintypes.HANDLE
_kernel32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
_kernel32.OpenProcess.restype = wintypes.HANDLE
_kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
_kernel32.CloseHandle.restype = wintypes.BOOL

_advapi32 = ctypes.WinDLL("advapi32", use_last_error=True)
_advapi32.OpenProcessToken.argtypes = [wintypes.HANDLE, wintypes.DWORD, ctypes.POINTER(wintypes.HANDLE)]
_advapi32.OpenProcessToken.restype = wintypes.BOOL
_advapi32.GetTokenInformation.argtypes = [
    wintypes.HANDLE,
    ctypes.c_int,
    ctypes.c_void_p,
    wintypes.DWORD,
    ctypes.POINTER(wintypes.DWORD),
]
_advapi32.GetTokenInformation.restype = wintypes.BOOL


def _is_process_handle_elevated(proc_handle: int) -> Optional[bool]:
    tok = wintypes.HANDLE()
    if not _advapi32.OpenProcessToken(proc_handle, 0x0008, ctypes.byref(tok)):  # TOKEN_QUERY
        return None
    try:
        elev = wintypes.DWORD(0)
        ret = wintypes.DWORD(0)
        if not _advapi32.GetTokenInformation(tok, 20, ctypes.byref(elev), ctypes.sizeof(elev), ctypes.byref(ret)):
            return None
        return bool(elev.value)
    finally:
        _kernel32.CloseHandle(tok)


def is_current_process_elevated() -> bool:
    """Returns True if this Python host process holds an elevated Administrator token."""
    res = _is_process_handle_elevated(_kernel32.GetCurrentProcess())
    return bool(res)


def is_foreground_uipi_protected() -> bool:
    """Returns True when foreground window is elevated and this host is non-elevated."""
    if is_current_process_elevated():
        return False
    hwnd = _user32.GetForegroundWindow()
    if not hwnd:
        return False
    pid = wintypes.DWORD(0)
    _user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
    if not pid.value:
        return False
    proc = _kernel32.OpenProcess(0x1000, False, pid.value)  # PROCESS_QUERY_LIMITED_INFORMATION
    if not proc:
        return ctypes.get_last_error() == 5  # ERROR_ACCESS_DENIED
    try:
        elev = _is_process_handle_elevated(proc)
        return True if elev is None else elev
    finally:
        _kernel32.CloseHandle(proc)


def send_scancode_key(scancode: int, vk: int, pressed: bool) -> bool:
    """Sends a single hardware scan-code key event via Win32 SendInput."""
    _ = vk  # Windows MSDN spec: wVk should be 0 when KEYEVENTF_SCANCODE is set.
    flags = _KEYEVENTF_SCANCODE | (0 if pressed else _KEYEVENTF_KEYUP)
    inp = _INPUT(
        type=_INPUT_KEYBOARD,
        union=_INPUT_UNION(ki=_KEYBDINPUT(wVk=0, wScan=scancode, dwFlags=flags, time=0, dwExtraInfo=0)),
    )
    return _user32.SendInput(1, ctypes.byref(inp), ctypes.sizeof(_INPUT)) == 1


class AtsKeyboardBridge:
    """Tracks pressed ATS simulator bits and view keys (1..9), with edge, min-hold & UIPI detection."""

    def __init__(
        self,
        enabled: bool = True,
        sender: Callable[[int, int, bool], bool] = send_scancode_key,
        min_hold_s: float = 0.0,
        detect_uipi: bool = False,
        on_uipi_blocked: Optional[Callable[[], None]] = None,
    ) -> None:
        self.enabled = enabled
        self._sender = sender
        self.min_hold_s = max(0.0, float(min_hold_s))
        self._detect_uipi = detect_uipi
        self._on_uipi_blocked = on_uipi_blocked
        self.sendinput_blocked = False
        self._warned_blocked = False
        self._last_uipi_check = 0.0
        self._fg_uipi_cached = False
        self._lock = threading.Lock()
        self._held: Dict[Tuple[int, int], float] = {}
        self._desired: Set[Tuple[int, int]] = set()
        self._timers: Dict[Tuple[int, int], threading.Timer] = {}
        self._by_mask: Dict[int, Tuple[int, int]] = {
            mask: (scan, vk) for mask, scan, vk, _ in ATS_KEY_BINDINGS
        }

    def _cancel_timer(self, key: Tuple[int, int]) -> None:
        t = self._timers.pop(key, None)
        if t is not None:
            t.cancel()

    def _delayed_release(self, key: Tuple[int, int]) -> None:
        with self._lock:
            self._timers.pop(key, None)
            if key in self._desired:
                return
            if key in self._held:
                self._held.pop(key, None)
                self._sender(key[0], key[1], False)

    def sync_buttons(self, buttons_mask: int, profile_mode: int, aux_flags: int = 0) -> None:
        if not self.enabled or profile_mode != 1:
            self.release_all()
            return

        desired: Set[Tuple[int, int]] = {
            key for mask, key in self._by_mask.items() if (buttons_mask & mask)
        }
        view_num = (aux_flags >> 8) & 0x0F
        if view_num in ATS_VIEW_KEYS:
            desired.add(ATS_VIEW_KEYS[view_num])

        now = time.monotonic()
        if self._detect_uipi and (now - self._last_uipi_check) >= 0.25:
            self._last_uipi_check = now
            self._fg_uipi_cached = is_foreground_uipi_protected()

        notify_blocked = False
        with self._lock:
            prev_desired = self._desired
            self._desired = desired
            for key in desired:
                self._cancel_timer(key)
                if key in self._held and key not in prev_desired:
                    # Rapid re-tap before min_hold_s expired: release first so game sees a fresh edge
                    self._sender(key[0], key[1], False)
                    self._held.pop(key, None)
                if key not in self._held:
                    ok = self._sender(key[0], key[1], True)
                    if ok and not self._fg_uipi_cached:
                        self.sendinput_blocked = False
                        self._held[key] = now
                    else:
                        if ok:
                            # Undo if foreground UIPI would drop delivery so nothing stays logically latched
                            self._sender(key[0], key[1], False)
                        self.sendinput_blocked = True
                        if not self._warned_blocked:
                            self._warned_blocked = True
                            notify_blocked = True

            for key in list(self._held):
                if key in desired:
                    continue
                held_for = now - self._held[key]
                remaining = self.min_hold_s - held_for
                if self.min_hold_s > 0.0 and remaining > 0.002:
                    if key not in self._timers:
                        t = threading.Timer(remaining, self._delayed_release, args=(key,))
                        t.daemon = True
                        self._timers[key] = t
                        t.start()
                else:
                    self._held.pop(key, None)
                    self._sender(key[0], key[1], False)

        if self._fg_uipi_cached:
            self.sendinput_blocked = True
            if not self._warned_blocked:
                self._warned_blocked = True
                notify_blocked = True

        if notify_blocked and self._on_uipi_blocked is not None:
            self._on_uipi_blocked()

    def release_all(self) -> None:
        with self._lock:
            self._desired = set()
            for t in self._timers.values():
                t.cancel()
            self._timers.clear()
            if not self._held:
                return
            for scan, vk in list(self._held):
                self._sender(scan, vk, False)
            self._held.clear()
