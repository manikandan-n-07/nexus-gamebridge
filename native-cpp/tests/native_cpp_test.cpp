#include <cassert>
#include <cstdio>
#include <cstring>

#include "nexus_win_native.h"

int main() {
    char driver_info[256] = {};
    int32_t vigem_status = nxgb_vigem_probe_driver(driver_info, sizeof(driver_info));
    std::printf("ViGEm probe (%d): %s\n", vigem_status, driver_info);

    char vjoy_info[256] = {};
    int32_t vjoy_status = nxgb_probe_vjoy_available(vjoy_info, sizeof(vjoy_info));
    std::printf("vJoy probe (%d): %s\n", vjoy_status, vjoy_info);

    NxgbBtAdapterInfo bt{};
    int32_t bt_ok = nxgb_bt_adapter_status(&bt);
    std::printf("Bluetooth adapter (%d): %s\n", bt_ok, bt.name);

    NxgbBtDeviceInfo paired[16]{};
    int32_t paired_count = nxgb_bt_list_paired_devices(paired, 16);
    std::printf("Paired BT devices: %d\n", paired_count);
    for (int32_t i = 0; i < paired_count; ++i) {
        std::printf("  - %s (auth=%d, conn=%d)\n", paired[i].name, paired[i].authenticated, paired[i].connected);
    }

    NxgbNetAdapterInfo nets[16]{};
    int32_t net_count = nxgb_get_local_ipv4_adapters(nets, 16);
    std::printf("Active IPv4 adapters: %d\n", net_count);
    for (int32_t i = 0; i < net_count; ++i) {
        std::printf("  - %s: %s (wifi=%d, usb=%d)\n", nets[i].name, nets[i].ipv4, nets[i].is_wifi, nets[i].is_usb_tethering);
    }

    NxgbProcessTelemetry tel{};
    assert(nxgb_get_process_telemetry(&tel) == 0);
    assert(tel.working_set_mb > 0.0);
    std::printf("Telemetry: %.2f MB RAM, %u threads\n", tel.working_set_mb, tel.thread_count);

    NxgbGamepadDeviceInfo gamepads[16]{};
    int32_t gp_count = nxgb_enumerate_gamepads(gamepads, 16);
    std::printf("Enumerated HID gamepads: %d\n", gp_count);

    nxgb_precise_sleep_us(500);
    std::printf("native_cpp_test PASSED\n");
    return 0;
}
