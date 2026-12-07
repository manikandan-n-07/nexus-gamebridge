use crate::calibration::{
    apply_radial_deadzone, apply_scalar_calibration, apply_steering_curve,
};
use crate::profiles::ControllerProfile;
use nexus_protocol::{buttons, ControllerInputState, ProfileMode};

pub mod xusb_buttons {
    pub const DPAD_UP: u16 = 0x0001;
    pub const DPAD_DOWN: u16 = 0x0002;
    pub const DPAD_LEFT: u16 = 0x0004;
    pub const DPAD_RIGHT: u16 = 0x0008;
    pub const START: u16 = 0x0010;
    pub const BACK: u16 = 0x0020;
    pub const LEFT_THUMB: u16 = 0x0040;
    pub const RIGHT_THUMB: u16 = 0x0080;
    pub const LEFT_SHOULDER: u16 = 0x0100;
    pub const RIGHT_SHOULDER: u16 = 0x0200;
    pub const GUIDE: u16 = 0x0400;
    pub const A: u16 = 0x1000;
    pub const B: u16 = 0x2000;
    pub const X: u16 = 0x4000;
    pub const Y: u16 = 0x8000;
}

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct VirtualXbox360Report {
    pub buttons: u16,
    pub left_trigger: u8,
    pub right_trigger: u8,
    pub thumb_lx: i16,
    pub thumb_ly: i16,
    pub thumb_rx: i16,
    pub thumb_ry: i16,
}

#[repr(C, packed)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct VirtualDs4Report {
    pub thumb_lx: u8,
    pub thumb_ly: u8,
    pub thumb_rx: u8,
    pub thumb_ry: u8,
    pub buttons: u16,
    pub special: u8,
    pub trigger_l: u8,
    pub trigger_r: u8,
}

