// What puts the shelf on the screen on Windows, and tells it of keys and the mouse.
//
// The shelf speaks to a compositor in the messages of Wayland. Here a part of the same program is one to it, for the messages that
// `stage.blood` and `clip.blood` use: each window is one of Windows, each part of it a visual of DirectComposition that the
// system's own compositor moves, crops, scales and fades. So the shelf is the same on both systems, and so are its tests.
//
// All of it runs on one thread, which owns the windows. The shelf's own thread is at the other end of a pair (`yobu_pair`).
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#define UNICODE
#include <stdio.h>
#include <winsock2.h>
#include <windows.h>
#include <windowsx.h>
#include <shellscalingapi.h>
#include <imm.h>
#include <dwmapi.h>
#include <d3d11.h>
#include <dxgi.h>
#include <dcomp.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

typedef unsigned int u32;
typedef unsigned char u8;

extern "C" {
int yobu_pair(int *ends);
int yobu_shut(int fd);
int yobu_twin(int fd);
long long yobu_send(int fd, const char *b, unsigned long long n);
long long yobu_recv(int fd, char *b, unsigned long long n, int now);
void *yobu_room_at(void);
void *yobu_icon(int little);
}

template <class T> static void drop(T *&p) { if (p) { p->Release(); p = nullptr; } }
template <class T> static T *fresh() { T *p = (T *)calloc(1, sizeof(T)); if (!p) abort(); return p; }

// ---------------------------------------------------------------------------------------------------------------- objects

enum Kind { NONE, DISPLAY, REGISTRY, COMPOSITOR, SUBCOMPOSITOR, SHM, POOL, BUFFER, SURFACE, SUBSURFACE, REGION, LAYERS, LAYER, VIEWER, VIEW, FADER, FADE, SCALING, SCALER, SHAPES, SHAPE, GRABS, GRAB, SEAT, POINTER, KEYBOARD, OUTPUT, BASES, BASE, TOP, IMES, IME, DEVICES, DEVICE, SOURCE, OFFER, LEAVERS, LEFT };

struct Surface;
struct Buffer { u32 id; int at, w, h, stride; Surface *on; };
/// A window of Windows, for a surface that has one.
struct Win {
    HWND h; Surface *s; IDCompositionTarget *target; IDCompositionVisual2 *all; HMONITOR on; double scale;
    bool docked, shown, listens, through, resized; int want_w, want_h, anchor, margin[4], least_w, least_h, screen; u32 role, base, grab;
    int left, top;       // where its own first pixel lies in the window
    HWND before;         // who had the keyboard before it
    int asks;            // how often it still asks for the keyboard
    bool hover, tracked; u32 title;
};
struct Surface {
    u32 id; IDCompositionVisual2 *v; IDCompositionVisual3 *v3; IDCompositionSurface *px; int px_w, px_h;
    Win *win; Surface *in; int x, y;
    Buffer *next; bool attached, empties;   // what the next commit brings
    double sx, sy, sw, sh; int dw, dh; float share; bool changed;
    u32 frame; Surface *more;
};
struct Obj { Kind kind; void *p; };

static Obj *objs; static u32 objs_n;
static Obj &obj(u32 id) {
    static Obj none; if (id >= 1u << 20) { none = {}; return none; }
    if (id >= objs_n) { u32 n = objs_n ? objs_n * 2 : 1024; while (n <= id) n *= 2; objs = (Obj *)realloc(objs, n * sizeof(Obj)); if (!objs) abort(); memset(objs + objs_n, 0, (n - objs_n) * sizeof(Obj)); objs_n = n; }
    return objs[id];
}
static u32 first(Kind k) { for (u32 i = 2; i < objs_n; i++) if (objs[i].kind == k) return i; return 0; }

// ---------------------------------------------------------------------------------------------------------------- what is said to the shelf

static int line = -1;     // our end
static HANDLE tick, want;
static u32 count;         // of keys and clicks
static u8 *out; static size_t out_n, out_room;

static void put(const void *b, size_t n) { if (out_n + n > out_room) { out_room = (out_n + n) * 2; out = (u8 *)realloc(out, out_room); if (!out) abort(); } memcpy(out + out_n, b, n); out_n += n; }
static void flush() {
    size_t at = 0;
    while (at < out_n) {
        long long k = yobu_send(line, (char *)out + at, out_n - at);
        if (k == -11) { WSAPOLLFD p = { (SOCKET)line, POLLWRNORM, 0 }; WSAPoll(&p, 1, 1000); continue; }
        if (k < 0) break;
        at += (size_t)k;
    }
    out_n = 0;
}
/// One message, its words after each other.
struct Say {
    size_t at; u32 op;
    Say(u32 id, u32 o) : at(out_n), op(o) { u32 h[2] = { id, 0 }; put(h, 8); }
    Say &n(u32 v) { put(&v, 4); return *this; }
    Say &f(double v) { return n((u32)(int)lround(v * 256)); }
    Say &t(const char *s) { u32 k = (u32)strlen(s) + 1; n(k); put(s, k); static const u8 zero[4] = {}; put(zero, (4 - k % 4) % 4); return *this; }
    ~Say() { u32 w = (u32)(out_n - at) << 16 | op; memcpy(out + at + 4, &w, 4); }
};
static void give(int fd) { Say(0, 0).n((u32)fd); }
static u32 now_ms() { LARGE_INTEGER t, f; QueryPerformanceCounter(&t); QueryPerformanceFrequency(&f); return (u32)(unsigned long long)((double)t.QuadPart * 1000.0 / (double)f.QuadPart); }
static void gone(u32 id) { obj(id) = {}; if (id < 0xff000000) Say(1, 1).n(id); }

// ---------------------------------------------------------------------------------------------------------------- screens

struct Mon { HMONITOR h; u32 name; char text[32]; int w, hi, x, y; double scale; int hz; };
static Mon mons[16]; static int mons_n; static u32 names = 100;
static BOOL CALLBACK each(HMONITOR h, HDC, LPRECT, LPARAM) {
    if (mons_n == 16) return FALSE;
    MONITORINFOEXW i; i.cbSize = sizeof i; if (!GetMonitorInfoW(h, &i)) return TRUE;
    Mon &m = mons[mons_n++]; m = {}; m.h = h; m.name = names++;
    // Without the taskbar, as a bar of the desktop keeps its place on Linux.
    m.x = i.rcWork.left; m.y = i.rcWork.top; m.w = i.rcWork.right - m.x; m.hi = i.rcWork.bottom - m.y;
    // `\\\\.\\DISPLAY1`, and people see it.
    const wchar_t *d0 = wcsrchr(i.szDevice, '\\'); WideCharToMultiByte(CP_UTF8, 0, d0 ? d0 + 1 : i.szDevice, -1, m.text, sizeof m.text, 0, 0);
    UINT x = 96, y = 96; GetDpiForMonitor(h, MDT_EFFECTIVE_DPI, &x, &y); m.scale = x / 96.0;
    DEVMODEW d = {}; d.dmSize = sizeof d; m.hz = EnumDisplaySettingsW(i.szDevice, ENUM_CURRENT_SETTINGS, &d) && d.dmDisplayFrequency > 1 ? d.dmDisplayFrequency : 60;
    return TRUE;
}
static Mon *mon_of(HMONITOR h) { for (int i = 0; i < mons_n; i++) if (mons[i].h == h) return &mons[i]; return mons_n ? &mons[0] : nullptr; }
static void tell_screens(u32 registry) { for (int i = 0; i < mons_n; i++) Say(registry, 0).n(mons[i].name).t("wl_output").n(4); }
static void screens_changed() {
    u32 r = first(REGISTRY); for (int i = 0; i < mons_n; i++) if (r) Say(r, 1).n(mons[i].name);
    mons_n = 0; EnumDisplayMonitors(nullptr, nullptr, each, 0); if (r) tell_screens(r);
}

// ---------------------------------------------------------------------------------------------------------------- drawing

