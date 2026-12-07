use crate::ffi::{self, BtRfcommListener, VigemTargetHandle, NXGB_TARGET_DS4, NXGB_TARGET_XBOX360};
use crate::pairing::PairingManager;
use nexus_core::profiles::{ControllerProfile, ProfileStorage, VirtualTargetKind};
use nexus_core::{
    ConnectionMetrics, ConnectionWatchdog, ControllerMapper, LatencyHistogram,
    VirtualDs4Report, VirtualXbox360Report,
};
use nexus_protocol::{
    decode_frame, encode_frame_into, ControllerInputState, FramePayload, ProfileMode,
    ProtocolFrame, ReplayWindow, RumbleState, SessionCipher, DEFAULT_DISCOVERY_PORT,
    DEFAULT_UDP_PORT, DEFAULT_USB_TCP_PORT, DIR_CLIENT_TO_SERVER, DIR_SERVER_TO_CLIENT,
    MAX_FRAME_SIZE,
};
use std::collections::VecDeque;
use std::io::{Read, Write};
use std::net::{SocketAddr, TcpListener, UdpSocket};
use std::path::PathBuf;
use std::process::Command;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, RwLock};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ActiveTransport {
    Disconnected,
    WifiUdp,
    UsbAdb,
    BluetoothRfcomm,
}

impl ActiveTransport {
    pub const fn label(self) -> &'static str {
        match self {
            Self::Disconnected => "Disconnected",
            Self::WifiUdp => "Wi-Fi (UDP Low-Latency)",
            Self::UsbAdb => "USB Wired (ADB Tunnel)",
            Self::BluetoothRfcomm => "Bluetooth Classic (RFCOMM)",
        }
    }
}

#[derive(Debug, Clone)]
pub struct EngineSnapshot {
    pub engine_running: bool,
    pub transport: ActiveTransport,
    pub connected_device_name: String,
    pub active_profile: ControllerProfile,
    pub available_profiles: Vec<ControllerProfile>,
    pub raw_input: ControllerInputState,
    pub xbox_output: VirtualXbox360Report,
    pub ds4_output: VirtualDs4Report,
    pub metrics: ConnectionMetrics,
    pub vigem_installed: bool,
    pub vigem_message: String,
    pub vigem_active: bool,
    pub vigem_slot: Option<u32>,
    pub vjoy_info: String,
    pub bt_available: bool,
    pub bt_adapter_name: String,
    pub bt_channel: Option<i32>,
    pub adb_available: bool,
    pub adb_device_serial: Option<String>,
    pub local_ips: Vec<ffi::NetAdapterSummary>,
    pub pairing_pin: String,
    pub qr_payload: String,
    pub qr_matrix: Option<(usize, Vec<bool>)>,
    pub require_encryption: bool,
    pub ram_mb: f64,
    pub cpu_percent: f64,
    pub logs: Vec<String>,
}

pub struct NexusEngine {
    pub snapshot: Arc<RwLock<EngineSnapshot>>,
    running: Arc<AtomicBool>,
    workers: Vec<JoinHandle<()>>,
    profile_storage: ProfileStorage,
    pairing: Arc<Mutex<PairingManager>>,
    mapper: Arc<Mutex<ControllerMapper>>,
    active_cipher: Arc<Mutex<Option<SessionCipher>>>,
    vigem: Arc<Mutex<Option<VigemTargetHandle>>>,
    udp_peer: Arc<Mutex<Option<(UdpSocket, SocketAddr)>>>,
    host_name: String,
}

