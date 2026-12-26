"""Pure-Python ctypes ViGEmBus v1 IOCTL client and XInput reader (zero .exe / third-party packages)."""

from __future__ import annotations

import ctypes
import ctypes.wintypes as wintypes
import threading
import time
from typing import Callable, Optional

from controller_mapper import Ds4ReportData, Xbox360ReportData

TARGET_XBOX360 = 0
TARGET_DS4 = 2

_DIGCF_PRESENT = 0x02
_DIGCF_DEVICEINTERFACE = 0x10
_GENERIC_READ = 0x80000000
_GENERIC_WRITE = 0x40000000
_FILE_SHARE_READ = 0x01
_FILE_SHARE_WRITE = 0x02
_OPEN_EXISTING = 3
_FILE_ATTRIBUTE_NORMAL = 0x80
_FILE_FLAG_OVERLAPPED = 0x40000000
_INVALID_HANDLE_VALUE = ctypes.c_void_p(-1).value
_ERROR_IO_PENDING = 997
_WAIT_OBJECT_0 = 0


def _ctl_code(device_type: int, function: int, method: int, access: int) -> int:
    return (device_type << 16) | (access << 14) | (function << 2) | method


_IOCTL_VIGEM_PLUGIN_TARGET = _ctl_code(0x2A, 0x801, 0, 2)
_IOCTL_VIGEM_UNPLUG_TARGET = _ctl_code(0x2A, 0x802, 0, 2)
_IOCTL_VIGEM_CHECK_VERSION = _ctl_code(0x2A, 0x803, 0, 2)
_IOCTL_VIGEM_WAIT_DEVICE_READY = _ctl_code(0x2A, 0x804, 0, 2)

_IOCTL_XUSB_REQUEST_NOTIFICATION = _ctl_code(0x2A, 0xA01, 0, 3)
_IOCTL_XUSB_SUBMIT_REPORT = _ctl_code(0x2A, 0xA02, 0, 2)
_IOCTL_DS4_SUBMIT_REPORT = _ctl_code(0x2A, 0xA03, 0, 2)
_IOCTL_DS4_REQUEST_NOTIFICATION = _ctl_code(0x2A, 0xA04, 0, 2)
_IOCTL_XUSB_GET_USER_INDEX = _ctl_code(0x2A, 0xA07, 0, 3)


class _GUID(ctypes.Structure):
    _fields_ = [
        ("Data1", wintypes.DWORD),
        ("Data2", wintypes.WORD),
        ("Data3", wintypes.WORD),
        ("Data4", ctypes.c_ubyte * 8),
    ]


_GUID_VIGEM_BUS = _GUID(
    0x96E42B22,
    0xF5E9,
    0x42F8,
    (ctypes.c_ubyte * 8)(0xB0, 0x43, 0xED, 0x0F, 0x93, 0x2F, 0x01, 0x4F),
)


class _SP_DEVICE_INTERFACE_DATA(ctypes.Structure):
    _fields_ = [
        ("cbSize", wintypes.DWORD),
        ("InterfaceClassGuid", _GUID),
        ("Flags", wintypes.DWORD),
        ("Reserved", ctypes.c_void_p),
    ]


class _OVERLAPPED(ctypes.Structure):
    _fields_ = [
        ("Internal", ctypes.c_size_t),
        ("InternalHigh", ctypes.c_size_t),
        ("Offset", wintypes.DWORD),
        ("OffsetHigh", wintypes.DWORD),
        ("hEvent", wintypes.HANDLE),
    ]


class _VigemCheckVersion(ctypes.Structure):
    _fields_ = [("Size", wintypes.ULONG), ("Version", wintypes.ULONG)]


class _VigemPluginTarget(ctypes.Structure):
    _fields_ = [
        ("Size", wintypes.ULONG),
        ("SerialNo", wintypes.ULONG),
        ("TargetType", ctypes.c_uint32),
        ("VendorId", wintypes.USHORT),
        ("ProductId", wintypes.USHORT),
    ]


class _VigemSerialReq(ctypes.Structure):
    _fields_ = [("Size", wintypes.ULONG), ("SerialNo", wintypes.ULONG)]


class _XusbReport(ctypes.Structure):
    _pack_ = 1
    _fields_ = [
        ("wButtons", wintypes.USHORT),
        ("bLeftTrigger", ctypes.c_ubyte),
        ("bRightTrigger", ctypes.c_ubyte),
        ("sThumbLX", ctypes.c_int16),
        ("sThumbLY", ctypes.c_int16),
        ("sThumbRX", ctypes.c_int16),
        ("sThumbRY", ctypes.c_int16),
    ]


