"""Controller calibration and Xbox 360 / DualShock 4 mapping for NXGB v1.

Matches `core-rust/crates/nexus-core/src/calibration.rs` and `mapping.rs`,
with American Truck Simulator (ATS) / Euro Truck Simulator 2 steering and simulator controls.
"""

from __future__ import annotations

import math
import time
from dataclasses import dataclass
from typing import Optional, Tuple

from nxgb_protocol import ControllerInputState

# ProfileMode discriminants
MODE_PS5_GAMEPAD = 0
MODE_TRUCK_SIMULATOR = 1
MODE_RACING = 2
MODE_CUSTOM = 3

# XInput / Xbox 360 button bitmasks
XUSB_DPAD_UP = 0x0001
XUSB_DPAD_DOWN = 0x0002
XUSB_DPAD_LEFT = 0x0004
XUSB_DPAD_RIGHT = 0x0008
XUSB_START = 0x0010
XUSB_BACK = 0x0020
XUSB_LEFT_THUMB = 0x0040
XUSB_RIGHT_THUMB = 0x0080
XUSB_LEFT_SHOULDER = 0x0100
XUSB_RIGHT_SHOULDER = 0x0200
XUSB_GUIDE = 0x0400
XUSB_A = 0x1000
XUSB_B = 0x2000
XUSB_X = 0x4000
XUSB_Y = 0x8000

# Standard NXGB button bit indices (0..14) -> Xbox 360 mask
_STANDARD_BIT_MAP = (
    (0, XUSB_A),
    (1, XUSB_B),
    (2, XUSB_X),
    (3, XUSB_Y),
    (4, XUSB_DPAD_UP),
    (5, XUSB_DPAD_DOWN),
    (6, XUSB_DPAD_LEFT),
    (7, XUSB_DPAD_RIGHT),
    (8, XUSB_LEFT_SHOULDER),
    (9, XUSB_RIGHT_SHOULDER),
    (10, XUSB_LEFT_THUMB),
    (11, XUSB_RIGHT_THUMB),
    (12, XUSB_START),
    (13, XUSB_BACK),
    (14, XUSB_GUIDE),
)

# Extended Simulator NXGB button bits (16..27) -> Xbox 360 mask
_SIM_BIT_MAP = (
    (1 << 16, XUSB_RIGHT_SHOULDER),  # SIM_GEAR_UP -> RB
    (1 << 17, XUSB_LEFT_SHOULDER),   # SIM_GEAR_DOWN -> LB
    (1 << 19, XUSB_B),               # SIM_HANDBRAKE -> B
    (1 << 20, XUSB_LEFT_THUMB),      # SIM_HORN -> LS Click
    (1 << 21, XUSB_START),           # SIM_ENGINE_START -> Start
    (1 << 22, XUSB_DPAD_DOWN),       # SIM_PARKING_BRAKE -> D-Pad Down
    (1 << 23, XUSB_DPAD_UP),         # SIM_HEADLIGHTS -> D-Pad Up
    (1 << 24, XUSB_DPAD_LEFT),       # SIM_BLINKER_LEFT -> D-Pad Left
    (1 << 25, XUSB_DPAD_RIGHT),      # SIM_BLINKER_RIGHT -> D-Pad Right
    (1 << 26, XUSB_BACK),            # SIM_CRUISE_CONTROL -> Back
    (1 << 27, XUSB_Y),               # SIM_CAMERA_NEXT -> Y
)


def _clamp(val: float, lo: float, hi: float) -> float:
    return lo if val < lo else (hi if val > hi else val)


@dataclass(frozen=True)
class MappingConfig:
    stick_inner_deadzone: float = 0.06
    stick_outer_deadzone: float = 0.03
    stick_sensitivity: float = 1.0
    stick_gamma: float = 1.15
    stick_smoothing: float = 1.0

    steering_deadzone: float = 0.01
    steering_sensitivity: float = 1.0
    steering_gamma: float = 1.0
    steering_smoothing: float = 1.0

    throttle_min: float = 0.01
    throttle_max: float = 0.99
    throttle_gamma: float = 1.0

    brake_min: float = 0.01
    brake_max: float = 0.99
    brake_gamma: float = 1.0

    ats_keyboard_assist: bool = True