impl NexusEngine {
    pub fn new(data_dir: PathBuf) -> Self {
        let profile_storage =
            ProfileStorage::new(data_dir.join("profiles")).expect("create profile dir");
        let profiles = profile_storage
            .ensure_defaults_seeded()
            .unwrap_or_else(|_| vec![ControllerProfile::default_ps5()]);
        let active_profile = profiles
            .iter()
            .find(|p| p.id == "ps5-universal")
            .or_else(|| profiles.iter().find(|p| p.mode == ProfileMode::Ps5Gamepad))
            .cloned()
            .unwrap_or_else(ControllerProfile::default_ps5);

        let pairing = PairingManager::new(data_dir.join("security"));
        let host_name = std::env::var("COMPUTERNAME").unwrap_or_else(|_| "NEXUS-PC".into());
        let local_ips = ffi::get_local_ipv4_adapters();
        let primary_ip = local_ips
            .iter()
            .find(|a| a.is_wifi)
            .or_else(|| local_ips.first())
            .map(|a| a.ipv4.clone())
            .unwrap_or_else(|| "127.0.0.1".into());

        let (vigem_installed, vigem_message) = ffi::probe_vigem_driver();
        let (_, vjoy_info) = ffi::probe_vjoy_driver();
        let bt_info = ffi::bt_adapter_status();
        let qr_payload = pairing.build_qr_payload(
            &primary_ip,
            DEFAULT_UDP_PORT,
            DEFAULT_USB_TCP_PORT,
            &host_name,
        );
        let qr_matrix = PairingManager::build_qr_matrix(&qr_payload);

        let snap = EngineSnapshot {
            engine_running: false,
            transport: ActiveTransport::Disconnected,
            connected_device_name: "Waiting for Android device...".into(),
            active_profile,
            available_profiles: profiles,
            raw_input: ControllerInputState::default(),
            xbox_output: VirtualXbox360Report::default(),
            ds4_output: VirtualDs4Report::default(),
            metrics: ConnectionMetrics::default(),
            vigem_installed,
            vigem_message,
            vigem_active: false,
            vigem_slot: None,
            vjoy_info,
            bt_available: bt_info.available,
            bt_adapter_name: bt_info.name,
            bt_channel: None,
            adb_available: find_adb_executable().is_some(),
            adb_device_serial: None,
            local_ips,
            pairing_pin: pairing.current_pin.clone(),
            qr_payload,
            qr_matrix,
            require_encryption: pairing.require_encryption,
            ram_mb: 0.0,
            cpu_percent: 0.0,
            logs: vec!["NEXUS GAMEBRIDGE initialized offline.".into()],
        };

        Self {
            snapshot: Arc::new(RwLock::new(snap)),
            running: Arc::new(AtomicBool::new(false)),
            workers: Vec::new(),
            profile_storage,
            pairing: Arc::new(Mutex::new(pairing)),
            mapper: Arc::new(Mutex::new(ControllerMapper::new())),
            active_cipher: Arc::new(Mutex::new(None)),
            vigem: Arc::new(Mutex::new(None)),
            udp_peer: Arc::new(Mutex::new(None)),
            host_name,
        }
    }

    pub fn log(&self, msg: impl Into<String>) {
        Self::push_log(&self.snapshot, msg.into());
    }

    fn push_log(snap: &Arc<RwLock<EngineSnapshot>>, msg: String) {
        let mut guard = snap.write().unwrap();
        if guard.logs.len() >= 120 {
            guard.logs.remove(0);
        }
        guard.logs.push(msg);
    }

    pub fn refresh_hardware_status(&self) {
        let (vigem_installed, vigem_message) = ffi::probe_vigem_driver();
        let (_, vjoy_info) = ffi::probe_vjoy_driver();
        let bt_info = ffi::bt_adapter_status();
        let local_ips = ffi::get_local_ipv4_adapters();
        let tel = ffi::get_process_telemetry();

        let mut s = self.snapshot.write().unwrap();
        s.vigem_installed = vigem_installed;
        s.vigem_message = vigem_message;
        s.vjoy_info = vjoy_info;
        s.bt_available = bt_info.available;
        s.bt_adapter_name = bt_info.name;
        s.local_ips = local_ips;
        s.ram_mb = tel.working_set_mb;
        s.cpu_percent = tel.cpu_percent;
    }

    pub fn set_active_profile(&self, profile_id: &str) -> bool {
        let found = {
            let s = self.snapshot.read().unwrap();
            s.available_profiles
                .iter()
                .find(|p| p.id == profile_id)
                .cloned()
        };
        let Some(prof) = found else {
            return false;
        };

        let need_reopen = {
            let s = self.snapshot.read().unwrap();
            s.active_profile.target_kind != prof.target_kind
        };

        self.snapshot.write().unwrap().active_profile = prof.clone();
        self.mapper.lock().unwrap().reset_filters();
        self.log(format!("Switched profile to '{}'", prof.name));

        if need_reopen && self.running.load(Ordering::Acquire) {
            self.reopen_vigem_target(prof.target_kind);
        }
        true
    }

    pub fn save_profile(&self, profile: ControllerProfile) {
        let _ = self.profile_storage.save(&profile);
        let mut s = self.snapshot.write().unwrap();
        if let Some(existing) = s.available_profiles.iter_mut().find(|p| p.id == profile.id) {
            *existing = profile.clone();
        } else {
            s.available_profiles.push(profile.clone());
        }
        if s.active_profile.id == profile.id {
            s.active_profile = profile;
        }
    }

