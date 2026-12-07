#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <iphlpapi.h>
#include <psapi.h>
#include <shellapi.h>
#include <tlhelp32.h>

#include <cctype>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#include "nexus_win_native.h"

#ifndef CREATE_WAITABLE_TIMER_HIGH_RESOLUTION
#define CREATE_WAITABLE_TIMER_HIGH_RESOLUTION 0x00000002
#endif

namespace {

constexpr wchar_t STARTUP_REG_PATH[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t STARTUP_VALUE_NAME[] = L"NexusGameBridge";

std::wstring utf8_to_wide(const char* src) {
    if (!src || !src[0]) return {};
    int needed = MultiByteToWideChar(CP_UTF8, 0, src, -1, nullptr, 0);
    if (needed <= 0) return {};
    std::wstring out(static_cast<size_t>(needed), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, src, -1, out.data(), needed);
    if (!out.empty() && out.back() == L'\0') out.pop_back();
    return out;
}

uint64_t filetime_to_u64(const FILETIME& ft) {
    return (static_cast<uint64_t>(ft.dwHighDateTime) << 32) | ft.dwLowDateTime;
}

std::mutex g_cpu_mutex;
uint64_t g_prev_sys_time = 0;
uint64_t g_prev_proc_time = 0;

bool contains_case_insensitive(const char* haystack, const char* needle) {
    if (!haystack || !needle) return false;
    std::string h(haystack), n(needle);
    for (char& c : h) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    for (char& c : n) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return h.find(n) != std::string::npos;
}

} // namespace

extern "C" {

int32_t nxgb_get_process_telemetry(NxgbProcessTelemetry* out_stats) {
    if (!out_stats) return -1;
    std::memset(out_stats, 0, sizeof(*out_stats));

    PROCESS_MEMORY_COUNTERS_EX pmc{};
    pmc.cb = sizeof(pmc);
    if (GetProcessMemoryInfo(GetCurrentProcess(), reinterpret_cast<PROCESS_MEMORY_COUNTERS*>(&pmc), sizeof(pmc))) {
        out_stats->working_set_mb = static_cast<double>(pmc.WorkingSetSize) / (1024.0 * 1024.0);
        out_stats->private_mb = static_cast<double>(pmc.PrivateUsage) / (1024.0 * 1024.0);
    }

    FILETIME ft_idle{}, ft_kernel{}, ft_user{};
    FILETIME p_create{}, p_exit{}, p_kernel{}, p_user{};
    if (GetSystemTimes(&ft_idle, &ft_kernel, &ft_user) &&
        GetProcessTimes(GetCurrentProcess(), &p_create, &p_exit, &p_kernel, &p_user)) {
        uint64_t sys_total = filetime_to_u64(ft_kernel) + filetime_to_u64(ft_user);
        uint64_t proc_total = filetime_to_u64(p_kernel) + filetime_to_u64(p_user);

        std::lock_guard<std::mutex> lock(g_cpu_mutex);
        if (g_prev_sys_time > 0 && sys_total > g_prev_sys_time) {
            uint64_t sys_delta = sys_total - g_prev_sys_time;
            uint64_t proc_delta = proc_total - g_prev_proc_time;
            out_stats->cpu_percent = (static_cast<double>(proc_delta) / static_cast<double>(sys_delta)) * 100.0;
        }
        g_prev_sys_time = sys_total;
        g_prev_proc_time = proc_total;
    }

    DWORD pid = GetCurrentProcessId();
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
    if (snap != INVALID_HANDLE_VALUE) {
        THREADENTRY32 te{};
        te.dwSize = sizeof(te);
        uint32_t threads = 0;
        if (Thread32First(snap, &te)) {
            do {
                if (te.th32OwnerProcessID == pid) ++threads;
            } while (Thread32Next(snap, &te));
        }
        out_stats->thread_count = threads;
        CloseHandle(snap);
    }

    return 0;
}

int32_t nxgb_get_local_ipv4_adapters(NxgbNetAdapterInfo* out_list, int32_t max_items) {
    if (!out_list || max_items <= 0) return 0;

    ULONG buf_len = 16384;
    std::vector<uint8_t> buf(buf_len);
    DWORD ret = GetAdaptersAddresses(
        AF_INET,
        GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER,
        nullptr,
        reinterpret_cast<PIP_ADAPTER_ADDRESSES>(buf.data()),
        &buf_len
    );
    if (ret == ERROR_BUFFER_OVERFLOW) {
        buf.resize(buf_len);
        ret = GetAdaptersAddresses(
            AF_INET,
            GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER,
            nullptr,
            reinterpret_cast<PIP_ADAPTER_ADDRESSES>(buf.data()),
            &buf_len
        );
    }
    if (ret != NO_ERROR) return 0;

    int32_t count = 0;
    for (auto* aa = reinterpret_cast<PIP_ADAPTER_ADDRESSES>(buf.data()); aa && count < max_items; aa = aa->Next) {
        if (aa->OperStatus != IfOperStatusUp || aa->IfType == IF_TYPE_SOFTWARE_LOOPBACK) continue;

        for (auto* ua = aa->FirstUnicastAddress; ua && count < max_items; ua = ua->Next) {
            if (!ua->Address.lpSockaddr || ua->Address.lpSockaddr->sa_family != AF_INET) continue;
            auto* sin = reinterpret_cast<sockaddr_in*>(ua->Address.lpSockaddr);

            NxgbNetAdapterInfo& item = out_list[count];
            std::memset(&item, 0, sizeof(item));
            inet_ntop(AF_INET, &sin->sin_addr, item.ipv4, sizeof(item.ipv4));

            if (std::strncmp(item.ipv4, "127.", 4) == 0 || std::strncmp(item.ipv4, "169.254.", 8) == 0) {
                continue;
            }

            char desc_utf8[128] = {};
            WideCharToMultiByte(CP_UTF8, 0, aa->Description, -1, desc_utf8, sizeof(desc_utf8) - 1, nullptr, nullptr);
            WideCharToMultiByte(CP_UTF8, 0, aa->FriendlyName, -1, item.name, sizeof(item.name) - 1, nullptr, nullptr);

            item.is_wifi = (aa->IfType == IF_TYPE_IEEE80211) ? 1 : 0;
            item.is_usb_tethering = (
                contains_case_insensitive(desc_utf8, "rndis") ||
                contains_case_insensitive(desc_utf8, "usb") ||
                contains_case_insensitive(item.name, "usb")
            ) ? 1 : 0;

            ++count;
        }
    }
    return count;
}

int32_t nxgb_set_windows_startup(int32_t enable, const char* exe_path_utf8) {
    HKEY key = nullptr;
    LONG res = RegCreateKeyExW(
        HKEY_CURRENT_USER,
        STARTUP_REG_PATH,
        0,
        nullptr,
        REG_OPTION_NON_VOLATILE,
        KEY_SET_VALUE | KEY_QUERY_VALUE,
        nullptr,
        &key,
        nullptr
    );
    if (res != ERROR_SUCCESS) return -1;

    if (enable) {
        std::wstring path = utf8_to_wide(exe_path_utf8);
        if (path.empty()) {
            RegCloseKey(key);
            return -2;
        }
        std::wstring quoted = L"\"" + path + L"\" --minimized";
        res = RegSetValueExW(
            key,
            STARTUP_VALUE_NAME,
            0,
            REG_SZ,
            reinterpret_cast<const BYTE*>(quoted.c_str()),
            static_cast<DWORD>((quoted.size() + 1) * sizeof(wchar_t))
        );
    } else {
        res = RegDeleteValueW(key, STARTUP_VALUE_NAME);
        if (res == ERROR_FILE_NOT_FOUND) res = ERROR_SUCCESS;
    }

    RegCloseKey(key);
    return (res == ERROR_SUCCESS) ? 0 : -3;
}

int32_t nxgb_is_windows_startup_enabled(void) {
    HKEY key = nullptr;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, STARTUP_REG_PATH, 0, KEY_QUERY_VALUE, &key) != ERROR_SUCCESS) {
        return 0;
    }
    DWORD type = 0;
    DWORD size = 0;
    LONG res = RegQueryValueExW(key, STARTUP_VALUE_NAME, nullptr, &type, nullptr, &size);
    RegCloseKey(key);
    return (res == ERROR_SUCCESS && type == REG_SZ && size > 0) ? 1 : 0;
}

