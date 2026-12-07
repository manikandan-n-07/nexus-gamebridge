use crate::transports::{ActiveTransport, NexusEngine};
use nexus_core::profiles::VirtualTargetKind;
use nexus_core::VirtualXbox360Report;
use nexus_protocol::{ControllerInputState, ProfileMode};
use std::ffi::CStr;
use std::os::raw::{c_char, c_void};
use std::path::PathBuf;

#[repr(C)]
pub struct NxgbUiState {
    pub engine_running: i32,
    pub transport_id: i32,
    pub connected_device: [u8; 128],
    pub active_profile_id: [u8; 64],
    pub active_profile_name: [u8; 64],
    pub active_mode: i32,
    pub target_kind: i32,
    pub steering_range_deg: f32,
    pub steering_sens: f32,
    pub left_deadzone: f32,
    pub rumble_enabled: i32,
    pub vigem_installed: i32,
    pub vigem_active: i32,
    pub vigem_slot: i32,
    pub vigem_msg: [u8; 128],
    pub vjoy_info: [u8; 128],
    pub bt_available: i32,
    pub bt_name: [u8; 64],
    pub bt_channel: i32,
    pub adb_available: i32,
    pub adb_serial: [u8; 64],
    pub primary_ip: [u8; 32],
    pub all_ips: [u8; 256],
    pub pairing_pin: [u8; 16],
    pub require_encryption: i32,
    pub qr_width: i32,
    pub qr_bits: [u8; 2500],
    pub latency_ms: f32,
    pub jitter_ms: f32,
    pub p95_ms: f32,
    pub loss_pct: f32,
    pub rate_hz: f32,
    pub quality_score: i32,
    pub packets_rx: u64,
    pub packets_corrupt: u64,
    pub ram_mb: f64,
    pub cpu_pct: f64,
    pub raw_buttons: u32,
    pub raw_wheel: i16,
    pub raw_gear: i8,
    pub raw_reserved: u8,
    pub raw_aux: u16,
    pub raw_clutch: u16,
    pub xbox_report: VirtualXbox360Report,
    pub log_count: i32,
    pub logs: [[u8; 128]; 16],
}

fn write_str_buf(dst: &mut [u8], src: &str) {
    dst.fill(0);
    let bytes = src.as_bytes();
    let take = bytes.len().min(dst.len().saturating_sub(1));
    dst[..take].copy_from_slice(&bytes[..take]);
}

