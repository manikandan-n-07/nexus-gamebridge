#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <windows.h>
#include <dwmapi.h>
#include <shellapi.h>
#include <gdiplus.h>

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#include "nexus_engine_capi.h"
#include "theme.h"

static_assert(offsetof(NxgbUiState, packets_rx) == 3536, "Rust/C++ ABI offset check");

namespace {

constexpr UINT WM_TRAY_ICON = WM_APP + 1;
constexpr UINT ID_TRAY_SHOW = 1001;
constexpr UINT ID_TRAY_EXIT = 1002;
constexpr UINT_PTR TIMER_UI_REFRESH = 1;

struct ClickZone {
    Gdiplus::RectF rect;
    int id;
    std::string payload;
};

enum ActionId {
    ACT_TAB_DASHBOARD = 1,
    ACT_TAB_TESTER,
    ACT_TAB_PROFILES,
    ACT_TAB_LOGS,
    ACT_TOGGLE_ENGINE,
    ACT_INSTALL_VIGEM,
    ACT_REGEN_PIN,
    ACT_TOGGLE_ENC,
    ACT_TOGGLE_STARTUP,
    ACT_TEST_PULSE,
    ACT_TEST_RESET,
    ACT_SELECT_PROFILE,
    ACT_STEER_RANGE_DEC,
    ACT_STEER_RANGE_INC,
    ACT_STEER_SENS_DEC,
    ACT_STEER_SENS_INC,
    ACT_DEADZONE_DEC,
    ACT_DEADZONE_INC,
    ACT_TOGGLE_TARGET_DS4,
    ACT_TOGGLE_RUMBLE,
    ACT_REFRESH_HW,
};

struct AppState {
    void* engine = nullptr;
    NxgbUiState ui{};
    NxgbXbox360Report hw_xinput{};
    bool hw_xinput_active = false;
    int active_tab = 0;
    int pulse_counter = 0;
    std::vector<ClickZone> zones;
    std::wstring exe_path;
    std::wstring vigem_installer_path;
    bool startup_enabled = false;
    bool tray_added = false;
    HWND hwnd = nullptr;
};

AppState g_app;

std::wstring utf8_w(const char* s) {
    if (!s || !s[0]) return L"";
    int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, nullptr, 0);
    if (n <= 0) return L"";
    std::wstring out(static_cast<size_t>(n), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s, -1, out.data(), n);
    if (!out.empty() && out.back() == L'\0') out.pop_back();
    return out;
}

std::string wide_utf8(const std::wstring& w) {
    if (w.empty()) return {};
    int n = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, nullptr, 0, nullptr, nullptr);
    if (n <= 0) return {};
    std::string out(static_cast<size_t>(n), '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, out.data(), n, nullptr, nullptr);
    if (!out.empty() && out.back() == '\0') out.pop_back();
    return out;
}

std::wstring locate_vigem_installer(const std::wstring& exe_path) {
    size_t slash = exe_path.find_last_of(L"\\/");
    std::wstring dir = (slash == std::wstring::npos) ? L"." : exe_path.substr(0, slash);
    std::wstring candidates[] = {
        dir + L"\\drivers\\vigembus\\ViGEmBus_1.22.0_x64_x86_arm64.exe",
        dir + L"\\..\\..\\drivers\\vigembus\\ViGEmBus_1.22.0_x64_x86_arm64.exe",
        dir + L"\\..\\..\\..\\drivers\\vigembus\\ViGEmBus_1.22.0_x64_x86_arm64.exe",
    };
    for (const auto& c : candidates) {
        if (GetFileAttributesW(c.c_str()) != INVALID_FILE_ATTRIBUTES) {
            return c;
        }
    }
    return candidates[0];
}

void add_zone(float x, float y, float w, float h, int id, const std::string& payload = "") {
    g_app.zones.push_back(ClickZone{Gdiplus::RectF(x, y, w, h), id, payload});
}

void draw_text(
    Gdiplus::Graphics& g,
    const std::wstring& text,
    float x,
    float y,
    float w,
    float h,
    Gdiplus::Color col,
    float size = 12.0f,
    bool bold = false,
    Gdiplus::StringAlignment align = Gdiplus::StringAlignmentNear
) {
    Gdiplus::FontFamily fam(L"Segoe UI");
    Gdiplus::Font font(&fam, size, bold ? Gdiplus::FontStyleBold : Gdiplus::FontStyleRegular, Gdiplus::UnitPoint);
    Gdiplus::SolidBrush br(col);
    Gdiplus::StringFormat fmt;
    fmt.SetAlignment(align);
    fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    fmt.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);
    Gdiplus::RectF rc(x, y, w, h);
    g.DrawString(text.c_str(), -1, &font, rc, &fmt, &br);
}

void draw_button(
    Gdiplus::Graphics& g,
    float x,
    float y,
    float w,
    float h,
    const std::wstring& label,
    Gdiplus::Color bg,
    Gdiplus::Color border,
    Gdiplus::Color fg,
    int action_id,
    const std::string& payload = ""
) {
    Gdiplus::SolidBrush br(bg);
    Gdiplus::Pen pen(border, 1.3f);
    nexus_ui::fill_round_rect(g, br, x, y, w, h, 8.0f);
    nexus_ui::stroke_round_rect(g, pen, x, y, w, h, 8.0f);
    draw_text(g, label, x + 6.0f, y, w - 12.0f, h, fg, 10.5f, true, Gdiplus::StringAlignmentCenter);
    add_zone(x, y, w, h, action_id, payload);
}

