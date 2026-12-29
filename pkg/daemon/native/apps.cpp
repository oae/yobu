// The applications of this computer, as the Start menu has them: the folder that Windows calls `AppsFolder`. Reading it takes a few
// tenths of a second, so a thread does that, and its last answer is kept until something is installed or removed.
//
// The folder gives each a name of its own (`id`), and only by that is one started.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#define UNICODE
#define _WIN32_WINNT 0x0A00
#define NTDDI_VERSION 0x0A000008
#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <knownfolders.h>
#include <shlguid.h>
#include <exdisp.h>
#include <shldisp.h>
#include <servprov.h>
#include <stdlib.h>
#include <string.h>

typedef unsigned char u8;
typedef unsigned long long u64;

/// A pointer to a part of Windows, given back at the end.
template <class T> struct Com { T *p = nullptr; Com() {} Com(const Com &) = delete; ~Com() { if (p) p->Release(); } T *operator->() { return p; } T **at() { return &p; } };
#define ASK(c) __uuidof(*(c).p), (void **)(c).at()

struct Text { char *b; size_t n, room; };
static void add(Text &t, const wchar_t *w) {
    int k = w ? WideCharToMultiByte(CP_UTF8, 0, w, -1, nullptr, 0, nullptr, nullptr) : 1; if (k < 1) k = 1;
    if (t.n + k > t.room) { t.room = (t.n + k) * 2; t.b = (char *)realloc(t.b, t.room); if (!t.b) abort(); }
    t.b[t.n + k - 1] = 0; if (w) WideCharToMultiByte(CP_UTF8, 0, w, -1, t.b + t.n, k, nullptr, nullptr);
    t.n += k;
}

static SRWLOCK door = SRWLOCK_INIT; static CONDITION_VARIABLE fresh = CONDITION_VARIABLE_INIT;
/// What was read last; `read` counts how often. `again`: something changed while a thread was reading.
static Text list; static u64 read, when; static bool busy, again, watching; static HWND told;

static const PROPERTYKEY TARGET = { { 0xb9b4b3fc, 0x2b51, 0x4a42, { 0xb5, 0xd8, 0x32, 0x41, 0x46, 0xaf, 0xcf, 0x25 } }, 2 };
static const PROPERTYKEY WORDS = { { 0x436f2667, 0x14e2, 0x4feb, { 0xb3, 0x0a, 0x14, 0x6c, 0x53, 0xb5, 0xb6, 0x74 } }, 100 };
static bool ends(const wchar_t *s, const wchar_t *with) { size_t n = wcslen(s), k = wcslen(with); return n >= k && !_wcsicmp(s + n - k, with); }
/// Pages, help and what takes a program away again stand in the Start menu as well, and are no applications.
static bool other(const wchar_t *target) {
    static const wchar_t *const not_these[] = { L".url", L".htm", L".html", L".chm", L".hlp", L".pdf", L".txt", L".rtf", L".md", L".doc", L".docx", L".xml", L".ini" };
    for (const wchar_t *e : not_these) if (ends(target, e)) return true;
    const wchar_t *n = wcsrchr(target, L'\\'); n = n ? n + 1 : target;
    return !_wcsnicmp(n, L"unins", 5) || !_wcsicmp(n, L"msiexec.exe");
}
/// All of them, four texts each with a zero behind it: the id, the name, what it leads to, and the words that go with that.
static bool gather(Text &out) {
    Com<IShellItem> folder; Com<IEnumShellItems> all; IShellItem *i = nullptr;
    if (SHGetKnownFolderItem(FOLDERID_AppsFolder, KF_FLAG_DEFAULT, nullptr, ASK(folder)) || folder->BindToHandler(nullptr, BHID_EnumItems, ASK(all))) return false;
    for (int n = 0; n < 5000 && all->Next(1, &i, nullptr) == S_OK; n++) {
        LPWSTR id = nullptr, name = nullptr, target = nullptr, words = nullptr; Com<IShellItem2> more;
        i->GetDisplayName(SIGDN_PARENTRELATIVEPARSING, &id); i->GetDisplayName(SIGDN_NORMALDISPLAY, &name);
        if (!i->QueryInterface(ASK(more))) { more->GetString(TARGET, &target); more->GetString(WORDS, &words); }
        if (id && name && !(target && other(target))) { add(out, id); add(out, name); add(out, target); add(out, words); }
        CoTaskMemFree(id); CoTaskMemFree(name); CoTaskMemFree(target); CoTaskMemFree(words); i->Release();
    }
    return true;
}
/// Has `told` hear when the Start menu changes.
static void watch(HWND h, UINT with) {
    PIDLIST_ABSOLUTE at[3] = {}; SHChangeNotifyEntry e[3]; int n = 0;
    static const KNOWNFOLDERID *const these[] = { &FOLDERID_AppsFolder, &FOLDERID_Programs, &FOLDERID_CommonPrograms };
    for (const KNOWNFOLDERID *f : these) if (!SHGetKnownFolderIDList(*f, 0, nullptr, &at[n])) { e[n] = { at[n], TRUE }; n++; }
    if (n) SHChangeNotifyRegister(h, SHCNRF_ShellLevel | SHCNRF_InterruptLevel, SHCNE_CREATE | SHCNE_DELETE | SHCNE_MKDIR | SHCNE_RMDIR | SHCNE_RENAMEITEM | SHCNE_RENAMEFOLDER | SHCNE_UPDATEITEM | SHCNE_UPDATEDIR, with, n, e);
    while (n) CoTaskMemFree(at[--n]);
}
static UINT change;
static DWORD WINAPI look(void *) {
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL); CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    for (bool more = true; more;) {
        // Before it is read, or what changes meanwhile would be missed.
        if (!watching && told) { watch(told, change); watching = true; }
        Text now = {}; bool well = gather(now); void *old = now.b;
        AcquireSRWLockExclusive(&door);
        if (well) { old = list.b; list = now; when = GetTickCount64(); }
        read++; more = again; again = false; busy = more; ReleaseSRWLockExclusive(&door); WakeAllConditionVariable(&fresh); free(old);
    }
    CoUninitialize(); return 0;
}
/// Reads them again, beside everything else.
extern "C" void yobu_apps_look(void) {
    AcquireSRWLockExclusive(&door); bool begin = !busy; if (busy) again = true; else busy = true; ReleaseSRWLockExclusive(&door);
    if (!begin) return;
    HANDLE t = CreateThread(nullptr, 0, look, nullptr, 0, nullptr); if (t) { CloseHandle(t); return; }
    AcquireSRWLockExclusive(&door); busy = false; read++; ReleaseSRWLockExclusive(&door); WakeAllConditionVariable(&fresh);
}
/// The same when nobody did so yet: the shelf may soon ask for them.
extern "C" void yobu_apps_first(void) { AcquireSRWLockExclusive(&door); bool never = !read && !busy; ReleaseSRWLockExclusive(&door); if (never) yobu_apps_look(); }
/// `h` gets the message `with` when the Start menu changes, from the first reading on.
void yobu_apps_tell(HWND h, UINT with) { change = with; told = h; }
/// The last answer: its length, and itself when it has room there. The first one of all is waited for.
extern "C" long long yobu_apps_list(char *out, u64 room) {
    AcquireSRWLockExclusive(&door); bool never = !read, old = GetTickCount64() - when > 600000; ReleaseSRWLockExclusive(&door);
    if (never || old) yobu_apps_look();
    AcquireSRWLockExclusive(&door); u64 until = GetTickCount64() + 3000;
    while (!read) { u64 now = GetTickCount64(); if (now >= until || !SleepConditionVariableSRW(&fresh, &door, (DWORD)(until - now), 0)) break; }
    long long n = (long long)list.n; if (list.n && list.n <= room) memcpy(out, list.b, list.n);
    ReleaseSRWLockExclusive(&door); return n;
}