    pub fn regenerate_pin(&self) {
        let primary_ip = {
            let s = self.snapshot.read().unwrap();
            s.local_ips
                .iter()
                .find(|a| a.is_wifi)
                .or_else(|| s.local_ips.first())
                .map(|a| a.ipv4.clone())
                .unwrap_or_else(|| "127.0.0.1".into())
        };
        let (pin, qr_payload, qr_matrix) = {
            let mut pm = self.pairing.lock().unwrap();
            pm.regenerate_pin();
            let payload = pm.build_qr_payload(
                &primary_ip,
                DEFAULT_UDP_PORT,
                DEFAULT_USB_TCP_PORT,
                &self.host_name,
            );
            let mat = PairingManager::build_qr_matrix(&payload);
            (pm.current_pin.clone(), payload, mat)
        };
        {
            let mut s = self.snapshot.write().unwrap();
            s.pairing_pin = pin.clone();
            s.qr_payload = qr_payload;
            s.qr_matrix = qr_matrix;
        }
        self.log(format!("Regenerated offline pairing PIN: {pin}"));
    }

    pub fn toggle_encryption(&self, enabled: bool) {
        self.pairing.lock().unwrap().require_encryption = enabled;
        self.snapshot.write().unwrap().require_encryption = enabled;
        if !enabled {
            *self.active_cipher.lock().unwrap() = None;
        }
        self.log(format!(
            "Session AEAD encryption {}",
            if enabled {
                "enabled"
            } else {
                "disabled (CRC32C plaintext)"
            }
        ));
    }

    fn reopen_vigem_target(&self, kind: VirtualTargetKind) {
        *self.vigem.lock().unwrap() = None;
        let native_kind = match kind {
            VirtualTargetKind::Xbox360 => NXGB_TARGET_XBOX360,
            VirtualTargetKind::DualShock4 => NXGB_TARGET_DS4,
        };
        match VigemTargetHandle::open(native_kind) {
            Ok(handle) => {
                let slot = handle.user_index();
                *self.vigem.lock().unwrap() = Some(handle);
                {
                    let mut s = self.snapshot.write().unwrap();
                    s.vigem_active = true;
                    s.vigem_slot = slot;
                }
                self.log(format!(
                    "Plugged virtual {:?} controller via ViGEmBus (slot {:?})",
                    kind, slot
                ));
            }
            Err(err) => {
                {
                    let mut s = self.snapshot.write().unwrap();
                    s.vigem_active = false;
                    s.vigem_slot = None;
                }
                self.log(format!(
                    "ViGEmBus unavailable (err {err}) — running in local telemetry preview mode"
                ));
            }
        }
    }

    pub fn start(&mut self) {
        if self.running.swap(true, Ordering::AcqRel) {
            return;
        }
        self.refresh_hardware_status();
        let target_kind = self.snapshot.read().unwrap().active_profile.target_kind;
        self.reopen_vigem_target(target_kind);

        self.snapshot.write().unwrap().engine_running = true;
        self.log("Engine started: Wi-Fi UDP (:48720), Discovery (:48721), USB ADB (:48722), Bluetooth RFCOMM");

        self.spawn_discovery_worker();
        self.spawn_udp_worker();
        self.spawn_usb_adb_worker();
        self.spawn_bluetooth_worker();
        self.spawn_watchdog_and_rumble_worker();
    }

    pub fn stop(&mut self) {
        if !self.running.swap(false, Ordering::AcqRel) {
            return;
        }
        for h in self.workers.drain(..) {
            let _ = h.join();
        }
        self.neutralize_outputs();
        *self.vigem.lock().unwrap() = None;
        *self.udp_peer.lock().unwrap() = None;

        {
            let mut s = self.snapshot.write().unwrap();
            s.engine_running = false;
            s.vigem_active = false;
            s.vigem_slot = None;
            s.transport = ActiveTransport::Disconnected;
            s.connected_device_name = "Engine Stopped".into();
        }
        self.log("Engine stopped cleanly; virtual controller unplugged.");
    }

    fn neutralize_outputs(&self) {
        let mode = self.snapshot.read().unwrap().active_profile.mode;
        let neutral_raw = ControllerInputState::neutral(mode);
        let neutral_xbox = VirtualXbox360Report::default();
        let neutral_ds4 = VirtualDs4Report::default();

        if let Some(ref handle) = *self.vigem.lock().unwrap() {
            if handle.target_kind == NXGB_TARGET_XBOX360 {
                let _ = handle.submit_xbox360(&neutral_xbox);
            } else {
                let _ = handle.submit_ds4(&neutral_ds4);
            }
        }

        self.mapper.lock().unwrap().reset_filters();
        let mut s = self.snapshot.write().unwrap();
        s.raw_input = neutral_raw;
        s.xbox_output = neutral_xbox;
        s.ds4_output = neutral_ds4;
    }

    pub fn inject_test_state(&self, input: ControllerInputState) -> VirtualXbox360Report {
        let profile = self.snapshot.read().unwrap().active_profile.clone();
        let xbox = self.mapper.lock().unwrap().map_to_xbox360(&input, &profile);
        let ds4 = ControllerMapper::to_ds4_report(&xbox);

        if let Some(ref handle) = *self.vigem.lock().unwrap() {
            if handle.target_kind == NXGB_TARGET_XBOX360 {
                let _ = handle.submit_xbox360(&xbox);
            } else {
                let _ = handle.submit_ds4(&ds4);
            }
        }

        let mut s = self.snapshot.write().unwrap();
        s.raw_input = input;
        s.xbox_output = xbox;
        s.ds4_output = ds4;
        xbox
    }