void draw_card(Gdiplus::Graphics& g, float x, float y, float w, float h, const std::wstring& title) {
    Gdiplus::SolidBrush br(nexus_ui::col_card());
    Gdiplus::Pen pen(nexus_ui::col_border(), 1.2f);
    nexus_ui::fill_round_rect(g, br, x, y, w, h, 10.0f);
    nexus_ui::stroke_round_rect(g, pen, x, y, w, h, 10.0f);
    draw_text(g, title, x + 16.0f, y + 8.0f, w - 32.0f, 24.0f, nexus_ui::col_cyan(), 11.0f, true);
}

void draw_stick_widget(Gdiplus::Graphics& g, float cx, float cy, float radius, int16_t sx, int16_t sy, const std::wstring& label) {
    Gdiplus::SolidBrush bg(Gdiplus::Color(255, 14, 18, 28));
    Gdiplus::Pen ring(nexus_ui::col_border(), 1.5f);
    Gdiplus::Pen cross(Gdiplus::Color(90, 142, 158, 184), 1.0f);
    g.FillEllipse(&bg, cx - radius, cy - radius, radius * 2.0f, radius * 2.0f);
    g.DrawEllipse(&ring, cx - radius, cy - radius, radius * 2.0f, radius * 2.0f);
    g.DrawLine(&cross, cx - radius, cy, cx + radius, cy);
    g.DrawLine(&cross, cx, cy - radius, cx, cy + radius);

    float nx = static_cast<float>(sx) / 32768.0f;
    float ny = static_cast<float>(sy) / 32768.0f;
    float px = cx + nx * (radius - 10.0f);
    float py = cy - ny * (radius - 10.0f);

    Gdiplus::Pen vec_pen(nexus_ui::col_cyan(), 2.0f);
    g.DrawLine(&vec_pen, cx, cy, px, py);
    Gdiplus::SolidBrush dot(nexus_ui::col_cyan());
    g.FillEllipse(&dot, px - 8.0f, py - 8.0f, 16.0f, 16.0f);

    wchar_t buf[64];
    std::swprintf(buf, 64, L"%s (%d, %d)", label.c_str(), sx, sy);
    draw_text(g, buf, cx - radius - 10.0f, cy + radius + 4.0f, radius * 2.0f + 20.0f, 22.0f, nexus_ui::col_muted(), 9.5f, false, Gdiplus::StringAlignmentCenter);
}

void draw_wheel_dial(Gdiplus::Graphics& g, float cx, float cy, float radius, int16_t raw_wheel, int8_t gear, float range_deg) {
    Gdiplus::SolidBrush bg(Gdiplus::Color(255, 14, 18, 28));
    Gdiplus::Pen rim(nexus_ui::col_amber(), 3.0f);
    g.FillEllipse(&bg, cx - radius, cy - radius, radius * 2.0f, radius * 2.0f);
    g.DrawEllipse(&rim, cx - radius, cy - radius, radius * 2.0f, radius * 2.0f);

    float norm = static_cast<float>(raw_wheel) / 32768.0f;
    float angle_deg = norm * (range_deg * 0.5f);
    float rad = (angle_deg - 90.0f) * 3.14159265f / 180.0f;
    float px = cx + std::cos(rad) * (radius - 8.0f);
    float py = cy + std::sin(rad) * (radius - 8.0f);
    Gdiplus::Pen needle(nexus_ui::col_cyan(), 3.0f);
    g.DrawLine(&needle, cx, cy, px, py);

    wchar_t gbuf[32];
    if (gear < 0) std::swprintf(gbuf, 32, L"R  |  %.0f°", angle_deg);
    else if (gear == 0) std::swprintf(gbuf, 32, L"N  |  %.0f°", angle_deg);
    else std::swprintf(gbuf, 32, L"G%d | %.0f°", gear, angle_deg);
    draw_text(g, gbuf, cx - radius, cy + radius + 4.0f, radius * 2.0f, 22.0f, nexus_ui::col_amber(), 10.0f, true, Gdiplus::StringAlignmentCenter);
}

