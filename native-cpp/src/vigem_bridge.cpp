#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <windows.h>
#include <initguid.h>
#include <setupapi.h>
#include <winioctl.h>

#include <atomic>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <thread>
#include <vector>

#include "nexus_win_native.h"

namespace {

// {96E42B22-F5E9-42F8-B043-ED0F932F014F}
DEFINE_GUID(NXGB_GUID_DEVINTERFACE_BUSENUM_VIGEM,
    0x96E42B22, 0xF5E9, 0x42F8, 0xB0, 0x43, 0xED, 0x0F, 0x93, 0x2F, 0x01, 0x4F);

constexpr ULONG VIGEM_COMMON_VERSION_NUM = 0x0001;
constexpr ULONG IOCTL_VIGEM_BASE_NUM = 0x801;

constexpr ULONG BUSENUM_W_IOCTL_CODE(ULONG idx) {
    return CTL_CODE(FILE_DEVICE_BUS_EXTENDER, idx, METHOD_BUFFERED, FILE_WRITE_DATA);
}
constexpr ULONG BUSENUM_RW_IOCTL_CODE(ULONG idx) {
    return CTL_CODE(FILE_DEVICE_BUS_EXTENDER, idx, METHOD_BUFFERED, FILE_WRITE_DATA | FILE_READ_DATA);
}

constexpr ULONG NX_IOCTL_VIGEM_PLUGIN_TARGET = BUSENUM_W_IOCTL_CODE(IOCTL_VIGEM_BASE_NUM + 0x000);
constexpr ULONG NX_IOCTL_VIGEM_UNPLUG_TARGET = BUSENUM_W_IOCTL_CODE(IOCTL_VIGEM_BASE_NUM + 0x001);
constexpr ULONG NX_IOCTL_VIGEM_CHECK_VERSION = BUSENUM_W_IOCTL_CODE(IOCTL_VIGEM_BASE_NUM + 0x002);
constexpr ULONG NX_IOCTL_VIGEM_WAIT_DEVICE_READY = BUSENUM_W_IOCTL_CODE(IOCTL_VIGEM_BASE_NUM + 0x003);

constexpr ULONG NX_IOCTL_XUSB_REQUEST_NOTIFICATION = BUSENUM_RW_IOCTL_CODE(IOCTL_VIGEM_BASE_NUM + 0x200);
constexpr ULONG NX_IOCTL_XUSB_SUBMIT_REPORT = BUSENUM_W_IOCTL_CODE(IOCTL_VIGEM_BASE_NUM + 0x201);
constexpr ULONG NX_IOCTL_DS4_SUBMIT_REPORT = BUSENUM_W_IOCTL_CODE(IOCTL_VIGEM_BASE_NUM + 0x202);
constexpr ULONG NX_IOCTL_DS4_REQUEST_NOTIFICATION = BUSENUM_W_IOCTL_CODE(IOCTL_VIGEM_BASE_NUM + 0x203);
constexpr ULONG NX_IOCTL_XUSB_GET_USER_INDEX = BUSENUM_RW_IOCTL_CODE(IOCTL_VIGEM_BASE_NUM + 0x206);

enum VigemTargetType : uint32_t {
    VigemXbox360Wired = 0,
    VigemDualShock4Wired = 2,
};

struct VigemCheckVersion {
    ULONG Size;
    ULONG Version;
};

struct VigemPluginTarget {
    ULONG Size;
    ULONG SerialNo;
    uint32_t TargetType;
    USHORT VendorId;
    USHORT ProductId;
};

struct VigemUnplugTarget {
    ULONG Size;
    ULONG SerialNo;
};

struct VigemWaitDeviceReady {
    ULONG Size;
    ULONG SerialNo;
};

struct VigemXusbSubmitReport {
    ULONG Size;
    ULONG SerialNo;
    NxgbXbox360Report Report;
};

struct VigemXusbRequestNotification {
    ULONG Size;
    ULONG SerialNo;
    UCHAR LargeMotor;
    UCHAR SmallMotor;
    UCHAR LedNumber;
};

struct VigemXusbGetUserIndex {
    ULONG Size;
    ULONG SerialNo;
    ULONG UserIndex;
};

struct VigemDs4OutputReport {
    UCHAR SmallMotor;
    UCHAR LargeMotor;
    UCHAR Red;
    UCHAR Green;
    UCHAR Blue;
};

struct VigemDs4RequestNotification {
    ULONG Size;
    ULONG SerialNo;
    VigemDs4OutputReport Report;
};

struct VigemDs4SubmitReport {
    ULONG Size;
    ULONG SerialNo;
    NxgbDs4Report Report;
};

static_assert(sizeof(NxgbXbox360Report) == 12, "XUSB report must match 12 bytes");
static_assert(sizeof(NxgbDs4Report) == 9, "Packed DS4 report must be 9 bytes");

HANDLE open_vigem_bus_handle(std::wstring* out_path) {
    HDEVINFO dev_info = SetupDiGetClassDevsW(
        &NXGB_GUID_DEVINTERFACE_BUSENUM_VIGEM,
        nullptr,
        nullptr,
        DIGCF_PRESENT | DIGCF_DEVICEINTERFACE
    );
    if (dev_info == INVALID_HANDLE_VALUE) {
        return INVALID_HANDLE_VALUE;
    }

    SP_DEVICE_INTERFACE_DATA iface_data{};
    iface_data.cbSize = sizeof(SP_DEVICE_INTERFACE_DATA);

    HANDLE result = INVALID_HANDLE_VALUE;
    for (DWORD idx = 0; SetupDiEnumDeviceInterfaces(dev_info, nullptr, &NXGB_GUID_DEVINTERFACE_BUSENUM_VIGEM, idx, &iface_data); ++idx) {
        DWORD req_size = 0;
        SetupDiGetDeviceInterfaceDetailW(dev_info, &iface_data, nullptr, 0, &req_size, nullptr);
        if (req_size == 0) continue;

        std::vector<uint8_t> detail_buf(req_size, 0);
        auto* detail = reinterpret_cast<PSP_DEVICE_INTERFACE_DETAIL_DATA_W>(detail_buf.data());
        detail->cbSize = sizeof(SP_DEVICE_INTERFACE_DETAIL_DATA_W);

        if (!SetupDiGetDeviceInterfaceDetailW(dev_info, &iface_data, detail, req_size, nullptr, nullptr)) {
            continue;
        }

        HANDLE h = CreateFileW(
            detail->DevicePath,
            GENERIC_READ | GENERIC_WRITE,
            FILE_SHARE_READ | FILE_SHARE_WRITE,
            nullptr,
            OPEN_EXISTING,
            FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OVERLAPPED,
            nullptr
        );
        if (h == INVALID_HANDLE_VALUE) {
            continue;
        }

        VigemCheckVersion ver{sizeof(VigemCheckVersion), VIGEM_COMMON_VERSION_NUM};
        OVERLAPPED ov{};
        ov.hEvent = CreateEventW(nullptr, TRUE, FALSE, nullptr);
        DWORD bytes = 0;
        BOOL ok = DeviceIoControl(h, NX_IOCTL_VIGEM_CHECK_VERSION, &ver, sizeof(ver), nullptr, 0, &bytes, &ov);
        if (!ok && GetLastError() == ERROR_IO_PENDING) {
            ok = GetOverlappedResult(h, &ov, &bytes, TRUE);
        }
        if (ov.hEvent) CloseHandle(ov.hEvent);

        if (ok) {
            if (out_path) *out_path = detail->DevicePath;
            result = h;
            break;
        }
        CloseHandle(h);
    }

    SetupDiDestroyDeviceInfoList(dev_info);
    return result;
}

bool ioctl_sync_overlapped(HANDLE dev, ULONG code, void* in_buf, DWORD in_sz, void* out_buf, DWORD out_sz, DWORD timeout_ms = 2000) {
    OVERLAPPED ov{};
    ov.hEvent = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    if (!ov.hEvent) return false;

    DWORD transferred = 0;
    BOOL ok = DeviceIoControl(dev, code, in_buf, in_sz, out_buf, out_sz, &transferred, &ov);
    if (!ok) {
        DWORD err = GetLastError();
        if (err == ERROR_IO_PENDING) {
            DWORD wait_res = WaitForSingleObject(ov.hEvent, timeout_ms);
            if (wait_res == WAIT_OBJECT_0) {
                ok = GetOverlappedResult(dev, &ov, &transferred, FALSE);
            } else {
                CancelIoEx(dev, &ov);
                ok = FALSE;
            }
        }
    }
    CloseHandle(ov.hEvent);
    return ok == TRUE;
}

struct VigemSession {
    HANDLE bus = INVALID_HANDLE_VALUE;
    ULONG serial = 1;
    int32_t target_kind = NXGB_TARGET_XBOX360;
    std::atomic<bool> running{false};
    std::atomic<uint8_t> rumble_low{0};
    std::atomic<uint8_t> rumble_high{0};
    std::atomic<bool> rumble_dirty{false};
    std::atomic<uint32_t> user_index{0xFFFFFFFFu};
    std::mutex io_mutex;
    std::thread notif_thread;
};

void rumble_worker(VigemSession* s) {
    HANDLE ev = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    if (!ev) return;

    while (s->running.load(std::memory_order_relaxed)) {
        ResetEvent(ev);
        OVERLAPPED ov{};
        ov.hEvent = ev;
        DWORD bytes = 0;

        if (s->target_kind == NXGB_TARGET_XBOX360) {
            VigemXusbRequestNotification req{};
            req.Size = sizeof(req);
            req.SerialNo = s->serial;
            BOOL ok = DeviceIoControl(s->bus, NX_IOCTL_XUSB_REQUEST_NOTIFICATION,
                                      &req, sizeof(req), &req, sizeof(req), &bytes, &ov);
            if (!ok && GetLastError() == ERROR_IO_PENDING) {
                while (s->running.load(std::memory_order_relaxed)) {
                    DWORD w = WaitForSingleObject(ev, 200);
                    if (w == WAIT_OBJECT_0) {
                        ok = GetOverlappedResult(s->bus, &ov, &bytes, FALSE);
                        break;
                    }
                }
                if (!s->running.load(std::memory_order_relaxed)) {
                    CancelIoEx(s->bus, &ov);
                    break;
                }
            }
            if (ok) {
                s->rumble_low.store(req.LargeMotor, std::memory_order_relaxed);
                s->rumble_high.store(req.SmallMotor, std::memory_order_relaxed);
                s->rumble_dirty.store(true, std::memory_order_release);
            } else {
                Sleep(25);
            }
        } else {
            VigemDs4RequestNotification req{};
            req.Size = sizeof(req);
            req.SerialNo = s->serial;
            BOOL ok = DeviceIoControl(s->bus, NX_IOCTL_DS4_REQUEST_NOTIFICATION,
                                      &req, sizeof(req), &req, sizeof(req), &bytes, &ov);
            if (!ok && GetLastError() == ERROR_IO_PENDING) {
                while (s->running.load(std::memory_order_relaxed)) {
                    DWORD w = WaitForSingleObject(ev, 200);
                    if (w == WAIT_OBJECT_0) {
                        ok = GetOverlappedResult(s->bus, &ov, &bytes, FALSE);
                        break;
                    }
                }
                if (!s->running.load(std::memory_order_relaxed)) {
                    CancelIoEx(s->bus, &ov);
                    break;
                }
            }
            if (ok) {
                s->rumble_low.store(req.Report.LargeMotor, std::memory_order_relaxed);
                s->rumble_high.store(req.Report.SmallMotor, std::memory_order_relaxed);
                s->rumble_dirty.store(true, std::memory_order_release);
            } else {
                Sleep(25);
            }
        }
    }
    CloseHandle(ev);
}

} // namespace

