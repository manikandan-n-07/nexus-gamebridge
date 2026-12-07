use nexus_core::{VirtualDs4Report, VirtualXbox360Report};
use std::ffi::{CStr, CString};
use std::os::raw::{c_char, c_int, c_void};

pub const NXGB_TARGET_XBOX360: i32 = 0;
pub const NXGB_TARGET_DS4: i32 = 1;

#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct NativeGamepadDeviceInfo {
    pub vendor_id: u32,
    pub product_id: u32,
    pub usage_page: u32,
    pub usage: u32,
    pub name: [c_char; 128],
}

impl Default for NativeGamepadDeviceInfo {
    fn default() -> Self {
        Self {
            vendor_id: 0,
            product_id: 0,
            usage_page: 0,
            usage: 0,
            name: [0; 128],
        }
    }
}

#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct NativeBtAdapterInfo {
    pub available: i32,
    pub address: u64,
    pub name: [c_char; 128],
}

impl Default for NativeBtAdapterInfo {
    fn default() -> Self {
        Self {
            available: 0,
            address: 0,
            name: [0; 128],
        }
    }
}

#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct NativeBtDeviceInfo {
    pub address: u64,
    pub connected: i32,
    pub remembered: i32,
    pub authenticated: i32,
    pub name: [c_char; 128],
}

impl Default for NativeBtDeviceInfo {
    fn default() -> Self {
        Self {
            address: 0,
            connected: 0,
            remembered: 0,
            authenticated: 0,
            name: [0; 128],
        }
    }
}

#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct NativeNetAdapterInfo {
    pub name: [c_char; 128],
    pub ipv4: [c_char; 32],
    pub is_usb_tethering: i32,
    pub is_wifi: i32,
}

impl Default for NativeNetAdapterInfo {
    fn default() -> Self {
        Self {
            name: [0; 128],
            ipv4: [0; 32],
            is_usb_tethering: 0,
            is_wifi: 0,
        }
    }
}

#[repr(C)]
#[derive(Debug, Clone, Copy, Default)]
pub struct NativeProcessTelemetry {
    pub working_set_mb: f64,
    pub private_mb: f64,
    pub cpu_percent: f64,
    pub thread_count: u32,
}

#[link(name = "nexus_win_native", kind = "static")]
#[link(name = "ws2_32")]
#[link(name = "bthprops")]
#[link(name = "setupapi")]
#[link(name = "iphlpapi")]
#[link(name = "psapi")]
#[link(name = "shell32")]
#[link(name = "advapi32")]
#[link(name = "ole32")]
#[link(name = "user32")]
#[cfg_attr(target_env = "gnu", link(name = "stdc++"))]
extern "C" {
    fn nxgb_vigem_probe_driver(info_buf: *mut c_char, buf_len: i32) -> i32;
    fn nxgb_vigem_open(target_kind: i32, out_error: *mut i32) -> *mut c_void;
    fn nxgb_vigem_submit_xbox360(handle: *mut c_void, report: *const VirtualXbox360Report) -> i32;
    fn nxgb_vigem_submit_ds4(handle: *mut c_void, report: *const VirtualDs4Report) -> i32;
    fn nxgb_vigem_poll_rumble(handle: *mut c_void, low_freq: *mut u8, high_freq: *mut u8) -> i32;
    fn nxgb_vigem_get_user_index(handle: *mut c_void) -> u32;
    fn nxgb_vigem_close(handle: *mut c_void);

    fn nxgb_xinput_read_state(user_index: u32, out_report: *mut VirtualXbox360Report) -> i32;
    fn nxgb_enumerate_gamepads(out_list: *mut NativeGamepadDeviceInfo, max_items: i32) -> i32;
    fn nxgb_probe_vjoy_available(info_buf: *mut c_char, buf_len: i32) -> i32;

    fn nxgb_bt_adapter_status(out_info: *mut NativeBtAdapterInfo) -> i32;
    fn nxgb_bt_list_paired_devices(out_list: *mut NativeBtDeviceInfo, max_items: i32) -> i32;
    fn nxgb_bt_rfcomm_listen_start(service_name: *const c_char, out_channel: *mut i32) -> *mut c_void;
    fn nxgb_bt_rfcomm_accept(
        listener: *mut c_void,
        timeout_ms: u32,
        out_client_sock: *mut *mut c_void,
        peer_name: *mut c_char,
        name_len: i32,
    ) -> i32;
    fn nxgb_bt_rfcomm_recv(
        client_sock: *mut c_void,
        buf: *mut u8,
        max_len: i32,
        timeout_ms: u32,
    ) -> i32;
    fn nxgb_bt_rfcomm_send(client_sock: *mut c_void, buf: *const u8, len: i32) -> i32;
    fn nxgb_bt_rfcomm_close_client(client_sock: *mut c_void);
    fn nxgb_bt_rfcomm_close_listener(listener: *mut c_void);

    fn nxgb_get_process_telemetry(out_stats: *mut NativeProcessTelemetry) -> i32;
    fn nxgb_get_local_ipv4_adapters(out_list: *mut NativeNetAdapterInfo, max_items: i32) -> i32;
    fn nxgb_set_windows_startup(enable: i32, exe_path_utf8: *const c_char) -> i32;
    fn nxgb_is_windows_startup_enabled() -> i32;
    fn nxgb_launch_elevated_installer(
        installer_path_utf8: *const c_char,
        args_utf8: *const c_char,
    ) -> i32;
    fn nxgb_precise_sleep_us(microseconds: u32);
}