static ID3D11Device *d3d; static ID3D11DeviceContext *d3c; static IDCompositionDesktopDevice *comp; static bool dirty, software;
static bool start_drawing() {
    const D3D_DRIVER_TYPE kinds[] = { D3D_DRIVER_TYPE_HARDWARE, D3D_DRIVER_TYPE_WARP };
    for (D3D_DRIVER_TYPE t : kinds) {
        if (FAILED(D3D11CreateDevice(nullptr, t, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0, D3D11_SDK_VERSION, &d3d, nullptr, &d3c))) continue;
        IDXGIDevice *x = nullptr; d3d->QueryInterface(&x);
        HRESULT h = DCompositionCreateDevice2(x, __uuidof(IDCompositionDesktopDevice), (void **)&comp); drop(x);
        if (SUCCEEDED(h)) { software = t == D3D_DRIVER_TYPE_WARP; return true; }
        drop(d3c); drop(d3d);
    }
    return false;
}
static Surface *surfaces;
/// The window that a part is in.
static Win *win_of(Surface *s) { while (s && !s->win) s = s->in; return s ? s->win : nullptr; }

static void lay(Surface *s) {
    Win *w = win_of(s); if (!w || !s->px) return;
    double k = w->scale, sw = s->sw > 0 ? s->sw : s->px_w, sh = s->sh > 0 ? s->sh : s->px_h, dw = (s->dw > 0 ? s->dw : sw) * k, dh = (s->dh > 0 ? s->dh : sh) * k;
    double kx = dw / sw, ky = dh / sh, x = round(s->x * k), y = round(s->y * k);
    // As good as pixel for pixel is that.
    if (fabs(dw - sw) < 1) kx = 1;
    if (fabs(dh - sh) < 1) ky = 1;
    if (kx == 1 && ky == 1) { s->v->SetTransform((IDCompositionTransform *)nullptr); } else { D2D1_MATRIX_3X2_F m = { (float)kx, 0, 0, (float)ky, 0, 0 }; s->v->SetTransform(m); }
    double ox = x - s->sx * kx, oy = y - s->sy * ky;
    if (kx == 1) ox = round(ox);
    if (ky == 1) oy = round(oy);
    s->v->SetOffsetX((float)ox); s->v->SetOffsetY((float)oy);
    D2D1_RECT_F c = { (float)s->sx, (float)s->sy, (float)(s->sx + sw), (float)(s->sy + sh) };
    if (kx == 1) { c.left = roundf(c.left); c.right = roundf(c.right); }
    if (ky == 1) { c.top = roundf(c.top); c.bottom = roundf(c.bottom); }
    s->v->SetClip(c);
    if (s->v3) s->v3->SetOpacity(s->share);
    dirty = true;
}
static void take_picture(Surface *s, Buffer *b) {
    if (b->on == s && s->px && s->px_w == b->w && s->px_h == b->h) return;
    if (!s->px || s->px_w != b->w || s->px_h != b->h) {
        drop(s->px); if (FAILED(comp->CreateSurface(b->w, b->h, DXGI_FORMAT_B8G8R8A8_UNORM, DXGI_ALPHA_MODE_PREMULTIPLIED, &s->px))) return;
        s->px_w = b->w; s->px_h = b->h; s->v->SetContent(s->px);
    }
    ID3D11Texture2D *t = nullptr; POINT o; if (FAILED(s->px->BeginDraw(nullptr, __uuidof(ID3D11Texture2D), (void **)&t, &o))) return;
    D3D11_BOX box = { (UINT)o.x, (UINT)o.y, 0, (UINT)o.x + b->w, (UINT)o.y + b->h, 1 };
    d3c->UpdateSubresource(t, 0, &box, (u8 *)yobu_room_at() + b->at, b->stride, 0);
    t->Release(); s->px->EndDraw(); b->on = s; dirty = true;
}
static void configure(Win *w);
static void show(Win *w);
/// The bar with the title has the colour of what is under it. Windows forgets it when it is told before the window is there.
static void tint(Win *w) {
    int r = w->title >> 16 & 255, g = w->title >> 8 & 255, l = w->title & 255; COLORREF bar = RGB(r, g, l); BOOL dark = r * 3 + g * 6 + l < 1280;
    DwmSetWindowAttribute(w->h, 20 /* dark letters and buttons, or light ones */, &dark, sizeof dark); DwmSetWindowAttribute(w->h, 35 /* the bar */, &bar, sizeof bar);
}
static void paint_title(Surface *s, Buffer *b) {
    // Its ground can be a single pixel, laid out over all of it.
    Win *w = s->win; if (!w || w->docked) return;
    int i = (b->w < b->h ? b->w : b->h) - 1; if (i > 2) i = 2;
    u32 c; memcpy(&c, (u8 *)yobu_room_at() + b->at + i * b->stride + i * 4, 4);
    if (c >> 24 != 255 || c == w->title) return;
    w->title = c; if (w->shown) tint(w);
}
static void commit(Surface *s) {
    if (s->attached) {
        s->attached = false;
        if (s->next) { Buffer *b = s->next; take_picture(s, b); paint_title(s, b); Say(b->id, 0); s->changed = true; }
        else if (s->px) { s->v->SetContent(nullptr); drop(s->px); s->px_w = s->px_h = 0; dirty = true; }
        s->next = nullptr;
    }
    if (s->changed) { lay(s); s->changed = false; }
    if (s->win) { if (!s->px) { if (!s->win->shown) configure(s->win); } else show(s->win); if (s->frame) { dirty = true; SetEvent(want); } }
}

// ---------------------------------------------------------------------------------------------------------------- windows

