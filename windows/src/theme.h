#pragma once
#include <windows.h>
#include <gdiplus.h>

namespace nexus_ui {

inline Gdiplus::Color col_bg()       { return Gdiplus::Color(255, 11, 14, 20); }
inline Gdiplus::Color col_surface()  { return Gdiplus::Color(255, 19, 24, 35); }
inline Gdiplus::Color col_card()     { return Gdiplus::Color(255, 25, 32, 46); }
inline Gdiplus::Color col_border()   { return Gdiplus::Color(255, 42, 54, 76); }
inline Gdiplus::Color col_cyan()     { return Gdiplus::Color(255, 0, 229, 255); }
inline Gdiplus::Color col_amber()    { return Gdiplus::Color(255, 255, 159, 28); }
inline Gdiplus::Color col_green()    { return Gdiplus::Color(255, 0, 230, 118); }
inline Gdiplus::Color col_red()      { return Gdiplus::Color(255, 255, 59, 92); }
inline Gdiplus::Color col_text()     { return Gdiplus::Color(255, 236, 242, 250); }
inline Gdiplus::Color col_muted()    { return Gdiplus::Color(255, 142, 158, 184); }

inline void fill_round_rect(Gdiplus::Graphics& g, Gdiplus::Brush& br, float x, float y, float w, float h, float r) {
    Gdiplus::GraphicsPath path;
    float d = r * 2.0f;
    path.AddArc(x, y, d, d, 180.0f, 90.0f);
    path.AddArc(x + w - d, y, d, d, 270.0f, 90.0f);
    path.AddArc(x + w - d, y + h - d, d, d, 0.0f, 90.0f);
    path.AddArc(x, y + h - d, d, d, 90.0f, 90.0f);
    path.CloseFigure();
    g.FillPath(&br, &path);
}

inline void stroke_round_rect(Gdiplus::Graphics& g, Gdiplus::Pen& pen, float x, float y, float w, float h, float r) {
    Gdiplus::GraphicsPath path;
    float d = r * 2.0f;
    path.AddArc(x, y, d, d, 180.0f, 90.0f);
    path.AddArc(x + w - d, y, d, d, 270.0f, 90.0f);
    path.AddArc(x + w - d, y + h - d, d, d, 0.0f, 90.0f);
    path.AddArc(x, y + h - d, d, d, 90.0f, 90.0f);
    path.CloseFigure();
    g.DrawPath(&pen, &path);
}

} // namespace nexus_ui