    fn process_incoming_packet(
        bytes: &[u8],
        transport: ActiveTransport,
        peer_label: &str,
        snapshot: &Arc<RwLock<EngineSnapshot>>,
        pairing: &Arc<Mutex<PairingManager>>,
        mapper: &Arc<Mutex<ControllerMapper>>,
        active_cipher: &Arc<Mutex<Option<SessionCipher>>>,
        vigem: &Arc<Mutex<Option<VigemTargetHandle>>>,
        replay: &mut ReplayWindow,
        histogram: &mut LatencyHistogram,
        watchdog: &mut ConnectionWatchdog,
        rate_timestamps: &mut VecDeque<Instant>,
    ) -> Option<([u8; MAX_FRAME_SIZE], usize)> {
        let cipher_guard = active_cipher.lock().unwrap().clone();
        let frame = match decode_frame(bytes, cipher_guard.as_ref(), DIR_CLIENT_TO_SERVER) {
            Ok(f) => f,
            Err(_) => {
                if let Ok(plain) = decode_frame(bytes, None, DIR_CLIENT_TO_SERVER) {
                    if matches!(
                        plain.payload,
                        FramePayload::PairRequest(_)
                            | FramePayload::PairConfirm(_)
                            | FramePayload::Ping(_)
                            | FramePayload::Disconnect(_)
                    ) {
                        plain
                    } else {
                        snapshot.write().unwrap().metrics.packets_dropped_corrupt += 1;
                        return None;
                    }
                } else {
                    snapshot.write().unwrap().metrics.packets_dropped_corrupt += 1;
                    return None;
                }
            }
        };

        let now = Instant::now();
        watchdog.kick(now);

        match frame.payload {
            FramePayload::PairRequest(req) => {
                let reply_payload = pairing.lock().unwrap().handle_pair_request(&req);
                let reply = ProtocolFrame {
                    flags: 0,
                    sequence: frame.sequence,
                    timestamp_us: frame.timestamp_us,
                    payload: reply_payload,
                };
                let mut out = [0u8; MAX_FRAME_SIZE];
                let len = encode_frame_into(&reply, None, DIR_SERVER_TO_CLIENT, &mut out).ok()?;
                Self::push_log(snapshot, format!("Pairing challenge sent to {peer_label}"));
                Some((out, len))
            }
            FramePayload::PairConfirm(cf) => {
                let res = pairing.lock().unwrap().handle_pair_confirm(&cf);
                if let Some((_id, cipher)) = res {
                    *active_cipher.lock().unwrap() = Some(cipher.clone());
                    replay.reset();
                    Self::push_log(
                        snapshot,
                        format!("Paired & encrypted session active with {peer_label}"),
                    );
                    let pong = ProtocolFrame {
                        flags: 0,
                        sequence: frame.sequence,
                        timestamp_us: frame.timestamp_us,
                        payload: FramePayload::Pong(nexus_protocol::PingPongData {
                            origin_timestamp_us: frame.timestamp_us,
                            processing_delay_us: 0,
                        }),
                    };
                    let mut out = [0u8; MAX_FRAME_SIZE];
                    let len =
                        encode_frame_into(&pong, Some(&cipher), DIR_SERVER_TO_CLIENT, &mut out)
                            .ok()?;
                    Some((out, len))
                } else {
                    Self::push_log(
                        snapshot,
                        format!("Rejected invalid pairing PIN proof from {peer_label}"),
                    );
                    None
                }
            }
            FramePayload::Ping(p) => {
                let pong = ProtocolFrame {
                    flags: 0,
                    sequence: frame.sequence,
                    timestamp_us: frame.timestamp_us,
                    payload: FramePayload::Pong(nexus_protocol::PingPongData {
                        origin_timestamp_us: p.origin_timestamp_us,
                        processing_delay_us: p.processing_delay_us,
                    }),
                };
                if p.processing_delay_us > 0 && p.processing_delay_us < 500_000 {
                    histogram.record_rtt_us(p.processing_delay_us);
                }
                let mut out = [0u8; MAX_FRAME_SIZE];
                let len = encode_frame_into(
                    &pong,
                    cipher_guard.as_ref(),
                    DIR_SERVER_TO_CLIENT,
                    &mut out,
                )
                .ok()?;
                let mut s = snapshot.write().unwrap();
                s.transport = transport;
                s.connected_device_name = peer_label.to_string();
                s.metrics.latency_ms = histogram.avg_ms();
                s.metrics.jitter_ms = histogram.jitter_ms();
                s.metrics.p95_latency_ms = histogram.p95_ms();
                s.metrics.recompute_quality();
                Some((out, len))
            }
            FramePayload::InputState(input) => {
                if !replay.accept(frame.sequence) {
                    return None;
                }

                rate_timestamps.push_back(now);
                while let Some(&front) = rate_timestamps.front() {
                    if now.duration_since(front) > Duration::from_secs(1) {
                        rate_timestamps.pop_front();
                    } else {
                        break;
                    }
                }

                let profile = snapshot.read().unwrap().active_profile.clone();
                let xbox = mapper.lock().unwrap().map_to_xbox360(&input, &profile);
                let ds4 = ControllerMapper::to_ds4_report(&xbox);

                if let Some(ref handle) = *vigem.lock().unwrap() {
                    if handle.target_kind == NXGB_TARGET_XBOX360 {
                        let _ = handle.submit_xbox360(&xbox);
                    } else {
                        let _ = handle.submit_ds4(&ds4);
                    }
                }

                let mut s = snapshot.write().unwrap();
                s.transport = transport;
                s.connected_device_name = peer_label.to_string();
                s.raw_input = input;
                s.xbox_output = xbox;
                s.ds4_output = ds4;
                s.metrics.record_valid_sequence(frame.sequence, bytes.len());
                s.metrics.update_rate_hz = rate_timestamps.len() as f32;
                None
            }
            FramePayload::Disconnect(_) => {
                watchdog.reset();
                if let Some(ref handle) = *vigem.lock().unwrap() {
                    let _ = handle.submit_xbox360(&VirtualXbox360Report::default());
                }
                {
                    let mut s = snapshot.write().unwrap();
                    s.transport = ActiveTransport::Disconnected;
                    s.connected_device_name = "Disconnected cleanly".into();
                    s.raw_input = ControllerInputState::neutral(s.active_profile.mode);
                    s.xbox_output = VirtualXbox360Report::default();
                    s.ds4_output = VirtualDs4Report::default();
                }
                Self::push_log(snapshot, format!("{peer_label} disconnected cleanly."));
                None
            }
            _ => None,
        }
    }