void paint_dashboard(Gdiplus::Graphics& g, float w, float h) {
    const auto& ui = g_app.ui;
    float col1_w = (w - 60.0f) * 0.55f;
    float col2_x = 24.0f + col1_w + 16.0f;
    float col2_w = w - col2_x - 24.0f;

    // Connection & Engine Control Card
    draw_card(g, 24.0f, 84.0f, col1_w, 220.0f, L"CONNECTION & CONTROLLER ENGINE");
    Gdiplus::Color status_col = (ui.transport_id > 0) ? nexus_ui::col_green()
                              : (ui.engine_running ? nexus_ui::col_amber() : nexus_ui::col_red());
    const wchar_t* tr_name = L"Disconnected";
    if (ui.transport_id == 1) tr_name = L"Wi-Fi UDP (Low-Latency)";
    else if (ui.transport_id == 2) tr_name = L"USB Wired (ADB Tunnel)";
    else if (ui.transport_id == 3) tr_name = L"Bluetooth Classic (RFCOMM)";

    wchar_t line1[256];
    std::swprintf(line1, 256, L"Engine: %s   |   Mode: %s",
                  ui.engine_running ? L"RUNNING" : L"STOPPED", tr_name);
    draw_text(g, line1, 40.0f, 118.0f, col1_w - 32.0f, 24.0f, status_col, 12.0f, true);

    draw_text(g, L"Device: " + utf8_w(ui.connected_device), 40.0f, 146.0f, col1_w - 32.0f, 22.0f, nexus_ui::col_text(), 10.5f);
    draw_text(g, L"Active Profile: " + utf8_w(ui.active_profile_name), 40.0f, 170.0f, col1_w - 32.0f, 22.0f, nexus_ui::col_muted(), 10.0f);

    wchar_t metrics[256];
    std::swprintf(metrics, 256,
                  L"RTT: %.2f ms (p95 %.2f ms)   |   Jitter: %.2f ms   |   Loss: %.2f%%   |   Rate: %.0f Hz   |   Quality: %d%%",
                  ui.latency_ms, ui.p95_ms, ui.jitter_ms, ui.loss_pct, ui.rate_hz, ui.quality_score);
    draw_text(g, metrics, 40.0f, 198.0f, col1_w - 32.0f, 24.0f, nexus_ui::col_cyan(), 9.5f, true);

    wchar_t sys_line[128];
    std::swprintf(sys_line, 128, L"Host Footprint: %.1f MB RAM   |   %.1f%% CPU   |   RX Frames: %llu (Dropped: %llu)",
                  ui.ram_mb, ui.cpu_pct, static_cast<unsigned long long>(ui.packets_rx),
                  static_cast<unsigned long long>(ui.packets_corrupt));
    draw_text(g, sys_line, 40.0f, 224.0f, col1_w - 32.0f, 22.0f, nexus_ui::col_muted(), 9.0f);

    draw_button(
        g, 40.0f, 254.0f, 180.0f, 36.0f,
        ui.engine_running ? L"STOP ENGINE" : L"START ENGINE",
        ui.engine_running ? Gdiplus::Color(255, 80, 22, 34) : Gdiplus::Color(255, 12, 74, 52),
        ui.engine_running ? nexus_ui::col_red() : nexus_ui::col_green(),
        nexus_ui::col_text(),
        ACT_TOGGLE_ENGINE
    );
    draw_button(
        g, 232.0f, 254.0f, 170.0f, 36.0f,
        g_app.startup_enabled ? L"Startup: ON" : L"Startup: OFF",
        nexus_ui::col_surface(),
        nexus_ui::col_border(),
        nexus_ui::col_text(),
        ACT_TOGGLE_STARTUP
    );
    draw_button(
        g, 414.0f, 254.0f, 120.0f, 36.0f,
        L"Refresh HW",
        nexus_ui::col_surface(),
        nexus_ui::col_border(),
        nexus_ui::col_cyan(),
        ACT_REFRESH_HW
    );

    // Virtual Driver & Transports Card
    draw_card(g, 24.0f, 318.0f, col1_w, h - 342.0f, L"VIRTUAL DRIVER & OFFLINE TRANSPORTS");
    Gdiplus::Color vcol = ui.vigem_active ? nexus_ui::col_green() : (ui.vigem_installed ? nexus_ui::col_amber() : nexus_ui::col_red());
    wchar_t vbuf[256];
    std::swprintf(vbuf, 256, L"ViGEmBus: %s (Slot: %d)", utf8_w(ui.vigem_msg).c_str(), ui.vigem_slot);
    draw_text(g, vbuf, 40.0f, 354.0f, col1_w - 32.0f, 22.0f, vcol, 10.0f, true);
    draw_text(g, L"Wheel Driver Probe: " + utf8_w(ui.vjoy_info), 40.0f, 378.0f, col1_w - 32.0f, 22.0f, nexus_ui::col_muted(), 9.0f);

    if (!ui.vigem_installed) {
        draw_button(
            g, 40.0f, 408.0f, 260.0f, 34.0f,
            L"Install ViGEmBus Driver (UAC Prompt)",
            Gdiplus::Color(255, 68, 42, 12),
            nexus_ui::col_amber(),
            nexus_ui::col_text(),
            ACT_INSTALL_VIGEM
        );
    }

    float ty = ui.vigem_installed ? 412.0f : 454.0f;
    draw_text(g, L"Local IPv4 Adapters: " + utf8_w(ui.all_ips), 40.0f, ty, col1_w - 32.0f, 24.0f, nexus_ui::col_text(), 9.5f);
    wchar_t usb_buf[192];
    std::swprintf(usb_buf, 192, L"USB ADB Tunnel: %s (Serial: %s)  |  Port 48722",
                  ui.adb_available ? L"adb.exe ready" : L"adb.exe not found (USB tethering OK)",
                  utf8_w(ui.adb_serial).c_str());
    draw_text(g, usb_buf, 40.0f, ty + 28.0f, col1_w - 32.0f, 22.0f, nexus_ui::col_cyan(), 9.5f);

    wchar_t bt_buf[192];
    std::swprintf(bt_buf, 192, L"Bluetooth Radio: %s  |  RFCOMM Ch: %d",
                  utf8_w(ui.bt_name).c_str(), ui.bt_channel);
    draw_text(g, bt_buf, 40.0f, ty + 54.0f, col1_w - 32.0f, 22.0f, ui.bt_available ? nexus_ui::col_green() : nexus_ui::col_muted(), 9.5f);

    // Offline Pairing & QR Card (Right column)
    draw_card(g, col2_x, 84.0f, col2_w, h - 108.0f, L"OFFLINE PAIRING & SECURITY (CHACHA20)");
    draw_text(g, L"Primary IP: " + utf8_w(ui.primary_ip) + L" : 48720", col2_x + 16.0f, 118.0f, col2_w - 32.0f, 22.0f, nexus_ui::col_text(), 10.5f, true);

    wchar_t pin_str[64];
    std::swprintf(pin_str, 64, L"PAIR PIN:  %s", utf8_w(ui.pairing_pin).c_str());
    draw_text(g, pin_str, col2_x + 16.0f, 148.0f, col2_w - 32.0f, 34.0f, nexus_ui::col_cyan(), 18.0f, true);

    // Draw QR Matrix
    if (ui.qr_width > 0 && ui.qr_width <= 49) {
        float qr_box = (std::min)(col2_w - 64.0f, 210.0f);
        float qx = col2_x + (col2_w - qr_box) * 0.5f;
        float qy = 192.0f;
        Gdiplus::SolidBrush white_br(Gdiplus::Color(255, 245, 248, 255));
        Gdiplus::SolidBrush black_br(Gdiplus::Color(255, 11, 14, 20));
        g.FillRectangle(&white_br, qx - 8.0f, qy - 8.0f, qr_box + 16.0f, qr_box + 16.0f);
        float cell = qr_box / static_cast<float>(ui.qr_width);
        for (int r = 0; r < ui.qr_width; ++r) {
            for (int c = 0; c < ui.qr_width; ++c) {
                if (ui.qr_bits[r * ui.qr_width + c]) {
                    g.FillRectangle(&black_br, qx + c * cell, qy + r * cell, cell + 0.4f, cell + 0.4f);
                }
            }
        }
    }

    draw_button(g, col2_x + 18.0f, 430.0f, col2_w - 36.0f, 34.0f, L"Regenerate PIN & QR", nexus_ui::col_surface(), nexus_ui::col_cyan(), nexus_ui::col_text(), ACT_REGEN_PIN);
    draw_button(
        g, col2_x + 18.0f, 474.0f, col2_w - 36.0f, 34.0f,
        ui.require_encryption ? L"Encryption: ChaCha20-Poly1305 ON" : L"Encryption: CRC32C Plaintext",
        nexus_ui::col_surface(),
        ui.require_encryption ? nexus_ui::col_green() : nexus_ui::col_amber(),
        nexus_ui::col_text(),
        ACT_TOGGLE_ENC
    );
}

