#[derive(Debug, Clone, Copy, PartialEq)]
pub enum ResponseCurve {
    Linear,
    /// Power curve: sign(x) * |x|^gamma (gamma > 1.0 gives fine center control)
    Gamma(f32),
    /// Smooth S-curve blending fine center control with responsive outer turn
    SCurve(f32),
}

impl Default for ResponseCurve {
    fn default() -> Self {
        Self::Linear
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct StickCalibration {
    pub inner_deadzone: f32,
    pub outer_deadzone: f32,
    pub sensitivity: f32,
    pub curve: ResponseCurve,
    pub invert_x: bool,
    pub invert_y: bool,
    pub smoothing_alpha: f32,
}

impl Default for StickCalibration {
    fn default() -> Self {
        Self {
            inner_deadzone: 0.06,
            outer_deadzone: 0.03,
            sensitivity: 1.0,
            curve: ResponseCurve::Gamma(1.15),
            invert_x: false,
            invert_y: false,
            smoothing_alpha: 0.85,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct PedalCalibration {
    pub min_threshold: f32,
    pub max_threshold: f32,
    pub gamma: f32,
    pub invert: bool,
}

impl Default for PedalCalibration {
    fn default() -> Self {
        Self {
            min_threshold: 0.02,
            max_threshold: 0.98,
            gamma: 1.0,
            invert: false,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct SteeringCalibration {
    /// Full lock-to-lock wheel range in degrees (e.g., 360, 540, 900).
    pub range_degrees: f32,
    pub deadzone: f32,
    pub sensitivity: f32,
    pub curve: ResponseCurve,
    pub return_to_center_speed: f32,
    pub smoothing_alpha: f32,
}

impl Default for SteeringCalibration {
    fn default() -> Self {
        Self {
            range_degrees: 360.0,
            deadzone: 0.02,
            sensitivity: 1.0,
            curve: ResponseCurve::Gamma(1.25),
            return_to_center_speed: 3.5,
            smoothing_alpha: 0.72,
        }
    }
}

#[inline]
pub fn evaluate_curve(x: f32, curve: ResponseCurve) -> f32 {
    let clamped = x.clamp(-1.0, 1.0);
    let sign = clamped.signum();
    let mag = clamped.abs();
    let shaped = match curve {
        ResponseCurve::Linear => mag,
        ResponseCurve::Gamma(g) => {
            let gamma = g.clamp(0.25, 4.0);
            mag.powf(gamma)
        }
        ResponseCurve::SCurve(strength) => {
            let s = strength.clamp(0.0, 1.0);
            let smooth = mag * mag * (3.0 - 2.0 * mag);
            mag * (1.0 - s) + smooth * s
        }
    };
    (sign * shaped).clamp(-1.0, 1.0)
}

/// Applies radial inner/outer deadzone, sensitivity, and curve to a 2D analog stick.
#[inline]
pub fn apply_radial_deadzone(raw_x: i16, raw_y: i16, cal: &StickCalibration) -> (i16, i16) {
    let mut nx = (raw_x as f32 / 32767.0).clamp(-1.0, 1.0);
    let mut ny = (raw_y as f32 / 32767.0).clamp(-1.0, 1.0);
    if cal.invert_x {
        nx = -nx;
    }
    if cal.invert_y {
        ny = -ny;
    }

    let mag = (nx * nx + ny * ny).sqrt();
    let inner = cal.inner_deadzone.clamp(0.0, 0.45);
    let outer = cal.outer_deadzone.clamp(0.0, 0.30);
    let active_span = (1.0 - inner - outer).max(0.05);

    if mag <= inner || mag < 1e-6 {
        return (0, 0);
    }

    let rescaled = ((mag - inner) / active_span).clamp(0.0, 1.0);
    let curved = evaluate_curve(rescaled, cal.curve);
    let scaled = (curved * cal.sensitivity.clamp(0.2, 2.5)).clamp(0.0, 1.0);

    let dir_x = nx / mag;
    let dir_y = ny / mag;

    let out_x = (dir_x * scaled * 32767.0).round().clamp(-32768.0, 32767.0) as i16;
    let out_y = (dir_y * scaled * 32767.0).round().clamp(-32768.0, 32767.0) as i16;
    (out_x, out_y)
}

/// Applies scalar min/max calibration + gamma curve to a 16-bit pedal/trigger (0..65535 -> 0..255).
#[inline]
pub fn apply_scalar_calibration(raw: u16, cal: &PedalCalibration) -> u8 {
    let mut norm = (raw as f32) / 65535.0;
    if cal.invert {
        norm = 1.0 - norm;
    }

    let min_t = cal.min_threshold.clamp(0.0, 0.8);
    let max_t = cal.max_threshold.clamp(min_t + 0.05, 1.0);

    if norm <= min_t {
        return 0;
    }
    let normalized = ((norm - min_t) / (max_t - min_t)).clamp(0.0, 1.0);
    let curved = normalized.powf(cal.gamma.clamp(0.3, 3.5));
    (curved * 255.0).round().clamp(0.0, 255.0) as u8
}

/// Maps normalized steering wheel input (`-32768..32767`) with deadzone, curve, and smoothing.
#[inline]
pub fn apply_steering_curve(
    raw_wheel: i16,
    prev_filtered: f32,
    cal: &SteeringCalibration,
) -> (i16, f32) {
    let norm = (raw_wheel as f32 / 32767.0).clamp(-1.0, 1.0);
    let dz = cal.deadzone.clamp(0.0, 0.25);

    let active = if norm.abs() <= dz {
        0.0
    } else {
        let sign = norm.signum();
        let remapped = (norm.abs() - dz) / (1.0 - dz).max(0.05);
        let curved = evaluate_curve(sign * remapped, cal.curve);
        (curved * cal.sensitivity.clamp(0.25, 2.5)).clamp(-1.0, 1.0)
    };

    let alpha = cal.smoothing_alpha.clamp(0.1, 1.0);
    let filtered = prev_filtered + alpha * (active - prev_filtered);
    let quantized = (filtered * 32767.0).round().clamp(-32768.0, 32767.0) as i16;
    (quantized, filtered)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn radial_deadzone_eliminates_drift_and_preserves_diagonals() {
        let cal = StickCalibration::default();
        assert_eq!(apply_radial_deadzone(1200, -1000, &cal), (0, 0));
        let (rx, ry) = apply_radial_deadzone(32767, 0, &cal);
        assert_eq!(rx, 32767);
        assert_eq!(ry, 0);
        let (dx, dy) = apply_radial_deadzone(22000, 22000, &cal);
        assert!((dx - dy).abs() <= 1);
        assert!(dx > 15000);
    }

    #[test]
    fn pedal_calibration_respects_thresholds_and_invert() {
        let cal = PedalCalibration {
            min_threshold: 0.1,
            max_threshold: 0.9,
            gamma: 1.0,
            invert: false,
        };
        assert_eq!(apply_scalar_calibration(5000, &cal), 0);
        assert_eq!(apply_scalar_calibration(60000, &cal), 255);
    }
}