class _VigemXusbSubmit(ctypes.Structure):
    _fields_ = [
        ("Size", wintypes.ULONG),
        ("SerialNo", wintypes.ULONG),
        ("Report", _XusbReport),
    ]


class _VigemXusbNotif(ctypes.Structure):
    _fields_ = [
        ("Size", wintypes.ULONG),
        ("SerialNo", wintypes.ULONG),
        ("LargeMotor", ctypes.c_ubyte),
        ("SmallMotor", ctypes.c_ubyte),
        ("LedNumber", ctypes.c_ubyte),
    ]


class _VigemXusbUserIndex(ctypes.Structure):
    _fields_ = [
        ("Size", wintypes.ULONG),
        ("SerialNo", wintypes.ULONG),
        ("UserIndex", wintypes.ULONG),
    ]


class _Ds4Report(ctypes.Structure):
    _pack_ = 1
    _fields_ = [
        ("bThumbLX", ctypes.c_ubyte),
        ("bThumbLY", ctypes.c_ubyte),
        ("bThumbRX", ctypes.c_ubyte),
        ("bThumbRY", ctypes.c_ubyte),
        ("wButtons", wintypes.USHORT),
        ("bSpecial", ctypes.c_ubyte),
        ("bTriggerL", ctypes.c_ubyte),
        ("bTriggerR", ctypes.c_ubyte),
    ]


class _VigemDs4Submit(ctypes.Structure):
    _fields_ = [
        ("Size", wintypes.ULONG),
        ("SerialNo", wintypes.ULONG),
        ("Report", _Ds4Report),
    ]


class _VigemDs4Notif(ctypes.Structure):
    _fields_ = [
        ("Size", wintypes.ULONG),
        ("SerialNo", wintypes.ULONG),
        ("SmallMotor", ctypes.c_ubyte),
        ("LargeMotor", ctypes.c_ubyte),
        ("Red", ctypes.c_ubyte),
        ("Green", ctypes.c_ubyte),
        ("Blue", ctypes.c_ubyte),
    ]


class _XINPUT_GAMEPAD(ctypes.Structure):
    _fields_ = [
        ("wButtons", wintypes.WORD),
        ("bLeftTrigger", ctypes.c_ubyte),
        ("bRightTrigger", ctypes.c_ubyte),
        ("sThumbLX", ctypes.c_int16),
        ("sThumbLY", ctypes.c_int16),
        ("sThumbRX", ctypes.c_int16),
        ("sThumbRY", ctypes.c_int16),
    ]


class _XINPUT_STATE(ctypes.Structure):
    _fields_ = [("dwPacketNumber", wintypes.DWORD), ("Gamepad", _XINPUT_GAMEPAD)]


_setupapi = ctypes.WinDLL("setupapi", use_last_error=True)
_kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)

_setupapi.SetupDiGetClassDevsW.argtypes = [ctypes.POINTER(_GUID), wintypes.LPCWSTR, wintypes.HWND, wintypes.DWORD]
_setupapi.SetupDiGetClassDevsW.restype = wintypes.HANDLE
_setupapi.SetupDiEnumDeviceInterfaces.argtypes = [
    wintypes.HANDLE, ctypes.c_void_p, ctypes.POINTER(_GUID), wintypes.DWORD, ctypes.POINTER(_SP_DEVICE_INTERFACE_DATA)
]
_setupapi.SetupDiEnumDeviceInterfaces.restype = wintypes.BOOL
_setupapi.SetupDiGetDeviceInterfaceDetailW.argtypes = [
    wintypes.HANDLE, ctypes.POINTER(_SP_DEVICE_INTERFACE_DATA), ctypes.c_void_p, wintypes.DWORD,
    ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p
]
_setupapi.SetupDiGetDeviceInterfaceDetailW.restype = wintypes.BOOL
_setupapi.SetupDiDestroyDeviceInfoList.argtypes = [wintypes.HANDLE]
_setupapi.SetupDiDestroyDeviceInfoList.restype = wintypes.BOOL

