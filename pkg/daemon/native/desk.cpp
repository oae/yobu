// What the daemon asks of Windows: the clipboard, the shortcut, the picture beside the clock, which window is in front, and the key
// of the history.
//
// The clipboard and the shortcut speak the messages of `clip.blood` (`ext_data_control_v1` and `hyprland_global_shortcuts_v1`) over a
// pair, as a compositor does, so that the daemon is the same on both systems. That part has a thread and a window of its own; the
// other functions answer at once, on the daemon's thread.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#define UNICODE
#include <winsock2.h>
#include <windows.h>
#include <shellapi.h>
#include <shellscalingapi.h>
#include <shlobj.h>
#include <wincred.h>
#include <wincodec.h>
#include <dwmapi.h>
#include <appmodel.h>
#include <propkey.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef unsigned int u32;
typedef unsigned char u8;
typedef unsigned long long u64;

extern "C" {
int yobu_pair(int *ends);
int yobu_shut(int fd);
int yobu_dial(const char *path, u64 n);
long long yobu_send(int fd, const char *b, u64 n);
long long yobu_recv(int fd, char *b, u64 n, int now);
void *yobu_icon(int little);
void yobu_apps_look(void);
}
void yobu_apps_tell(HWND h, UINT with);

static wchar_t *wide(const char *s, int n) { int k = MultiByteToWideChar(CP_UTF8, 0, s, n, 0, 0); wchar_t *w = (wchar_t *)malloc((k + 1) * sizeof *w); if (!w) abort(); MultiByteToWideChar(CP_UTF8, 0, s, n, w, k); w[k] = 0; return w; }
/// Text with its room, to which more is added.
struct Out { char *b; size_t n, room; };
static void put(Out &o, const void *b, size_t n) { if (o.n + n + 1 > o.room) { o.room = (o.n + n + 1) * 2; o.b = (char *)realloc(o.b, o.room); if (!o.b) abort(); } memcpy(o.b + o.n, b, n); o.n += n; o.b[o.n] = 0; }
static void put(Out &o, const char *s) { put(o, s, strlen(s)); }
static void put16(Out &o, const wchar_t *w, int n) { int k = WideCharToMultiByte(CP_UTF8, 0, w, n, 0, 0, 0, 0); char *t = (char *)malloc(k + 1); if (!t) abort(); WideCharToMultiByte(CP_UTF8, 0, w, n, t, k, 0, 0); put(o, t, k); free(t); }
static bool all_of(int to, const char *b, size_t n) { size_t at = 0; while (at < n) { long long k = yobu_send(to, b + at, n - at); if (k <= 0) return false; at += (size_t)k; } return true; }

// ---------------------------------------------------------------------------------------------------------------- windows and programs