    fn spawn_discovery_worker(&mut self) {
        let running = self.running.clone();
        let snapshot = self.snapshot.clone();
        let host_name = self.host_name.clone();

        let h = thread::spawn(move || {
            let Ok(sock) = UdpSocket::bind(("0.0.0.0", DEFAULT_DISCOVERY_PORT)) else {
                Self::push_log(
                    &snapshot,
                    format!("Warning: UDP discovery port {DEFAULT_DISCOVERY_PORT} bind failed."),
                );
                return;
            };
            let _ = sock.set_read_timeout(Some(Duration::from_millis(250)));
            let _ = sock.set_broadcast(true);

            let mut rx = [0u8; 256];
            let mut tx = [0u8; MAX_FRAME_SIZE];
            let mut seq = 1u32;

            while running.load(Ordering::Acquire) {
                if let Ok((len, src)) = sock.recv_from(&mut rx) {
                    if let Ok(frame) = decode_frame(&rx[..len], None, DIR_CLIENT_TO_SERVER) {
                        if matches!(frame.payload, FramePayload::DiscoveryQuery(_)) {
                            let enc_flag = if snapshot.read().unwrap().require_encryption {
                                1
                            } else {
                                0
                            };
                            let host_id = fnv1a_32(host_name.as_bytes());
                            let reply = ProtocolFrame {
                                flags: 0,
                                sequence: seq,
                                timestamp_us: frame.timestamp_us,
                                payload: FramePayload::DiscoveryReply {
                                    host_port: DEFAULT_UDP_PORT,
                                    flags: enc_flag,
                                    host_id,
                                },
                            };
                            seq = seq.wrapping_add(1);
                            if let Ok(n) =
                                encode_frame_into(&reply, None, DIR_SERVER_TO_CLIENT, &mut tx)
                            {
                                let mut full = Vec::with_capacity(n + 64);
                                full.extend_from_slice(&tx[..n]);
                                full.extend_from_slice(host_name.as_bytes());
                                let _ = sock.send_to(&full, src);
                            }
                        }
                    }
                }
            }
        });
        self.workers.push(h);
    }