_kernel32.CreateFileW.argtypes = [
    wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE
]
_kernel32.CreateFileW.restype = wintypes.HANDLE
_kernel32.CreateEventW.argtypes = [ctypes.c_void_p, wintypes.BOOL, wintypes.BOOL, wintypes.LPCWSTR]
_kernel32.CreateEventW.restype = wintypes.HANDLE
_kernel32.DeviceIoControl.argtypes = [
    wintypes.HANDLE, wintypes.DWORD, ctypes.c_void_p, wintypes.DWORD, ctypes.c_void_p, wintypes.DWORD,
    ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p
]
_kernel32.DeviceIoControl.restype = wintypes.BOOL
_kernel32.GetOverlappedResult.argtypes = [wintypes.HANDLE, ctypes.c_void_p, ctypes.POINTER(wintypes.DWORD), wintypes.BOOL]
_kernel32.GetOverlappedResult.restype = wintypes.BOOL
_kernel32.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
_kernel32.WaitForSingleObject.restype = wintypes.DWORD
_kernel32.CancelIoEx.argtypes = [wintypes.HANDLE, ctypes.c_void_p]
_kernel32.CancelIoEx.restype = wintypes.BOOL
_kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
_kernel32.CloseHandle.restype = wintypes.BOOL
_kernel32.ResetEvent.argtypes = [wintypes.HANDLE]
_kernel32.ResetEvent.restype = wintypes.BOOL

_xinput_dll = None
for _name in ("xinput1_4.dll", "xinput1_3.dll", "xinput9_1_0.dll"):
    try:
        _xinput_dll = ctypes.WinDLL(_name)
        _xinput_dll.XInputGetState.argtypes = [wintypes.DWORD, ctypes.POINTER(_XINPUT_STATE)]
        _xinput_dll.XInputGetState.restype = wintypes.DWORD
        break
    except OSError:
        continue


_tls = threading.local()


def _get_thread_event() -> Optional[int]:
    ev = getattr(_tls, "event_handle", None)
    if ev:
        _kernel32.ResetEvent(ev)
        return ev
    ev = _kernel32.CreateEventW(None, True, False, None)
    if ev:
        _tls.event_handle = ev
    return ev


def _ioctl_sync(handle: int, code: int, in_buf, out_buf=None, timeout_ms: int = 2000) -> bool:
    ev = _get_thread_event()
    if not ev:
        return False
    ov = _OVERLAPPED()
    ov.hEvent = ev
    transferred = wintypes.DWORD(0)
    out_ptr = ctypes.byref(out_buf) if out_buf is not None else None
    out_sz = ctypes.sizeof(out_buf) if out_buf is not None else 0
    ok = _kernel32.DeviceIoControl(
        handle, code, ctypes.byref(in_buf), ctypes.sizeof(in_buf),
        out_ptr, out_sz, ctypes.byref(transferred), ctypes.byref(ov)
    )
    if not ok:
        if ctypes.get_last_error() != _ERROR_IO_PENDING:
            return False
        wait_res = _kernel32.WaitForSingleObject(ev, timeout_ms)
        if wait_res == _WAIT_OBJECT_0:
            ok = _kernel32.GetOverlappedResult(handle, ctypes.byref(ov), ctypes.byref(transferred), False)
        else:
            _kernel32.CancelIoEx(handle, ctypes.byref(ov))
            return False
    return bool(ok)


def _open_vigem_bus_handle() -> Optional[int]:
    dev_info = _setupapi.SetupDiGetClassDevsW(
        ctypes.byref(_GUID_VIGEM_BUS), None, None, _DIGCF_PRESENT | _DIGCF_DEVICEINTERFACE
    )
    if not dev_info or dev_info == _INVALID_HANDLE_VALUE:
        return None
    try:
        iface = _SP_DEVICE_INTERFACE_DATA()
        iface.cbSize = ctypes.sizeof(_SP_DEVICE_INTERFACE_DATA)
        idx = 0
        cb_size = 8 if ctypes.sizeof(ctypes.c_void_p) == 8 else 6
        while _setupapi.SetupDiEnumDeviceInterfaces(dev_info, None, ctypes.byref(_GUID_VIGEM_BUS), idx, ctypes.byref(iface)):
            idx += 1
            req = wintypes.DWORD(0)
            _setupapi.SetupDiGetDeviceInterfaceDetailW(dev_info, ctypes.byref(iface), None, 0, ctypes.byref(req), None)
            if req.value <= 4:
                continue
            buf = ctypes.create_string_buffer(req.value)
            ctypes.cast(buf, ctypes.POINTER(wintypes.DWORD))[0] = cb_size
            if not _setupapi.SetupDiGetDeviceInterfaceDetailW(
                dev_info, ctypes.byref(iface), buf, req.value, None, None
            ):
                continue
            path = ctypes.wstring_at(ctypes.addressof(buf) + 4)
            h = _kernel32.CreateFileW(
                path, _GENERIC_READ | _GENERIC_WRITE, _FILE_SHARE_READ | _FILE_SHARE_WRITE,
                None, _OPEN_EXISTING, _FILE_ATTRIBUTE_NORMAL | _FILE_FLAG_OVERLAPPED, None
            )
            if not h or h == _INVALID_HANDLE_VALUE:
                continue
            ver = _VigemCheckVersion(ctypes.sizeof(_VigemCheckVersion), 1)
            if _ioctl_sync(h, _IOCTL_VIGEM_CHECK_VERSION, ver, None, 1500):
                return h
            _kernel32.CloseHandle(h)
        return None
    finally:
        _setupapi.SetupDiDestroyDeviceInfoList(dev_info)