struct Exe { wchar_t path[600]; };
static bool exe_of(DWORD pid, Exe &e) {
    e.path[0] = 0; HANDLE p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid); if (!p) return false;
    DWORD n = 600; bool ok = QueryFullProcessImageNameW(p, 0, e.path, &n); CloseHandle(p); return ok;
}
static const wchar_t *last_of(const wchar_t *path) { const wchar_t *n = wcsrchr(path, L'\\'); return n ? n + 1 : path; }
static BOOL CALLBACK other(HWND h, LPARAM p) { DWORD pid = 0; GetWindowThreadProcessId(h, &pid); DWORD *x = (DWORD *)p; if (pid && pid != x[0]) { x[1] = pid; return FALSE; } return TRUE; }
static double scale_of(HMONITOR m) { UINT x = 96, y = 96; GetDpiForMonitor(m, MDT_EFFECTIVE_DPI, &x, &y); return x / 96.0; }
/// The program a window belongs to. An application of the store sits in a frame of another program.
static DWORD pid_of(HWND h) {
    DWORD x[2] = { 0, 0 }; GetWindowThreadProcessId(h, x); Exe e;
    if (exe_of(x[0], e) && !_wcsicmp(last_of(e.path), L"ApplicationFrameHost.exe")) { EnumChildWindows(h, other, (LPARAM)x); if (x[1]) return x[1]; }
    return x[0];
}
/// Its name without the `.exe`, as the class of a window is on Linux: letters, digits, `.`, `-` and `_`.
static void put_class(Out &o, DWORD pid) {
    Exe e; if (!exe_of(pid, e)) return;
    const wchar_t *n = last_of(e.path); size_t k = wcslen(n); if (k > 4 && !_wcsicmp(n + k - 4, L".exe")) k -= 4;
    for (size_t i = 0; i < k; i++) { char c = n[i] < 128 ? (char)n[i] : '_'; if (c == ' ') c = '-'; if ((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '.' || c == '-' || c == '_') put(o, &c, 1); }
}
/// The name that the Start menu has for the application of a window, when it has one: the window says it, or the package that its program
/// came in.
static bool put_id(Out &o, HWND h, DWORD pid) {
    wchar_t id[400] = L""; IPropertyStore *s = nullptr;
    if (!SHGetPropertyStoreForWindow(h, IID_PPV_ARGS(&s))) { PROPVARIANT v = {}; if (!s->GetValue(PKEY_AppUserModel_ID, &v) && v.vt == VT_LPWSTR && wcslen(v.pwszVal) < 400) wcscpy_s(id, v.pwszVal); PropVariantClear(&v); s->Release(); }
    if (!id[0]) { UINT32 n = 400; HANDLE p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid); if (p) { if (GetApplicationUserModelId(p, &n, id)) id[0] = 0; CloseHandle(p); } }
    for (wchar_t *c = id; *c; c++) { if (*c < 32) return false; }
    for (wchar_t *c = id; *c; c++) { if (*c == '"' || *c == '\\') put(o, "\\"); if (*c >= 0xd800 && *c < 0xdc00 && c[1]) { put16(o, c, 2); c++; } else put16(o, c, 1); }
    return id[0];
}
/// `named`: its class is the name of its application, when there is one, and the program the first class.
/// A window that only its button at the bottom shows is on no picture of the screen: that is another place.
static void put_window(Out &o, HWND h, DWORD pid, int order, bool named = false) {
    char t[80]; put(o, "{\"class\":\""); if (!named || !put_id(o, h, pid)) put_class(o, pid);
    if (named) { put(o, "\",\"initialClass\":\""); put_class(o, pid); }
    snprintf(t, sizeof t, "\",\"address\":\"0x%llx\",\"focusHistoryID\":%d,\"workspace\":{\"name\":\"%s\"}}", (u64)(ULONG_PTR)h, order, h && IsIconic(h) ? "bar" : "1"); put(o, t);
}
struct Many { Out *o; int n; };
static BOOL CALLBACK each_window(HWND h, LPARAM p) {
    Many *m = (Many *)p; if (!IsWindowVisible(h) || !GetWindowTextLengthW(h) || h == GetShellWindow()) return TRUE;
    // Those that the bar at the bottom shows.
    LONG_PTR x = GetWindowLongPtrW(h, GWL_EXSTYLE); if (!(x & WS_EX_APPWINDOW) && (x & (WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE) || GetWindow(h, GW_OWNER))) return TRUE;
    DWORD hidden = 0; DwmGetWindowAttribute(h, DWMWA_CLOAKED, &hidden, sizeof hidden); if (hidden) return TRUE;
    if (m->n) put(*m->o, ","); put_window(*m->o, h, pid_of(h), m->n++, true); return m->n < 200;
}
/// The window that the person works in. A click on the icon makes a part of the taskbar the one in front, and a paste would go there.
static HWND last;
/// Whether that is only in front on the way to something else: the taskbar, what opens from it, the menu of the icon.
static bool passing(HWND h) {
    static const wchar_t *const parts[] = { L"Shell_TrayWnd", L"Shell_SecondaryTrayWnd", L"TopLevelWindowForOverflowXamlIsland", L"NotifyIconOverflowWindow", L"XamlExplorerHostIslandWindow", L"ForegroundStaging", L"Windows.UI.Core.CoreWindow", L"Yobu daemon" };
    wchar_t c[64] = L""; GetClassNameW(h, c, 64); for (const wchar_t *p : parts) if (!wcscmp(c, p)) return true;
    return false;
}
/// Start, the search and the like, which are no windows among others: they lie over all, and Esc closes them.
static bool over_all(HWND h) { wchar_t c[64] = L""; GetClassNameW(h, c, 64); return !wcscmp(c, L"Windows.UI.Core.CoreWindow"); }
/// The window in front, or the one before when that is only passing.
static HWND worked_in() { HWND h = GetForegroundWindow(); return (!h || passing(h)) && last && IsWindowVisible(last) && !IsIconic(last) ? last : h; }
static HWND watcher;
/// What Hyprland answers to the same words. `j/copier`: the program that filled the clipboard, else the one in front.
extern "C" long long yobu_desk_ask(const char *what, u64 n, char *out, u64 room) {
    Out o = {}; put(o, "");
    if (n == 14 && !memcmp(what, "j/activewindow", 14)) { HWND h = worked_in(); if (h) put_window(o, h, pid_of(h), 0); else put(o, "{}"); }
    else if (n == 8 && !memcmp(what, "j/copier", 8)) {
        HWND h = GetClipboardOwner(); DWORD pid = 0; if (h) GetWindowThreadProcessId(h, &pid);
        // Copies that go through the system, such as those of a remote desktop, belong to a part of it.
        HWND front = GetForegroundWindow(); if (!pid || h == watcher) pid = front ? pid_of(front) : 0;
        put_window(o, h, pid, 0);
    }
    else if (n == 9 && !memcmp(what, "j/clients", 9)) { put(o, "["); Many m = { &o, 0 }; EnumWindows(each_window, (LPARAM)&m); put(o, "]"); }
    else if (n == 10 && !memcmp(what, "j/monitors", 10)) {
        // The one with the pointer, as large as its taskbar leaves it.
        POINT p = {}; GetCursorPos(&p); HMONITOR m = MonitorFromPoint(p, MONITOR_DEFAULTTOPRIMARY);
        MONITORINFOEXW i = {}; i.cbSize = sizeof i; put(o, "[{\"focused\":true,\"name\":\"");
        if (GetMonitorInfoW(m, &i)) for (wchar_t *c = i.szDevice; *c; c++) { char t = (char)*c; if (t != '\\' && t != '.') put(o, &t, 1); }
        char t[160]; const RECT &r = i.rcWork; snprintf(t, sizeof t, "\",\"x\":0,\"y\":0,\"width\":%ld,\"height\":%ld,\"scale\":%.4f}]", r.right - r.left, r.bottom - r.top, scale_of(m)); put(o, t);
    } else if (n == 11 && !memcmp(what, "j/cursorpos", 11)) {
        POINT p = {}; if (!GetCursorPos(&p)) { put(o, "{}"); } else {
            HMONITOR m = MonitorFromPoint(p, MONITOR_DEFAULTTOPRIMARY); MONITORINFO i = {}; i.cbSize = sizeof i; GetMonitorInfoW(m, &i); const RECT &r = i.rcWork; double k = scale_of(m);
            // Over the taskbar it counts as at the end of what is beside that.
            long x = p.x < r.left ? r.left : p.x >= r.right ? r.right - 1 : p.x, y = p.y < r.top ? r.top : p.y >= r.bottom ? r.bottom - 1 : p.y;
            char t[80]; snprintf(t, sizeof t, "{\"x\":%ld,\"y\":%ld}", (long)((x - r.left) / k), (long)((y - r.top) / k)); put(o, t);
        }
    } else put(o, "{}");
    size_t k = o.n < room ? o.n : 0; memcpy(out, o.b, k); free(o.b); return (long long)k;
}
/// The name of the program in that file, as its maker wrote it into it.
static bool described(const wchar_t *path, Out &o) {
    DWORD none, n = GetFileVersionInfoSizeW(path, &none); if (!n) return false;
    void *b = malloc(n); bool ok = false;
    if (b && GetFileVersionInfoW(path, 0, n, b)) {
        struct { WORD lang, page; } *t = nullptr; UINT k = 0; wchar_t *s = nullptr, q[64];
        if (VerQueryValueW(b, L"\\VarFileInfo\\Translation", (void **)&t, &k) && k >= 4) {
            swprintf(q, 64, L"\\StringFileInfo\\%04x%04x\\FileDescription", t->lang, t->page);
            if (VerQueryValueW(b, q, (void **)&s, &k) && k > 1 && s[0]) { put16(o, s, (int)wcsnlen(s, k)); ok = true; }
        }
    }
    free(b); return ok;
}
struct Seek { const char *name; size_t n; wchar_t path[600]; };
static BOOL CALLBACK seek(HWND h, LPARAM p) { Seek *s = (Seek *)p; Out o = {}; put(o, ""); DWORD pid = pid_of(h); put_class(o, pid); Exe e; bool hit = o.n == s->n && !memcmp(o.b, s->name, o.n) && exe_of(pid, e); if (hit) wcscpy_s(s->path, e.path); free(o.b); return !hit; }
/// The picture that the Start menu has for an application of the store: its program has none. It stands in the list of what belongs to it,
/// next to the program or one or two folders up, and lies there in many sizes.
static bool store_icon(const wchar_t *exe, wchar_t (&out)[600]) {
    wchar_t dir[600]; wcscpy_s(dir, exe); HANDLE f = INVALID_HANDLE_VALUE;
    for (int up = 0; up < 3 && f == INVALID_HANDLE_VALUE; up++) {
        wchar_t *end = wcsrchr(dir, L'\\'), at[640]; if (!end || end - dir < 3) return false;
        *end = 0; swprintf(at, 640, L"%ls\\AppxManifest.xml", dir); f = CreateFileW(at, GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
    }
    if (f == INVALID_HANDLE_VALUE) return false;
    static const char KEY[] = "Square44x44Logo=\""; DWORD n = 0; char *b = (char *)malloc(1 << 19); if (!b) abort();
    if (!ReadFile(f, b, (1 << 19) - 1, &n, nullptr)) n = 0;
    CloseHandle(f); b[n] = 0; char *v = strstr(b, KEY), *e = v ? strchr(v += sizeof KEY - 1, '"') : nullptr; bool ok = false;
    if (e && e - v < 200) {
        wchar_t *logo = wide(v, (int)(e - v)), *dot = wcsrchr(logo, L'.');
        if (dot && !wcsstr(logo, L"..") && !wcschr(logo, L':') && !_wcsicmp(dot, L".png")) {
            *dot = 0; static const wchar_t *const sizes[] = { L".targetsize-48_altform-unplated", L".targetsize-48", L".targetsize-64", L".targetsize-32", L".scale-200", L".scale-150", L".scale-100", L"" };
            for (const wchar_t *z : sizes) if (!ok) { ok = swprintf(out, 600, L"%ls\\%ls%ls.png", dir, logo, z) > 0 && GetFileAttributesW(out) != INVALID_FILE_ATTRIBUTES; }
        }
        free(logo);
    }
    free(b); return ok;
}
/// The name of the application whose window has this class, and in a second line the file with its icon. Nothing when it is not there.
extern "C" long long yobu_desk_name(const char *cls, u64 n, char *out, u64 room) {
    Seek s = { cls, (size_t)n, {} }; EnumWindows(seek, (LPARAM)&s); Out o = {}; put(o, "");
    if (s.path[0]) { wchar_t own[600]; described(s.path, o); put(o, "\n"); put16(o, store_icon(s.path, own) ? own : s.path, -1); o.n = strlen(o.b); }
    size_t k = o.n < room ? o.n : 0; memcpy(out, o.b, k); free(o.b); return (long long)k;
}
/// Gives that window the keyboard. 0 when it is gone.
extern "C" int yobu_desk_front(u64 window) {
    HWND h = (HWND)(ULONG_PTR)window; if (!IsWindow(h)) return 0;
    if (IsIconic(h)) ShowWindowAsync(h, SW_RESTORE);
    if (GetForegroundWindow() == h) return 1;
    // The shelf gives it back as well when it leaves, whoever is first.
    if (!SetForegroundWindow(h)) { INPUT none = {}; none.type = INPUT_MOUSE; SendInput(1, &none, sizeof none); SetForegroundWindow(h); }
    return 1;
}
static void press(INPUT *i, int &n, WORD key, bool up) { i[n] = {}; i[n].type = INPUT_KEYBOARD; i[n].ki.wVk = key; i[n].ki.wScan = (WORD)MapVirtualKeyW(key, MAPVK_VK_TO_VSC); i[n].ki.dwFlags = (up ? KEYEVENTF_KEYUP : 0) | (key == VK_LWIN || key == VK_RWIN || key == VK_RCONTROL || key == VK_RMENU || key == VK_INSERT ? KEYEVENTF_EXTENDEDKEY : 0); n++; }
/// Presses Ctrl+V there, with Shift when `shift`. 1: it is in front and got the keys; 0: it is not in front (yet).
extern "C" int yobu_desk_paste(u64 window, int shift) {
    HWND h = (HWND)(ULONG_PTR)window; if (GetForegroundWindow() != h) return 0;
    INPUT i[24]; int n = 0;
    // What the person still holds would make other keys of it. They are not pressed again: it may be let go meanwhile.
    static const WORD held[] = { VK_LSHIFT, VK_RSHIFT, VK_LCONTROL, VK_RCONTROL, VK_LMENU, VK_RMENU, VK_LWIN, VK_RWIN };
    for (WORD k : held) if (GetAsyncKeyState(k) & 0x8000) {
        // Windows opens its menu for its key, and a program its own for Alt, when that comes up alone.
        if (k == VK_LWIN || k == VK_RWIN || k == VK_LMENU) { press(i, n, 0xe8, false); press(i, n, 0xe8, true); }
        press(i, n, k, true);
    }
    press(i, n, VK_LCONTROL, false); if (shift) press(i, n, VK_LSHIFT, false);
    press(i, n, 'V', false); press(i, n, 'V', true);
    if (shift) press(i, n, VK_LSHIFT, true); press(i, n, VK_LCONTROL, true);
    return SendInput(n, i, sizeof *i) == (UINT)n;
}
/// Whether the person wants dark programs: 1, 0, or -1 when Windows does not say.
extern "C" int yobu_desk_dark(void) { DWORD v = 0, n = sizeof v; return RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", L"AppsUseLightTheme", RRF_RT_REG_DWORD, nullptr, &v, &n) ? -1 : !v; }
/// Opens a web address with the browser of the person, or a thread with T3 Code when that is there. Nothing else gets here.
extern "C" int yobu_desk_open(const char *url, u64 n) {
    bool thread = n > 17 && !memcmp(url, "t3code://threads/", 17); HKEY k;
    if (!thread && (n < 8 || (_strnicmp(url, "http://", 7) && _strnicmp(url, "https://", 8)))) return 0;
    // Else Windows would offer to look for such a program in its store.
    if (thread) { if (RegOpenKeyExW(HKEY_CLASSES_ROOT, L"t3code\\shell\\open\\command", 0, KEY_QUERY_VALUE, &k)) return 0; RegCloseKey(k); }
    // Only who has the last key or click may let another program come to the front. The shelf had it, for Yobu.
    INPUT none = {}; none.type = INPUT_MOUSE; SendInput(1, &none, sizeof none);
    wchar_t *w = wide(url, (int)n); AllowSetForegroundWindow(ASFW_ANY); INT_PTR r = (INT_PTR)ShellExecuteW(nullptr, L"open", w, nullptr, nullptr, SW_SHOWNORMAL); free(w); return r > 32;
}
/// 1: no other daemon of this person runs, and none will while this one does.
extern "C" int yobu_desk_only(const char *name, u64 n) {
    wchar_t *w = wide(name, (int)n); for (wchar_t *c = w; *c; c++) if (*c == '\\' || *c == '/' || *c == ':') *c = '_';
    wchar_t all[400]; swprintf(all, 400, L"Local\\Yobu-%.300s", w); free(w);
    return CreateMutexW(nullptr, FALSE, all) && GetLastError() != ERROR_ALREADY_EXISTS;
}

// ---------------------------------------------------------------------------------------------------------------- the key of the history

// Windows keeps it with the password of the person around it, as the keyring does on Linux.
static const wchar_t KEY[] = L"Yobu history";
/// 1: here it is; 0: there is none; below zero it could not be read.
extern "C" int yobu_desk_key(u8 *key) {
    CREDENTIALW *c = nullptr; if (!CredReadW(KEY, CRED_TYPE_GENERIC, 0, &c)) return GetLastError() == ERROR_NOT_FOUND ? 0 : -(int)GetLastError();
    int r = -1; if (c->CredentialBlobSize == 32) { memcpy(key, c->CredentialBlob, 32); r = 1; }
    SecureZeroMemory(c->CredentialBlob, c->CredentialBlobSize); CredFree(c); return r;
}
extern "C" int yobu_desk_keep(const u8 *key) {
    CREDENTIALW c = {}; wchar_t who[] = L"sqlcipher"; c.Type = CRED_TYPE_GENERIC; c.TargetName = (LPWSTR)KEY; c.UserName = who; c.CredentialBlob = (u8 *)key; c.CredentialBlobSize = 32; c.Persist = CRED_PERSIST_LOCAL_MACHINE;
    return CredWriteW(&c, 0);
}

// ---------------------------------------------------------------------------------------------------------------- the clipboard

enum Kind : u8 { NONE, DISPLAY, REGISTRY, CONTROL, SEAT, SHORTCUTS, DEVICE, SOURCE, OFFER, SHORTCUT };
struct Source { char *mimes[16]; int n; };
struct Obj { Kind kind; Source *s; };
static Obj objs[4096]; static int line = -1; static Out out; static u32 device, shortcut, owned, offer, offers = 0xff000000; static DWORD seen;
static UINT PNG, JFIF, MARK, NO_WATCH, NO_HISTORY, NO_CLOUD, IGNORE_ME, EFFECT, TASKBAR;
static const char CLIP_MARK[] = "application/x-yobu-clip", SECRET[] = "x-kde-passwordManagerHint", TEXT_[] = "text/plain;charset=utf-8";

struct Say {
    size_t at; u32 op;
    Say(u32 id, u32 o) : at(out.n), op(o) { u32 h[2] = { id, 0 }; put(out, h, 8); }
    Say &n(u32 v) { put(out, &v, 4); return *this; }
    Say &t(const char *s) { u32 k = (u32)strlen(s) + 1; n(k); put(out, s, k); static const u8 zero[4] = {}; put(out, zero, (4 - k % 4) % 4); return *this; }
    ~Say() { u32 w = (u32)(out.n - at) << 16 | op; memcpy(out.b + at + 4, &w, 4); }
};
static void give(int fd) { Say(0, 0).n((u32)fd); }
static void flush() { if (out.n) all_of(line, out.b, out.n); out.n = 0; }
static Obj &obj(u32 id) { static Obj none; if (id < 4096) return objs[id]; none = {}; return none; }

static bool there(UINT f) { return f && IsClipboardFormatAvailable(f); }
static bool open_clipboard() { for (int i = 0; i < 40; i++) { if (OpenClipboard(watcher)) return true; Sleep(5); } return false; }
/// Whether whoever filled it asks that nobody keeps it: password managers do.
static bool is_secret() {
    if (there(NO_WATCH) || there(IGNORE_ME)) return true;
    if (!there(NO_HISTORY)) return false;
    // The mark is there, and nobody can say what it says.
    if (!open_clipboard()) return true;
    HANDLE h = GetClipboardData(NO_HISTORY); DWORD *v = h ? (DWORD *)GlobalLock(h) : nullptr; bool no = v && GlobalSize(h) >= 4 && !*v; if (v) GlobalUnlock(h);
    CloseClipboard(); return no;
}
static void tell_clipboard() {
    DWORD now = GetClipboardSequenceNumber(); if (!device || now == seen) return;
    seen = now; if (offers == 0xffffffff) offers = 0xff000000;
    bool text = there(CF_UNICODETEXT), files = there(CF_HDROP);
    // A table of numbers comes with a picture of itself, which is not what was copied.
    bool picture = !text && !files && (there(PNG) || there(JFIF) || there(CF_DIBV5) || there(CF_DIB) || there(CF_BITMAP));
    if (!text && !files && !picture && !there(MARK)) { offer = 0; Say(device, 1).n(0); return; }
    offer = offers++; Say(device, 0).n(offer);
    if (is_secret()) Say(offer, 0).t(SECRET);
    if (there(MARK) || GetClipboardOwner() == watcher) Say(offer, 0).t(CLIP_MARK);
    if (files) Say(offer, 0).t("text/uri-list");
    if (text) Say(offer, 0).t(TEXT_);
    if (picture) Say(offer, 0).t(!there(PNG) && there(JFIF) ? "image/jpeg" : "image/png");
    Say(device, 1).n(offer);
}

/// A picture of Windows, packed as a DIB, as a PNG.
static void png_of(const u8 *dib, size_t n, Out &o) {
    const BITMAPINFOHEADER *h = (const BITMAPINFOHEADER *)dib; if (n < sizeof *h || h->biSize < sizeof *h || h->biSize > n) return;
    size_t head = h->biSize; if (h->biSize == sizeof *h && (h->biCompression == BI_BITFIELDS)) head += 12;
    if (h->biBitCount <= 8) head += (h->biClrUsed ? h->biClrUsed : 1u << h->biBitCount) * 4;
    if (head >= n) return;
    // It is a file of its own with fourteen bytes before it.
    Out file = {}; BITMAPFILEHEADER f = {}; f.bfType = 0x4d42; f.bfSize = (DWORD)(n + sizeof f); f.bfOffBits = (DWORD)(sizeof f + head); put(file, &f, sizeof f); put(file, dib, n);
    IWICImagingFactory *w = nullptr; IWICStream *in = nullptr, *to = nullptr; IWICBitmapDecoder *d = nullptr; IWICBitmapFrameDecode *p = nullptr; IWICBitmapEncoder *e = nullptr; IWICBitmapFrameEncode *q = nullptr; IStream *mem = nullptr; IWICBitmapSource *px = nullptr;
    if (SUCCEEDED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&w))) && SUCCEEDED(w->CreateStream(&in)) && SUCCEEDED(in->InitializeFromMemory((BYTE *)file.b, (DWORD)file.n))
        && SUCCEEDED(w->CreateDecoderFromStream(in, nullptr, WICDecodeMetadataCacheOnDemand, &d)) && SUCCEEDED(d->GetFrame(0, &p)) && SUCCEEDED(CreateStreamOnHGlobal(nullptr, TRUE, &mem))
        && SUCCEEDED(w->CreateEncoder(GUID_ContainerFormatPng, nullptr, &e)) && SUCCEEDED(e->Initialize(mem, WICBitmapEncoderNoCache)) && SUCCEEDED(e->CreateNewFrame(&q, nullptr)) && SUCCEEDED(q->Initialize(nullptr))) {
        // Thirty-two bits say nothing of whether the last eight are anything: mostly they are zeros, and the picture has none.
        bool clear = h->biBitCount == 32; if (clear) for (size_t i = head + 3; i < n; i += 4) if (dib[i]) { clear = false; break; }
        WICPixelFormatGUID as = h->biBitCount == 32 && !clear ? GUID_WICPixelFormat32bppBGRA : GUID_WICPixelFormat24bppBGR;
        STATSTG s = {}; HGLOBAL g = nullptr;
        if (SUCCEEDED(WICConvertBitmapSource(as, p, &px)) && SUCCEEDED(q->SetPixelFormat(&as)) && SUCCEEDED(q->WriteSource(px, nullptr)) && SUCCEEDED(q->Commit()) && SUCCEEDED(e->Commit()) && SUCCEEDED(mem->Stat(&s, STATFLAG_NONAME)) && SUCCEEDED(GetHGlobalFromStream(mem, &g))) { put(o, GlobalLock(g), (size_t)s.cbSize.QuadPart); GlobalUnlock(g); }
    }
    if (px) px->Release(); if (q) q->Release(); if (e) e->Release(); if (mem) mem->Release(); if (p) p->Release(); if (d) d->Release(); if (in) in->Release(); if (to) to->Release(); if (w) w->Release(); free(file.b);
}
/// A PNG or JPEG or WebP as a DIB, for the programs that know nothing else.
static HGLOBAL dib_of(const char *b, size_t n) {
    IWICImagingFactory *w = nullptr; IWICStream *in = nullptr; IWICBitmapDecoder *d = nullptr; IWICBitmapFrameDecode *p = nullptr; IWICBitmapSource *px = nullptr; HGLOBAL g = nullptr; UINT x = 0, y = 0;
    if (SUCCEEDED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&w))) && SUCCEEDED(w->CreateStream(&in)) && SUCCEEDED(in->InitializeFromMemory((BYTE *)b, (DWORD)n)) && SUCCEEDED(w->CreateDecoderFromStream(in, nullptr, WICDecodeMetadataCacheOnDemand, &d))
        && SUCCEEDED(d->GetFrame(0, &p)) && SUCCEEDED(WICConvertBitmapSource(GUID_WICPixelFormat32bppBGRA, p, &px)) && SUCCEEDED(px->GetSize(&x, &y)) && x && y && (u64)x * y <= 1u << 28 && (g = GlobalAlloc(GMEM_MOVEABLE, sizeof(BITMAPV5HEADER) + (size_t)x * y * 4))) {
        BITMAPV5HEADER *h = (BITMAPV5HEADER *)GlobalLock(g); memset(h, 0, sizeof *h); h->bV5Size = sizeof *h; h->bV5Width = (LONG)x; h->bV5Height = (LONG)y; h->bV5Planes = 1; h->bV5BitCount = 32; h->bV5Compression = BI_BITFIELDS; h->bV5SizeImage = x * y * 4;
        h->bV5RedMask = 0xff0000; h->bV5GreenMask = 0xff00; h->bV5BlueMask = 0xff; h->bV5AlphaMask = 0xff000000; h->bV5CSType = LCS_sRGB; h->bV5Intent = LCS_GM_IMAGES;
        u8 *to = (u8 *)(h + 1); bool ok = true;
        // From the lowest line up.
        for (UINT i = 0; i < y && ok; i++) { WICRect r = { 0, (INT)i, (INT)x, 1 }; ok = SUCCEEDED(px->CopyPixels(&r, x * 4, x * 4, to + (size_t)(y - 1 - i) * x * 4)); }
        GlobalUnlock(g); if (!ok) { GlobalFree(g); g = nullptr; }
    }
    if (px) px->Release(); if (p) p->Release(); if (d) d->Release(); if (in) in->Release(); if (w) w->Release(); return g;
}
static void put_uri(Out &o, const wchar_t *path) {
    Out p = {}; put16(p, path, -1); size_t n = strlen(p.b); put(o, "file://"); if (n > 1 && p.b[1] == ':') put(o, "/");
    for (size_t i = 0; i < n; i++) { u8 c = (u8)p.b[i]; if (c == '\\') put(o, "/"); else if ((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || strchr("-._~/:()!$&'*+,;=@", c)) put(o, &c, 1); else { char t[4]; snprintf(t, 4, "%%%02X", c); put(o, t); } }
    put(o, "\r\n"); free(p.b);
}
struct Job { int to; UINT format; void *b; size_t n; };
/// Takes what was read to whoever asked. A picture is made here, away from the messages.
static DWORD WINAPI hand_on(void *p) {
    Job *j = (Job *)p; Out o = {};
    if (j->format == CF_UNICODETEXT) { const wchar_t *w = (const wchar_t *)j->b; int n = (int)wcsnlen(w, j->n / 2); if (n) put16(o, w, n); }
    else if (j->format == CF_DIBV5) { CoInitializeEx(nullptr, COINIT_MULTITHREADED); png_of((u8 *)j->b, j->n, o); CoUninitialize(); }
    else put(o, j->b, j->n);
    if (o.n) all_of(j->to, o.b, o.n);
    yobu_shut(j->to); if (o.b) { SecureZeroMemory(o.b, o.n); free(o.b); } SecureZeroMemory(j->b, j->n); free(j->b); free(j); return 0;
}
/// `most`: past this many bytes nobody wants them.
static void read_clipboard(const char *mime, int to) {
    UINT f = !strcmp(mime, "text/uri-list") ? CF_HDROP : !strncmp(mime, "text/", 5) ? CF_UNICODETEXT : !strcmp(mime, "image/jpeg") ? JFIF : there(PNG) ? PNG : CF_DIBV5;
    Job *j = (Job *)calloc(1, sizeof(Job)); if (!j) abort(); j->to = to; j->format = f;
    // What was copied since would be read under the name of what was there before.
    if (GetClipboardSequenceNumber() == seen && open_clipboard()) {
        // Also what was copied while this waited for it, perhaps by a password manager. From here on nobody else can.
        HANDLE h = GetClipboardSequenceNumber() == seen ? GetClipboardData(f) : nullptr;
        if (h && f == CF_HDROP) { Out o = {}; UINT n = DragQueryFileW((HDROP)h, 0xffffffff, nullptr, 0); wchar_t *w = (wchar_t *)malloc(32768 * 2); if (!w) abort(); for (UINT i = 0; i < n; i++) if (DragQueryFileW((HDROP)h, i, w, 32768)) put_uri(o, w); free(w); j->b = o.b; j->n = o.n; }
        else if (h) { size_t n = GlobalSize(h); void *b = GlobalLock(h); if (b && (j->b = malloc(n + 2))) { memcpy(j->b, b, n); j->n = n; } if (b) GlobalUnlock(h); }
        CloseClipboard();
    }
    HANDLE t = j->b ? CreateThread(nullptr, 0, hand_on, j, 0, nullptr) : nullptr; if (t) CloseHandle(t); else { yobu_shut(to); free(j->b); free(j); }
}

/// What the daemon has put on the clipboard, for the program that asks for a picture in another form.
static Out held;
static bool fetch(u32 source, const char *mime, Out &to) {
    int e[2]; if (yobu_pair(e)) return false;
    give(e[1]); Say(source, 0).t(mime); flush(); to.n = 0;
    for (;;) { if (to.room < to.n + 1048577) { to.room = to.room * 2 + 1048577; to.b = (char *)realloc(to.b, to.room); if (!to.b) abort(); } long long k = yobu_recv(e[0], to.b + to.n, 1048576, 0); if (k <= 0) break; to.n += (size_t)k; }
    yobu_shut(e[0]); return to.n > 0;
}
static bool lay(UINT f, const void *b, size_t n) { HGLOBAL g = GlobalAlloc(GMEM_MOVEABLE, n ? n : 1); if (!g) return false; memcpy(GlobalLock(g), b, n); GlobalUnlock(g); if (SetClipboardData(f, g)) return true; GlobalFree(g); return false; }
static int hex_of(char c) { return c >= '0' && c <= '9' ? c - '0' : (c | 32) >= 'a' && (c | 32) <= 'f' ? (c | 32) - 'a' + 10 : -1; }
/// The files of a list of addresses, as Explorer copies them.
static void lay_files(const char *b, size_t n) {
    Out all = {}; DROPFILES d = {}; d.pFiles = sizeof d; d.fWide = TRUE; put(all, &d, sizeof d); int many = 0;
    for (size_t at = 0; at < n;) {
        size_t end = at; while (end < n && b[end] != '\n' && b[end] != '\r') end++;
        if (end - at > 8 && !_strnicmp(b + at, "file:///", 8)) {
            Out p = {}; for (size_t i = at + 8; i < end; i++) { char c = b[i]; if (c == '%' && i + 2 < end && hex_of(b[i + 1]) >= 0 && hex_of(b[i + 2]) >= 0) { c = (char)(hex_of(b[i + 1]) * 16 + hex_of(b[i + 2])); i += 2; } if (c == '/') c = '\\'; put(p, &c, 1); }
            wchar_t *w = wide(p.b, (int)p.n); put(all, w, (wcslen(w) + 1) * 2); free(w); free(p.b); many++;
        }
        at = end + 1;
    }
    put(all, L"", 2); if (many) { lay(CF_HDROP, all.b, all.n); DWORD copy = 1; lay(EFFECT, &copy, 4); } free(all.b);
}
static void lay_text(const char *b, size_t n) { wchar_t *w = wide(b, (int)n); lay(CF_UNICODETEXT, w, (wcslen(w) + 1) * 2); SecureZeroMemory(w, wcslen(w) * 2); free(w); }
static void set_clipboard(u32 id) {
    Source *s = obj(id).s; if (!s || !s->n) return;
    const char *mime = s->mimes[0]; bool secret = false; for (int i = 0; i < s->n; i++) if (!strcmp(s->mimes[i], SECRET)) secret = true;
    Out now = {}; if (!fetch(id, mime, now) || !open_clipboard()) { if (now.b) SecureZeroMemory(now.b, now.n); free(now.b); Say(id, 1); return; }
    // When the last one was from here as well, this takes `held` away (WM_DESTROYCLIPBOARD) before it returns.
    EmptyClipboard(); held = now;
    // Windows' own history and its cloud leave out what is covered here.
    if (secret) { DWORD no = 0; lay(NO_WATCH, &no, 4); lay(NO_HISTORY, &no, 4); lay(NO_CLOUD, &no, 4); }
    lay(MARK, "1", 1);
    if (!strcmp(mime, "text/uri-list")) { lay_files(held.b, held.n); lay_text(held.b, held.n); }
    else if (!strncmp(mime, "image/", 6)) { lay(!strcmp(mime, "image/png") ? PNG : !strcmp(mime, "image/jpeg") ? JFIF : RegisterClipboardFormatA(mime), held.b, held.n); SetClipboardData(CF_DIBV5, nullptr); }
    else lay_text(held.b, held.n);
    CloseClipboard();
    if (strncmp(mime, "image/", 6)) { SecureZeroMemory(held.b, held.n); free(held.b); held = {}; }
    if (owned && owned != id && obj(owned).s) Say(owned, 1);
    owned = id;
}
static void lay_dib() { if (!held.n) return; HGLOBAL g = dib_of(held.b, held.n); if (g && !SetClipboardData(CF_DIBV5, g)) GlobalFree(g); }

// ---------------------------------------------------------------------------------------------------------------- the icon beside the clock

static NOTIFYICONDATAW icon; static wchar_t note[100] = L"Yobu"; static SRWLOCK note_lock = SRWLOCK_INIT; static char door[600];
enum { TRAY = WM_APP + 1, NOTE, APPS, KEYS, SHOW = 1, SETTINGS, QUIT };
static void place_icon(DWORD what) { AcquireSRWLockShared(&note_lock); wcscpy_s(icon.szTip, note); ReleaseSRWLockShared(&note_lock); Shell_NotifyIconW(what, &icon); }
/// The shelf itself has the class of the settings, which are a window like others, but is no window of the taskbar.
static bool shelf(HWND h) { wchar_t c[8] = L""; return GetClassNameW(h, c, 8) && !wcscmp(c, L"Yobu") && GetWindowLongPtrW(h, GWL_EXSTYLE) & WS_EX_TOOLWINDOW; }
static void CALLBACK fronted(HWINEVENTHOOK, DWORD, HWND h, LONG, LONG, DWORD, DWORD) { if (h && !passing(h) && !shelf(h)) last = h; }
/// The keys, or a click on the icon. Before the daemon has asked for them they wait until it does.
static bool early;
static void pressed() {
    if (!shortcut) { early = true; return; }
    // The window is in front again before the shelf opens: it is where a paste goes, and what the shelf gives the keyboard back to.
    HWND now = GetForegroundWindow(); if (now != worked_in()) SetForegroundWindow(last);
    // While Start or the search is open Windows gives the front to nobody else: that goes first. The shelf asks until it has gone.
    now = GetForegroundWindow();
    if (now && over_all(now)) { INPUT esc[2] = {}; for (INPUT &i : esc) { i.type = INPUT_KEYBOARD; i.ki.wVk = VK_ESCAPE; } esc[1].ki.dwFlags = KEYEVENTF_KEYUP; SendInput(2, esc, sizeof *esc); }
    Say(shortcut, 0).n(0).n(0).n(0);
}
/// The keys that call the shelf, `vk` 0 for none. The daemon chooses them, and this thread, which hears of them, takes them.
struct Chosen { UINT mods, vk; wchar_t name[64]; };
static Chosen chosen;
static Chosen chosen_now() { AcquireSRWLockShared(&note_lock); Chosen c = chosen; ReleaseSRWLockShared(&note_lock); return c; }
static void take_keys() { UnregisterHotKey(watcher, 1); Chosen c = chosen_now(); if (c.vk) RegisterHotKey(watcher, 1, c.mods | MOD_NOREPEAT, c.vk); }
/// 0 when Windows or another program has them. `held` as in `keys.blood`.
extern "C" int yobu_desk_keys(u32 held_keys, u32 vk, const char *name, u64 n) {
    if (vk > 0xff) { SHORT at = VkKeyScanW((wchar_t)(vk - 0x100)); if (at == -1) return 0; vk = at & 0xff; }
    Chosen c = {}; c.vk = vk; c.mods = (held_keys & 1 ? MOD_SHIFT : 0) | (held_keys & 4 ? MOD_CONTROL : 0) | (held_keys & 8 ? MOD_ALT : 0) | (held_keys & 64 ? MOD_WIN : 0);
    wchar_t *w = wide(name, (int)n); wcsncpy_s(c.name, w, _TRUNCATE); free(w);
    Chosen old = chosen_now(); if (old.vk == c.vk && old.mods == c.mods) return 1;
    if (!RegisterHotKey(nullptr, 2, c.mods | MOD_NOREPEAT, c.vk)) return 0;
    UnregisterHotKey(nullptr, 2);
    AcquireSRWLockExclusive(&note_lock); chosen = c; ReleaseSRWLockExclusive(&note_lock);
    // The shelf says it while it is empty: nothing else tells which one it became.
    SetEnvironmentVariableW(L"YOBU_KEYS", c.name);
    if (watcher) PostMessageW(watcher, KEYS, 0, 0);
    return 1;
}
extern "C" long long yobu_desk_keys_now(char *out, u64 room) { Chosen c = chosen_now(); Out o = {}; put(o, ""); put16(o, c.name, -1); size_t k = strlen(o.b); if (k > room) k = 0; memcpy(out, o.b, k); free(o.b); return (long long)k; }
/// Says a word to the daemon's own door, as the command line does.
static void ask_door(const char *line) { int e = yobu_dial(door, strlen(door)); if (e < 0) return; AllowSetForegroundWindow(ASFW_ANY); all_of(e, line, strlen(line)); char b[256]; yobu_recv(e, b, sizeof b, 0); yobu_shut(e); }
static DWORD WINAPI ask_settings(void *) { ask_door("{\"method\":\"settings\"}\n"); return 0; }
static void menu(HWND h) {
    wchar_t open[90] = L"Open Yobu"; Chosen keys = chosen_now(); if (keys.vk) { wcscat_s(open, L"\t"); wcscat_s(open, keys.name); }
    HMENU m = CreatePopupMenu(); AppendMenuW(m, MF_STRING, SHOW, open); AppendMenuW(m, MF_STRING, SETTINGS, L"Settings"); AppendMenuW(m, MF_SEPARATOR, 0, nullptr); AppendMenuW(m, MF_STRING, QUIT, L"Quit"); SetMenuDefaultItem(m, SHOW, FALSE);
    POINT p; GetCursorPos(&p); SetForegroundWindow(h);
    int c = TrackPopupMenu(m, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, p.x, p.y, 0, h, nullptr); DestroyMenu(m); PostMessageW(h, WM_NULL, 0, 0);
    if (c == SHOW) pressed();
    if (c == SETTINGS) { HANDLE t = CreateThread(nullptr, 0, ask_settings, nullptr, 0, nullptr); if (t) CloseHandle(t); }
    if (c == QUIT && device) Say(device, 2);
}
/// What stands at the icon. It takes effect at once, from whichever thread.
extern "C" void yobu_desk_note(const char *text, u64 n) { wchar_t *w = wide(text, (int)n); AcquireSRWLockExclusive(&note_lock); bool other = wcsncmp(note, w, 99) != 0; wcsncpy_s(note, w, _TRUNCATE); ReleaseSRWLockExclusive(&note_lock); free(w); if (other && watcher) PostMessageW(watcher, NOTE, 0, 0); }


static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM a, LPARAM b) {
    switch (m) {
        // Many at once when something is installed: read when it is quiet again.
        case APPS: SetTimer(h, APPS, 1000, nullptr); return 0;
        case WM_TIMER: if (a == APPS) { KillTimer(h, APPS); yobu_apps_look(); } return 0;
        case WM_CLIPBOARDUPDATE: tell_clipboard(); return 0;
        // While others are chosen in the settings they are only shown to those.
        case WM_HOTKEY: { HWND f = GetForegroundWindow(); if (f && GetPropW(f, L"Yobu.keys")) PostMessageW(f, RegisterWindowMessageW(L"Yobu.keys"), 0, 0); else pressed(); return 0; }
        case KEYS: take_keys(); return 0;
        case WM_RENDERFORMAT: if (a == CF_DIBV5) lay_dib(); return 0;
        case WM_RENDERALLFORMATS: if (held.n && open_clipboard()) { if (GetClipboardOwner() == h) lay_dib(); CloseClipboard(); } return 0;
        // Something else is on it now.
        case WM_DESTROYCLIPBOARD: if (held.b) { free(held.b); held = {}; } return 0;
        case TRAY: if (LOWORD(b) == WM_LBUTTONUP) pressed(); else if (LOWORD(b) == WM_RBUTTONUP || LOWORD(b) == WM_CONTEXTMENU) menu(h); return 0;
        case NOTE: place_icon(NIM_MODIFY); return 0;
        case WM_ENDSESSION: if (a && device) { Say(device, 2); flush(); } return 0;
    }
    if (m == TASKBAR && TASKBAR) { place_icon(NIM_ADD); return 0; }
    return DefWindowProcW(h, m, a, b);
}