    fn spawn_udp_worker(&mut self) {
        let running = self.running.clone();
        let snapshot = self.snapshot.clone();
        let pairing = self.pairing.clone();
        let mapper = self.mapper.clone();
        let active_cipher = self.active_cipher.clone();
        let vigem = self.vigem.clone();
        let udp_peer = self.udp_peer.clone();

        let h = thread::spawn(move || {
            let Ok(sock) = UdpSocket::bind(("0.0.0.0", DEFAULT_UDP_PORT)) else {
                Self::push_log(
                    &snapshot,
                    format!("ERROR: Failed to bind UDP port {DEFAULT_UDP_PORT}"),
                );
                return;
            };
            let _ = sock.set_read_timeout(Some(Duration::from_millis(50)));

            let mut buf = [0u8; 256];
            let mut replay = ReplayWindow::new();
            let mut histogram = LatencyHistogram::new();
            let mut watchdog = ConnectionWatchdog::new(450);
            let mut rate_ts = VecDeque::with_capacity(300);

            while running.load(Ordering::Acquire) {
                match sock.recv_from(&mut buf) {
                    Ok((n, src)) => {
                        if let Ok(cloned) = sock.try_clone() {
                            *udp_peer.lock().unwrap() = Some((cloned, src));
                        }
                        let peer_label = format!("Android @ {}", src.ip());
                        if let Some((reply_buf, reply_len)) = Self::process_incoming_packet(
                            &buf[..n],
                            ActiveTransport::WifiUdp,
                            &peer_label,
                            &snapshot,
                            &pairing,
                            &mapper,
                            &active_cipher,
                            &vigem,
                            &mut replay,
                            &mut histogram,
                            &mut watchdog,
                            &mut rate_ts,
                        ) {
                            let _ = sock.send_to(&reply_buf[..reply_len], src);
                        }
                    }
                    Err(_) => {
                        if watchdog.poll_expired(Instant::now())
                            && snapshot.read().unwrap().transport == ActiveTransport::WifiUdp
                        {
                            if let Some(ref handle) = *vigem.lock().unwrap() {
                                let _ = handle.submit_xbox360(&VirtualXbox360Report::default());
                            }
                            {
                                let mut s = snapshot.write().unwrap();
                                s.transport = ActiveTransport::Disconnected;
                                s.connected_device_name =
                                    "Wi-Fi timed out (inputs safely released)".into();
                                s.raw_input = ControllerInputState::neutral(s.active_profile.mode);
                                s.xbox_output = VirtualXbox360Report::default();
                            }
                            Self::push_log(
                                &snapshot,
                                "Wi-Fi heartbeat timeout -> virtual controller released.".into(),
                            );
                        }
                    }
                }
            }
        });
        self.workers.push(h);
    }