void paint_tester(Gdiplus::Graphics& g, float w, float h) {
    const auto& x = g_app.ui.xbox_report;
    draw_card(g, 24.0f, 84.0f, w - 48.0f, h - 108.0f, L"REAL-TIME VIRTUAL CONTROLLER & AXIS TESTER");

    draw_stick_widget(g, 130.0f, 210.0f, 70.0f, x.thumb_lx, x.thumb_ly, L"Left Stick");
    draw_stick_widget(g, 320.0f, 210.0f, 70.0f, x.thumb_rx, x.thumb_ry, L"Right Stick");
    draw_wheel_dial(g, 520.0f, 210.0f, 70.0f, g_app.ui.raw_wheel, g_app.ui.raw_gear, g_app.ui.steering_range_deg);

    // Triggers & Clutch bars
    auto draw_bar = [&](float bx, const wchar_t* lbl, uint16_t val, uint16_t maxv, Gdiplus::Color col) {
        Gdiplus::SolidBrush bg(Gdiplus::Color(255, 14, 18, 28));
        Gdiplus::SolidBrush fill(col);
        Gdiplus::Pen border(nexus_ui::col_border(), 1.2f);
        g.FillRectangle(&bg, bx, 140.0f, 34.0f, 140.0f);
        float frac = maxv > 0 ? static_cast<float>(val) / static_cast<float>(maxv) : 0.0f;
        float fh = frac * 140.0f;
        g.FillRectangle(&fill, bx, 280.0f - fh, 34.0f, fh);
        g.DrawRectangle(&border, bx, 140.0f, 34.0f, 140.0f);
        wchar_t t[32];
        std::swprintf(t, 32, L"%s\n%u", lbl, val);
        draw_text(g, t, bx - 10.0f, 285.0f, 54.0f, 34.0f, nexus_ui::col_muted(), 8.5f, false, Gdiplus::StringAlignmentCenter);
    };
    draw_bar(650.0f, L"LT/Brk", x.left_trigger, 255, nexus_ui::col_red());
    draw_bar(710.0f, L"RT/Thr", x.right_trigger, 255, nexus_ui::col_green());
    draw_bar(770.0f, L"Clutch", g_app.ui.raw_clutch, 65535, nexus_ui::col_amber());

    // Buttons matrix
    struct BtnVis { const wchar_t* name; uint16_t mask; };
    BtnVis btns[] = {
        {L"A / Cross", 0x1000}, {L"B / Circle", 0x2000}, {L"X / Square", 0x4000}, {L"Y / Tri", 0x8000},
        {L"LB / L1", 0x0100},   {L"RB / R1", 0x0200},   {L"LS / L3", 0x0040},   {L"RS / R3", 0x0080},
        {L"Start", 0x0010},     {L"Back", 0x0020},      {L"Guide", 0x0400},     {L"D-Up", 0x0001},
        {L"D-Down", 0x0002},    {L"D-Left", 0x0004},    {L"D-Right", 0x0008},
    };
    float bx0 = 56.0f, by0 = 342.0f;
    for (int i = 0; i < 15; ++i) {
        int row = i / 5, col = i % 5;
        float bx = bx0 + col * 158.0f;
        float by = by0 + row * 44.0f;
        bool active = (x.buttons & btns[i].mask) != 0;
        Gdiplus::SolidBrush br(active ? nexus_ui::col_cyan() : nexus_ui::col_surface());
        Gdiplus::Pen pen(active ? nexus_ui::col_cyan() : nexus_ui::col_border(), 1.2f);
        nexus_ui::fill_round_rect(g, br, bx, by, 146.0f, 34.0f, 6.0f);
        nexus_ui::stroke_round_rect(g, pen, bx, by, 146.0f, 34.0f, 6.0f);
        draw_text(g, btns[i].name, bx, by, 146.0f, 34.0f,
                  active ? nexus_ui::col_bg() : nexus_ui::col_text(), 9.5f, true, Gdiplus::StringAlignmentCenter);
    }

    // XInput real OS verification readout
    wchar_t xstat[256];
    if (g_app.hw_xinput_active) {
        std::swprintf(xstat, 256, L"OS XInput Slot 0 LIVE: Buttons=0x%04X LX=%d LY=%d LT=%u RT=%u",
                      g_app.hw_xinput.buttons, g_app.hw_xinput.thumb_lx, g_app.hw_xinput.thumb_ly,
                      g_app.hw_xinput.left_trigger, g_app.hw_xinput.right_trigger);
    } else {
        std::swprintf(xstat, 256, L"OS XInput Slot 0: Not active (start engine with ViGEmBus installed to expose hardware XInput)");
    }
    draw_text(g, xstat, 56.0f, 486.0f, w - 112.0f, 24.0f,
              g_app.hw_xinput_active ? nexus_ui::col_green() : nexus_ui::col_amber(), 10.0f, true);

    draw_button(g, 56.0f, 520.0f, 190.0f, 34.0f, L"Inject Test Signal Pulse", nexus_ui::col_surface(), nexus_ui::col_cyan(), nexus_ui::col_text(), ACT_TEST_PULSE);
    draw_button(g, 260.0f, 520.0f, 160.0f, 34.0f, L"Neutralize Outputs", nexus_ui::col_surface(), nexus_ui::col_red(), nexus_ui::col_text(), ACT_TEST_RESET);
}