static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM a, LPARAM b);
static double long_of(Win *w, int px) { return px / w->scale; }
/// Where a docked window lies: `x`, `y`, `w`, `h` in the shelf's own units, from the corner of its screen.
static void dock(Win *w, double *x, double *y, double *wide, double *high) {
    Mon *m = mon_of(w->on); double W = m->w / w->scale, H = m->hi / w->scale;
    *wide = w->want_w ? w->want_w : W - w->margin[1] - w->margin[3]; *high = w->want_h ? w->want_h : H - w->margin[0] - w->margin[2];
    // 1 top, 2 bottom, 4 left, 8 right
    *x = w->anchor & 4 ? w->margin[3] : W - *wide - w->margin[1]; *y = w->anchor & 1 ? w->margin[0] : H - *high - w->margin[2];
}
static void say_scale(Win *w) { for (u32 i = 2; i < objs_n; i++) if (objs[i].kind == SCALER && objs[i].p == w->s) Say(i, 0).n((u32)lround(w->scale * 120)); }
static void configure(Win *w) {
    if (w->docked) {
        Mon *m = nullptr; for (int i = 0; i < mons_n; i++) if ((int)mons[i].name == w->screen) m = &mons[i];
        if (!m) { POINT p; GetCursorPos(&p); m = mon_of(MonitorFromPoint(p, MONITOR_DEFAULTTOPRIMARY)); }
        if (!m) return;
        w->on = m->h; w->scale = m->scale;
        double x, y, wide, high; dock(w, &x, &y, &wide, &high); say_scale(w);
        Say(w->role, 0).n(++count).n((u32)lround(wide)).n((u32)lround(high));
    } else {
        RECT r; GetClientRect(w->h, &r); w->on = MonitorFromWindow(w->h, MONITOR_DEFAULTTONEAREST); w->scale = GetDpiForWindow(w->h) / 96.0; say_scale(w);
        Say(w->role, 0).n((u32)lround(long_of(w, r.right))).n((u32)lround(long_of(w, r.bottom))).n(0); Say(w->base, 0).n(++count);
    }
    for (int i = 0; i < mons_n; i++) if (mons[i].h == w->on) for (u32 k = 2; k < objs_n; k++) if (objs[k].kind == OUTPUT && (u32)(size_t)objs[k].p == mons[i].name) Say(w->s->id, 0).n(k);
}
enum { FRONT = 77 };
static void ask_front(Win *w) {
    HWND now = GetForegroundWindow(); if (now == w->h) { w->asks = 0; return; }
    if (now) w->before = now;
    // Windows gives the front only to who had the last key or click. The daemon that heard the shortcut passes that on; for the rest
    // a movement of the mouse by nothing is enough.
    if (!SetForegroundWindow(w->h) || GetForegroundWindow() != w->h) { INPUT none = {}; none.type = INPUT_MOUSE; SendInput(1, &none, sizeof none); SetForegroundWindow(w->h); }
    SetFocus(w->h);
    if (GetForegroundWindow() == w->h) w->asks = 0;
}
/// Start takes a moment to go, and gives the front to nobody until then.
static void to_front(Win *w) { w->asks = 60; ask_front(w); if (w->asks) SetTimer(w->h, FRONT, 15, nullptr); }
static void place(Win *w) {
    double x, y, wide, high; dock(w, &x, &y, &wide, &high); Mon *m = mon_of(w->on); double k = w->scale;
    int l = m->x + (int)lround(x * k), t = m->y + (int)lround(y * k), r = l + (int)lround(wide * k), b = t + (int)lround(high * k);
    // What reaches over the screen would show on the one next to it.
    int cl = l > m->x ? l : m->x, ct = t > m->y ? t : m->y, cr = r < m->x + m->w ? r : m->x + m->w, cb = b < m->y + m->hi ? b : m->y + m->hi;
    w->left = l - cl; w->top = t - ct; w->all->SetOffsetX((float)w->left); w->all->SetOffsetY((float)w->top);
    SetWindowPos(w->h, HWND_TOPMOST, cl, ct, cr - cl, cb - ct, SWP_NOACTIVATE | SWP_SHOWWINDOW);
}
static void show(Win *w) {
    if (w->shown) return;
    w->shown = true;
    if (w->docked) {
        place(w); if (w->listens) to_front(w);
    } else { ShowWindow(w->h, SW_SHOW); if (w->title) tint(w); to_front(w); }
}
static void give_back(Win *w) {
    HWND to = w->before; w->before = nullptr;
    if (GetForegroundWindow() == w->h && to && IsWindow(to)) SetForegroundWindow(to);
}
static Win *new_win(Surface *s, bool docked) {
    Win *w = fresh<Win>(); w->s = s; s->win = w; w->docked = docked; w->scale = 1;
    static ATOM kind; HINSTANCE me = GetModuleHandleW(nullptr);
    if (!kind) { WNDCLASSEXW c = { sizeof c }; c.lpfnWndProc = proc; c.hInstance = me; c.lpszClassName = L"Yobu"; c.hCursor = nullptr; c.hIcon = (HICON)yobu_icon(0); c.hIconSm = (HICON)yobu_icon(1); kind = RegisterClassExW(&c); }
    // As wide as the pages are, in the middle of the screen with the pointer. Windows would take a part of the screen, however large that is.
    RECT r = {}; POINT p; GetCursorPos(&p); Mon *m = docked ? nullptr : mon_of(MonitorFromPoint(p, MONITOR_DEFAULTTOPRIMARY));
    if (m) {
        r = { 0, 0, (LONG)(1060 * m->scale), (LONG)(720 * m->scale) }; AdjustWindowRectExForDpi(&r, WS_OVERLAPPEDWINDOW, FALSE, 0, (UINT)lround(m->scale * 96));
        LONG wide = r.right - r.left, high = r.bottom - r.top; if (wide > m->w * 9 / 10) wide = m->w * 9 / 10; if (high > m->hi * 9 / 10) high = m->hi * 9 / 10;
        r.left = m->x + (m->w - wide) / 2; r.top = m->y + (m->hi - high) / 2; r.right = r.left + wide; r.bottom = r.top + high;
    }
    w->h = CreateWindowExW(WS_EX_NOREDIRECTIONBITMAP | (docked ? WS_EX_TOPMOST | WS_EX_TOOLWINDOW : 0), L"Yobu", L"Yobu", docked ? WS_POPUP : WS_OVERLAPPEDWINDOW, r.left, r.top, r.right - r.left, r.bottom - r.top, nullptr, nullptr, me, w);
    if (!w->h) return w;
    comp->CreateTargetForHwnd(w->h, TRUE, &w->target); comp->CreateVisual(&w->all);
    // Its own drawing lies among its parts, so that one of them can go below it.
    w->all->AddVisual(s->v, TRUE, nullptr); if (w->target) w->target->SetRoot(w->all);
    ImmAssociateContextEx(w->h, nullptr, 0);
    return w;
}
static void end_win(Win *w) {
    if (!w) return;
    give_back(w);
    if (w->all) w->all->RemoveAllVisuals();
    HWND h = w->h; SetWindowLongPtrW(h, GWLP_USERDATA, 0); drop(w->target); drop(w->all); DestroyWindow(h);
    if (w->s) w->s->win = nullptr;
    free(w); dirty = true;
}

// ---------------------------------------------------------------------------------------------------------------- the mouse

static u32 hand; static HCURSOR cursor;
static void at_of(Win *w, LPARAM b, double *x, double *y) { *x = (GET_X_LPARAM(b) - w->left) / w->scale; *y = (GET_Y_LPARAM(b) - w->top) / w->scale; }
static void moved(Win *w, LPARAM b) {
    u32 p = first(POINTER); if (!p) return;
    double x, y; at_of(w, b, &x, &y);
    if (!w->hover) {
        w->hover = true; TRACKMOUSEEVENT t = { sizeof t, TME_LEAVE, w->h, 0 }; TrackMouseEvent(&t);
        Say(p, 0).n(++count).n(w->s->id).f(x).f(y);
    } else Say(p, 2).n(now_ms()).f(x).f(y);
    Say(p, 5);
}
static void clicked(Win *w, u32 button, bool down, LPARAM b) {
    moved(w, b); u32 p = first(POINTER); if (!p) return;
    if (down) SetCapture(w->h); else ReleaseCapture();
    Say(p, 3).n(++count).n(now_ms()).n(button).n(down); Say(p, 5);
}
static void wheeled(int axis, double by) { u32 p = first(POINTER); if (!p) return; Say(p, 6).n(0); Say(p, 9).n(axis).n((u32)(int)lround(by * 120)); Say(p, 4).n(now_ms()).n(axis).f(by * 15); Say(p, 5); }

// ---------------------------------------------------------------------------------------------------------------- the keyboard

/// The shelf knows keys by the names of X11. Those that write something have the number of their letter.
static u32 name_of(UINT vk, bool ext) {
    switch (vk) {
        case VK_ESCAPE: return 0xff1b; case VK_RETURN: return ext ? 0xff8d : 0xff0d; case VK_TAB: return GetKeyState(VK_SHIFT) < 0 ? 0xfe20 : 0xff09; case VK_BACK: return 0xff08; case VK_DELETE: return 0xffff;
        case VK_INSERT: return 0xff63; case VK_HOME: return 0xff50; case VK_LEFT: return 0xff51; case VK_UP: return 0xff52; case VK_RIGHT: return 0xff53; case VK_DOWN: return 0xff54; case VK_PRIOR: return 0xff55; case VK_NEXT: return 0xff56; case VK_END: return 0xff57;
        case VK_MENU: return ext ? 0xffea : 0xffe9; case VK_LMENU: return 0xffe9; case VK_RMENU: return 0xffea; case VK_SHIFT: return 0xffe1; case VK_CONTROL: return ext ? 0xffe4 : 0xffe3; case VK_LWIN: return 0xffeb; case VK_RWIN: return 0xffec; case VK_CAPITAL: return 0xffe5; case VK_APPS: return 0xff67;
    }
    return vk >= VK_F1 && vk <= VK_F24 ? 0xffbe + vk - VK_F1 : 0;
}
static u32 name_of_letter(u32 c) { return c < 0x100 ? c : 0x01000000 + c; }
enum { SHIFT = 1, CTRL = 2, ALT = 4, LOGO = 8 };
/// The key's name and letter go ahead of it, where a compositor says which other keys are held.
static void key(Win *w, UINT vk, LPARAM b, bool down) {
    u32 k = first(KEYBOARD); if (!k) return;
    bool ext = b >> 24 & 1; u32 code = (b >> 16 & 0xff) | (ext ? 0x100 : 0);
    BYTE state[256]; GetKeyboardState(state);
    bool alt_gr = state[VK_RMENU] & 0x80 && state[VK_CONTROL] & 0x80, ctrl = state[VK_CONTROL] & 0x80 && !alt_gr, alt = state[VK_MENU] & 0x80 && !alt_gr;
    u32 sym = name_of(vk, ext), letter = 0; HKL how = GetKeyboardLayout(0);
    if (!sym) {
        wchar_t t[8]; BYTE plain[256]; memcpy(plain, state, 256);
        // What the key writes without Ctrl and Alt says which it is.
        if (ctrl || alt) { plain[VK_CONTROL] = plain[VK_LCONTROL] = plain[VK_RCONTROL] = plain[VK_MENU] = plain[VK_LMENU] = plain[VK_RMENU] = 0; }
        // 4: the accent that waits for its letter goes on waiting.
        int n = ToUnicodeEx(vk, code & 0xff, plain, t, 8, down && !ctrl && !alt ? 0 : 4, how);
        if (n > 0) { u32 c = t[0]; if (n > 1 && c >= 0xd800 && c < 0xdc00) c = 0x10000 + ((c - 0xd800) << 10) + (t[1] - 0xdc00); sym = name_of_letter(c); if (down && !ctrl && !alt && c >= 32 && c != 127) letter = c; }
        else sym = n < 0 ? 0xfe50 : 0;
        // A layout without Latin letters: Ctrl+C is where it is on others.
        if (ctrl && sym > 0xff && vk >= 'A' && vk <= 'Z') sym = vk + 32;
    }
    u32 mods = (state[VK_SHIFT] & 0x80 ? SHIFT : 0) | (ctrl ? CTRL : 0) | (alt ? ALT : 0) | ((state[VK_LWIN] | state[VK_RWIN]) & 0x80 ? LOGO : 0);
    Say(k, 4).n(++count).n(mods | (u32)vk << 8).n(sym).n(letter).n(code);
    Say(k, 3).n(++count).n(now_ms()).n(code).n(down);
}
static void focus(Win *w, bool on) {
    u32 k = first(KEYBOARD); if (!k) return;
    if (on) Say(k, 1).n(++count).n(w->s->id).n(0); else Say(k, 2).n(++count).n(w->s->id);
}
static void let_go_of(Win *w) { if (w->grab) { Say(w->grab, 0); w->grab = 0; } }