    fn spawn_usb_adb_worker(&mut self) {
        let running = self.running.clone();
        let snapshot = self.snapshot.clone();
        let pairing = self.pairing.clone();
        let mapper = self.mapper.clone();
        let active_cipher = self.active_cipher.clone();
        let vigem = self.vigem.clone();

        let run_adb = running.clone();
        let snap_adb = snapshot.clone();
        let adb_mon = thread::spawn(move || {
            let mut last_serial: Option<String> = None;
            while run_adb.load(Ordering::Acquire) {
                if let Some(adb) = find_adb_executable() {
                    let serial = detect_first_adb_device(&adb);
                    if serial != last_serial {
                        if let Some(ref ser) = serial {
                            let ok = setup_adb_reverse(&adb, ser, DEFAULT_USB_TCP_PORT);
                            Self::push_log(
                                &snap_adb,
                                format!(
                                    "USB ADB device detected ({ser}); reverse tcp:{DEFAULT_USB_TCP_PORT} {}",
                                    if ok { "ready" } else { "failed" }
                                ),
                            );
                        }
                        snap_adb.write().unwrap().adb_device_serial = serial.clone();
                        last_serial = serial;
                    }
                }
                for _ in 0..20 {
                    if !run_adb.load(Ordering::Acquire) {
                        return;
                    }
                    thread::sleep(Duration::from_millis(100));
                }
            }
        });
        self.workers.push(adb_mon);

        let h = thread::spawn(move || {
            let Ok(listener) = TcpListener::bind(("127.0.0.1", DEFAULT_USB_TCP_PORT)) else {
                Self::push_log(
                    &snapshot,
                    format!("Warning: USB TCP port {DEFAULT_USB_TCP_PORT} bind failed."),
                );
                return;
            };
            let _ = listener.set_nonblocking(true);

            while running.load(Ordering::Acquire) {
                match listener.accept() {
                    Ok((mut stream, addr)) => {
                        let _ = stream.set_nonblocking(false);
                        let _ = stream.set_nodelay(true);
                        let _ = stream.set_read_timeout(Some(Duration::from_millis(200)));
                        Self::push_log(&snapshot, format!("USB wired client connected ({addr})"));

                        let mut replay = ReplayWindow::new();
                        let mut histogram = LatencyHistogram::new();
                        let mut watchdog = ConnectionWatchdog::new(600);
                        let mut rate_ts = VecDeque::with_capacity(300);
                        let mut len_buf = [0u8; 2];
                        let mut pkt_buf = [0u8; 128];

                        while running.load(Ordering::Acquire) {
                            match stream.read_exact(&mut len_buf) {
                                Ok(()) => {
                                    let frame_len = u16::from_le_bytes(len_buf) as usize;
                                    if frame_len == 0 || frame_len > pkt_buf.len() {
                                        break;
                                    }
                                    if stream.read_exact(&mut pkt_buf[..frame_len]).is_err() {
                                        break;
                                    }
                                    if let Some((reply, rlen)) = Self::process_incoming_packet(
                                        &pkt_buf[..frame_len],
                                        ActiveTransport::UsbAdb,
                                        "Android (USB Wired)",
                                        &snapshot,
                                        &pairing,
                                        &mapper,
                                        &active_cipher,
                                        &vigem,
                                        &mut replay,
                                        &mut histogram,
                                        &mut watchdog,
                                        &mut rate_ts,
                                    ) {
                                        let hdr = (rlen as u16).to_le_bytes();
                                        let _ = stream.write_all(&hdr);
                                        let _ = stream.write_all(&reply[..rlen]);
                                    }
                                }
                                Err(e)
                                    if e.kind() == std::io::ErrorKind::WouldBlock
                                        || e.kind() == std::io::ErrorKind::TimedOut =>
                                {
                                    if watchdog.poll_expired(Instant::now()) {
                                        if let Some(ref handle) = *vigem.lock().unwrap() {
                                            let _ = handle
                                                .submit_xbox360(&VirtualXbox360Report::default());
                                        }
                                    }
                                }
                                Err(_) => break,
                            }
                        }

                        if let Some(ref handle) = *vigem.lock().unwrap() {
                            let _ = handle.submit_xbox360(&VirtualXbox360Report::default());
                        }
                        if snapshot.read().unwrap().transport == ActiveTransport::UsbAdb {
                            let mut s = snapshot.write().unwrap();
                            s.transport = ActiveTransport::Disconnected;
                            s.connected_device_name = "USB disconnected".into();
                            s.raw_input = ControllerInputState::neutral(s.active_profile.mode);
                            s.xbox_output = VirtualXbox360Report::default();
                        }
                    }
                    Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(15));
                    }
                    Err(_) => thread::sleep(Duration::from_millis(120)),
                }
            }
        });
        self.workers.push(h);
    }

    fn spawn_bluetooth_worker(&mut self) {
        let running = self.running.clone();
        let snapshot = self.snapshot.clone();
        let pairing = self.pairing.clone();
        let mapper = self.mapper.clone();
        let active_cipher = self.active_cipher.clone();
        let vigem = self.vigem.clone();

        let h = thread::spawn(move || {
            let Some(listener) = BtRfcommListener::start("NEXUS GAMEBRIDGE") else {
                Self::push_log(
                    &snapshot,
                    "Bluetooth RFCOMM listener unavailable (no active BT radio or permission)"
                        .into(),
                );
                return;
            };
            snapshot.write().unwrap().bt_channel = Some(listener.channel);
            Self::push_log(
                &snapshot,
                format!(
                    "Bluetooth RFCOMM SDP service listening on channel {}",
                    listener.channel
                ),
            );

            let mut replay = ReplayWindow::new();
            let mut histogram = LatencyHistogram::new();
            let mut watchdog = ConnectionWatchdog::new(800);
            let mut rate_ts = VecDeque::with_capacity(300);

            while running.load(Ordering::Acquire) {
                if let Some((client, peer_name)) = listener.accept(250) {
                    let label = format!("Bluetooth ({peer_name})");
                    Self::push_log(&snapshot, format!("Bluetooth client connected: {label}"));

                    let mut stream_acc: Vec<u8> = Vec::with_capacity(512);
                    let mut chunk = [0u8; 256];

                    while running.load(Ordering::Acquire) {
                        let n = client.recv(&mut chunk, 100);
                        if n > 0 {
                            stream_acc.extend_from_slice(&chunk[..n as usize]);
                            while stream_acc.len() >= 2 {
                                let pkt_len =
                                    u16::from_le_bytes([stream_acc[0], stream_acc[1]]) as usize;
                                if pkt_len == 0 || pkt_len > 128 {
                                    stream_acc.clear();
                                    break;
                                }
                                if stream_acc.len() < 2 + pkt_len {
                                    break;
                                }
                                let pkt: Vec<u8> = stream_acc.drain(..2 + pkt_len).skip(2).collect();
                                if let Some((reply, rlen)) = Self::process_incoming_packet(
                                    &pkt,
                                    ActiveTransport::BluetoothRfcomm,
                                    &label,
                                    &snapshot,
                                    &pairing,
                                    &mapper,
                                    &active_cipher,
                                    &vigem,
                                    &mut replay,
                                    &mut histogram,
                                    &mut watchdog,
                                    &mut rate_ts,
                                ) {
                                    let mut out = Vec::with_capacity(2 + rlen);
                                    out.extend_from_slice(&(rlen as u16).to_le_bytes());
                                    out.extend_from_slice(&reply[..rlen]);
                                    let _ = client.send(&out);
                                }
                            }
                        } else if n == 0 {
                            if watchdog.poll_expired(Instant::now())
                                && snapshot.read().unwrap().transport
                                    == ActiveTransport::BluetoothRfcomm
                            {
                                if let Some(ref handle) = *vigem.lock().unwrap() {
                                    let _ = handle.submit_xbox360(&VirtualXbox360Report::default());
                                }
                            }
                        } else {
                            break;
                        }
                    }

                    if snapshot.read().unwrap().transport == ActiveTransport::BluetoothRfcomm {
                        if let Some(ref handle) = *vigem.lock().unwrap() {
                            let _ = handle.submit_xbox360(&VirtualXbox360Report::default());
                        }
                        let mut s = snapshot.write().unwrap();
                        s.transport = ActiveTransport::Disconnected;
                        s.connected_device_name = "Bluetooth disconnected".into();
                        s.raw_input = ControllerInputState::neutral(s.active_profile.mode);
                        s.xbox_output = VirtualXbox360Report::default();
                    }
                }
            }
        });
        self.workers.push(h);
    }

    fn spawn_watchdog_and_rumble_worker(&mut self) {
        let running = self.running.clone();
        let snapshot = self.snapshot.clone();
        let vigem = self.vigem.clone();
        let udp_peer = self.udp_peer.clone();
        let active_cipher = self.active_cipher.clone();

        let h = thread::spawn(move || {
            let mut seq = 1u32;
            let mut tick = 0u32;
            let mut tx = [0u8; MAX_FRAME_SIZE];
            while running.load(Ordering::Acquire) {
                if let Some(ref handle) = *vigem.lock().unwrap() {
                    if let Some((low, high)) = handle.poll_rumble() {
                        if snapshot.read().unwrap().active_profile.rumble_enabled {
                            if let Some((ref sock, addr)) = *udp_peer.lock().unwrap() {
                                let frame = ProtocolFrame {
                                    flags: 0,
                                    sequence: seq,
                                    timestamp_us: 0,
                                    payload: FramePayload::RumbleFeedback(RumbleState {
                                        low_freq: low,
                                        high_freq: high,
                                        duration_ms: 150,
                                    }),
                                };
                                seq = seq.wrapping_add(1);
                                let cipher = active_cipher.lock().unwrap().clone();
                                if let Ok(n) = encode_frame_into(
                                    &frame,
                                    cipher.as_ref(),
                                    DIR_SERVER_TO_CLIENT,
                                    &mut tx,
                                ) {
                                    let _ = sock.send_to(&tx[..n], addr);
                                }
                            }
                        }
                    }
                }

                tick += 1;
                if tick % 20 == 0 {
                    let tel = ffi::get_process_telemetry();
                    let mut s = snapshot.write().unwrap();
                    s.ram_mb = tel.working_set_mb;
                    s.cpu_percent = tel.cpu_percent;
                }
                ffi::precise_sleep_us(25_000);
            }
        });
        self.workers.push(h);
    }
}

