#pragma once

#include <cstdint>

#ifdef __cplusplus
extern "C" {
#endif

#define NXGB_TARGET_XBOX360 0
#define NXGB_TARGET_DS4 1

#pragma pack(push, 1)
typedef struct NxgbXbox360Report {
    uint16_t buttons;
    uint8_t left_trigger;
    uint8_t right_trigger;
    int16_t thumb_lx;
    int16_t thumb_ly;
    int16_t thumb_rx;
    int16_t thumb_ry;
} NxgbXbox360Report;

typedef struct NxgbDs4Report {
    uint8_t thumb_lx;
    uint8_t thumb_ly;
    uint8_t thumb_rx;
    uint8_t thumb_ry;
    uint16_t buttons;
    uint8_t special;
    uint8_t trigger_l;
    uint8_t trigger_r;
} NxgbDs4Report;
#pragma pack(pop)

typedef struct NxgbGamepadDeviceInfo {
    uint32_t vendor_id;
    uint32_t product_id;
    uint32_t usage_page;
    uint32_t usage;
    char name[128];
} NxgbGamepadDeviceInfo;

typedef struct NxgbBtAdapterInfo {
    int32_t available;
    uint64_t address;
    char name[128];
} NxgbBtAdapterInfo;

typedef struct NxgbBtDeviceInfo {
    uint64_t address;
    int32_t connected;
    int32_t remembered;
    int32_t authenticated;
    char name[128];
} NxgbBtDeviceInfo;

typedef struct NxgbNetAdapterInfo {
    char name[128];
    char ipv4[32];
    int32_t is_usb_tethering;
    int32_t is_wifi;
} NxgbNetAdapterInfo;

typedef struct NxgbProcessTelemetry {
    double working_set_mb;
    double private_mb;
    double cpu_percent;
    uint32_t thread_count;
} NxgbProcessTelemetry;

// --- ViGEmBus Kernel Driver Bridge ---
int32_t nxgb_vigem_probe_driver(char* info_buf, int32_t buf_len);
void* nxgb_vigem_open(int32_t target_kind, int32_t* out_error);
int32_t nxgb_vigem_submit_xbox360(void* handle, const NxgbXbox360Report* report);
int32_t nxgb_vigem_submit_ds4(void* handle, const NxgbDs4Report* report);
int32_t nxgb_vigem_poll_rumble(void* handle, uint8_t* low_freq, uint8_t* high_freq);
uint32_t nxgb_vigem_get_user_index(void* handle);
void nxgb_vigem_close(void* handle);

// --- XInput, RawInput HID & Optional vJoy Probe ---
int32_t nxgb_xinput_read_state(uint32_t user_index, NxgbXbox360Report* out_report);
int32_t nxgb_enumerate_gamepads(NxgbGamepadDeviceInfo* out_list, int32_t max_items);
int32_t nxgb_probe_vjoy_available(char* info_buf, int32_t buf_len);

// --- Native Win32 Bluetooth Classic (RFCOMM + Device Discovery) ---
int32_t nxgb_bt_adapter_status(NxgbBtAdapterInfo* out_info);
int32_t nxgb_bt_list_paired_devices(NxgbBtDeviceInfo* out_list, int32_t max_items);
void* nxgb_bt_rfcomm_listen_start(const char* service_name, int32_t* out_channel);
int32_t nxgb_bt_rfcomm_accept(void* listener, uint32_t timeout_ms, void** out_client_sock, char* peer_name, int32_t name_len);
int32_t nxgb_bt_rfcomm_recv(void* client_sock, uint8_t* buf, int32_t max_len, uint32_t timeout_ms);
int32_t nxgb_bt_rfcomm_send(void* client_sock, const uint8_t* buf, int32_t len);
void nxgb_bt_rfcomm_close_client(void* client_sock);
void nxgb_bt_rfcomm_close_listener(void* listener);

// --- Windows System Integration & Telemetry ---
int32_t nxgb_get_process_telemetry(NxgbProcessTelemetry* out_stats);
int32_t nxgb_get_local_ipv4_adapters(NxgbNetAdapterInfo* out_list, int32_t max_items);
int32_t nxgb_set_windows_startup(int32_t enable, const char* exe_path_utf8);
int32_t nxgb_is_windows_startup_enabled(void);
int32_t nxgb_launch_elevated_installer(const char* installer_path_utf8, const char* args_utf8);
void nxgb_precise_sleep_us(uint32_t microseconds);

#ifdef __cplusplus
}
#endif