/// Text that an input method, or the system's list of emoji, writes.
static u32 told; static RECT caret; static bool typing;
static char *utf8(const wchar_t *s, int n) { int k = WideCharToMultiByte(CP_UTF8, 0, s, n, 0, 0, 0, 0); char *t = (char *)malloc(k + 1); if (!t) abort(); WideCharToMultiByte(CP_UTF8, 0, s, n, t, k, 0, 0); t[k] = 0; return t; }
static void wrote(const wchar_t *done, int n, const wchar_t *half, int m) {
    u32 i = first(IME); if (!i) return;
    if (half && m) { char *t = utf8(half, m); Say(i, 2).t(t).n((u32)strlen(t)).n((u32)strlen(t)); free(t); }
    if (done && n) { char *t = utf8(done, n); Say(i, 3).t(t); free(t); }
    Say(i, 5).n(told);
}
static void place_ime(HWND h) {
    HIMC c = ImmGetContext(h); if (!c) return;
    COMPOSITIONFORM f = { CFS_POINT, { caret.left, caret.top }, {} }; ImmSetCompositionWindow(c, &f);
    CANDIDATEFORM d = { 0, CFS_EXCLUDE, { caret.left, caret.bottom }, caret }; ImmSetCandidateWindow(c, &d); ImmReleaseContext(h, c);
}

// ---------------------------------------------------------------------------------------------------------------- the clipboard

static u32 offers = 0xff000000, offer; static HWND watcher;
/// Tells the shelf whether the clipboard has text for its own fields.
static void tell_clipboard() {
    u32 d = first(DEVICE); if (!d) return;
    if (IsClipboardFormatAvailable(CF_UNICODETEXT)) { offer = offers++; if (offers == 0xffffffff) offers = 0xff000000; Say(d, 0).n(offer); Say(offer, 0).t("text/plain;charset=utf-8"); Say(d, 5).n(offer); }
    else if (offer) { offer = 0; Say(d, 5).n(0); }
}
struct Text { int to; char *s; };
static DWORD WINAPI write_out(void *p) { Text *t = (Text *)p; size_t n = strlen(t->s), at = 0; while (at < n) { long long k = yobu_send(t->to, t->s + at, n - at); if (k <= 0) break; at += (size_t)k; } yobu_shut(t->to); free(t->s); free(t); return 0; }
static void read_clipboard(int to) {
    char *s = nullptr;
    for (int i = 0; i < 10 && !s; i++) {
        if (!OpenClipboard(watcher)) { Sleep(5); continue; }
        HANDLE h = GetClipboardData(CF_UNICODETEXT); const wchar_t *w = h ? (const wchar_t *)GlobalLock(h) : nullptr;
        s = w ? utf8(w, (int)wcsnlen(w, GlobalSize(h) / 2)) : _strdup(""); if (w) GlobalUnlock(h);
        CloseClipboard();
    }
    Text *t = fresh<Text>(); t->to = to; t->s = s ? s : _strdup("");
    HANDLE h = CreateThread(nullptr, 0, write_out, t, 0, nullptr); if (h) CloseHandle(h); else write_out(t);
}
static void set_clipboard(u32 source) {
    int e[2]; if (yobu_pair(e)) return;
    give(e[1]); Say(source, 1).t("text/plain;charset=utf-8"); flush();
    char *all = nullptr; size_t n = 0, room = 0;
    for (;;) { if (n + 65536 > room) { room = room * 2 + 131072; all = (char *)realloc(all, room); if (!all) abort(); } long long k = yobu_recv(e[0], all + n, 65536, 0); if (k <= 0) break; n += (size_t)k; }
    yobu_shut(e[0]);
    int k = MultiByteToWideChar(CP_UTF8, 0, all, (int)n, 0, 0); HGLOBAL g = GlobalAlloc(GMEM_MOVEABLE, (k + 1) * sizeof(wchar_t)); wchar_t *w = g ? (wchar_t *)GlobalLock(g) : nullptr;
    if (w) {
        MultiByteToWideChar(CP_UTF8, 0, all, (int)n, w, k); w[k] = 0; GlobalUnlock(g);
        for (int i = 0; i < 20; i++) { if (OpenClipboard(watcher)) { EmptyClipboard(); if (!SetClipboardData(CF_UNICODETEXT, g)) GlobalFree(g); CloseClipboard(); break; } Sleep(5); }
    }
    free(all);
    // Windows keeps it from now on, also when this program has ended.
    Say(source, 2);
}

// ---------------------------------------------------------------------------------------------------------------- what Windows says

