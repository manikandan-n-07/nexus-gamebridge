use crate::calibration::{PedalCalibration, ResponseCurve, SteeringCalibration, StickCalibration};
use crate::mapping::{MappingRule, XboxAction};
use nexus_protocol::ProfileMode;
use std::collections::HashMap;
use std::fmt::Write as _;
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VirtualTargetKind {
    Xbox360,
    DualShock4,
}

impl VirtualTargetKind {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Xbox360 => "Xbox360",
            Self::DualShock4 => "DualShock4",
        }
    }

    pub fn from_str_name(s: &str) -> Option<Self> {
        match s {
            "Xbox360" => Some(Self::Xbox360),
            "DualShock4" => Some(Self::DualShock4),
            _ => None,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ControllerProfile {
    pub id: String,
    pub name: String,
    pub game_title: String,
    pub mode: ProfileMode,
    pub target_kind: VirtualTargetKind,
    pub polling_hz: u16,
    pub left_stick: StickCalibration,
    pub right_stick: StickCalibration,
    pub throttle_or_r2: PedalCalibration,
    pub brake_or_l2: PedalCalibration,
    pub clutch: PedalCalibration,
    pub steering: SteeringCalibration,
    pub rumble_enabled: bool,
    pub button_mappings: Vec<MappingRule>,
}

pub fn default_ps5_button_mappings() -> Vec<MappingRule> {
    vec![
        MappingRule { source_bit: 0, target: XboxAction::A },
        MappingRule { source_bit: 1, target: XboxAction::B },
        MappingRule { source_bit: 2, target: XboxAction::X },
        MappingRule { source_bit: 3, target: XboxAction::Y },
        MappingRule { source_bit: 4, target: XboxAction::DpadUp },
        MappingRule { source_bit: 5, target: XboxAction::DpadDown },
        MappingRule { source_bit: 6, target: XboxAction::DpadLeft },
        MappingRule { source_bit: 7, target: XboxAction::DpadRight },
        MappingRule { source_bit: 8, target: XboxAction::LeftBumper },
        MappingRule { source_bit: 9, target: XboxAction::RightBumper },
        MappingRule { source_bit: 10, target: XboxAction::LeftStickClick },
        MappingRule { source_bit: 11, target: XboxAction::RightStickClick },
        MappingRule { source_bit: 12, target: XboxAction::Start },
        MappingRule { source_bit: 13, target: XboxAction::Back },
        MappingRule { source_bit: 14, target: XboxAction::Guide },
    ]
}

impl ControllerProfile {
    pub fn default_ps5() -> Self {
        Self {
            id: "ps5-universal".to_string(),
            name: "PS5 DualSense Universal".to_string(),
            game_title: "Universal XInput / Steam".to_string(),
            mode: ProfileMode::Ps5Gamepad,
            target_kind: VirtualTargetKind::Xbox360,
            polling_hz: 120,
            left_stick: StickCalibration::default(),
            right_stick: StickCalibration::default(),
            throttle_or_r2: PedalCalibration::default(),
            brake_or_l2: PedalCalibration::default(),
            clutch: PedalCalibration::default(),
            steering: SteeringCalibration::default(),
            rumble_enabled: true,
            button_mappings: default_ps5_button_mappings(),
        }
    }

    pub fn default_truck_sim() -> Self {
        Self {
            id: "truck-ets2-ats".to_string(),
            name: "Truck Simulator (ETS2 / ATS)".to_string(),
            game_title: "Euro Truck Simulator 2 / ATS".to_string(),
            mode: ProfileMode::TruckSimulator,
            target_kind: VirtualTargetKind::Xbox360,
            polling_hz: 120,
            left_stick: StickCalibration {
                inner_deadzone: 0.03,
                outer_deadzone: 0.01,
                sensitivity: 1.0,
                curve: ResponseCurve::SCurve(0.45),
                invert_x: false,
                invert_y: false,
                smoothing_alpha: 0.78,
            },
            right_stick: StickCalibration::default(),
            throttle_or_r2: PedalCalibration {
                min_threshold: 0.02,
                max_threshold: 0.98,
                gamma: 1.1,
                invert: false,
            },
            brake_or_l2: PedalCalibration {
                min_threshold: 0.02,
                max_threshold: 0.98,
                gamma: 1.2,
                invert: false,
            },
            clutch: PedalCalibration::default(),
            steering: SteeringCalibration {
                range_degrees: 360.0,
                deadzone: 0.015,
                sensitivity: 1.0,
                curve: ResponseCurve::Gamma(1.35),
                return_to_center_speed: 3.5,
                smoothing_alpha: 0.72,
            },
            rumble_enabled: true,
            button_mappings: default_ps5_button_mappings(),
        }
    }

    pub fn default_racing() -> Self {
        Self {
            id: "racing-forza-asphalt".to_string(),
            name: "Racing Pro (Forza / Asphalt)".to_string(),
            game_title: "Forza Horizon / Racing Simulators".to_string(),
            mode: ProfileMode::Racing,
            target_kind: VirtualTargetKind::Xbox360,
            polling_hz: 120,
            left_stick: StickCalibration::default(),
            right_stick: StickCalibration::default(),
            throttle_or_r2: PedalCalibration {
                min_threshold: 0.01,
                max_threshold: 0.99,
                gamma: 0.95,
                invert: false,
            },
            brake_or_l2: PedalCalibration {
                min_threshold: 0.01,
                max_threshold: 0.99,
                gamma: 1.05,
                invert: false,
            },
            clutch: PedalCalibration::default(),
            steering: SteeringCalibration {
                range_degrees: 270.0,
                deadzone: 0.01,
                sensitivity: 1.1,
                curve: ResponseCurve::SCurve(0.35),
                return_to_center_speed: 5.0,
                smoothing_alpha: 0.85,
            },
            rumble_enabled: true,
            button_mappings: default_ps5_button_mappings(),
        }
    }

    pub fn default_custom(name: &str) -> Self {
        let mut p = Self::default_ps5();
        p.id = format!(
            "custom-{}",
            name.to_lowercase()
                .replace(|c: char| !c.is_alphanumeric(), "-")
        );
        p.name = name.to_string();
        p.mode = ProfileMode::Custom;
        p.game_title = "Custom User Game".to_string();
        p
    }

    pub fn to_json_string(&self) -> String {
        let mut s = String::with_capacity(1024);
        let _ = writeln!(s, "{{");
        let _ = writeln!(s, "  \"id\": \"{}\",", json_escape(&self.id));
        let _ = writeln!(s, "  \"name\": \"{}\",", json_escape(&self.name));
        let _ = writeln!(s, "  \"game_title\": \"{}\",", json_escape(&self.game_title));
        let _ = writeln!(s, "  \"mode\": \"{}\",", self.mode.as_str());
        let _ = writeln!(s, "  \"target_kind\": \"{}\",", self.target_kind.as_str());
        let _ = writeln!(s, "  \"polling_hz\": {},", self.polling_hz);
        let _ = writeln!(s, "  \"rumble_enabled\": {},", self.rumble_enabled);
        let _ = writeln!(s, "  \"steering_range_deg\": {:.2},", self.steering.range_degrees);
        let _ = writeln!(s, "  \"steering_deadzone\": {:.4},", self.steering.deadzone);
        let _ = writeln!(s, "  \"steering_sensitivity\": {:.4},", self.steering.sensitivity);
        let _ = writeln!(s, "  \"steering_rtc_speed\": {:.4},", self.steering.return_to_center_speed);
        let _ = writeln!(s, "  \"steering_smoothing\": {:.4},", self.steering.smoothing_alpha);
        let _ = writeln!(s, "  \"left_deadzone\": {:.4},", self.left_stick.inner_deadzone);
        let _ = writeln!(s, "  \"left_sensitivity\": {:.4},", self.left_stick.sensitivity);
        let _ = writeln!(s, "  \"right_deadzone\": {:.4},", self.right_stick.inner_deadzone);
        let _ = writeln!(s, "  \"right_sensitivity\": {:.4},", self.right_stick.sensitivity);
        let _ = writeln!(s, "  \"throttle_min\": {:.4},", self.throttle_or_r2.min_threshold);
        let _ = writeln!(s, "  \"throttle_max\": {:.4},", self.throttle_or_r2.max_threshold);
        let _ = writeln!(s, "  \"throttle_gamma\": {:.4},", self.throttle_or_r2.gamma);
        let _ = writeln!(s, "  \"brake_min\": {:.4},", self.brake_or_l2.min_threshold);
        let _ = writeln!(s, "  \"brake_max\": {:.4},", self.brake_or_l2.max_threshold);
        let _ = writeln!(s, "  \"brake_gamma\": {:.4},", self.brake_or_l2.gamma);
        let mut map_parts = Vec::with_capacity(self.button_mappings.len());
        for m in &self.button_mappings {
            map_parts.push(format!("{}:{}", m.source_bit, m.target.as_str()));
        }
        let _ = writeln!(s, "  \"mappings\": \"{}\"", map_parts.join(","));
        let _ = write!(s, "}}");
        s
    }

    pub fn from_json_str(text: &str) -> Option<Self> {
        let kv = parse_flat_json_object(text);
        let mode = ProfileMode::from_str_name(kv.get("mode")?.as_str())?;
        let mut base = match mode {
            ProfileMode::Ps5Gamepad => Self::default_ps5(),
            ProfileMode::TruckSimulator => Self::default_truck_sim(),
            ProfileMode::Racing => Self::default_racing(),
            ProfileMode::Custom => Self::default_custom("Custom"),
        };
        if let Some(v) = kv.get("id") {
            base.id = v.clone();
        }
        if let Some(v) = kv.get("name") {
            base.name = v.clone();
        }
        if let Some(v) = kv.get("game_title") {
            base.game_title = v.clone();
        }
        if let Some(v) = kv.get("target_kind").and_then(|s| VirtualTargetKind::from_str_name(s)) {
            base.target_kind = v;
        }
        if let Some(v) = kv.get("polling_hz").and_then(|s| s.parse().ok()) {
            base.polling_hz = v;
        }
        if let Some(v) = kv.get("rumble_enabled").and_then(|s| s.parse().ok()) {
            base.rumble_enabled = v;
        }
        if let Some(v) = kv.get("steering_range_deg").and_then(|s| s.parse().ok()) {
            base.steering.range_degrees = v;
        }
        if let Some(v) = kv.get("steering_deadzone").and_then(|s| s.parse().ok()) {
            base.steering.deadzone = v;
        }
        if let Some(v) = kv.get("steering_sensitivity").and_then(|s| s.parse().ok()) {
            base.steering.sensitivity = v;
        }
        if let Some(v) = kv.get("steering_rtc_speed").and_then(|s| s.parse().ok()) {
            base.steering.return_to_center_speed = v;
        }
        if let Some(v) = kv.get("steering_smoothing").and_then(|s| s.parse().ok()) {
            base.steering.smoothing_alpha = v;
        }
        if let Some(v) = kv.get("left_deadzone").and_then(|s| s.parse().ok()) {
            base.left_stick.inner_deadzone = v;
        }
        if let Some(v) = kv.get("left_sensitivity").and_then(|s| s.parse().ok()) {
            base.left_stick.sensitivity = v;
        }
        if let Some(v) = kv.get("right_deadzone").and_then(|s| s.parse().ok()) {
            base.right_stick.inner_deadzone = v;
        }
        if let Some(v) = kv.get("right_sensitivity").and_then(|s| s.parse().ok()) {
            base.right_stick.sensitivity = v;
        }
        if let Some(v) = kv.get("throttle_min").and_then(|s| s.parse().ok()) {
            base.throttle_or_r2.min_threshold = v;
        }
        if let Some(v) = kv.get("throttle_max").and_then(|s| s.parse().ok()) {
            base.throttle_or_r2.max_threshold = v;
        }
        if let Some(v) = kv.get("throttle_gamma").and_then(|s| s.parse().ok()) {
            base.throttle_or_r2.gamma = v;
        }
        if let Some(v) = kv.get("brake_min").and_then(|s| s.parse().ok()) {
            base.brake_or_l2.min_threshold = v;
        }
        if let Some(v) = kv.get("brake_max").and_then(|s| s.parse().ok()) {
            base.brake_or_l2.max_threshold = v;
        }
        if let Some(v) = kv.get("brake_gamma").and_then(|s| s.parse().ok()) {
            base.brake_or_l2.gamma = v;
        }
        if let Some(m) = kv.get("mappings") {
            let mut rules = Vec::new();
            for pair in m.split(',') {
                let mut it = pair.split(':');
                if let (Some(bit_s), Some(act_s)) = (it.next(), it.next()) {
                    if let (Ok(bit), Some(act)) = (bit_s.parse::<u8>(), XboxAction::from_str_name(act_s)) {
                        rules.push(MappingRule {
                            source_bit: bit,
                            target: act,
                        });
                    }
                }
            }
            if !rules.is_empty() {
                base.button_mappings = rules;
            }
        }
        Some(base)
    }
}

fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            _ => out.push(c),
        }
    }
    out
}