@dataclass(frozen=True)
class Xbox360ReportData:
    buttons: int = 0
    left_trigger: int = 0
    right_trigger: int = 0
    thumb_lx: int = 0
    thumb_ly: int = 0
    thumb_rx: int = 0
    thumb_ry: int = 0


@dataclass(frozen=True)
class Ds4ReportData:
    thumb_lx: int = 128
    thumb_ly: int = 128
    thumb_rx: int = 128
    thumb_ry: int = 128
    buttons: int = 0x0008
    special: int = 0
    trigger_l: int = 0
    trigger_r: int = 0


def apply_radial_deadzone(
    raw_x: int,
    raw_y: int,
    inner_dz: float = 0.06,
    outer_dz: float = 0.03,
    sensitivity: float = 1.0,
    gamma: float = 1.15,
) -> Tuple[int, int]:
    """Applies radial inner/outer deadzone, gamma curve, and sensitivity."""
    nx = _clamp(raw_x / 32767.0, -1.0, 1.0)
    ny = _clamp(raw_y / 32767.0, -1.0, 1.0)
    mag = math.hypot(nx, ny)
    inner = _clamp(inner_dz, 0.0, 0.45)
    outer = _clamp(outer_dz, 0.0, 0.30)
    span = max(0.05, 1.0 - inner - outer)

    if mag <= inner or mag < 1e-6:
        return 0, 0

    rescaled = _clamp((mag - inner) / span, 0.0, 1.0)
    curved = rescaled ** _clamp(gamma, 0.25, 4.0)
    scaled = _clamp(curved * _clamp(sensitivity, 0.2, 2.5), 0.0, 1.0)

    out_x = int(round((nx / mag) * scaled * 32767.0))
    out_y = int(round((ny / mag) * scaled * 32767.0))
    return max(-32768, min(32767, out_x)), max(-32768, min(32767, out_y))


def apply_scalar_calibration(raw: int, min_t: float, max_t: float, gamma: float) -> int:
    """Maps a 16-bit pedal/trigger (0..65535) to an 8-bit XInput trigger (0..255)."""
    norm = _clamp(raw / 65535.0, 0.0, 1.0)
    lo = _clamp(min_t, 0.0, 0.8)
    hi = _clamp(max_t, lo + 0.05, 1.0)
    if norm <= lo:
        return 0
    normalized = _clamp((norm - lo) / (hi - lo), 0.0, 1.0)
    curved = normalized ** _clamp(gamma, 0.3, 3.5)
    return int(_clamp(round(curved * 255.0), 0.0, 255.0))