static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM a, LPARAM b) {
    if (m == WM_NCCREATE) SetWindowLongPtrW(h, GWLP_USERDATA, (LONG_PTR)((CREATESTRUCTW *)b)->lpCreateParams);
    Win *w = (Win *)GetWindowLongPtrW(h, GWLP_USERDATA);
    if (!w || !w->s) { if (m == WM_CLIPBOARDUPDATE) { tell_clipboard(); return 0; } return DefWindowProcW(h, m, a, b); }
    static wchar_t half; static UINT called = RegisterWindowMessageW(L"Yobu.keys");
    // The shortcut as it is, while another one is chosen: that means the same as keeping it.
    if (m == called) { key(w, VK_ESCAPE, 1 << 16, true); key(w, VK_ESCAPE, 1 << 16, false); return 0; }
    switch (m) {
        case WM_TIMER: if (a != FRONT) break; if (w->shown && w->asks > 0 && (w->listens || !w->docked)) { w->asks--; ask_front(w); } else w->asks = 0; if (!w->asks) KillTimer(h, FRONT); return 0;
        case WM_ERASEBKGND: return 1;
        case WM_PAINT: ValidateRect(h, nullptr); return 0;
        case WM_MOUSEACTIVATE: return w->docked && !w->listens ? MA_NOACTIVATE : MA_ACTIVATE;
        case WM_NCHITTEST: if (w->through) return HTTRANSPARENT; break;
        case WM_SETCURSOR: if (LOWORD(b) == HTCLIENT) { SetCursor(cursor ? cursor : LoadCursorW(nullptr, IDC_ARROW)); return TRUE; } break;
        case WM_MOUSEMOVE: moved(w, b); return 0;
        case WM_MOUSELEAVE: if (w->hover) { w->hover = false; u32 p = first(POINTER); if (p) { Say(p, 1).n(++count).n(w->s->id); Say(p, 5); } } return 0;
        case WM_LBUTTONDOWN: case WM_LBUTTONDBLCLK: clicked(w, 0x110, true, b); return 0; case WM_LBUTTONUP: clicked(w, 0x110, false, b); return 0;
        case WM_RBUTTONDOWN: clicked(w, 0x111, true, b); return 0; case WM_RBUTTONUP: clicked(w, 0x111, false, b); return 0;
        case WM_MBUTTONDOWN: clicked(w, 0x112, true, b); return 0; case WM_MBUTTONUP: clicked(w, 0x112, false, b); return 0;
        case WM_MOUSEWHEEL: wheeled(0, -GET_WHEEL_DELTA_WPARAM(a) / 120.0); return 0; case WM_MOUSEHWHEEL: wheeled(1, GET_WHEEL_DELTA_WPARAM(a) / 120.0); return 0;
        case WM_KEYDOWN: case WM_SYSKEYDOWN:
            if (a == VK_PROCESSKEY) break;
            if (a == VK_PACKET) { MSG g = { h, m, a, b }; TranslateMessage(&g); return 0; }
            if (m == WM_SYSKEYDOWN && a == VK_F4) break;
            // The shelf repeats a held key itself.
            if (!(b >> 30 & 1)) key(w, (UINT)a, b, true);
            return 0;
        case WM_KEYUP: case WM_SYSKEYUP: if (a != VK_PACKET) key(w, (UINT)a, b, false); return 0;
        case WM_CHAR: case WM_IME_CHAR: {
            wchar_t t[2] = { half, (wchar_t)a }; if (a >= 0xd800 && a < 0xdc00) { half = (wchar_t)a; return 0; }
            if (half) wrote(t, 2, nullptr, 0); else if (a >= 32) wrote(t + 1, 1, nullptr, 0);
            half = 0; return 0; }
        case WM_IME_SETCONTEXT: return DefWindowProcW(h, m, a, b & ~(LPARAM)ISC_SHOWUICOMPOSITIONWINDOW);
        case WM_IME_STARTCOMPOSITION: place_ime(h); return 0;
        case WM_IME_COMPOSITION: {
            HIMC c = ImmGetContext(h); wchar_t d[512], e[512]; int n = 0, k = 0;
            if (c) { if (b & GCS_RESULTSTR) n = ImmGetCompositionStringW(c, GCS_RESULTSTR, d, sizeof d) / 2; if (b & GCS_COMPSTR) k = ImmGetCompositionStringW(c, GCS_COMPSTR, e, sizeof e) / 2; ImmReleaseContext(h, c); }
            wrote(d, n > 0 ? n : 0, e, k > 0 ? k : 0); return 0; }
        case WM_IME_ENDCOMPOSITION: wrote(nullptr, 0, nullptr, 0); return 0;
        case WM_SETFOCUS: focus(w, true); return 0; case WM_KILLFOCUS: focus(w, false); return 0;
        case WM_ACTIVATE: if (LOWORD(a) == WA_INACTIVE && w->shown) let_go_of(w); break;
        case WM_SIZE: if (!w->docked && w->shown && a != SIZE_MINIMIZED) configure(w); return 0;
        case WM_GETMINMAXINFO: if (w->least_w) { RECT r = { 0, 0, (LONG)(w->least_w * w->scale), (LONG)(w->least_h * w->scale) }; AdjustWindowRectExForDpi(&r, WS_OVERLAPPEDWINDOW, FALSE, 0, GetDpiForWindow(h)); ((MINMAXINFO *)b)->ptMinTrackSize = { r.right - r.left, r.bottom - r.top }; } return 0;
        case WM_DPICHANGED: { RECT *r = (RECT *)b; screens_changed(); if (!w->docked) SetWindowPos(h, nullptr, r->left, r->top, r->right - r->left, r->bottom - r->top, SWP_NOZORDER | SWP_NOACTIVATE); if (w->shown) configure(w); return 0; }
        case WM_CLOSE: Say(w->role, 1); return 0;
        case WM_DISPLAYCHANGE: screens_changed(); if (w->docked && w->shown) configure(w); return 0;
        case WM_SETTINGCHANGE: if (a == SPI_SETWORKAREA) screens_changed(); return 0;
        case WM_CLIPBOARDUPDATE: tell_clipboard(); return 0;
    }
    return DefWindowProcW(h, m, a, b);
}

// ---------------------------------------------------------------------------------------------------------------- what the shelf says

static int fds[64], fds_n;
static int take_fd() { if (!fds_n) return -1; int f = fds[0]; memmove(fds, fds + 1, --fds_n * sizeof *fds); return f; }
static void unlink(Surface *s) { if (s->in) { Win *w = win_of(s); if (w && w->all) w->all->RemoveVisual(s->v); s->in = nullptr; dirty = true; } }

static const struct { const char *name; Kind kind; u32 version; } GLOBALS[] = {
    { "wl_compositor", COMPOSITOR, 6 }, { "wl_subcompositor", SUBCOMPOSITOR, 1 }, { "wl_shm", SHM, 1 }, { "zwlr_layer_shell_v1", LAYERS, 4 }, { "wp_viewporter", VIEWER, 1 }, { "wp_alpha_modifier_v1", FADER, 1 },
    { "wp_fractional_scale_manager_v1", SCALING, 1 }, { "wp_cursor_shape_manager_v1", SHAPES, 1 }, { "hyprland_focus_grab_manager_v1", GRABS, 1 }, { "zwp_text_input_manager_v3", IMES, 1 }, { "wl_data_device_manager", DEVICES, 3 }, { "xdg_wm_base", BASES, 1 }, { "wl_seat", SEAT, 8 },
    { "zwp_keyboard_shortcuts_inhibit_manager_v1", LEAVERS, 1 } };