static const struct { const char *name; Kind kind; } GLOBALS[] = { { "ext_data_control_manager_v1", CONTROL }, { "wl_seat", SEAT }, { "hyprland_global_shortcuts_manager_v1", SHORTCUTS } };
static int fds[64], fds_n;
static int take_fd() { if (!fds_n) return -1; int f = fds[0]; memmove(fds, fds + 1, --fds_n * sizeof *fds); return f; }
static void gone(u32 id) { Source *s = obj(id).s; if (s) { for (int i = 0; i < s->n; i++) free(s->mimes[i]); free(s); } obj(id) = {}; if (owned == id) owned = 0; Say(1, 1).n(id); }

static void heard(u32 id, u32 op, const u32 *a, u32 n) {
    auto arg = [&](u32 i) { return i < n ? a[i] : 0u; };
    if (id >= 0xff000000) {
        if (op == 0) { int to = take_fd(); if (to < 0) return; if (id == offer && n > 1 && ((char *)(a + 1))[arg(0) - 1] == 0) read_clipboard((const char *)(a + 1), to); else yobu_shut(to); }
        return;
    }
    switch (obj(id).kind) {
        case DISPLAY: if (op == 0) { Say(arg(0), 0).n(0); Say(1, 1).n(arg(0)); } else if (op == 1) { obj(arg(0)) = { REGISTRY }; for (u32 i = 0; i < 3; i++) Say(arg(0), 0).n(i + 1).t(GLOBALS[i].name).n(1); } break;
        case REGISTRY: { u32 k = 2 + (arg(1) + 3) / 4; if (arg(0) >= 1 && arg(0) <= 3) { obj(arg(k + 1)) = { GLOBALS[arg(0) - 1].kind }; if (GLOBALS[arg(0) - 1].kind == SEAT) Say(arg(k + 1), 0).n(0); } break; }
        case CONTROL: if (op == 0) { obj(arg(0)) = { SOURCE, (Source *)calloc(1, sizeof(Source)) }; } else if (op == 1) { obj(arg(0)) = { DEVICE }; device = arg(0); seen = GetClipboardSequenceNumber() - 1; tell_clipboard(); } break;
        case DEVICE: if (op == 0 && arg(0)) set_clipboard(arg(0)); else if (op == 1) { device = 0; gone(id); } break;
        case SOURCE: { Source *s = obj(id).s; if (op == 0 && s && s->n < 16 && n > 1) s->mimes[s->n++] = _strdup((const char *)(a + 1)); else if (op == 1) gone(id); break; }
        case SHORTCUTS: if (op == 0) { obj(arg(0)) = { SHORTCUT }; shortcut = arg(0); if (early) pressed(); early = false; } break;
        default: break;
    }
}