impl Drop for NexusEngine {
    fn drop(&mut self) {
        self.stop();
    }
}

fn fnv1a_32(bytes: &[u8]) -> u32 {
    let mut hash: u32 = 0x811c_9dc5;
    for &b in bytes {
        hash ^= b as u32;
        hash = hash.wrapping_mul(0x0100_0193);
    }
    hash
}

pub fn find_adb_executable() -> Option<PathBuf> {
    if let Ok(local) = std::env::var("LOCALAPPDATA") {
        let sdk_adb = PathBuf::from(local)
            .join("Android")
            .join("Sdk")
            .join("platform-tools")
            .join("adb.exe");
        if sdk_adb.exists() {
            return Some(sdk_adb);
        }
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            let local_adb = dir.join("tools").join("adb.exe");
            if local_adb.exists() {
                return Some(local_adb);
            }
        }
    }
    None
}

fn detect_first_adb_device(adb: &PathBuf) -> Option<String> {
    let out = Command::new(adb).arg("devices").output().ok()?;
    let text = String::from_utf8_lossy(&out.stdout);
    for line in text.lines().skip(1) {
        let parts: Vec<&str> = line.split_whitespace().collect();
        if parts.len() >= 2 && parts[1] == "device" {
            return Some(parts[0].to_string());
        }
    }
    None
}

fn setup_adb_reverse(adb: &PathBuf, serial: &str, port: u16) -> bool {
    Command::new(adb)
        .args(["-s", serial, "reverse", &format!("tcp:{port}"), &format!("tcp:{port}")])
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}
