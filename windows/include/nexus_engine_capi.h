#pragma once

#include <cstdint>
#include "nexus_win_native.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct NxgbUiState {
    int32_t engine_running;
    int32_t transport_id;
    char connected_device[128];
    char active_profile_id[64];
    char active_profile_name[64];
    int32_t active_mode;
    int32_t target_kind;
    float steering_range_deg;
    float steering_sens;
    float left_deadzone;
    int32_t rumble_enabled;
    int32_t vigem_installed;
    int32_t vigem_active;
    int32_t vigem_slot;
    char vigem_msg[128];
    char vjoy_info[128];
    int32_t bt_available;
    char bt_name[64];
    int32_t bt_channel;
    int32_t adb_available;
    char adb_serial[64];
    char primary_ip[32];
    char all_ips[256];
    char pairing_pin[16];
    int32_t require_encryption;
    int32_t qr_width;
    uint8_t qr_bits[2500];
    float latency_ms;
    float jitter_ms;
    float p95_ms;
    float loss_pct;
    float rate_hz;
    int32_t quality_score;
    uint64_t packets_rx;
    uint64_t packets_corrupt;
    double ram_mb;
    double cpu_pct;
    uint32_t raw_buttons;
    int16_t raw_wheel;
    int8_t raw_gear;
    uint8_t raw_reserved;
    uint16_t raw_aux;
    uint16_t raw_clutch;
    NxgbXbox360Report xbox_report;
    int32_t log_count;
    char logs[16][128];
} NxgbUiState;

void* nxgb_engine_create(const char* data_dir_utf8);
void nxgb_engine_destroy(void* engine);
void nxgb_engine_start(void* engine);
void nxgb_engine_stop(void* engine);
void nxgb_engine_refresh(void* engine);
int32_t nxgb_engine_set_profile(void* engine, const char* id_utf8);
void nxgb_engine_regenerate_pin(void* engine);
void nxgb_engine_set_encryption(void* engine, int32_t enabled);
int32_t nxgb_engine_update_active_tuning(
    void* engine,
    float steering_range_deg,
    float steering_sens,
    float left_deadzone,
    int32_t target_kind,
    int32_t rumble_enabled
);
void nxgb_engine_inject_test(
    void* engine,
    uint32_t buttons,
    int16_t lx,
    int16_t ly,
    int16_t rx,
    int16_t ry,
    uint16_t lt,
    uint16_t rt,
    int16_t wheel_angle,
    int8_t gear,
    uint8_t profile_mode
);
int32_t nxgb_engine_get_profile_count(void* engine);
int32_t nxgb_engine_get_profile_info(
    void* engine,
    int32_t index,
    char* id_buf,
    int32_t id_len,
    char* name_buf,
    int32_t name_len,
    char* game_buf,
    int32_t game_len
);
int32_t nxgb_engine_get_state(void* engine, NxgbUiState* out_state);

#ifdef __cplusplus
}
#endif