int32_t nxgb_launch_elevated_installer(const char* installer_path_utf8, const char* args_utf8) {
    std::wstring path = utf8_to_wide(installer_path_utf8);
    if (path.empty()) return -1;
    std::wstring args = utf8_to_wide(args_utf8);

    SHELLEXECUTEINFOW sei{};
    sei.cbSize = sizeof(sei);
    sei.fMask = SEE_MASK_NOCLOSEPROCESS;
    sei.lpVerb = L"runas"; // Explicit Windows UAC prompt for driver installation
    sei.lpFile = path.c_str();
    sei.lpParameters = args.empty() ? nullptr : args.c_str();
    sei.nShow = SW_SHOWNORMAL;

    if (!ShellExecuteExW(&sei)) {
        return -2;
    }
    if (sei.hProcess) {
        WaitForSingleObject(sei.hProcess, 60000);
        DWORD code = 0;
        GetExitCodeProcess(sei.hProcess, &code);
        CloseHandle(sei.hProcess);
        return static_cast<int32_t>(code);
    }
    return 0;
}

void nxgb_precise_sleep_us(uint32_t microseconds) {
    if (microseconds == 0) return;
    thread_local HANDLE timer = CreateWaitableTimerExW(
        nullptr,
        nullptr,
        CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,
        TIMER_ALL_ACCESS
    );
    if (!timer) {
        Sleep(microseconds >= 1000 ? microseconds / 1000 : 1);
        return;
    }
    LARGE_INTEGER due{};
    due.QuadPart = -static_cast<LONGLONG>(microseconds) * 10LL; // 100-ns units, relative
    if (SetWaitableTimer(timer, &due, 0, nullptr, nullptr, FALSE)) {
        WaitForSingleObject(timer, INFINITE);
    } else {
        Sleep(1);
    }
}

} // extern "C"