void paint_profiles(Gdiplus::Graphics& g, float w, float h) {
    draw_card(g, 24.0f, 84.0f, (w - 64.0f) * 0.48f, h - 108.0f, L"CONTROLLER & GAME PROFILES");
    int count = nxgb_engine_get_profile_count(g_app.engine);
    float py = 122.0f;
    for (int i = 0; i < count && i < 8; ++i) {
        char id[64] = {}, name[64] = {}, game[64] = {};
        if (nxgb_engine_get_profile_info(g_app.engine, i, id, 64, name, 64, game, 64)) {
            bool is_sel = (std::strcmp(id, g_app.ui.active_profile_id) == 0);
            draw_button(
                g, 40.0f, py, (w - 64.0f) * 0.48f - 32.0f, 40.0f,
                utf8_w(name) + L"  [" + utf8_w(game) + L"]",
                is_sel ? Gdiplus::Color(255, 16, 48, 64) : nexus_ui::col_surface(),
                is_sel ? nexus_ui::col_cyan() : nexus_ui::col_border(),
                nexus_ui::col_text(),
                ACT_SELECT_PROFILE,
                id
            );
            py += 48.0f;
        }
    }

    float rx = 24.0f + (w - 64.0f) * 0.48f + 16.0f;
    float rw = w - rx - 24.0f;
    draw_card(g, rx, 84.0f, rw, h - 108.0f, L"CALIBRATION & VIRTUAL TARGET");

    wchar_t tbuf[128];
    std::swprintf(tbuf, 128, L"Steering Range: %.0f°", g_app.ui.steering_range_deg);
    draw_text(g, tbuf, rx + 16.0f, 130.0f, 220.0f, 28.0f, nexus_ui::col_text(), 10.5f, true);
    draw_button(g, rx + 240.0f, 128.0f, 54.0f, 30.0f, L"-90°", nexus_ui::col_surface(), nexus_ui::col_border(), nexus_ui::col_text(), ACT_STEER_RANGE_DEC);
    draw_button(g, rx + 302.0f, 128.0f, 54.0f, 30.0f, L"+90°", nexus_ui::col_surface(), nexus_ui::col_border(), nexus_ui::col_text(), ACT_STEER_RANGE_INC);

    std::swprintf(tbuf, 128, L"Steering Sensitivity: %.2fx", g_app.ui.steering_sens);
    draw_text(g, tbuf, rx + 16.0f, 174.0f, 220.0f, 28.0f, nexus_ui::col_text(), 10.5f, true);
    draw_button(g, rx + 240.0f, 172.0f, 54.0f, 30.0f, L"-0.1", nexus_ui::col_surface(), nexus_ui::col_border(), nexus_ui::col_text(), ACT_STEER_SENS_DEC);
    draw_button(g, rx + 302.0f, 172.0f, 54.0f, 30.0f, L"+0.1", nexus_ui::col_surface(), nexus_ui::col_border(), nexus_ui::col_text(), ACT_STEER_SENS_INC);

    std::swprintf(tbuf, 128, L"Stick Deadzone: %.2f", g_app.ui.left_deadzone);
    draw_text(g, tbuf, rx + 16.0f, 218.0f, 220.0f, 28.0f, nexus_ui::col_text(), 10.5f, true);
    draw_button(g, rx + 240.0f, 216.0f, 54.0f, 30.0f, L"-0.02", nexus_ui::col_surface(), nexus_ui::col_border(), nexus_ui::col_text(), ACT_DEADZONE_DEC);
    draw_button(g, rx + 302.0f, 216.0f, 54.0f, 30.0f, L"+0.02", nexus_ui::col_surface(), nexus_ui::col_border(), nexus_ui::col_text(), ACT_DEADZONE_INC);

    draw_button(
        g, rx + 16.0f, 266.0f, rw - 32.0f, 34.0f,
        g_app.ui.target_kind == 1 ? L"Virtual Device: Sony DualShock 4 (DirectInput)" : L"Virtual Device: Microsoft Xbox 360 (XInput)",
        nexus_ui::col_surface(), nexus_ui::col_cyan(), nexus_ui::col_text(), ACT_TOGGLE_TARGET_DS4
    );
    draw_button(
        g, rx + 16.0f, 310.0f, rw - 32.0f, 34.0f,
        g_app.ui.rumble_enabled ? L"Vibration / Rumble Feedback: ENABLED" : L"Vibration / Rumble Feedback: MUTED",
        nexus_ui::col_surface(), nexus_ui::col_border(), nexus_ui::col_text(), ACT_TOGGLE_RUMBLE
    );
    draw_text(
        g,
        L"Game Compatibility Notes:\n"
        L"• ETS2 / ATS: Select XInput Gamepad, Steering=Joy X, Throttle=RT, Brake=LT.\n"
        L"• Forza Horizon: Set in-game deadzone inside=0, outside=100.\n"
        L"• Bus Sim / Asphalt / Steam: Plug-and-play XInput or DualShock 4.",
        rx + 16.0f, 360.0f, rw - 32.0f, 140.0f, nexus_ui::col_muted(), 9.2f
    );
}