impl Default for VirtualDs4Report {
    fn default() -> Self {
        Self {
            thumb_lx: 128,
            thumb_ly: 128,
            thumb_rx: 128,
            thumb_ry: 128,
            buttons: 0x0008,
            special: 0,
            trigger_l: 0,
            trigger_r: 0,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum XboxAction {
    A,
    B,
    X,
    Y,
    DpadUp,
    DpadDown,
    DpadLeft,
    DpadRight,
    LeftBumper,
    RightBumper,
    LeftStickClick,
    RightStickClick,
    Start,
    Back,
    Guide,
}

impl XboxAction {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::A => "A",
            Self::B => "B",
            Self::X => "X",
            Self::Y => "Y",
            Self::DpadUp => "DpadUp",
            Self::DpadDown => "DpadDown",
            Self::DpadLeft => "DpadLeft",
            Self::DpadRight => "DpadRight",
            Self::LeftBumper => "LeftBumper",
            Self::RightBumper => "RightBumper",
            Self::LeftStickClick => "LeftStickClick",
            Self::RightStickClick => "RightStickClick",
            Self::Start => "Start",
            Self::Back => "Back",
            Self::Guide => "Guide",
        }
    }

    pub fn from_str_name(s: &str) -> Option<Self> {
        match s {
            "A" => Some(Self::A),
            "B" => Some(Self::B),
            "X" => Some(Self::X),
            "Y" => Some(Self::Y),
            "DpadUp" => Some(Self::DpadUp),
            "DpadDown" => Some(Self::DpadDown),
            "DpadLeft" => Some(Self::DpadLeft),
            "DpadRight" => Some(Self::DpadRight),
            "LeftBumper" => Some(Self::LeftBumper),
            "RightBumper" => Some(Self::RightBumper),
            "LeftStickClick" => Some(Self::LeftStickClick),
            "RightStickClick" => Some(Self::RightStickClick),
            "Start" => Some(Self::Start),
            "Back" => Some(Self::Back),
            "Guide" => Some(Self::Guide),
            _ => None,
        }
    }

    pub const fn to_xusb_mask(self) -> u16 {
        match self {
            Self::A => xusb_buttons::A,
            Self::B => xusb_buttons::B,
            Self::X => xusb_buttons::X,
            Self::Y => xusb_buttons::Y,
            Self::DpadUp => xusb_buttons::DPAD_UP,
            Self::DpadDown => xusb_buttons::DPAD_DOWN,
            Self::DpadLeft => xusb_buttons::DPAD_LEFT,
            Self::DpadRight => xusb_buttons::DPAD_RIGHT,
            Self::LeftBumper => xusb_buttons::LEFT_SHOULDER,
            Self::RightBumper => xusb_buttons::RIGHT_SHOULDER,
            Self::LeftStickClick => xusb_buttons::LEFT_THUMB,
            Self::RightStickClick => xusb_buttons::RIGHT_THUMB,
            Self::Start => xusb_buttons::START,
            Self::Back => xusb_buttons::BACK,
            Self::Guide => xusb_buttons::GUIDE,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MappingRule {
    pub source_bit: u8,
    pub target: XboxAction,
}

#[derive(Debug, Clone)]
pub struct ControllerMapper {
    prev_wheel_filtered: f32,
    prev_lx: f32,
    prev_ly: f32,
    prev_rx: f32,
    prev_ry: f32,
}

impl Default for ControllerMapper {
    fn default() -> Self {
        Self::new()
    }
}

impl ControllerMapper {
    pub const fn new() -> Self {
        Self {
            prev_wheel_filtered: 0.0,
            prev_lx: 0.0,
            prev_ly: 0.0,
            prev_rx: 0.0,
            prev_ry: 0.0,
        }
    }

    pub fn reset_filters(&mut self) {
        self.prev_wheel_filtered = 0.0;
        self.prev_lx = 0.0;
        self.prev_ly = 0.0;
        self.prev_rx = 0.0;
        self.prev_ry = 0.0;
    }

    pub fn map_to_xbox360(
        &mut self,
        input: &ControllerInputState,
        profile: &ControllerProfile,
    ) -> VirtualXbox360Report {
        let mut xbuttons = 0u16;

        for rule in &profile.button_mappings {
            if rule.source_bit < 32 && (input.buttons & (1u32 << rule.source_bit)) != 0 {
                xbuttons |= rule.target.to_xusb_mask();
            }
        }

        let (raw_lx, raw_ly) = apply_radial_deadzone(input.lx, input.ly, &profile.left_stick);
        let (raw_rx, raw_ry) = apply_radial_deadzone(input.rx, input.ry, &profile.right_stick);

        let alpha_l = profile.left_stick.smoothing_alpha.clamp(0.15, 1.0);
        let alpha_r = profile.right_stick.smoothing_alpha.clamp(0.15, 1.0);

        self.prev_lx += alpha_l * (raw_lx as f32 - self.prev_lx);
        self.prev_ly += alpha_l * (raw_ly as f32 - self.prev_ly);
        self.prev_rx += alpha_r * (raw_rx as f32 - self.prev_rx);
        self.prev_ry += alpha_r * (raw_ry as f32 - self.prev_ry);

        let mut thumb_lx = self.prev_lx.round().clamp(-32768.0, 32767.0) as i16;
        let thumb_ly = self.prev_ly.round().clamp(-32768.0, 32767.0) as i16;
        let thumb_rx = self.prev_rx.round().clamp(-32768.0, 32767.0) as i16;
        let mut thumb_ry = self.prev_ry.round().clamp(-32768.0, 32767.0) as i16;

        let left_trigger = apply_scalar_calibration(input.lt, &profile.brake_or_l2);
        let right_trigger = apply_scalar_calibration(input.rt, &profile.throttle_or_r2);

        match input.profile_mode {
            ProfileMode::TruckSimulator | ProfileMode::Racing => {
                let (wheel_q, wf) = apply_steering_curve(
                    input.wheel_angle,
                    self.prev_wheel_filtered,
                    &profile.steering,
                );
                self.prev_wheel_filtered = wf;
                if wheel_q != 0 || thumb_lx == 0 {
                    thumb_lx = wheel_q;
                }
                if input.clutch > 1024 && thumb_ry.abs() < 512 {
                    let clutch_u8 = apply_scalar_calibration(input.clutch, &profile.clutch);
                    thumb_ry = ((clutch_u8 as i32) * 128).clamp(-32768, 32767) as i16;
                }
                if (input.buttons & buttons::SIM_GEAR_UP) != 0 {
                    xbuttons |= xusb_buttons::RIGHT_SHOULDER;
                }
                if (input.buttons & buttons::SIM_GEAR_DOWN) != 0 {
                    xbuttons |= xusb_buttons::LEFT_SHOULDER;
                }
                if (input.buttons & buttons::SIM_HANDBRAKE) != 0 {
                    xbuttons |= xusb_buttons::B;
                }
                if (input.buttons & buttons::SIM_HORN) != 0 {
                    xbuttons |= xusb_buttons::LEFT_THUMB;
                }
                if (input.buttons & buttons::SIM_ENGINE_START) != 0 {
                    xbuttons |= xusb_buttons::START;
                }
                if (input.buttons & buttons::SIM_PARKING_BRAKE) != 0 {
                    xbuttons |= xusb_buttons::DPAD_DOWN;
                }
                if (input.buttons & buttons::SIM_HEADLIGHTS) != 0 {
                    xbuttons |= xusb_buttons::DPAD_UP;
                }
                if (input.buttons & buttons::SIM_BLINKER_LEFT) != 0 {
                    xbuttons |= xusb_buttons::DPAD_LEFT;
                }
                if (input.buttons & buttons::SIM_BLINKER_RIGHT) != 0 {
                    xbuttons |= xusb_buttons::DPAD_RIGHT;
                }
                if (input.buttons & buttons::SIM_CRUISE_CONTROL) != 0 {
                    xbuttons |= xusb_buttons::BACK;
                }
                if (input.buttons & buttons::SIM_CAMERA_NEXT) != 0 {
                    xbuttons |= xusb_buttons::Y;
                }
            }
            ProfileMode::Ps5Gamepad | ProfileMode::Custom => {
                self.prev_wheel_filtered = 0.0;
            }
        }

        VirtualXbox360Report {
            buttons: xbuttons,
            left_trigger,
            right_trigger,
            thumb_lx,
            thumb_ly,
            thumb_rx,
            thumb_ry,
        }
    }

    pub fn to_ds4_report(x: &VirtualXbox360Report) -> VirtualDs4Report {
        let up = (x.buttons & xusb_buttons::DPAD_UP) != 0;
        let down = (x.buttons & xusb_buttons::DPAD_DOWN) != 0;
        let left = (x.buttons & xusb_buttons::DPAD_LEFT) != 0;
        let right = (x.buttons & xusb_buttons::DPAD_RIGHT) != 0;

        let dpad_hat: u16 = match (up, right, down, left) {
            (true, false, false, false) => 0,
            (true, true, false, false) => 1,
            (false, true, false, false) => 2,
            (false, true, true, false) => 3,
            (false, false, true, false) => 4,
            (false, false, true, true) => 5,
            (false, false, false, true) => 6,
            (true, false, false, true) => 7,
            _ => 8,
        };

        let mut ds4_btns = dpad_hat;
        if (x.buttons & xusb_buttons::X) != 0 {
            ds4_btns |= 1 << 4;
        }
        if (x.buttons & xusb_buttons::A) != 0 {
            ds4_btns |= 1 << 5;
        }
        if (x.buttons & xusb_buttons::B) != 0 {
            ds4_btns |= 1 << 6;
        }
        if (x.buttons & xusb_buttons::Y) != 0 {
            ds4_btns |= 1 << 7;
        }
        if (x.buttons & xusb_buttons::LEFT_SHOULDER) != 0 {
            ds4_btns |= 1 << 8;
        }
        if (x.buttons & xusb_buttons::RIGHT_SHOULDER) != 0 {
            ds4_btns |= 1 << 9;
        }
        if x.left_trigger > 20 {
            ds4_btns |= 1 << 10;
        }
        if x.right_trigger > 20 {
            ds4_btns |= 1 << 11;
        }
        if (x.buttons & xusb_buttons::BACK) != 0 {
            ds4_btns |= 1 << 12;
        }
        if (x.buttons & xusb_buttons::START) != 0 {
            ds4_btns |= 1 << 13;
        }
        if (x.buttons & xusb_buttons::LEFT_THUMB) != 0 {
            ds4_btns |= 1 << 14;
        }
        if (x.buttons & xusb_buttons::RIGHT_THUMB) != 0 {
            ds4_btns |= 1 << 15;
        }

        let special = if (x.buttons & xusb_buttons::GUIDE) != 0 {
            0x01
        } else {
            0x00
        };

        let axis_to_u8 = |v: i16, invert: bool| -> u8 {
            let scaled = if invert { -(v as i32) } else { v as i32 };
            (((scaled + 32768) * 255) / 65535).clamp(0, 255) as u8
        };

        VirtualDs4Report {
            thumb_lx: axis_to_u8(x.thumb_lx, false),
            thumb_ly: axis_to_u8(x.thumb_ly, true),
            thumb_rx: axis_to_u8(x.thumb_rx, false),
            thumb_ry: axis_to_u8(x.thumb_ry, true),
            buttons: ds4_btns,
            special,
            trigger_l: x.left_trigger,
            trigger_r: x.right_trigger,
        }
    }
}
