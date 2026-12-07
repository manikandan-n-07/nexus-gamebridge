#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <windows.h>
#include <xinput.h>

#include <cstdio>
#include <cstring>
#include <mutex>
#include <vector>

#include "nexus_win_native.h"

namespace {

using XInputGetStateFn = DWORD(WINAPI*)(DWORD dwUserIndex, XINPUT_STATE* pState);

std::once_flag g_xinput_init_once;
XInputGetStateFn g_xinput_get_state = nullptr;

void init_xinput() {
    HMODULE mod = LoadLibraryW(L"xinput1_4.dll");
    if (!mod) mod = LoadLibraryW(L"xinput1_3.dll");
    if (!mod) mod = LoadLibraryW(L"xinput9_1_0.dll");
    if (mod) {
        g_xinput_get_state = reinterpret_cast<XInputGetStateFn>(
            reinterpret_cast<void*>(GetProcAddress(mod, "XInputGetState"))
        );
    }
}

} // namespace

extern "C" {

int32_t nxgb_xinput_read_state(uint32_t user_index, NxgbXbox360Report* out_report) {
    if (!out_report || user_index >= 4) return -1;
    std::call_once(g_xinput_init_once, init_xinput);
    if (!g_xinput_get_state) return -2;

    XINPUT_STATE state{};
    DWORD res = g_xinput_get_state(user_index, &state);
    if (res != ERROR_SUCCESS) {
        return 0; // Not connected at this slot
    }

    out_report->buttons = state.Gamepad.wButtons;
    out_report->left_trigger = state.Gamepad.bLeftTrigger;
    out_report->right_trigger = state.Gamepad.bRightTrigger;
    out_report->thumb_lx = state.Gamepad.sThumbLX;
    out_report->thumb_ly = state.Gamepad.sThumbLY;
    out_report->thumb_rx = state.Gamepad.sThumbRX;
    out_report->thumb_ry = state.Gamepad.sThumbRY;
    return 1;
}

int32_t nxgb_enumerate_gamepads(NxgbGamepadDeviceInfo* out_list, int32_t max_items) {
    if (!out_list || max_items <= 0) return 0;

    UINT num_devices = 0;
    if (GetRawInputDeviceList(nullptr, &num_devices, sizeof(RAWINPUTDEVICELIST)) != 0 || num_devices == 0) {
        return 0;
    }

    std::vector<RAWINPUTDEVICELIST> raw_list(num_devices);
    if (GetRawInputDeviceList(raw_list.data(), &num_devices, sizeof(RAWINPUTDEVICELIST)) == static_cast<UINT>(-1)) {
        return 0;
    }

    int32_t count = 0;
    for (UINT i = 0; i < num_devices && count < max_items; ++i) {
        if (raw_list[i].dwType != RIM_TYPEHID) continue;

        RID_DEVICE_INFO dev_info{};
        dev_info.cbSize = sizeof(RID_DEVICE_INFO);
        UINT info_size = sizeof(RID_DEVICE_INFO);
        if (GetRawInputDeviceInfoW(raw_list[i].hDevice, RIDI_DEVICEINFO, &dev_info, &info_size) == static_cast<UINT>(-1)) {
            continue;
        }

        // Generic Desktop (0x01) -> Joystick (0x04) or Gamepad (0x05) or Multi-axis Controller (0x08)
        if (dev_info.hid.usUsagePage != 0x01 ||
            (dev_info.hid.usUsage != 0x04 && dev_info.hid.usUsage != 0x05 && dev_info.hid.usUsage != 0x08)) {
            continue;
        }

        wchar_t wname[256] = {};
        UINT name_chars = 255;
        GetRawInputDeviceInfoW(raw_list[i].hDevice, RIDI_DEVICENAME, wname, &name_chars);

        NxgbGamepadDeviceInfo& dst = out_list[count++];
        std::memset(&dst, 0, sizeof(dst));
        dst.vendor_id = dev_info.hid.dwVendorId;
        dst.product_id = dev_info.hid.dwProductId;
        dst.usage_page = dev_info.hid.usUsagePage;
        dst.usage = dev_info.hid.usUsage;

        int converted = WideCharToMultiByte(CP_UTF8, 0, wname, -1, dst.name, sizeof(dst.name) - 1, nullptr, nullptr);
        if (converted <= 0) {
            std::snprintf(dst.name, sizeof(dst.name), "HID Gamepad VID_%04X PID_%04X", dst.vendor_id, dst.product_id);
        }
    }
    return count;
}

int32_t nxgb_probe_vjoy_available(char* info_buf, int32_t buf_len) {
    // Probe whether optional vJoy DirectInput/FFB driver is installed on Windows.
    HMODULE vjoy = LoadLibraryW(L"vJoyInterface.dll");
    if (!vjoy) {
        HKEY key = nullptr;
        LONG reg = RegOpenKeyExW(
            HKEY_LOCAL_MACHINE,
            L"SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\{8E31F76F-74C3-43F1-9550-E041EEDC5F47}_is1",
            0,
            KEY_READ,
            &key
        );
        if (reg == ERROR_SUCCESS) {
            RegCloseKey(key);
            if (info_buf && buf_len > 0) {
                std::snprintf(info_buf, static_cast<size_t>(buf_len),
                              "vJoy registry entry detected (vJoyInterface.dll not in PATH)");
            }
            return 1;
        }
        if (info_buf && buf_len > 0) {
            std::snprintf(info_buf, static_cast<size_t>(buf_len),
                          "vJoy not installed (using ViGEmBus XInput/DS4 virtual gamepad)");
        }
        return 0;
    }

    FreeLibrary(vjoy);
    if (info_buf && buf_len > 0) {
        std::snprintf(info_buf, static_cast<size_t>(buf_len),
                      "vJoyInterface.dll detected (optional 8-axis DirectInput wheel integration available)");
    }
    return 1;
}

} // extern "C"