void paint_logs(Gdiplus::Graphics& g, float w, float h) {
    draw_card(g, 24.0f, 84.0f, w - 48.0f, h - 108.0f, L"DIAGNOSTIC EVENT LOGS");
    float ly = 120.0f;
    for (int i = 0; i < g_app.ui.log_count && i < 16; ++i) {
        draw_text(g, utf8_w(g_app.ui.logs[i]), 40.0f, ly, w - 80.0f, 22.0f, nexus_ui::col_text(), 9.5f);
        ly += 24.0f;
    }
}

void paint_window(HWND hwnd) {
    PAINTSTRUCT ps;
    HDC hdc = BeginPaint(hwnd, &ps);
    RECT rc{};
    GetClientRect(hwnd, &rc);
    int iw = (std::max)(1, static_cast<int>(rc.right - rc.left));
    int ih = (std::max)(1, static_cast<int>(rc.bottom - rc.top));

    HDC mem_dc = CreateCompatibleDC(hdc);
    HBITMAP bmp = CreateCompatibleBitmap(hdc, iw, ih);
    HGDIOBJ old_bmp = SelectObject(mem_dc, bmp);

    {
        Gdiplus::Graphics g(mem_dc);
        g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
        g.SetTextRenderingHint(Gdiplus::TextRenderingHintClearTypeGridFit);

        g_app.zones.clear();

        Gdiplus::SolidBrush bg(nexus_ui::col_bg());
        g.FillRectangle(&bg, 0, 0, iw, ih);

        // Header bar
        Gdiplus::SolidBrush hdr(nexus_ui::col_surface());
        g.FillRectangle(&hdr, 0.0f, 0.0f, static_cast<float>(iw), 68.0f);
        draw_text(g, L"NEXUS GAMEBRIDGE", 24.0f, 10.0f, 250.0f, 28.0f, nexus_ui::col_cyan(), 14.0f, true);
        draw_text(g, L"Low-Latency Offline Android-to-Windows Controller Bridge", 24.0f, 38.0f, 340.0f, 20.0f, nexus_ui::col_muted(), 8.8f);

        const wchar_t* tabs[] = {L"Dashboard", L"Controller Tester", L"Profiles & Mapping", L"Diagnostics"};
        int tab_ids[] = {ACT_TAB_DASHBOARD, ACT_TAB_TESTER, ACT_TAB_PROFILES, ACT_TAB_LOGS};
        float tx = 380.0f;
        for (int i = 0; i < 4; ++i) {
            bool active = (g_app.active_tab == i);
            draw_button(
                g, tx, 16.0f, 134.0f, 36.0f, tabs[i],
                active ? Gdiplus::Color(255, 14, 48, 66) : nexus_ui::col_card(),
                active ? nexus_ui::col_cyan() : nexus_ui::col_border(),
                active ? nexus_ui::col_cyan() : nexus_ui::col_text(),
                tab_ids[i]
            );
            tx += 144.0f;
        }

        float fw = static_cast<float>(iw);
        float fh = static_cast<float>(ih);
        if (g_app.active_tab == 0) paint_dashboard(g, fw, fh);
        else if (g_app.active_tab == 1) paint_tester(g, fw, fh);
        else if (g_app.active_tab == 2) paint_profiles(g, fw, fh);
        else paint_logs(g, fw, fh);
    }

    BitBlt(hdc, 0, 0, iw, ih, mem_dc, 0, 0, SRCCOPY);
    SelectObject(mem_dc, old_bmp);
    DeleteObject(bmp);
    DeleteDC(mem_dc);
    EndPaint(hwnd, &ps);
}