// ---------------------------------------------------------------------------------------------------------------- starting one

/// Has the desktop itself start it, as a click on it does: so it gets nothing of Yobu's, neither its surroundings nor its place among the
/// processes, and Windows' own questions come up as always.
static bool by_desktop(const wchar_t *what) {
    Com<IShellWindows> all; Com<IDispatch> desk; Com<IServiceProvider> gives; Com<IShellBrowser> browser; Com<IShellView> view; Com<IDispatch> back, app; Com<IShellFolderViewDual> dual; Com<IShellDispatch2> shell;
    VARIANT at, none; VariantInit(&at); VariantInit(&none); at.vt = VT_I4; at.lVal = CSIDL_DESKTOP; long window = 0;
    if (CoCreateInstance(CLSID_ShellWindows, nullptr, CLSCTX_LOCAL_SERVER, ASK(all)) || all->FindWindowSW(&at, &none, SWC_DESKTOP, &window, SWFO_NEEDDISPATCH, desk.at()) != S_OK || !desk.p) return false;
    if (desk->QueryInterface(ASK(gives)) || gives->QueryService(SID_STopLevelBrowser, ASK(browser)) || browser->QueryActiveShellView(view.at())) return false;
    if (view->GetItemObject(SVGIO_BACKGROUND, ASK(back)) || back->QueryInterface(ASK(dual)) || dual->get_Application(app.at()) || app->QueryInterface(ASK(shell))) return false;
    BSTR s = SysAllocString(what); HRESULT r = shell->ShellExecute(s, none, none, none, none); SysFreeString(s); return r == S_OK;
}
/// 0 none, 1 it is being started, 2 it was, 3 it was not.
static volatile LONG begun;
static DWORD WINAPI start(void *p) {
    wchar_t *what = (wchar_t *)p; CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE); bool well = false;
    { Com<IShellItem> there; if (!SHCreateItemFromParsingName(what, nullptr, ASK(there))) well = by_desktop(what) || (INT_PTR)ShellExecuteW(nullptr, nullptr, what, nullptr, nullptr, SW_SHOWNORMAL) > 32; }
    free(what); CoUninitialize(); InterlockedExchange(&begun, well ? 2 : 3); return 0;
}
/// Starts the one with this id. 0: another one is still under way.
extern "C" int yobu_apps_start(const char *id, u64 n) {
    if (!n || n > 2000 || InterlockedExchange(&begun, 1) == 1) return 0;
    static const wchar_t FOLDER[] = L"shell:AppsFolder\\"; size_t f = sizeof FOLDER / sizeof *FOLDER - 1;
    wchar_t *w = (wchar_t *)calloc(f + n + 1, sizeof *w); if (!w) abort();
    memcpy(w, FOLDER, sizeof FOLDER); MultiByteToWideChar(CP_UTF8, 0, id, (int)n, w + f, (int)n);
    // Only who has the last key or click may let another program come to the front. The shelf had it, for Yobu.
    INPUT none = {}; none.type = INPUT_MOUSE; SendInput(1, &none, sizeof none); AllowSetForegroundWindow(ASFW_ANY);
    HANDLE t = CreateThread(nullptr, 0, start, w, 0, nullptr); if (t) { CloseHandle(t); return 1; }
    free(w); InterlockedExchange(&begun, 3); return 1;
}
/// How that went: -1 nobody knows yet, else 0 or 1.
extern "C" int yobu_apps_begun(void) { LONG b = begun; return b == 1 ? -1 : b == 2; }