class ControllerMapper:
    """Stateful smoother and mapper from NXGB `ControllerInputState` to XInput/DS4."""

    def __init__(self, config: MappingConfig | None = None) -> None:
        self.config = config or MappingConfig()
        self._prev_wheel = 0.0
        self._prev_lx = 0.0
        self._prev_ly = 0.0
        self._prev_rx = 0.0
        self._prev_ry = 0.0
        self._fb_gear_dir = 0
        self._fb_gear_start = 0.0
        self._prev_want_gear_dir = 0

    def reset_filters(self) -> None:
        self._prev_wheel = 0.0
        self._prev_lx = 0.0
        self._prev_ly = 0.0
        self._prev_rx = 0.0
        self._prev_ry = 0.0
        self._fb_gear_dir = 0
        self._fb_gear_start = 0.0
        self._prev_want_gear_dir = 0

    def map_to_xbox360(
        self,
        state: ControllerInputState,
        use_ats_xinput_fallback: bool = False,
        now: Optional[float] = None,
    ) -> Xbox360ReportData:
        cfg = self.config
        xbuttons = 0
        for bit_idx, mask in _STANDARD_BIT_MAP:
            if state.buttons & (1 << bit_idx):
                xbuttons |= mask

        raw_lx, raw_ly = apply_radial_deadzone(
            state.lx,
            state.ly,
            inner_dz=cfg.stick_inner_deadzone,
            outer_dz=cfg.stick_outer_deadzone,
            sensitivity=cfg.stick_sensitivity,
            gamma=cfg.stick_gamma,
        )
        raw_rx, raw_ry = apply_radial_deadzone(
            state.rx,
            state.ry,
            inner_dz=cfg.stick_inner_deadzone,
            outer_dz=cfg.stick_outer_deadzone,
            sensitivity=cfg.stick_sensitivity,
            gamma=cfg.stick_gamma,
        )

        alpha = _clamp(cfg.stick_smoothing, 0.15, 1.0)
        self._prev_lx += alpha * (raw_lx - self._prev_lx)
        self._prev_ly += alpha * (raw_ly - self._prev_ly)
        self._prev_rx += alpha * (raw_rx - self._prev_rx)
        self._prev_ry += alpha * (raw_ry - self._prev_ry)

        thumb_lx = int(_clamp(round(self._prev_lx), -32768.0, 32767.0))
        thumb_ly = int(_clamp(round(self._prev_ly), -32768.0, 32767.0))
        thumb_rx = int(_clamp(round(self._prev_rx), -32768.0, 32767.0))
        thumb_ry = int(_clamp(round(self._prev_ry), -32768.0, 32767.0))

        is_sim = state.profile_mode in (MODE_TRUCK_SIMULATOR, MODE_RACING)
        if is_sim:
            lt_val = apply_scalar_calibration(state.lt, cfg.brake_min, cfg.brake_max, cfg.brake_gamma)
            rt_val = apply_scalar_calibration(state.rt, cfg.throttle_min, cfg.throttle_max, cfg.throttle_gamma)

            norm = _clamp(state.wheel_angle / 32767.0, -1.0, 1.0)
            dz = _clamp(cfg.steering_deadzone, 0.0, 0.25)
            if abs(norm) <= dz:
                active = 0.0
            else:
                sign = -1.0 if norm < 0 else 1.0
                remapped = (abs(norm) - dz) / max(0.05, 1.0 - dz)
                curved = sign * (remapped ** _clamp(cfg.steering_gamma, 0.25, 4.0))
                active = _clamp(curved * _clamp(cfg.steering_sensitivity, 0.25, 2.5), -1.0, 1.0)

            s_alpha = _clamp(cfg.steering_smoothing, 0.1, 1.0)
            self._prev_wheel += s_alpha * (active - self._prev_wheel)
            wheel_q = int(_clamp(round(self._prev_wheel * 32767.0), -32768.0, 32767.0))
            if wheel_q != 0 or thumb_lx == 0:
                thumb_lx = wheel_q

            if state.clutch > 1024 and abs(thumb_ry) < 512:
                clutch_u8 = apply_scalar_calibration(state.clutch, 0.02, 0.98, 1.0)
                thumb_ry = max(-32768, min(32767, clutch_u8 * 128))

            if not (cfg.ats_keyboard_assist and state.profile_mode == MODE_TRUCK_SIMULATOR):
                self._fb_gear_dir = 0
                for sim_mask, xusb_mask in _SIM_BIT_MAP:
                    if state.buttons & sim_mask:
                        xbuttons |= xusb_mask
            else:
                if use_ats_xinput_fallback:
                    cur_time = time.monotonic() if now is None else now
                    want_dir = 1 if (state.buttons & (1 << 16)) else (-1 if (state.buttons & (1 << 17)) else 0)
                    rising_edge = want_dir != 0 and want_dir != self._prev_want_gear_dir
                    self._prev_want_gear_dir = want_dir

                    if want_dir != 0:
                        if rising_edge or self._fb_gear_dir != want_dir:
                            self._fb_gear_dir = want_dir
                            self._fb_gear_start = cur_time
                    elif self._fb_gear_dir != 0:
                        if (cur_time - self._fb_gear_start) >= 0.065:
                            self._fb_gear_dir = 0

                    if self._fb_gear_dir != 0:
                        xbuttons |= XUSB_LEFT_SHOULDER
                        if (cur_time - self._fb_gear_start) >= 0.010:
                            thumb_ry = 32767 if self._fb_gear_dir > 0 else -32768

                    if state.buttons & ((1 << 24) | (1 << 18)):
                        xbuttons |= XUSB_DPAD_LEFT
                    if state.buttons & ((1 << 25) | (1 << 21)):
                        xbuttons |= XUSB_DPAD_RIGHT
                    if state.buttons & ((1 << 22) | (1 << 30)):
                        xbuttons |= XUSB_DPAD_DOWN
                    view_num = (state.aux_flags >> 8) & 0x0F
                    if (state.buttons & (1 << 27)) or view_num in (1, 9):
                        xbuttons |= XUSB_DPAD_UP
                    if state.buttons & ((1 << 23) | (1 << 28)):
                        xbuttons |= XUSB_X
                    if state.buttons & (1 << 20):
                        xbuttons |= XUSB_LEFT_THUMB
                    if state.buttons & ((1 << 29) | (1 << 31)):
                        xbuttons |= XUSB_BACK
                    if state.buttons & (1 << 26):
                        xbuttons |= XUSB_B
                else:
                    self._fb_gear_dir = 0

                if state.buttons & (1 << 19):
                    # Keep SIM_HANDBRAKE -> Xbox B active alongside keyboard assist
                    xbuttons |= XUSB_B
        else:
            self._prev_wheel = 0.0
            self._fb_gear_dir = 0
            lt_val = apply_scalar_calibration(state.lt, 0.02, 0.98, 1.0)
            rt_val = apply_scalar_calibration(state.rt, 0.02, 0.98, 1.0)

        return Xbox360ReportData(
            buttons=xbuttons,
            left_trigger=lt_val,
            right_trigger=rt_val,
            thumb_lx=thumb_lx,
            thumb_ly=thumb_ly,
            thumb_rx=thumb_rx,
            thumb_ry=thumb_ry,
        )

    @staticmethod
    def to_ds4_report(x: Xbox360ReportData) -> Ds4ReportData:
        up = bool(x.buttons & XUSB_DPAD_UP)
        down = bool(x.buttons & XUSB_DPAD_DOWN)
        left = bool(x.buttons & XUSB_DPAD_LEFT)
        right = bool(x.buttons & XUSB_DPAD_RIGHT)
        hat_table = {
            (True, False, False, False): 0,
            (True, True, False, False): 1,
            (False, True, False, False): 2,
            (False, True, True, False): 3,
            (False, False, True, False): 4,
            (False, False, True, True): 5,
            (False, False, False, True): 6,
            (True, False, False, True): 7,
        }
        ds4_btns = hat_table.get((up, right, down, left), 8)
        if x.buttons & XUSB_X: ds4_btns |= 1 << 4
        if x.buttons & XUSB_A: ds4_btns |= 1 << 5
        if x.buttons & XUSB_B: ds4_btns |= 1 << 6
        if x.buttons & XUSB_Y: ds4_btns |= 1 << 7
        if x.buttons & XUSB_LEFT_SHOULDER: ds4_btns |= 1 << 8
        if x.buttons & XUSB_RIGHT_SHOULDER: ds4_btns |= 1 << 9
        if x.left_trigger > 20: ds4_btns |= 1 << 10
        if x.right_trigger > 20: ds4_btns |= 1 << 11
        if x.buttons & XUSB_BACK: ds4_btns |= 1 << 12
        if x.buttons & XUSB_START: ds4_btns |= 1 << 13
        if x.buttons & XUSB_LEFT_THUMB: ds4_btns |= 1 << 14
        if x.buttons & XUSB_RIGHT_THUMB: ds4_btns |= 1 << 15

        def axis_u8(v: int, invert: bool) -> int:
            scaled = -v if invert else v
            return int(_clamp(((scaled + 32768) * 255) // 65535, 0, 255))

        return Ds4ReportData(
            thumb_lx=axis_u8(x.thumb_lx, False),
            thumb_ly=axis_u8(x.thumb_ly, True),
            thumb_rx=axis_u8(x.thumb_rx, False),
            thumb_ry=axis_u8(x.thumb_ry, True),
            buttons=ds4_btns,
            special=0x01 if (x.buttons & XUSB_GUIDE) else 0x00,
            trigger_l=x.left_trigger,
            trigger_r=x.right_trigger,
        )