pub fn parse_flat_json_object(text: &str) -> HashMap<String, String> {
    let mut map = HashMap::new();
    for line in text.lines() {
        let trimmed = line.trim().trim_end_matches(',');
        if let Some(colon) = trimmed.find(':') {
            let k = trimmed[..colon].trim().trim_matches('"');
            let v_raw = trimmed[colon + 1..].trim();
            let v = if v_raw.starts_with('"') && v_raw.ends_with('"') && v_raw.len() >= 2 {
                v_raw[1..v_raw.len() - 1]
                    .replace("\\\"", "\"")
                    .replace("\\\\", "\\")
            } else {
                v_raw.to_string()
            };
            if !k.is_empty() {
                map.insert(k.to_string(), v);
            }
        }
    }
    map
}

#[derive(Debug, Clone)]
pub struct GamePreset {
    pub profile: ControllerProfile,
    pub recommended_in_game_notes: String,
    pub steering_nonlinearity_hint: String,
}

pub fn builtin_game_presets() -> Vec<GamePreset> {
    let mut bus_sim = ControllerProfile::default_truck_sim();
    bus_sim.id = "bus-simulator".to_string();
    bus_sim.name = "Bus Simulator & Logistics".to_string();
    bus_sim.game_title = "Bus Simulator / Truck & Logistics Simulator".to_string();
    bus_sim.steering.range_degrees = 450.0;

    let mut forza = ControllerProfile::default_racing();
    forza.id = "forza-horizon".to_string();
    forza.name = "Forza Horizon 4 / 5".to_string();
    forza.game_title = "Forza Horizon 5".to_string();

    let mut asphalt = ControllerProfile::default_racing();
    asphalt.id = "asphalt-pc".to_string();
    asphalt.name = "Asphalt Legends PC".to_string();
    asphalt.game_title = "Asphalt Legends Unite".to_string();
    asphalt.steering.range_degrees = 180.0;
    asphalt.steering.sensitivity = 1.25;

    let mut ds4_steam = ControllerProfile::default_ps5();
    ds4_steam.id = "ps5-ds4-native".to_string();
    ds4_steam.name = "DualShock 4 DirectInput / Steam".to_string();
    ds4_steam.game_title = "Steam Input / DS4-Compatible Games".to_string();
    ds4_steam.target_kind = VirtualTargetKind::DualShock4;

    vec![
        GamePreset {
            profile: ControllerProfile::default_ps5(),
            recommended_in_game_notes: "Works natively with XInput games without extra configuration.".into(),
            steering_nonlinearity_hint: "N/A (Dual-Stick)".into(),
        },
        GamePreset {
            profile: ControllerProfile::default_truck_sim(),
            recommended_in_game_notes: "In ETS2/ATS Controls: select XInput Gamepad, bind Steering to Joy X, Throttle to RTrigger, Brake to LTrigger.".into(),
            steering_nonlinearity_hint: "Set in-game non-linearity to 0%; NEXUS applies Gamma 1.35.".into(),
        },
        GamePreset {
            profile: bus_sim,
            recommended_in_game_notes: "Map Steering to Left Stick X, Indicators to D-Pad, Ignition to Start.".into(),
            steering_nonlinearity_hint: "450-degree virtual wheel lock for smooth city turns.".into(),
        },
        GamePreset {
            profile: forza,
            recommended_in_game_notes: "Set Forza Steering Deadzone Inside to 0 and Outside to 100.".into(),
            steering_nonlinearity_hint: "S-Curve 0.35 provides steady highway precision.".into(),
        },
        GamePreset {
            profile: asphalt,
            recommended_in_game_notes: "Enable Gamepad mode in Asphalt Controls and bind Drift to Circle/B.".into(),
            steering_nonlinearity_hint: "180-degree high-agility range for arcade cornering.".into(),
        },
        GamePreset {
            profile: ds4_steam,
            recommended_in_game_notes: "Emulates Sony DualShock 4 over ViGEmBus for native PlayStation glyphs.".into(),
            steering_nonlinearity_hint: "N/A (Dual-Stick)".into(),
        },
    ]
}