static void heard(u32 id, u32 op, const u32 *a, u32 n) {
    auto arg = [&](u32 i) { return i < n ? a[i] : 0u; };
    Obj o = obj(id);
    switch (o.kind) {
        case DISPLAY:
            if (op == 0) { Say(arg(0), 0).n(0); Say(1, 1).n(arg(0)); }
            else if (op == 1) { obj(arg(0)) = { REGISTRY, nullptr }; for (u32 i = 0; i < ARRAYSIZE(GLOBALS); i++) Say(arg(0), 0).n(i + 1).t(GLOBALS[i].name).n(GLOBALS[i].version); tell_screens(arg(0)); }
            break;
        case REGISTRY: {
            u32 k = 2 + (arg(1) + 3) / 4, made = arg(k + 1), name = arg(0);
            if (name >= 100) {
                obj(made) = { OUTPUT, (void *)(size_t)name };
                for (int i = 0; i < mons_n; i++) if (mons[i].name == name) { Say(made, 1).n(3).n((u32)(mons[i].w / mons[i].scale + .5)).n((u32)(mons[i].hi / mons[i].scale + .5)).n(mons[i].hz * 1000); Say(made, 4).t(mons[i].text); Say(made, 2); }
            } else if (name >= 1 && name <= ARRAYSIZE(GLOBALS)) { obj(made) = { GLOBALS[name - 1].kind, nullptr }; if (GLOBALS[name - 1].kind == SEAT) Say(made, 0).n(3); }
            break; }
        case COMPOSITOR:
            if (op == 0) { Surface *s = fresh<Surface>(); s->id = arg(0); s->share = 1; comp->CreateVisual(&s->v); s->v->QueryInterface(&s->v3); s->v->SetBitmapInterpolationMode(DCOMPOSITION_BITMAP_INTERPOLATION_MODE_LINEAR); s->more = surfaces; surfaces = s; obj(arg(0)) = { SURFACE, s }; }
            else if (op == 1) obj(arg(0)) = { REGION, nullptr };  // With `p` it has an area.
            break;
        case SUBCOMPOSITOR: if (op == 1) {
            Surface *s = (Surface *)obj(arg(1)).p, *in = (Surface *)obj(arg(2)).p; if (!s || !in || !in->win) break;
            unlink(s); s->in = in; s->x = s->y = 0; in->win->all->AddVisual(s->v, FALSE, nullptr); obj(arg(0)) = { SUBSURFACE, s }; dirty = true; } break;
        case SHM: if (op == 0) { obj(arg(0)) = { POOL, nullptr }; take_fd(); } break;
        case POOL: if (op == 0) { Buffer *b = fresh<Buffer>(); b->id = arg(0); b->at = (int)arg(1); b->w = (int)arg(2); b->h = (int)arg(3); b->stride = (int)arg(4); obj(arg(0)) = { BUFFER, b }; } break;
        case BUFFER: if (op == 0) { for (Surface *s = surfaces; s; s = s->more) if (s->next == o.p) { s->next = nullptr; s->attached = false; } free(o.p); gone(id); } break;
        case SURFACE: {
            Surface *s = (Surface *)o.p;
            if (op == 0) {
                unlink(s); if (s->win) end_win(s->win);
                for (Surface *k = surfaces; k; k = k->more) if (k->in == s) k->in = nullptr;
                for (u32 i = 2; i < objs_n; i++) { if ((objs[i].kind == VIEW || objs[i].kind == FADE || objs[i].kind == SCALER || objs[i].kind == SUBSURFACE || objs[i].kind == LAYER || objs[i].kind == BASE || objs[i].kind == TOP || objs[i].kind == LEFT) && objs[i].p == s) objs[i].p = nullptr; if (objs[i].kind == BUFFER && ((Buffer *)objs[i].p)->on == s) ((Buffer *)objs[i].p)->on = nullptr; }
                for (Surface **k = &surfaces; *k; k = &(*k)->more) if (*k == s) { *k = s->more; break; }
                drop(s->px); drop(s->v3); drop(s->v); free(s); gone(id); dirty = true;
            } else if (op == 1) { s->attached = true; s->next = arg(0) && obj(arg(0)).kind == BUFFER ? (Buffer *)obj(arg(0)).p : nullptr; }
            else if (op == 3) s->frame = arg(0);
            else if (op == 5) { if (s->win) { bool t = arg(0) != 0 && !obj(arg(0)).p; if (t != s->win->through) { s->win->through = t; LONG_PTR e = GetWindowLongPtrW(s->win->h, GWL_EXSTYLE); SetWindowLongPtrW(s->win->h, GWL_EXSTYLE, t ? e | WS_EX_TRANSPARENT | WS_EX_LAYERED : e & ~(WS_EX_TRANSPARENT | WS_EX_LAYERED)); } } }
            else if (op == 6) commit(s);
            break; }
        case SUBSURFACE: {
            Surface *s = (Surface *)o.p;
            if (op == 0) { if (s) unlink(s); gone(id); }
            else if (op == 1 && s) { s->x = (int)arg(0); s->y = (int)arg(1); lay(s); }
            else if (op == 3 && s) { Surface *r = (Surface *)obj(arg(0)).p; Win *w = win_of(s); if (r && w) { w->all->RemoveVisual(s->v); w->all->AddVisual(s->v, FALSE, r->v); dirty = true; } }
            break; }
        case REGION: if (op == 0) gone(id); else if (op == 1) obj(id).p = (void *)1; break;
        case LAYERS: if (op == 0) { Surface *s = (Surface *)obj(arg(1)).p; if (!s) break; Win *w = new_win(s, true); w->role = arg(0); w->screen = arg(2) ? (int)(size_t)obj(arg(2)).p : 0; obj(arg(0)) = { LAYER, s }; } break;
        case LAYER: {
            Surface *s = (Surface *)o.p; Win *w = s ? s->win : nullptr;
            if (op == 7) { if (w) end_win(w); gone(id); }
            else if (!w) break;
            else if (op == 0) { w->want_w = (int)arg(0); w->want_h = (int)arg(1); w->resized = w->shown; } else if (op == 1) w->anchor = (int)arg(0);
            else if (op == 3) { for (int i = 0; i < 4; i++) w->margin[i] = (int)arg(i); w->resized = w->shown; }
            else if (op == 4) { bool was = w->listens; w->listens = arg(0) != 0; if (w->shown && w->listens && !was) to_front(w); if (was && !w->listens) { let_go_of(w); give_back(w); } }
            break; }
        case VIEWER: if (op == 1) obj(arg(0)) = { VIEW, obj(arg(1)).p }; break;
        case VIEW: {
            Surface *s = (Surface *)o.p;
            if (op == 0) gone(id); else if (!s) break;
            else if (op == 1) { s->sx = (int)arg(0) / 256.0; s->sy = (int)arg(1) / 256.0; s->sw = (int)arg(2) / 256.0; s->sh = (int)arg(3) / 256.0; if (s->sw <= 0) s->sx = s->sy = s->sw = s->sh = 0; s->changed = true; }
            else if (op == 2) { s->dw = (int)arg(0); s->dh = (int)arg(1); s->changed = true; }
            break; }
        case FADER: if (op == 1) obj(arg(0)) = { FADE, obj(arg(1)).p }; break;
        case FADE: { Surface *s = (Surface *)o.p; if (op == 0) gone(id); else if (op == 1 && s) { s->share = (float)(arg(0) / 4294967295.0); s->changed = true; } break; }
        case SCALING: if (op == 1) obj(arg(0)) = { SCALER, obj(arg(1)).p }; break;
        case SCALER: if (op == 0) gone(id); break;
        case SHAPES: if (op == 1) obj(arg(0)) = { SHAPE, nullptr }; break;
        case SHAPE: if (op == 1) { hand = arg(1); cursor = LoadCursorW(nullptr, hand == 4 ? IDC_HAND : hand == 9 ? IDC_IBEAM : hand == 26 ? IDC_SIZEWE : hand == 27 ? IDC_SIZENS : hand == 16 || hand == 17 ? IDC_SIZEALL : IDC_ARROW); POINT p; HWND h; if (GetCursorPos(&p) && (h = WindowFromPoint(p)) && GetWindowThreadProcessId(h, nullptr) == GetCurrentThreadId()) SetCursor(cursor); } break;
        case GRABS: if (op == 0) obj(arg(0)) = { GRAB, nullptr }; break;
        case GRAB:
            if (op == 0) obj(id).p = obj(arg(0)).p;
            else if (op == 2) { Surface *s = (Surface *)o.p; if (s && s->win) { s->win->grab = id; if (s->win->shown) to_front(s->win); } }
            else if (op == 3) { for (Surface *s = surfaces; s; s = s->more) if (s->win && s->win->grab == id) s->win->grab = 0; gone(id); }
            break;
        case SEAT:
            if (op == 0) obj(arg(0)) = { POINTER, nullptr };
            else if (op == 1) {
                obj(arg(0)) = { KEYBOARD, nullptr }; int wait = 1; DWORD rate = 31; SystemParametersInfoW(SPI_GETKEYBOARDDELAY, 0, &wait, 0); SystemParametersInfoW(SPI_GETKEYBOARDSPEED, 0, &rate, 0);
                // The map of the keys is Windows' own (`xkb_keymap_new_from_buffer` below).
                give(-1); Say(arg(0), 0).n(1).n(0);
                Say(arg(0), 5).n((u32)lround(2.5 + rate * 27.5 / 31)).n(250 * (wait + 1));
            }
            break;
        case POINTER: case KEYBOARD: gone(id); break;
        case BASES: if (op == 2) { Surface *s = (Surface *)obj(arg(1)).p; if (!s) break; Win *w = new_win(s, false); w->base = arg(0); obj(arg(0)) = { BASE, s }; } break;
        case BASE: if (op == 0) gone(id); else if (op == 1) { Surface *s = (Surface *)o.p; if (s && s->win) s->win->role = arg(0); obj(arg(0)) = { TOP, s }; } break;
        case TOP: {
            Surface *s = (Surface *)o.p; Win *w = s ? s->win : nullptr;
            if (op == 0) { if (w) end_win(w); gone(id); }
            else if (op == 2 && w && n) { wchar_t t[256]; int k = MultiByteToWideChar(CP_UTF8, 0, (const char *)(a + 1), -1, t, 256); if (k) SetWindowTextW(w->h, t); }
            else if (op == 8 && w) { w->least_w = (int)arg(0); w->least_h = (int)arg(1); }
            break; }
        case IMES: if (op == 1) obj(arg(0)) = { IME, nullptr }; break;
        case IME: {
            HWND h = GetFocus(); Win *w = h ? (Win *)GetWindowLongPtrW(h, GWLP_USERDATA) : nullptr;
            if (op == 1) typing = true; else if (op == 2) typing = false;
            else if (op == 6 && w) { double k = w->scale; caret.left = (LONG)((int)arg(0) * k) + w->left; caret.top = (LONG)((int)arg(1) * k) + w->top; caret.right = caret.left + (LONG)((int)arg(2) * k); caret.bottom = caret.top + (LONG)((int)arg(3) * k); }
            else if (op == 7) { told++; if (h) { ImmAssociateContextEx(h, nullptr, typing ? IACE_DEFAULT : 0); if (typing) place_ime(h); } }
            break; }
        case DEVICES: if (op == 0) obj(arg(0)) = { SOURCE, nullptr }; else if (op == 1) { obj(arg(0)) = { DEVICE, nullptr }; tell_clipboard(); } break;
        case DEVICE: if (op == 1 && arg(0)) set_clipboard(arg(0)); break;
        case SOURCE: if (op == 1) gone(id); break;
        // The daemon, which hears of the shortcut, looks for this mark (`desk.cpp`).
        case LEAVERS: if (op == 1) { Surface *s = (Surface *)obj(arg(1)).p; obj(arg(0)) = { LEFT, s }; if (s && s->win) SetPropW(s->win->h, L"Yobu.keys", (HANDLE)1); } break;
        case LEFT: if (op == 0) { Surface *s = (Surface *)o.p; if (s && s->win) RemovePropW(s->win->h, L"Yobu.keys"); gone(id); } break;
        default: if (id >= 0xff000000 && op == 1) { int to = take_fd(); if (to >= 0) read_clipboard(to); } break;
    }
}