extern "C" {

int32_t nxgb_vigem_probe_driver(char* info_buf, int32_t buf_len) {
    std::wstring dev_path;
    HANDLE h = open_vigem_bus_handle(&dev_path);
    if (h == INVALID_HANDLE_VALUE) {
        if (info_buf && buf_len > 0) {
            std::snprintf(info_buf, static_cast<size_t>(buf_len),
                          "ViGEmBus driver not detected (install drivers/vigembus/ViGEmBus_1.22.0_x64_x86_arm64.exe)");
        }
        return 0;
    }
    CloseHandle(h);
    if (info_buf && buf_len > 0) {
        std::snprintf(info_buf, static_cast<size_t>(buf_len),
                      "ViGEmBus kernel driver active (protocol v1)");
    }
    return 1;
}

void* nxgb_vigem_open(int32_t target_kind, int32_t* out_error) {
    if (out_error) *out_error = 0;

    HANDLE bus = open_vigem_bus_handle(nullptr);
    if (bus == INVALID_HANDLE_VALUE) {
        if (out_error) *out_error = static_cast<int32_t>(GetLastError());
        return nullptr;
    }

    auto* session = new VigemSession();
    session->bus = bus;
    session->target_kind = (target_kind == NXGB_TARGET_DS4) ? NXGB_TARGET_DS4 : NXGB_TARGET_XBOX360;

    bool plugged = false;
    for (ULONG serial = 1; serial <= 8; ++serial) {
        VigemPluginTarget plugin{};
        plugin.Size = sizeof(plugin);
        plugin.SerialNo = serial;
        plugin.TargetType = (session->target_kind == NXGB_TARGET_DS4) ? VigemDualShock4Wired : VigemXbox360Wired;
        if (ioctl_sync_overlapped(bus, NX_IOCTL_VIGEM_PLUGIN_TARGET, &plugin, sizeof(plugin), nullptr, 0)) {
            session->serial = serial;
            plugged = true;
            break;
        }
    }

    if (!plugged) {
        if (out_error) *out_error = static_cast<int32_t>(GetLastError());
        CloseHandle(bus);
        delete session;
        return nullptr;
    }

    VigemWaitDeviceReady wait_req{sizeof(VigemWaitDeviceReady), session->serial};
    ioctl_sync_overlapped(bus, NX_IOCTL_VIGEM_WAIT_DEVICE_READY, &wait_req, sizeof(wait_req), nullptr, 0, 4000);

    // Submit an initial neutral report so Windows XInput PnP immediately completes slot assignment
    if (session->target_kind == NXGB_TARGET_XBOX360) {
        VigemXusbSubmitReport init_rep{};
        init_rep.Size = sizeof(init_rep);
        init_rep.SerialNo = session->serial;
        ioctl_sync_overlapped(bus, NX_IOCTL_XUSB_SUBMIT_REPORT, &init_rep, sizeof(init_rep), nullptr, 0, 500);

        VigemXusbGetUserIndex idx_req{sizeof(VigemXusbGetUserIndex), session->serial, 0xFFFFFFFFu};
        if (ioctl_sync_overlapped(bus, NX_IOCTL_XUSB_GET_USER_INDEX, &idx_req, sizeof(idx_req), &idx_req, sizeof(idx_req))) {
            session->user_index.store(idx_req.UserIndex, std::memory_order_relaxed);
        }
    }

    session->running.store(true, std::memory_order_release);
    session->notif_thread = std::thread(rumble_worker, session);
    return session;
}

int32_t nxgb_vigem_submit_xbox360(void* handle, const NxgbXbox360Report* report) {
    if (!handle || !report) return -1;
    auto* s = static_cast<VigemSession*>(handle);
    if (s->target_kind != NXGB_TARGET_XBOX360) return -2;

    VigemXusbSubmitReport req{};
    req.Size = sizeof(req);
    req.SerialNo = s->serial;
    req.Report = *report;

    std::lock_guard<std::mutex> lock(s->io_mutex);
    return ioctl_sync_overlapped(s->bus, NX_IOCTL_XUSB_SUBMIT_REPORT, &req, sizeof(req), nullptr, 0, 250) ? 0 : -3;
}

int32_t nxgb_vigem_submit_ds4(void* handle, const NxgbDs4Report* report) {
    if (!handle || !report) return -1;
    auto* s = static_cast<VigemSession*>(handle);
    if (s->target_kind != NXGB_TARGET_DS4) return -2;

    VigemDs4SubmitReport req{};
    req.Size = sizeof(req);
    req.SerialNo = s->serial;
    req.Report = *report;

    std::lock_guard<std::mutex> lock(s->io_mutex);
    return ioctl_sync_overlapped(s->bus, NX_IOCTL_DS4_SUBMIT_REPORT, &req, sizeof(req), nullptr, 0, 250) ? 0 : -3;
}

int32_t nxgb_vigem_poll_rumble(void* handle, uint8_t* low_freq, uint8_t* high_freq) {
    if (!handle || !low_freq || !high_freq) return 0;
    auto* s = static_cast<VigemSession*>(handle);
    if (!s->rumble_dirty.exchange(false, std::memory_order_acquire)) {
        return 0;
    }
    *low_freq = s->rumble_low.load(std::memory_order_relaxed);
    *high_freq = s->rumble_high.load(std::memory_order_relaxed);
    return 1;
}

uint32_t nxgb_vigem_get_user_index(void* handle) {
    if (!handle) return 0xFFFFFFFFu;
    auto* s = static_cast<VigemSession*>(handle);
    uint32_t cached = s->user_index.load(std::memory_order_relaxed);
    if (cached >= 4 && s->target_kind == NXGB_TARGET_XBOX360) {
        VigemXusbGetUserIndex idx_req{sizeof(VigemXusbGetUserIndex), s->serial, 0xFFFFFFFFu};
        std::lock_guard<std::mutex> lock(s->io_mutex);
        if (ioctl_sync_overlapped(s->bus, NX_IOCTL_XUSB_GET_USER_INDEX, &idx_req, sizeof(idx_req), &idx_req, sizeof(idx_req), 200)) {
            if (idx_req.UserIndex < 4) {
                s->user_index.store(idx_req.UserIndex, std::memory_order_relaxed);
                return idx_req.UserIndex;
            }
        }
    }
    return cached;
}

void nxgb_vigem_close(void* handle) {
    if (!handle) return;
    auto* s = static_cast<VigemSession*>(handle);
    s->running.store(false, std::memory_order_release);

    // Send neutral state before unplugging so no game observes stuck inputs
    if (s->target_kind == NXGB_TARGET_XBOX360) {
        NxgbXbox360Report neutral{};
        nxgb_vigem_submit_xbox360(s, &neutral);
    } else {
        NxgbDs4Report neutral{};
        neutral.thumb_lx = 128;
        neutral.thumb_ly = 128;
        neutral.thumb_rx = 128;
        neutral.thumb_ry = 128;
        neutral.buttons = 0x0008;
        nxgb_vigem_submit_ds4(s, &neutral);
    }

    if (s->bus != INVALID_HANDLE_VALUE) {
        CancelIoEx(s->bus, nullptr);
        VigemUnplugTarget unplug{sizeof(VigemUnplugTarget), s->serial};
        ioctl_sync_overlapped(s->bus, NX_IOCTL_VIGEM_UNPLUG_TARGET, &unplug, sizeof(unplug), nullptr, 0, 1000);
    }

    if (s->notif_thread.joinable()) {
        s->notif_thread.join();
    }

    if (s->bus != INVALID_HANDLE_VALUE) {
        CloseHandle(s->bus);
    }
    delete s;
}

} // extern "C"