fn c_buf_to_string(buf: &[c_char]) -> String {
    unsafe {
        CStr::from_ptr(buf.as_ptr())
            .to_string_lossy()
            .into_owned()
    }
}

pub fn probe_vigem_driver() -> (bool, String) {
    let mut buf = [0 as c_char; 256];
    let rc = unsafe { nxgb_vigem_probe_driver(buf.as_mut_ptr(), buf.len() as i32) };
    (rc == 1, c_buf_to_string(&buf))
}

pub fn probe_vjoy_driver() -> (bool, String) {
    let mut buf = [0 as c_char; 256];
    let rc = unsafe { nxgb_probe_vjoy_available(buf.as_mut_ptr(), buf.len() as i32) };
    (rc == 1, c_buf_to_string(&buf))
}

pub struct VigemTargetHandle {
    ptr: *mut c_void,
    pub target_kind: i32,
}

unsafe impl Send for VigemTargetHandle {}

impl VigemTargetHandle {
    pub fn open(target_kind: i32) -> Result<Self, i32> {
        let mut err = 0i32;
        let ptr = unsafe { nxgb_vigem_open(target_kind, &mut err) };
        if ptr.is_null() {
            Err(if err == 0 { -1 } else { err })
        } else {
            Ok(Self { ptr, target_kind })
        }
    }

    pub fn submit_xbox360(&self, report: &VirtualXbox360Report) -> Result<(), i32> {
        let rc = unsafe { nxgb_vigem_submit_xbox360(self.ptr, report) };
        if rc == 0 { Ok(()) } else { Err(rc) }
    }

    pub fn submit_ds4(&self, report: &VirtualDs4Report) -> Result<(), i32> {
        let rc = unsafe { nxgb_vigem_submit_ds4(self.ptr, report) };
        if rc == 0 { Ok(()) } else { Err(rc) }
    }

    pub fn poll_rumble(&self) -> Option<(u8, u8)> {
        let mut low = 0u8;
        let mut high = 0u8;
        let rc = unsafe { nxgb_vigem_poll_rumble(self.ptr, &mut low, &mut high) };
        if rc == 1 { Some((low, high)) } else { None }
    }

    pub fn user_index(&self) -> Option<u32> {
        let idx = unsafe { nxgb_vigem_get_user_index(self.ptr) };
        if idx < 4 { Some(idx) } else { None }
    }
}

impl Drop for VigemTargetHandle {
    fn drop(&mut self) {
        if !self.ptr.is_null() {
            unsafe { nxgb_vigem_close(self.ptr) };
            self.ptr = std::ptr::null_mut();
        }
    }
}

pub fn read_xinput_slot(user_index: u32) -> Option<VirtualXbox360Report> {
    let mut rep = VirtualXbox360Report::default();
    let rc = unsafe { nxgb_xinput_read_state(user_index, &mut rep) };
    if rc == 1 { Some(rep) } else { None }
}

#[derive(Debug, Clone)]
pub struct HidGamepadSummary {
    pub vendor_id: u32,
    pub product_id: u32,
    pub name: String,
}

pub fn enumerate_hid_gamepads() -> Vec<HidGamepadSummary> {
    let mut raw = vec![NativeGamepadDeviceInfo::default(); 16];
    let n = unsafe { nxgb_enumerate_gamepads(raw.as_mut_ptr(), raw.len() as c_int) };
    raw.into_iter()
        .take(n.max(0) as usize)
        .map(|d| HidGamepadSummary {
            vendor_id: d.vendor_id,
            product_id: d.product_id,
            name: c_buf_to_string(&d.name),
        })
        .collect()
}

#[derive(Debug, Clone)]
pub struct BtAdapterSummary {
    pub available: bool,
    pub address: u64,
    pub name: String,
}

pub fn bt_adapter_status() -> BtAdapterSummary {
    let mut info = NativeBtAdapterInfo::default();
    unsafe { nxgb_bt_adapter_status(&mut info) };
    BtAdapterSummary {
        available: info.available != 0,
        address: info.address,
        name: c_buf_to_string(&info.name),
    }
}

#[derive(Debug, Clone)]
pub struct BtPairedDevice {
    pub address: u64,
    pub connected: bool,
    pub authenticated: bool,
    pub name: String,
}