static DWORD WINAPI clock_of(void *) {
    typedef DWORD(WINAPI * Wait)(UINT, const HANDLE *, DWORD); Wait wait = (Wait)(void *)GetProcAddress(GetModuleHandleW(L"dcomp.dll"), "DCompositionWaitForCompositorClock");
    for (;;) { WaitForSingleObject(want, INFINITE); if (!wait || wait(0, nullptr, 100) == WAIT_FAILED) if (FAILED(DwmFlush())) Sleep(16); SetEvent(tick); }
}
static void said() {
    // A window that shows takes its new size right after a frame, together with what is on it: before the next one both are there.
    bool waited = false;
    for (Surface *s = surfaces; s; s = s->more) if (s->win && s->win->resized) { if (!waited) { waited = true; DwmFlush(); } s->win->resized = false; place(s->win); dirty = true; }
    if (dirty) { comp->Commit(); dirty = false; }
}
/// For `yobu smooth`: how long this thread has worked, in nanoseconds. Only it writes that.
static volatile long long worked;
static long long nanos() { static LARGE_INTEGER f; if (!f.QuadPart) QueryPerformanceFrequency(&f); LARGE_INTEGER t; QueryPerformanceCounter(&t); return (long long)((double)t.QuadPart * 1e9 / (double)f.QuadPart); }
static DWORD WINAPI run(void *) {
    SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    if (!start_drawing()) { yobu_shut(line); return 1; }
    EnumDisplayMonitors(nullptr, nullptr, each, 0);
    obj(1) = { DISPLAY, nullptr }; want = CreateEventW(nullptr, FALSE, FALSE, nullptr); tick = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    CloseHandle(CreateThread(nullptr, 65536, clock_of, nullptr, 0, nullptr));
    HANDLE told_us = WSACreateEvent(); WSAEventSelect((SOCKET)line, told_us, FD_READ | FD_CLOSE);
    size_t n = 0, room = 1 << 18; u8 *in = (u8 *)malloc(room); if (!in) abort();
    HANDLE all[2] = { told_us, tick };
    for (;;) {
        DWORD r = MsgWaitForMultipleObjectsEx(2, all, INFINITE, QS_ALLINPUT, MWMO_INPUTAVAILABLE); long long woke = nanos();
        if (r == WAIT_OBJECT_0 + 1) for (Surface *s = surfaces; s; s = s->more) if (s->frame) { u32 f = s->frame; s->frame = 0; Say(f, 0).n(now_ms()); Say(1, 1).n(f); }
        if (r == WAIT_OBJECT_0) {
            WSANETWORKEVENTS e; WSAEnumNetworkEvents((SOCKET)line, told_us, &e);
            for (;;) {
                if (n + 65536 > room) { room *= 2; in = (u8 *)realloc(in, room); if (!in) abort(); }
                int k = recv((SOCKET)line, (char *)in + n, 65536, 0);
                if (k == 0 || (k < 0 && WSAGetLastError() != WSAEWOULDBLOCK)) { for (Surface *s = surfaces; s; s = s->more) if (s->win) ShowWindow(s->win->h, SW_HIDE); return 0; }
                if (k < 0) break;
                n += k; size_t at = 0;
                while (n - at >= 8) {
                    u32 h[2]; memcpy(h, in + at, 8); u32 size = h[1] >> 16; if (size < 8) size = 8; if (n - at < size) break;
                    if (!h[0]) { if (fds_n < 64) fds[fds_n++] = *(int *)(in + at + 8); } else heard(h[0], h[1] & 0xffff, (u32 *)(in + at + 8), (size - 8) / 4);
                    at += size;
                }
                memmove(in, in + at, n - at); n -= at;
            }
            said();
        }
        MSG m; while (PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE)) { if (m.message == WM_QUIT) return 0; DispatchMessageW(&m); }
        said(); flush(); InterlockedExchange64(&worked, worked + nanos() - woke);
    }
}
extern "C" unsigned long long yobu_screen_worked(void) { return (unsigned long long)InterlockedCompareExchange64(&worked, 0, 0); }
/// What makes a difference to how smooth it is, and nothing that says whose computer it is. Called when the counting begins too, for
/// the load since then.
extern "C" int yobu_screen_machine(char *to, unsigned long long cap) {
    static unsigned long long idle0, all0; FILETIME a, b, c; unsigned long long idle = 0, all_ = 0;
    if (GetSystemTimes(&a, &b, &c)) { auto n = [](FILETIME t) { return (unsigned long long)t.dwHighDateTime << 32 | t.dwLowDateTime; }; idle = n(a); all_ = n(b) + n(c); }
    int load = idle0 && all_ > all0 ? (int)(100 - (idle - idle0) * 100 / (all_ - all0)) : -1; idle0 = idle; all0 = all_;
    OSVERSIONINFOW v = { sizeof v }; typedef LONG(WINAPI * Ask)(OSVERSIONINFOW *); Ask ask = (Ask)(void *)GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "RtlGetVersion"); if (ask) ask(&v);
    char card[256] = "?"; IDXGIDevice *x = nullptr; IDXGIAdapter *d = nullptr; DXGI_ADAPTER_DESC i;
    if (d3d && SUCCEEDED(d3d->QueryInterface(&x)) && SUCCEEDED(x->GetAdapter(&d)) && SUCCEEDED(d->GetDesc(&i))) { WideCharToMultiByte(CP_UTF8, 0, i.Description, -1, card, sizeof card - 1, 0, 0); if (i.VendorId == 0x1414) software = true; }
    drop(d); drop(x);
    SYSTEM_POWER_STATUS p = {}; GetSystemPowerStatus(&p); BOOL moves = TRUE; SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &moves, 0);
    char busy[48] = ""; if (load >= 0) snprintf(busy, sizeof busy, ", all programs together %d %% busy", load);
    int k = snprintf(to, cap, "Windows %d (build %lu), %lu processors%s\nDrawn by %s%s\n%s%s%s%s", v.dwBuildNumber >= 22000 ? 11 : v.dwMajorVersion, v.dwBuildNumber, GetActiveProcessorCount(ALL_PROCESSOR_GROUPS), busy,
        card, software ? ", in software: no graphics card is used" : "", p.ACLineStatus ? "Plugged in" : "On battery", p.SystemStatusFlag & 1 ? ", saving energy" : "", GetSystemMetrics(SM_REMOTESESSION) ? ", seen from another computer (remote desktop)" : "", moves ? "" : ", animations are off in Windows");
    return k < 0 ? 0 : k < (int)cap ? k : (int)cap - 1;
}