pub struct ProfileStorage {
    dir: PathBuf,
}

impl ProfileStorage {
    pub fn new(dir: impl AsRef<Path>) -> std::io::Result<Self> {
        let dir_buf = dir.as_ref().to_path_buf();
        fs::create_dir_all(&dir_buf)?;
        Ok(Self { dir: dir_buf })
    }

    pub fn save(&self, profile: &ControllerProfile) -> std::io::Result<PathBuf> {
        let safe_id: String = profile
            .id
            .chars()
            .map(|c| if c.is_ascii_alphanumeric() || c == '-' || c == '_' { c } else { '_' })
            .collect();
        let path = self.dir.join(format!("{safe_id}.json"));
        fs::write(&path, profile.to_json_string())?;
        Ok(path)
    }

    pub fn load_all(&self) -> std::io::Result<Vec<ControllerProfile>> {
        let mut out = Vec::new();
        for entry in fs::read_dir(&self.dir)? {
            let entry = entry?;
            let path = entry.path();
            if path.extension().and_then(|s| s.to_str()) == Some("json") {
                if let Ok(text) = fs::read_to_string(&path) {
                    if let Some(profile) = ControllerProfile::from_json_str(&text) {
                        out.push(profile);
                    }
                }
            }
        }
        out.sort_by(|a, b| a.id.cmp(&b.id));
        Ok(out)
    }

    pub fn ensure_defaults_seeded(&self) -> std::io::Result<Vec<ControllerProfile>> {
        let existing = self.load_all()?;
        if !existing.is_empty() {
            return Ok(existing);
        }
        for preset in builtin_game_presets() {
            self.save(&preset.profile)?;
        }
        self.load_all()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn json_roundtrip_and_offline_seed() {
        let p = ControllerProfile::default_truck_sim();
        let json = p.to_json_string();
        let decoded = ControllerProfile::from_json_str(&json).unwrap();
        assert_eq!(decoded.id, p.id);
        assert_eq!(decoded.mode, p.mode);
        assert_eq!(decoded.button_mappings.len(), p.button_mappings.len());
    }
}