void handle_click(float x, float y) {
    for (const auto& z : g_app.zones) {
        if (!z.rect.Contains(x, y)) continue;
        switch (z.id) {
            case ACT_TAB_DASHBOARD: g_app.active_tab = 0; break;
            case ACT_TAB_TESTER: g_app.active_tab = 1; break;
            case ACT_TAB_PROFILES: g_app.active_tab = 2; break;
            case ACT_TAB_LOGS: g_app.active_tab = 3; break;
            case ACT_TOGGLE_ENGINE:
                if (g_app.ui.engine_running) nxgb_engine_stop(g_app.engine);
                else nxgb_engine_start(g_app.engine);
                break;
            case ACT_INSTALL_VIGEM: {
                std::string p = wide_utf8(g_app.vigem_installer_path);
                nxgb_launch_elevated_installer(p.c_str(), "");
                nxgb_engine_refresh(g_app.engine);
                break;
            }
            case ACT_REGEN_PIN:
                nxgb_engine_regenerate_pin(g_app.engine);
                break;
            case ACT_TOGGLE_ENC:
                nxgb_engine_set_encryption(g_app.engine, g_app.ui.require_encryption ? 0 : 1);
                break;
            case ACT_TOGGLE_STARTUP: {
                std::string exe = wide_utf8(g_app.exe_path);
                nxgb_set_windows_startup(g_app.startup_enabled ? 0 : 1, exe.c_str());
                g_app.startup_enabled = (nxgb_is_windows_startup_enabled() == 1);
                break;
            }
            case ACT_REFRESH_HW:
                nxgb_engine_refresh(g_app.engine);
                break;
            case ACT_TEST_PULSE:
                g_app.pulse_counter = (g_app.pulse_counter + 1) % 4;
                nxgb_engine_inject_test(
                    g_app.engine,
                    (1u << 0) | (1u << 9),
                    18000, -12000, 10000, 5000, 32768, 58000,
                    g_app.pulse_counter % 2 == 0 ? 16000 : -16000,
                    3, static_cast<uint8_t>(g_app.ui.active_mode)
                );
                break;
            case ACT_TEST_RESET:
                nxgb_engine_inject_test(g_app.engine, 0, 0, 0, 0, 0, 0, 0, 0, 0, static_cast<uint8_t>(g_app.ui.active_mode));
                break;
            case ACT_SELECT_PROFILE:
                nxgb_engine_set_profile(g_app.engine, z.payload.c_str());
                break;
            case ACT_STEER_RANGE_DEC:
                nxgb_engine_update_active_tuning(g_app.engine, g_app.ui.steering_range_deg - 90.0f, g_app.ui.steering_sens, g_app.ui.left_deadzone, g_app.ui.target_kind, g_app.ui.rumble_enabled);
                break;
            case ACT_STEER_RANGE_INC:
                nxgb_engine_update_active_tuning(g_app.engine, g_app.ui.steering_range_deg + 90.0f, g_app.ui.steering_sens, g_app.ui.left_deadzone, g_app.ui.target_kind, g_app.ui.rumble_enabled);
                break;
            case ACT_STEER_SENS_DEC:
                nxgb_engine_update_active_tuning(g_app.engine, g_app.ui.steering_range_deg, g_app.ui.steering_sens - 0.1f, g_app.ui.left_deadzone, g_app.ui.target_kind, g_app.ui.rumble_enabled);
                break;
            case ACT_STEER_SENS_INC:
                nxgb_engine_update_active_tuning(g_app.engine, g_app.ui.steering_range_deg, g_app.ui.steering_sens + 0.1f, g_app.ui.left_deadzone, g_app.ui.target_kind, g_app.ui.rumble_enabled);
                break;
            case ACT_DEADZONE_DEC:
                nxgb_engine_update_active_tuning(g_app.engine, g_app.ui.steering_range_deg, g_app.ui.steering_sens, g_app.ui.left_deadzone - 0.02f, g_app.ui.target_kind, g_app.ui.rumble_enabled);
                break;
            case ACT_DEADZONE_INC:
                nxgb_engine_update_active_tuning(g_app.engine, g_app.ui.steering_range_deg, g_app.ui.steering_sens, g_app.ui.left_deadzone + 0.02f, g_app.ui.target_kind, g_app.ui.rumble_enabled);
                break;
            case ACT_TOGGLE_TARGET_DS4:
                nxgb_engine_update_active_tuning(g_app.engine, g_app.ui.steering_range_deg, g_app.ui.steering_sens, g_app.ui.left_deadzone, g_app.ui.target_kind == 0 ? 1 : 0, g_app.ui.rumble_enabled);
                break;
            case ACT_TOGGLE_RUMBLE:
                nxgb_engine_update_active_tuning(g_app.engine, g_app.ui.steering_range_deg, g_app.ui.steering_sens, g_app.ui.left_deadzone, g_app.ui.target_kind, g_app.ui.rumble_enabled ? 0 : 1);
                break;
        }
        nxgb_engine_get_state(g_app.engine, &g_app.ui);
        InvalidateRect(g_app.hwnd, nullptr, FALSE);
        break;
    }
}