pub fn bt_list_paired_devices() -> Vec<BtPairedDevice> {
    let mut list = vec![NativeBtDeviceInfo::default(); 24];
    let n = unsafe { nxgb_bt_list_paired_devices(list.as_mut_ptr(), list.len() as c_int) };
    list.into_iter()
        .take(n.max(0) as usize)
        .map(|d| BtPairedDevice {
            address: d.address,
            connected: d.connected != 0,
            authenticated: d.authenticated != 0,
            name: c_buf_to_string(&d.name),
        })
        .collect()
}

pub struct BtRfcommListener {
    ptr: *mut c_void,
    pub channel: i32,
}

unsafe impl Send for BtRfcommListener {}

impl BtRfcommListener {
    pub fn start(service_name: &str) -> Option<Self> {
        let cname = CString::new(service_name).ok()?;
        let mut ch = -1i32;
        let ptr = unsafe { nxgb_bt_rfcomm_listen_start(cname.as_ptr(), &mut ch) };
        if ptr.is_null() {
            None
        } else {
            Some(Self { ptr, channel: ch })
        }
    }

    pub fn accept(&self, timeout_ms: u32) -> Option<(BtRfcommClient, String)> {
        let mut client_ptr: *mut c_void = std::ptr::null_mut();
        let mut name_buf = [0 as c_char; 64];
        let rc = unsafe {
            nxgb_bt_rfcomm_accept(
                self.ptr,
                timeout_ms,
                &mut client_ptr,
                name_buf.as_mut_ptr(),
                name_buf.len() as i32,
            )
        };
        if rc == 1 && !client_ptr.is_null() {
            Some((
                BtRfcommClient { ptr: client_ptr },
                c_buf_to_string(&name_buf),
            ))
        } else {
            None
        }
    }
}

impl Drop for BtRfcommListener {
    fn drop(&mut self) {
        if !self.ptr.is_null() {
            unsafe { nxgb_bt_rfcomm_close_listener(self.ptr) };
            self.ptr = std::ptr::null_mut();
        }
    }
}

pub struct BtRfcommClient {
    ptr: *mut c_void,
}

unsafe impl Send for BtRfcommClient {}

impl BtRfcommClient {
    pub fn recv(&self, buf: &mut [u8], timeout_ms: u32) -> i32 {
        unsafe { nxgb_bt_rfcomm_recv(self.ptr, buf.as_mut_ptr(), buf.len() as i32, timeout_ms) }
    }

    pub fn send(&self, buf: &[u8]) -> i32 {
        unsafe { nxgb_bt_rfcomm_send(self.ptr, buf.as_ptr(), buf.len() as i32) }
    }
}

impl Drop for BtRfcommClient {
    fn drop(&mut self) {
        if !self.ptr.is_null() {
            unsafe { nxgb_bt_rfcomm_close_client(self.ptr) };
            self.ptr = std::ptr::null_mut();
        }
    }
}

#[derive(Debug, Clone)]
pub struct NetAdapterSummary {
    pub name: String,
    pub ipv4: String,
    pub is_usb_tethering: bool,
    pub is_wifi: bool,
}

pub fn get_local_ipv4_adapters() -> Vec<NetAdapterSummary> {
    let mut raw = vec![NativeNetAdapterInfo::default(); 16];
    let n = unsafe { nxgb_get_local_ipv4_adapters(raw.as_mut_ptr(), raw.len() as i32) };
    raw.into_iter()
        .take(n.max(0) as usize)
        .map(|a| NetAdapterSummary {
            name: c_buf_to_string(&a.name),
            ipv4: c_buf_to_string(&a.ipv4),
            is_usb_tethering: a.is_usb_tethering != 0,
            is_wifi: a.is_wifi != 0,
        })
        .collect()
}

pub fn get_process_telemetry() -> NativeProcessTelemetry {
    let mut stats = NativeProcessTelemetry::default();
    unsafe { nxgb_get_process_telemetry(&mut stats) };
    stats
}

pub fn set_windows_startup(enable: bool, exe_path: &str) -> bool {
    let Ok(cpath) = CString::new(exe_path) else {
        return false;
    };
    unsafe { nxgb_set_windows_startup(if enable { 1 } else { 0 }, cpath.as_ptr()) == 0 }
}

pub fn is_windows_startup_enabled() -> bool {
    unsafe { nxgb_is_windows_startup_enabled() == 1 }
}

pub fn launch_elevated_installer(path: &str, args: &str) -> i32 {
    let Ok(cpath) = CString::new(path) else {
        return -1;
    };
    let Ok(cargs) = CString::new(args) else {
        return -1;
    };
    unsafe { nxgb_launch_elevated_installer(cpath.as_ptr(), cargs.as_ptr()) }
}

pub fn precise_sleep_us(us: u32) {
    unsafe { nxgb_precise_sleep_us(us) };
}