static DWORD WINAPI run(void *) {
    SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2); CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    PNG = RegisterClipboardFormatW(L"PNG"); JFIF = RegisterClipboardFormatW(L"JFIF"); MARK = RegisterClipboardFormatA(CLIP_MARK); NO_WATCH = RegisterClipboardFormatW(L"ExcludeClipboardContentFromMonitorProcessing"); NO_HISTORY = RegisterClipboardFormatW(L"CanIncludeInClipboardHistory");
    NO_CLOUD = RegisterClipboardFormatW(L"CanUploadToCloudClipboard"); IGNORE_ME = RegisterClipboardFormatW(L"Clipboard Viewer Ignore"); EFFECT = RegisterClipboardFormatW(L"Preferred DropEffect"); TASKBAR = RegisterWindowMessageW(L"TaskbarCreated");
    HINSTANCE me = GetModuleHandleW(nullptr); WNDCLASSEXW c = { sizeof c }; c.lpfnWndProc = proc; c.hInstance = me; c.lpszClassName = L"Yobu daemon"; RegisterClassExW(&c);
    // A window that is never shown. One for messages only would not hear of the taskbar.
    watcher = CreateWindowExW(WS_EX_TOOLWINDOW, L"Yobu daemon", L"", WS_POPUP, 0, 0, 0, 0, nullptr, nullptr, me, nullptr);
    if (!watcher) { yobu_shut(line); return 1; }
    fronted(nullptr, 0, GetForegroundWindow(), 0, 0, 0, 0); SetWinEventHook(EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND, nullptr, fronted, 0, 0, WINEVENT_OUTOFCONTEXT);
    AddClipboardFormatListener(watcher); yobu_apps_tell(watcher, APPS);
    take_keys();
    icon.cbSize = sizeof icon; icon.hWnd = watcher; icon.uID = 1; icon.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP; icon.uCallbackMessage = TRAY;
    icon.hIcon = (HICON)yobu_icon(1);
    place_icon(NIM_ADD);
    objs[1] = { DISPLAY }; HANDLE told = WSACreateEvent(); WSAEventSelect((SOCKET)line, told, FD_READ | FD_CLOSE);
    static u8 in[1 << 17]; size_t n = 0;
    for (;;) {
        DWORD r = MsgWaitForMultipleObjectsEx(1, &told, INFINITE, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
        if (r == WAIT_OBJECT_0) {
            WSANETWORKEVENTS e; WSAEnumNetworkEvents((SOCKET)line, told, &e);
            for (;;) {
                int k = recv((SOCKET)line, (char *)in + n, (int)(sizeof in - n), 0);
                if (k == 0 || (k < 0 && WSAGetLastError() != WSAEWOULDBLOCK)) { Shell_NotifyIconW(NIM_DELETE, &icon); DestroyWindow(watcher); return 0; }
                if (k < 0) break;
                n += k; size_t at = 0;
                while (n - at >= 8) {
                    u32 h[2]; memcpy(h, in + at, 8); u32 size = h[1] >> 16; if (size < 8) size = 8; if (n - at < size) break;
                    if (!h[0]) { if (fds_n < 64) fds[fds_n++] = *(int *)(in + at + 8); } else heard(h[0], h[1] & 0xffff, (u32 *)(in + at + 8), (size - 8) / 4);
                    at += size;
                }
                memmove(in, in + at, n - at); n -= at;
            }
        }
        MSG m; while (PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE)) DispatchMessageW(&m);
        flush();
    }
}
/// Begins, and answers the end that `Clip` talks through. `path`: the daemon's own door, for the menu of the icon.
extern "C" int yobu_desk_open_line(const char *path, u64 n) {
    int e[2]; int bad = yobu_pair(e); if (bad) return bad;
    if (n < sizeof door) { memcpy(door, path, n); door[n] = 0; }
    line = e[1]; HANDLE h = CreateThread(nullptr, 0, run, nullptr, 0, nullptr); if (!h) { yobu_shut(e[0]); yobu_shut(e[1]); return -5; }
    CloseHandle(h); return e[0];
}