void update_tray_icon(HWND hwnd, bool add) {
    NOTIFYICONDATAW nid{};
    nid.cbSize = sizeof(nid);
    nid.hWnd = hwnd;
    nid.uID = 1;
    if (add) {
        nid.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
        nid.uCallbackMessage = WM_TRAY_ICON;
        nid.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
        std::wcsncpy(nid.szTip, L"NEXUS GAMEBRIDGE", 64);
        Shell_NotifyIconW(NIM_ADD, &nid);
        g_app.tray_added = true;
    } else if (g_app.tray_added) {
        Shell_NotifyIconW(NIM_DELETE, &nid);
        g_app.tray_added = false;
    }
}

LRESULT CALLBACK wnd_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    switch (msg) {
        case WM_ERASEBKGND:
            return 1;
        case WM_PAINT:
            paint_window(hwnd);
            return 0;
        case WM_TIMER:
            if (wp == TIMER_UI_REFRESH && g_app.engine) {
                nxgb_engine_get_state(g_app.engine, &g_app.ui);
                g_app.hw_xinput_active = (nxgb_xinput_read_state(0, &g_app.hw_xinput) == 1);
                InvalidateRect(hwnd, nullptr, FALSE);
            }
            return 0;
        case WM_LBUTTONDOWN:
            handle_click(static_cast<float>(LOWORD(lp)), static_cast<float>(HIWORD(lp)));
            return 0;
        case WM_SIZE:
            if (wp == SIZE_MINIMIZED) {
                update_tray_icon(hwnd, true);
                ShowWindow(hwnd, SW_HIDE);
            }
            return 0;
        case WM_TRAY_ICON:
            if (lp == WM_LBUTTONDBLCLK) {
                ShowWindow(hwnd, SW_SHOW);
                ShowWindow(hwnd, SW_RESTORE);
                SetForegroundWindow(hwnd);
            } else if (lp == WM_RBUTTONUP) {
                POINT pt;
                GetCursorPos(&pt);
                HMENU menu = CreatePopupMenu();
                AppendMenuW(menu, MF_STRING, ID_TRAY_SHOW, L"Open NEXUS GAMEBRIDGE");
                AppendMenuW(menu, MF_STRING, ID_TRAY_EXIT, L"Exit");
                SetForegroundWindow(hwnd);
                UINT cmd = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_NONOTIFY, pt.x, pt.y, 0, hwnd, nullptr);
                DestroyMenu(menu);
                if (cmd == ID_TRAY_SHOW) {
                    ShowWindow(hwnd, SW_SHOW);
                    ShowWindow(hwnd, SW_RESTORE);
                } else if (cmd == ID_TRAY_EXIT) {
                    DestroyWindow(hwnd);
                }
            }
            return 0;
        case WM_DESTROY:
            KillTimer(hwnd, TIMER_UI_REFRESH);
            update_tray_icon(hwnd, false);
            if (g_app.engine) {
                nxgb_engine_destroy(g_app.engine);
                g_app.engine = nullptr;
            }
            PostQuitMessage(0);
            return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

} // namespace

int WINAPI wWinMain(HINSTANCE hInst, HINSTANCE, PWSTR cmdLine, int nCmdShow) {
    Gdiplus::GdiplusStartupInput gdi_in{};
    ULONG_PTR gdi_token = 0;
    Gdiplus::GdiplusStartup(&gdi_token, &gdi_in, nullptr);

    wchar_t exe_buf[MAX_PATH] = {};
    GetModuleFileNameW(nullptr, exe_buf, MAX_PATH);
    g_app.exe_path = exe_buf;
    g_app.vigem_installer_path = locate_vigem_installer(g_app.exe_path);
    g_app.startup_enabled = (nxgb_is_windows_startup_enabled() == 1);

    g_app.engine = nxgb_engine_create(nullptr);
    nxgb_engine_start(g_app.engine);
    nxgb_engine_get_state(g_app.engine, &g_app.ui);

    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = wnd_proc;
    wc.hInstance = hInst;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
    wc.lpszClassName = L"NexusGameBridgeMainWnd";
    RegisterClassExW(&wc);

    HWND hwnd = CreateWindowExW(
        0,
        wc.lpszClassName,
        L"NEXUS GAMEBRIDGE — Universal Virtual Controller Host",
        WS_OVERLAPPEDWINDOW,
        CW_USEDEFAULT, CW_USEDEFAULT, 1020, 660,
        nullptr, nullptr, hInst, nullptr
    );
    g_app.hwnd = hwnd;

    BOOL dark = TRUE;
    DwmSetWindowAttribute(hwnd, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &dark, sizeof(dark));

    bool start_min = (cmdLine && std::wcsstr(cmdLine, L"--minimized") != nullptr);
    ShowWindow(hwnd, start_min ? SW_MINIMIZE : nCmdShow);
    UpdateWindow(hwnd);
    SetTimer(hwnd, TIMER_UI_REFRESH, 33, nullptr); // ~30 Hz lightweight UI redraw

    MSG msg{};
    while (GetMessageW(&msg, nullptr, 0, 0)) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }

    Gdiplus::GdiplusShutdown(gdi_token);
    return 0;
}
