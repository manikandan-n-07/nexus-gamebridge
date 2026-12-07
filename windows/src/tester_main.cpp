#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <windows.h>
#include <dwmapi.h>
#include <gdiplus.h>

#include <algorithm>
#include <cstdio>
#include <cwchar>
#include <string>

#include "nexus_win_native.h"
#include "theme.h"

namespace {

NxgbXbox360Report g_slots[4]{};
bool g_active[4]{};
NxgbGamepadDeviceInfo g_hid_list[12]{};
int32_t g_hid_count = 0;
char g_vigem_info[256] = {};
int32_t g_vigem_ok = 0;

void draw_txt(Gdiplus::Graphics& g, const std::wstring& t, float x, float y, float w, float h, Gdiplus::Color c, float sz = 10.5f, bool bold = false) {
    Gdiplus::FontFamily fam(L"Segoe UI");
    Gdiplus::Font font(&fam, sz, bold ? Gdiplus::FontStyleBold : Gdiplus::FontStyleRegular, Gdiplus::UnitPoint);
    Gdiplus::SolidBrush br(c);
    Gdiplus::StringFormat fmt;
    fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    Gdiplus::RectF rc(x, y, w, h);
    g.DrawString(t.c_str(), -1, &font, rc, &fmt, &br);
}

void paint_tester_wnd(HWND hwnd) {
    PAINTSTRUCT ps;
    HDC hdc = BeginPaint(hwnd, &ps);
    RECT rc{};
    GetClientRect(hwnd, &rc);
    int iw = (std::max)(1, static_cast<int>(rc.right - rc.left));
    int ih = (std::max)(1, static_cast<int>(rc.bottom - rc.top));

    HDC mem = CreateCompatibleDC(hdc);
    HBITMAP bmp = CreateCompatibleBitmap(hdc, iw, ih);
    HGDIOBJ old = SelectObject(mem, bmp);

    {
        Gdiplus::Graphics g(mem);
        g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
        Gdiplus::SolidBrush bg(nexus_ui::col_bg());
        g.FillRectangle(&bg, 0, 0, iw, ih);

        draw_txt(g, L"NEXUS REAL-TIME WINDOWS XINPUT & HID CONTROLLER TESTER", 20.0f, 12.0f, 700.0f, 30.0f, nexus_ui::col_cyan(), 13.0f, true);

        wchar_t vig[320] = {};
        MultiByteToWideChar(CP_UTF8, 0, g_vigem_info, -1, vig, 319);
        draw_txt(g, std::wstring(L"Driver: ") + vig, 20.0f, 44.0f, 760.0f, 22.0f, g_vigem_ok ? nexus_ui::col_green() : nexus_ui::col_amber(), 9.5f);

        float y = 78.0f;
        for (int s = 0; s < 4; ++s) {
            Gdiplus::SolidBrush card(nexus_ui::col_card());
            Gdiplus::Pen border(g_active[s] ? nexus_ui::col_green() : nexus_ui::col_border(), 1.3f);
            nexus_ui::fill_round_rect(g, card, 20.0f, y, static_cast<float>(iw - 40), 76.0f, 8.0f);
            nexus_ui::stroke_round_rect(g, border, 20.0f, y, static_cast<float>(iw - 40), 76.0f, 8.0f);

            wchar_t hdr[256];
            if (g_active[s]) {
                std::swprintf(hdr, 256,
                              L"XInput Slot %d [CONNECTED]   Buttons: 0x%04X   LX: %d   LY: %d   RX: %d   RY: %d   LT: %u   RT: %u",
                              s, g_slots[s].buttons, g_slots[s].thumb_lx, g_slots[s].thumb_ly,
                              g_slots[s].thumb_rx, g_slots[s].thumb_ry,
                              g_slots[s].left_trigger, g_slots[s].right_trigger);
            } else {
                std::swprintf(hdr, 256, L"XInput Slot %d [Empty]", s);
            }
            draw_txt(g, hdr, 36.0f, y + 10.0f, static_cast<float>(iw - 72), 26.0f, g_active[s] ? nexus_ui::col_text() : nexus_ui::col_muted(), 10.0f, g_active[s]);

            // Visual stick & trigger mini-bars
            float lx_norm = (static_cast<float>(g_slots[s].thumb_lx) + 32768.0f) / 65535.0f;
            float rt_norm = static_cast<float>(g_slots[s].right_trigger) / 255.0f;
            Gdiplus::SolidBrush bar_bg(nexus_ui::col_bg());
            Gdiplus::SolidBrush bar_c(nexus_ui::col_cyan());
            Gdiplus::SolidBrush bar_g(nexus_ui::col_green());
            g.FillRectangle(&bar_bg, 36.0f, y + 44.0f, 240.0f, 14.0f);
            g.FillRectangle(&bar_c, 36.0f + lx_norm * 228.0f, y + 42.0f, 12.0f, 18.0f);
            g.FillRectangle(&bar_bg, 300.0f, y + 44.0f, 240.0f, 14.0f);
            g.FillRectangle(&bar_g, 300.0f, y + 44.0f, rt_norm * 240.0f, 14.0f);

            y += 86.0f;
        }

        wchar_t hid_hdr[64];
        std::swprintf(hid_hdr, 64, L"Enumerated HID RawInput Gamepads (%d):", g_hid_count);
        draw_txt(g, hid_hdr, 20.0f, y + 4.0f, 400.0f, 22.0f, nexus_ui::col_cyan(), 10.0f, true);
        y += 28.0f;
        for (int i = 0; i < g_hid_count && i < 5; ++i) {
            wchar_t dev_name[160] = {};
            MultiByteToWideChar(CP_UTF8, 0, g_hid_list[i].name, -1, dev_name, 159);
            wchar_t row[220];
            std::swprintf(row, 220, L"  VID_%04X PID_%04X : %s", g_hid_list[i].vendor_id, g_hid_list[i].product_id, dev_name);
            draw_txt(g, row, 24.0f, y, static_cast<float>(iw - 48), 20.0f, nexus_ui::col_muted(), 8.8f);
            y += 20.0f;
        }
    }

    BitBlt(hdc, 0, 0, iw, ih, mem, 0, 0, SRCCOPY);
    SelectObject(mem, old);
    DeleteObject(bmp);
    DeleteDC(mem);
    EndPaint(hwnd, &ps);
}

LRESULT CALLBACK tester_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    switch (msg) {
        case WM_ERASEBKGND:
            return 1;
        case WM_PAINT:
            paint_tester_wnd(hwnd);
            return 0;
        case WM_TIMER:
            for (uint32_t i = 0; i < 4; ++i) {
                g_active[i] = (nxgb_xinput_read_state(i, &g_slots[i]) == 1);
            }
            g_hid_count = nxgb_enumerate_gamepads(g_hid_list, 12);
            g_vigem_ok = nxgb_vigem_probe_driver(g_vigem_info, sizeof(g_vigem_info));
            InvalidateRect(hwnd, nullptr, FALSE);
            return 0;
        case WM_DESTROY:
            KillTimer(hwnd, 1);
            PostQuitMessage(0);
            return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

} // namespace

int WINAPI wWinMain(HINSTANCE hInst, HINSTANCE, PWSTR, int nCmdShow) {
    Gdiplus::GdiplusStartupInput gdi_in{};
    ULONG_PTR token = 0;
    Gdiplus::GdiplusStartup(&token, &gdi_in, nullptr);

    g_vigem_ok = nxgb_vigem_probe_driver(g_vigem_info, sizeof(g_vigem_info));
    g_hid_count = nxgb_enumerate_gamepads(g_hid_list, 12);

    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = tester_proc;
    wc.hInstance = hInst;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
    wc.lpszClassName = L"NexusControllerTesterWnd";
    RegisterClassExW(&wc);

    HWND hwnd = CreateWindowExW(
        0, wc.lpszClassName, L"NEXUS Virtual Controller Tester (XInput + HID)",
        WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT, 840, 580,
        nullptr, nullptr, hInst, nullptr
    );
    BOOL dark = TRUE;
    DwmSetWindowAttribute(hwnd, 20, &dark, sizeof(dark));

    ShowWindow(hwnd, nCmdShow);
    UpdateWindow(hwnd);
    SetTimer(hwnd, 1, 16, nullptr); // 60 Hz real-time monitor

    MSG msg{};
    while (GetMessageW(&msg, nullptr, 0, 0)) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }

    Gdiplus::GdiplusShutdown(token);
    return 0;
}