/// Begins, and answers the end that the shelf talks through.
extern "C" int yobu_screen_open(void) {
    int e[2]; int bad = yobu_pair(e); if (bad) return bad;
    line = e[1]; HANDLE h = CreateThread(nullptr, 0, run, nullptr, 0, nullptr); if (!h) { yobu_shut(e[0]); yobu_shut(e[1]); return -5; }
    CloseHandle(h); return e[0];
}

// ---------------------------------------------------------------------------------------------------------------- what the shelf asks of a key

// `keyboard.blood` asks xkbcommon. Here the answer came with the key (`key`), and these functions keep it.
struct Keys { u32 mods, code[8], sym[8], letter[8], vk[8]; int at; };
extern "C" {
void *xkb_context_new(int) { static int c; return &c; }
void *xkb_keymap_new_from_buffer(void *c, const char *, size_t, int, int) { return c; }
void xkb_keymap_unref(void *) {}
void *xkb_state_new(void *) { return fresh<Keys>(); }
void xkb_state_unref(void *s) { free(s); }
int xkb_state_update_mask(Keys *s, u32 mods, u32 sym, u32 letter, u32, u32, u32 code) {
    s->mods = mods & 0xff; int i = 0; while (i < 8 && s->code[i] != code) i++;
    if (i == 8) { i = s->at; s->at = (s->at + 1) % 8; }
    s->code[i] = code; s->sym[i] = sym; s->letter[i] = letter; s->vk[i] = mods >> 8; return 0;
}
static int place_of(Keys *s, u32 key) { for (int i = 0; i < 8; i++) if (s->code[i] == key - 8 && s->sym[i]) return i; return -1; }
u32 xkb_state_key_get_one_sym(Keys *s, u32 key) { int i = place_of(s, key); return i < 0 ? 0 : s->sym[i]; }
u32 yobu_key_plain(Keys *s, u32 key) {
    int i = place_of(s, key); u32 vk = i < 0 ? 0 : s->vk[i]; if (vk >= 'A' && vk <= 'Z') return vk + 32;
    if ((vk >= '0' && vk <= '9') || vk == VK_SPACE) return vk;
    // A key of signs: what it writes with nothing held, also when it waits for a letter to put it on.
    u32 name = name_of(vk, false), sign = vk >= VK_OEM_1 && vk <= VK_OEM_102 ? MapVirtualKeyW(vk, MAPVK_VK_TO_CHAR) & 0x7fff : 0;
    return !name && sign > ' ' && sign < 0x7f ? sign : name;
}
int xkb_state_key_get_utf8(Keys *s, u32 key, char *to, size_t) {
    int i = place_of(s, key); u32 c = i < 0 ? 0 : s->letter[i]; if (!c) return 0;
    if (c < 0x80) { to[0] = (char)c; return 1; }
    if (c < 0x800) { to[0] = (char)(0xc0 | c >> 6); to[1] = (char)(0x80 | (c & 63)); return 2; }
    if (c < 0x10000) { to[0] = (char)(0xe0 | c >> 12); to[1] = (char)(0x80 | (c >> 6 & 63)); to[2] = (char)(0x80 | (c & 63)); return 3; }
    to[0] = (char)(0xf0 | c >> 18); to[1] = (char)(0x80 | (c >> 12 & 63)); to[2] = (char)(0x80 | (c >> 6 & 63)); to[3] = (char)(0x80 | (c & 63)); return 4;
}
int xkb_state_mod_name_is_active(Keys *s, const char *name, int) { return (s->mods & (*name == 'C' ? CTRL : *name == 'S' ? SHIFT : !strcmp(name, "Mod1") ? ALT : LOGO)) != 0; }
int xkb_keymap_key_repeats(void *, u32 key) {
    u32 vk = MapVirtualKeyW((key - 8) & 0xff, MAPVK_VSC_TO_VK_EX); return !(vk == VK_LSHIFT || vk == VK_RSHIFT || vk == VK_LCONTROL || vk == VK_LMENU || vk == VK_CAPITAL || vk == VK_NUMLOCK || (key - 8) == 0x15b || (key - 8) == 0x15c);
}
void *xkb_compose_table_new_from_locale(void *, const char *, int) { return nullptr; }
void *xkb_compose_state_new(void *, int) { return nullptr; }
int xkb_compose_state_feed(void *, u32) { return 0; }
int xkb_compose_state_get_status(void *) { return 0; }
int xkb_compose_state_get_utf8(void *, char *, size_t) { return 0; }
void xkb_compose_state_reset(void *) {}
}

// ---------------------------------------------------------------------------------------------------------------- icons of programs

/// The icon of a program, `side` pixels wide, as premultiplied BGRA. `name`: its file, or the name that Windows knows it by. Only from a
/// disk of this computer: another one would be waited for while the shelf is drawn.
extern "C" int yobu_program_icon(const char *name, unsigned long long n, unsigned long long side, unsigned char *out) {
    wchar_t w[1024], path[1024] = L""; int k = n && n < 1000 ? MultiByteToWideChar(CP_UTF8, 0, name, (int)n, w, 1023) : 0; if (!k) return 0;
    w[k] = 0;
    if (wcschr(w, L'\\')) wcscpy_s(path, w);
    else if (!wcspbrk(w, L"/:%")) {
        wchar_t key[1200]; swprintf(key, 1200, L"Software\\Microsoft\\Windows\\CurrentVersion\\App Paths\\%ls.exe", w);
        static const HKEY places[] = { HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE }; for (HKEY from : places) { DWORD room = sizeof path; if (!path[0] && RegGetValueW(from, key, nullptr, RRF_RT_REG_SZ, nullptr, path, &room)) path[0] = 0; }
        if (path[0] == L'"') { memmove(path, path + 1, wcslen(path) * 2); if (wchar_t *q = wcschr(path, L'"')) *q = 0; }
        if (!path[0]) { wchar_t win[300]; if (GetWindowsDirectoryW(win, 300)) swprintf(path, 1024, L"%ls\\%ls.exe", win, w); }
    }
    wchar_t root[4] = { path[0], L':', L'\\', 0 }; if (path[1] != L':' || path[2] != L'\\') return 0;
    UINT disk = GetDriveTypeW(root); if (disk != DRIVE_FIXED && disk != DRIVE_REMOVABLE) return 0;
    HICON icon = nullptr; UINT id; int s = (int)side; if (PrivateExtractIconsW(path, 0, s, s, &icon, &id, 1, 0) != 1 || !icon) return 0;
    ICONINFO i = {}; bool ok = false;
    if (GetIconInfo(icon, &i) && i.hbmColor) {
        BITMAPINFO b = {}; b.bmiHeader.biSize = sizeof b.bmiHeader; b.bmiHeader.biWidth = s; b.bmiHeader.biHeight = -s; b.bmiHeader.biPlanes = 1; b.bmiHeader.biBitCount = 32;
        HDC dc = GetDC(nullptr); size_t all = (size_t)side * side * 4; unsigned char *mask = (unsigned char *)malloc(all); bool clear = true;
        ok = mask && GetDIBits(dc, i.hbmColor, 0, s, out, &b, DIB_RGB_COLORS) == s && GetDIBits(dc, i.hbmMask, 0, s, mask, &b, DIB_RGB_COLORS) == s;
        for (size_t p = 3; ok && p < all; p += 4) if (out[p]) { clear = false; break; }
        // An old icon says with a second picture where it is.
        for (size_t p = 0; ok && p < all; p += 4) { unsigned a = clear ? (mask[p] ? 0 : 255) : out[p + 3]; for (int c = 0; c < 3; c++) out[p + c] = (unsigned char)((out[p + c] * a + 127) / 255); out[p + 3] = (unsigned char)a; }
        free(mask); ReleaseDC(nullptr, dc);
    }
    if (i.hbmColor) DeleteObject(i.hbmColor);
    if (i.hbmMask) DeleteObject(i.hbmMask);
    DestroyIcon(icon); return ok;
}