def probe_vigem_installed() -> bool:
    """Returns True if the ViGEmBus kernel driver is installed and responds."""
    h = _open_vigem_bus_handle()
    if h is None:
        return False
    _kernel32.CloseHandle(h)
    return True


def read_xinput_state(user_index: int) -> Optional[Xbox360ReportData]:
    """Reads live OS XInput state for verification/diagnostics."""
    if _xinput_dll is None or not (0 <= user_index < 4):
        return None
    st = _XINPUT_STATE()
    if _xinput_dll.XInputGetState(user_index, ctypes.byref(st)) != 0:
        return None
    gp = st.Gamepad
    return Xbox360ReportData(
        buttons=gp.wButtons,
        left_trigger=gp.bLeftTrigger,
        right_trigger=gp.bRightTrigger,
        thumb_lx=gp.sThumbLX,
        thumb_ly=gp.sThumbLY,
        thumb_rx=gp.sThumbRX,
        thumb_ry=gp.sThumbRY,
    )


class VigemVirtualController:
    """Manages a plugged virtual Xbox 360 or DualShock 4 controller on ViGEmBus."""

    def __init__(
        self,
        target_type: int = TARGET_XBOX360,
        on_rumble: Optional[Callable[[int, int], None]] = None,
    ) -> None:
        self.target_type = TARGET_DS4 if target_type == TARGET_DS4 else TARGET_XBOX360
        self._on_rumble = on_rumble
        self._bus: Optional[int] = None
        self._serial: int = 1
        self._io_lock = threading.Lock()
        self._running = False
        self._notif_thread: Optional[threading.Thread] = None
        self.user_index: Optional[int] = None

    def open(self) -> None:
        bus = _open_vigem_bus_handle()
        if bus is None:
            raise RuntimeError(
                "ViGEmBus driver not detected. Install drivers/vigembus/ViGEmBus_1.22.0_x64_x86_arm64.exe."
            )

        plugged = False
        for serial in range(1, 9):
            req = _VigemPluginTarget(
                ctypes.sizeof(_VigemPluginTarget), serial, self.target_type, 0, 0
            )
            if _ioctl_sync(bus, _IOCTL_VIGEM_PLUGIN_TARGET, req, None, 2000):
                self._serial = serial
                plugged = True
                break

        if not plugged:
            _kernel32.CloseHandle(bus)
            raise RuntimeError("Failed to plug virtual gamepad into ViGEmBus (slots 1..8 busy).")

        self._bus = bus
        _ioctl_sync(
            bus,
            _IOCTL_VIGEM_WAIT_DEVICE_READY,
            _VigemSerialReq(ctypes.sizeof(_VigemSerialReq), self._serial),
            None,
            4000,
        )

        if self.target_type == TARGET_XBOX360:
            self.submit_xbox360(Xbox360ReportData())
            idx_req = _VigemXusbUserIndex(ctypes.sizeof(_VigemXusbUserIndex), self._serial, 0xFFFFFFFF)
            if _ioctl_sync(bus, _IOCTL_XUSB_GET_USER_INDEX, idx_req, idx_req, 500) and idx_req.UserIndex < 4:
                self.user_index = int(idx_req.UserIndex)
        else:
            self.submit_ds4(Ds4ReportData())

        self._running = True
        if self._on_rumble is not None:
            self._notif_thread = threading.Thread(target=self._rumble_loop, daemon=True, name="VigemRumble")
            self._notif_thread.start()

    def submit_xbox360(self, report: Xbox360ReportData) -> bool:
        if self._bus is None or self.target_type != TARGET_XBOX360:
            return False
        req = _VigemXusbSubmit(
            ctypes.sizeof(_VigemXusbSubmit),
            self._serial,
            _XusbReport(
                report.buttons & 0xFFFF,
                report.left_trigger & 0xFF,
                report.right_trigger & 0xFF,
                max(-32768, min(32767, report.thumb_lx)),
                max(-32768, min(32767, report.thumb_ly)),
                max(-32768, min(32767, report.thumb_rx)),
                max(-32768, min(32767, report.thumb_ry)),
            ),
        )
        with self._io_lock:
            return _ioctl_sync(self._bus, _IOCTL_XUSB_SUBMIT_REPORT, req, None, 250)

    def submit_ds4(self, report: Ds4ReportData) -> bool:
        if self._bus is None or self.target_type != TARGET_DS4:
            return False
        req = _VigemDs4Submit(
            ctypes.sizeof(_VigemDs4Submit),
            self._serial,
            _Ds4Report(
                report.thumb_lx & 0xFF,
                report.thumb_ly & 0xFF,
                report.thumb_rx & 0xFF,
                report.thumb_ry & 0xFF,
                report.buttons & 0xFFFF,
                report.special & 0xFF,
                report.trigger_l & 0xFF,
                report.trigger_r & 0xFF,
            ),
        )
        with self._io_lock:
            return _ioctl_sync(self._bus, _IOCTL_DS4_SUBMIT_REPORT, req, None, 250)

    def neutralize(self) -> None:
        if self.target_type == TARGET_XBOX360:
            self.submit_xbox360(Xbox360ReportData())
        else:
            self.submit_ds4(Ds4ReportData())

    def get_user_index(self) -> Optional[int]:
        if self._bus is None or self.target_type != TARGET_XBOX360:
            return None
        if self.user_index is not None and self.user_index < 4:
            return self.user_index
        idx_req = _VigemXusbUserIndex(ctypes.sizeof(_VigemXusbUserIndex), self._serial, 0xFFFFFFFF)
        with self._io_lock:
            if _ioctl_sync(self._bus, _IOCTL_XUSB_GET_USER_INDEX, idx_req, idx_req, 200) and idx_req.UserIndex < 4:
                self.user_index = int(idx_req.UserIndex)
        return self.user_index

    def _rumble_loop(self) -> None:
        ev = _kernel32.CreateEventW(None, True, False, None)
        if not ev:
            return
        try:
            while self._running and self._bus is not None:
                _kernel32.ResetEvent(ev)
                ov = _OVERLAPPED()
                ov.hEvent = ev
                transferred = wintypes.DWORD(0)

                if self.target_type == TARGET_XBOX360:
                    req = _VigemXusbNotif(ctypes.sizeof(_VigemXusbNotif), self._serial, 0, 0, 0)
                    code = _IOCTL_XUSB_REQUEST_NOTIFICATION
                else:
                    req = _VigemDs4Notif(ctypes.sizeof(_VigemDs4Notif), self._serial, 0, 0, 0, 0, 0)
                    code = _IOCTL_DS4_REQUEST_NOTIFICATION

                ok = _kernel32.DeviceIoControl(
                    self._bus, code, ctypes.byref(req), ctypes.sizeof(req),
                    ctypes.byref(req), ctypes.sizeof(req), ctypes.byref(transferred), ctypes.byref(ov)
                )
                if not ok and ctypes.get_last_error() == _ERROR_IO_PENDING:
                    while self._running:
                        w = _kernel32.WaitForSingleObject(ev, 200)
                        if w == _WAIT_OBJECT_0:
                            ok = _kernel32.GetOverlappedResult(self._bus, ctypes.byref(ov), ctypes.byref(transferred), False)
                            break
                    if not self._running:
                        _kernel32.CancelIoEx(self._bus, ctypes.byref(ov))
                        break

                if ok and self._on_rumble is not None:
                    self._on_rumble(int(req.LargeMotor), int(req.SmallMotor))
                elif not ok:
                    time.sleep(0.025)
        finally:
            _kernel32.CloseHandle(ev)

    def close(self) -> None:
        self._running = False
        if self._bus is not None:
            try:
                self.neutralize()
            except Exception:
                pass
            _kernel32.CancelIoEx(self._bus, None)
            _ioctl_sync(
                self._bus,
                _IOCTL_VIGEM_UNPLUG_TARGET,
                _VigemSerialReq(ctypes.sizeof(_VigemSerialReq), self._serial),
                None,
                1000,
            )
            if self._notif_thread is not None and self._notif_thread.is_alive():
                self._notif_thread.join(timeout=1.0)
            _kernel32.CloseHandle(self._bus)
            self._bus = None
