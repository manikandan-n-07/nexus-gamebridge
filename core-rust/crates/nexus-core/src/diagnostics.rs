use std::time::{Duration, Instant};

const HIST_CAP: usize = 128;

/// Zero-allocation fixed ring buffer measuring actual RTT latency and RFC 3550 jitter.
#[derive(Debug, Clone)]
pub struct LatencyHistogram {
    samples_us: [u32; HIST_CAP],
    count: usize,
    cursor: usize,
    ema_us: f64,
    jitter_us: f64,
    last_transit_us: Option<u32>,
}

impl Default for LatencyHistogram {
    fn default() -> Self {
        Self::new()
    }
}

impl LatencyHistogram {
    pub const fn new() -> Self {
        Self {
            samples_us: [0; HIST_CAP],
            count: 0,
            cursor: 0,
            ema_us: 0.0,
            jitter_us: 0.0,
            last_transit_us: None,
        }
    }

    pub fn record_rtt_us(&mut self, rtt_us: u32) {
        self.samples_us[self.cursor] = rtt_us;
        self.cursor = (self.cursor + 1) % HIST_CAP;
        if self.count < HIST_CAP {
            self.count += 1;
        }

        if self.count == 1 {
            self.ema_us = rtt_us as f64;
        } else {
            self.ema_us = self.ema_us * 0.85 + (rtt_us as f64) * 0.15;
        }

        if let Some(prev) = self.last_transit_us {
            let diff = (rtt_us as i64 - prev as i64).abs() as f64;
            self.jitter_us += (diff - self.jitter_us) / 16.0;
        }
        self.last_transit_us = Some(rtt_us);
    }

    pub fn avg_ms(&self) -> f32 {
        (self.ema_us / 1000.0) as f32
    }

    pub fn jitter_ms(&self) -> f32 {
        (self.jitter_us / 1000.0) as f32
    }

    pub fn p95_ms(&self) -> f32 {
        if self.count == 0 {
            return 0.0;
        }
        let mut scratch = [0u32; HIST_CAP];
        scratch[..self.count].copy_from_slice(&self.samples_us[..self.count]);
        scratch[..self.count].sort_unstable();
        let idx = ((self.count - 1) * 95) / 100;
        (scratch[idx] as f32) / 1000.0
    }
}

#[derive(Debug, Clone, Default)]
pub struct ConnectionMetrics {
    pub packets_received: u64,
    pub packets_dropped_corrupt: u64,
    pub packets_lost_estimated: u64,
    pub bytes_received: u64,
    pub last_seq: Option<u32>,
    pub latency_ms: f32,
    pub jitter_ms: f32,
    pub p95_latency_ms: f32,
    pub packet_loss_pct: f32,
    pub update_rate_hz: f32,
    pub quality_score: u8,
}

impl ConnectionMetrics {
    pub fn record_valid_sequence(&mut self, seq: u32, byte_len: usize) {
        self.packets_received += 1;
        self.bytes_received += byte_len as u64;

        if let Some(prev) = self.last_seq {
            let delta = seq.wrapping_sub(prev);
            if delta > 1 && delta < 10_000 {
                self.packets_lost_estimated += (delta - 1) as u64;
            }
        }
        self.last_seq = Some(seq);
        let total = self.packets_received + self.packets_lost_estimated;
        self.packet_loss_pct = if total > 0 {
            ((self.packets_lost_estimated as f64 / total as f64) * 100.0) as f32
        } else {
            0.0
        };
        self.recompute_quality();
    }

    pub fn recompute_quality(&mut self) {
        let latency_penalty = (self.latency_ms * 1.1).min(50.0);
        let loss_penalty = (self.packet_loss_pct * 8.0).min(45.0);
        let jitter_penalty = (self.jitter_ms * 1.5).min(20.0);
        let score = (100.0 - latency_penalty - loss_penalty - jitter_penalty).clamp(0.0, 100.0);
        self.quality_score = score.round() as u8;
    }
}

/// Fail-safe watchdog that triggers controller neutralization when heartbeat expires.
#[derive(Debug, Clone)]
pub struct ConnectionWatchdog {
    timeout: Duration,
    last_packet_at: Option<Instant>,
    timed_out: bool,
}

impl ConnectionWatchdog {
    pub fn new(timeout_ms: u64) -> Self {
        Self {
            timeout: Duration::from_millis(timeout_ms.max(100)),
            last_packet_at: None,
            timed_out: false,
        }
    }

    pub fn kick(&mut self, now: Instant) {
        self.last_packet_at = Some(now);
        self.timed_out = false;
    }

    pub fn reset(&mut self) {
        self.last_packet_at = None;
        self.timed_out = false;
    }

    /// Returns `true` exactly on the transition into timeout so caller releases virtual controller once.
    pub fn poll_expired(&mut self, now: Instant) -> bool {
        let Some(last) = self.last_packet_at else {
            return false;
        };
        if !self.timed_out && now.duration_since(last) >= self.timeout {
            self.timed_out = true;
            return true;
        }
        false
    }

    pub fn is_active(&self, now: Instant) -> bool {
        match self.last_packet_at {
            Some(last) => !self.timed_out && now.duration_since(last) < self.timeout,
            None => false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn watchdog_fires_once_on_timeout() {
        let mut wd = ConnectionWatchdog::new(200);
        let t0 = Instant::now();
        wd.kick(t0);
        assert!(wd.is_active(t0 + Duration::from_millis(50)));
        assert!(!wd.poll_expired(t0 + Duration::from_millis(150)));
        assert!(wd.poll_expired(t0 + Duration::from_millis(210)));
        assert!(!wd.poll_expired(t0 + Duration::from_millis(300)));
    }

    #[test]
    fn latency_histogram_computes_p95_and_jitter() {
        let mut h = LatencyHistogram::new();
        for v in [2000u32, 2200, 2100, 2300, 5000] {
            h.record_rtt_us(v);
        }
        assert!(h.avg_ms() > 1.5 && h.avg_ms() < 4.5);
        assert!(h.p95_ms() >= 2.3);
        assert!(h.jitter_ms() > 0.0);
    }
}
