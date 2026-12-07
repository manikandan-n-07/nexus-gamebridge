pub mod calibration;
pub mod diagnostics;
pub mod mapping;
pub mod profiles;

pub use calibration::{
    apply_radial_deadzone, apply_scalar_calibration, apply_steering_curve, PedalCalibration,
    ResponseCurve, SteeringCalibration, StickCalibration,
};
pub use diagnostics::{ConnectionMetrics, ConnectionWatchdog, LatencyHistogram};
pub use mapping::{
    ControllerMapper, MappingRule, VirtualDs4Report, VirtualXbox360Report, XboxAction,
};
pub use profiles::{builtin_game_presets, ControllerProfile, GamePreset, ProfileStorage};