#[no_mangle]
pub extern "C" fn nxgb_engine_create(data_dir_utf8: *const c_char) -> *mut c_void {
    let dir = if data_dir_utf8.is_null() {
        std::env::var("APPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|_| PathBuf::from("."))
            .join("NexusGameBridge")
    } else {
        let s = unsafe { CStr::from_ptr(data_dir_utf8) }
            .to_string_lossy()
            .into_owned();
        PathBuf::from(s)
    };
    let engine = Box::new(NexusEngine::new(dir));
    Box::into_raw(engine) as *mut c_void
}

#[no_mangle]
pub extern "C" fn nxgb_engine_destroy(ptr: *mut c_void) {
    if !ptr.is_null() {
        unsafe { drop(Box::from_raw(ptr as *mut NexusEngine)) };
    }
}

#[no_mangle]
pub extern "C" fn nxgb_engine_start(ptr: *mut c_void) {
    if !ptr.is_null() {
        let eng = unsafe { &mut *(ptr as *mut NexusEngine) };
        eng.start();
    }
}

#[no_mangle]
pub extern "C" fn nxgb_engine_stop(ptr: *mut c_void) {
    if !ptr.is_null() {
        let eng = unsafe { &mut *(ptr as *mut NexusEngine) };
        eng.stop();
    }
}

#[no_mangle]
pub extern "C" fn nxgb_engine_refresh(ptr: *mut c_void) {
    if !ptr.is_null() {
        let eng = unsafe { &*(ptr as *const NexusEngine) };
        eng.refresh_hardware_status();
    }
}

#[no_mangle]
pub extern "C" fn nxgb_engine_set_profile(ptr: *mut c_void, id_utf8: *const c_char) -> i32 {
    if ptr.is_null() || id_utf8.is_null() {
        return 0;
    }
    let eng = unsafe { &*(ptr as *const NexusEngine) };
    let id = unsafe { CStr::from_ptr(id_utf8) }.to_string_lossy();
    if eng.set_active_profile(&id) { 1 } else { 0 }
}

#[no_mangle]
pub extern "C" fn nxgb_engine_regenerate_pin(ptr: *mut c_void) {
    if !ptr.is_null() {
        let eng = unsafe { &*(ptr as *const NexusEngine) };
        eng.regenerate_pin();
    }
}

#[no_mangle]
pub extern "C" fn nxgb_engine_set_encryption(ptr: *mut c_void, enabled: i32) {
    if !ptr.is_null() {
        let eng = unsafe { &*(ptr as *const NexusEngine) };
        eng.toggle_encryption(enabled != 0);
    }
}

#[no_mangle]
pub extern "C" fn nxgb_engine_update_active_tuning(
    ptr: *mut c_void,
    steering_range_deg: f32,
    steering_sens: f32,
    left_deadzone: f32,
    target_kind: i32,
    rumble_enabled: i32,
) -> i32 {
    if ptr.is_null() {
        return 0;
    }
    let eng = unsafe { &*(ptr as *const NexusEngine) };
    let mut prof = eng.snapshot.read().unwrap().active_profile.clone();
    prof.steering.range_degrees = steering_range_deg.clamp(180.0, 900.0);
    prof.steering.sensitivity = steering_sens.clamp(0.3, 2.2);
    prof.left_stick.inner_deadzone = left_deadzone.clamp(0.0, 0.35);
    prof.target_kind = if target_kind == 1 {
        VirtualTargetKind::DualShock4
    } else {
        VirtualTargetKind::Xbox360
    };
    prof.rumble_enabled = rumble_enabled != 0;
    let id = prof.id.clone();
    eng.save_profile(prof);
    eng.set_active_profile(&id);
    1
}

#[no_mangle]
pub extern "C" fn nxgb_engine_inject_test(
    ptr: *mut c_void,
    buttons: u32,
    lx: i16,
    ly: i16,
    rx: i16,
    ry: i16,
    lt: u16,
    rt: u16,
    wheel_angle: i16,
    gear: i8,
    profile_mode: u8,
) {
    if ptr.is_null() {
        return;
    }
    let eng = unsafe { &*(ptr as *const NexusEngine) };
    let mode = ProfileMode::try_from(profile_mode).unwrap_or(ProfileMode::Ps5Gamepad);
    eng.inject_test_state(ControllerInputState {
        buttons,
        lx,
        ly,
        rx,
        ry,
        lt,
        rt,
        wheel_angle,
        clutch: 0,
        gear,
        profile_mode: mode,
        aux_flags: 0,
    });
}

#[no_mangle]
pub extern "C" fn nxgb_engine_get_profile_count(ptr: *mut c_void) -> i32 {
    if ptr.is_null() {
        return 0;
    }
    let eng = unsafe { &*(ptr as *const NexusEngine) };
    eng.snapshot.read().unwrap().available_profiles.len() as i32
}

#[no_mangle]
pub extern "C" fn nxgb_engine_get_profile_info(
    ptr: *mut c_void,
    index: i32,
    id_buf: *mut u8,
    id_len: i32,
    name_buf: *mut u8,
    name_len: i32,
    game_buf: *mut u8,
    game_len: i32,
) -> i32 {
    if ptr.is_null() || index < 0 {
        return 0;
    }
    let eng = unsafe { &*(ptr as *const NexusEngine) };
    let s = eng.snapshot.read().unwrap();
    let Some(p) = s.available_profiles.get(index as usize) else {
        return 0;
    };
    unsafe {
        if !id_buf.is_null() && id_len > 0 {
            write_str_buf(std::slice::from_raw_parts_mut(id_buf, id_len as usize), &p.id);
        }
        if !name_buf.is_null() && name_len > 0 {
            write_str_buf(std::slice::from_raw_parts_mut(name_buf, name_len as usize), &p.name);
        }
        if !game_buf.is_null() && game_len > 0 {
            write_str_buf(std::slice::from_raw_parts_mut(game_buf, game_len as usize), &p.game_title);
        }
    }
    1
}

#[no_mangle]
pub extern "C" fn nxgb_engine_get_state(ptr: *mut c_void, out: *mut NxgbUiState) -> i32 {
    if ptr.is_null() || out.is_null() {
        return -1;
    }
    let eng = unsafe { &*(ptr as *const NexusEngine) };
    let snap = eng.snapshot.read().unwrap();
    let dst = unsafe { &mut *out };

    dst.engine_running = if snap.engine_running { 1 } else { 0 };
    dst.transport_id = match snap.transport {
        ActiveTransport::Disconnected => 0,
        ActiveTransport::WifiUdp => 1,
        ActiveTransport::UsbAdb => 2,
        ActiveTransport::BluetoothRfcomm => 3,
    };
    write_str_buf(&mut dst.connected_device, &snap.connected_device_name);
    write_str_buf(&mut dst.active_profile_id, &snap.active_profile.id);
    write_str_buf(&mut dst.active_profile_name, &snap.active_profile.name);
    dst.active_mode = snap.active_profile.mode as i32;
    dst.target_kind = match snap.active_profile.target_kind {
        VirtualTargetKind::Xbox360 => 0,
        VirtualTargetKind::DualShock4 => 1,
    };
    dst.steering_range_deg = snap.active_profile.steering.range_degrees;
    dst.steering_sens = snap.active_profile.steering.sensitivity;
    dst.left_deadzone = snap.active_profile.left_stick.inner_deadzone;
    dst.rumble_enabled = if snap.active_profile.rumble_enabled { 1 } else { 0 };
    dst.vigem_installed = if snap.vigem_installed { 1 } else { 0 };
    dst.vigem_active = if snap.vigem_active { 1 } else { 0 };
    dst.vigem_slot = snap.vigem_slot.map(|v| v as i32).unwrap_or(-1);
    write_str_buf(&mut dst.vigem_msg, &snap.vigem_message);
    write_str_buf(&mut dst.vjoy_info, &snap.vjoy_info);
    dst.bt_available = if snap.bt_available { 1 } else { 0 };
    write_str_buf(&mut dst.bt_name, &snap.bt_adapter_name);
    dst.bt_channel = snap.bt_channel.unwrap_or(-1);
    dst.adb_available = if snap.adb_available { 1 } else { 0 };
    write_str_buf(
        &mut dst.adb_serial,
        snap.adb_device_serial.as_deref().unwrap_or("None"),
    );

    let primary = snap
        .local_ips
        .iter()
        .find(|a| a.is_wifi)
        .or_else(|| snap.local_ips.first())
        .map(|a| a.ipv4.as_str())
        .unwrap_or("127.0.0.1");
    write_str_buf(&mut dst.primary_ip, primary);

    let joined_ips: Vec<String> = snap
        .local_ips
        .iter()
        .map(|a| {
            let tag = if a.is_usb_tethering {
                " [USB]"
            } else if a.is_wifi {
                " [Wi-Fi]"
            } else {
                ""
            };
            format!("{}{tag}: {}", a.name, a.ipv4)
        })
        .collect();
    write_str_buf(&mut dst.all_ips, &joined_ips.join(" | "));
    write_str_buf(&mut dst.pairing_pin, &snap.pairing_pin);
    dst.require_encryption = if snap.require_encryption { 1 } else { 0 };

    if let Some((w, ref bits)) = snap.qr_matrix {
        dst.qr_width = w as i32;
        let copy_len = bits.len().min(dst.qr_bits.len());
        for (i, &b) in bits[..copy_len].iter().enumerate() {
            dst.qr_bits[i] = if b { 1 } else { 0 };
        }
    } else {
        dst.qr_width = 0;
    }

    dst.latency_ms = snap.metrics.latency_ms;
    dst.jitter_ms = snap.metrics.jitter_ms;
    dst.p95_ms = snap.metrics.p95_latency_ms;
    dst.loss_pct = snap.metrics.packet_loss_pct;
    dst.rate_hz = snap.metrics.update_rate_hz;
    dst.quality_score = snap.metrics.quality_score as i32;
    dst.packets_rx = snap.metrics.packets_received;
    dst.packets_corrupt = snap.metrics.packets_dropped_corrupt;
    dst.ram_mb = snap.ram_mb;
    dst.cpu_pct = snap.cpu_percent;
    dst.raw_buttons = snap.raw_input.buttons;
    dst.raw_wheel = snap.raw_input.wheel_angle;
    dst.raw_gear = snap.raw_input.gear;
    dst.raw_reserved = 0;
    dst.raw_aux = snap.raw_input.aux_flags;
    dst.raw_clutch = snap.raw_input.clutch;
    dst.xbox_report = snap.xbox_output;

    let recent_start = snap.logs.len().saturating_sub(16);
    let recent = &snap.logs[recent_start..];
    dst.log_count = recent.len() as i32;
    for (i, line) in recent.iter().enumerate() {
        write_str_buf(&mut dst.logs[i], line);
    }

    0
}
