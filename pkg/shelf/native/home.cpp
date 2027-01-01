// Where Yobu lives on Windows: its place among the programs of the person, what starts it when they sign in, and how it goes again.
#define UNICODE
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <commctrl.h>
#include <tlhelp32.h>
#include <wincred.h>
#include <userenv.h>
#include <stdlib.h>
#include <wchar.h>

typedef unsigned long long u64;
static const wchar_t RUN[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", ENTRY[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Yobu";
static wchar_t dir[MAX_PATH];
/// The folder that this program lies in, without a slash at its end.
static bool here() { DWORD n = GetModuleFileNameW(nullptr, dir, MAX_PATH); if (!n || n >= MAX_PATH) return false; wchar_t *s = wcsrchr(dir, L'\\'); if (!s) return false; *s = 0; return true; }
static void set(HKEY k, const wchar_t *name, const wchar_t *text) { RegSetValueExW(k, name, 0, REG_SZ, (const BYTE *)text, (DWORD)((wcslen(text) + 1) * 2)); }
static bool link_path(wchar_t *out) { PWSTR p = nullptr; bool ok = SUCCEEDED(SHGetKnownFolderPath(FOLDERID_Programs, 0, nullptr, &p)); if (ok) swprintf(out, MAX_PATH, L"%ls\\Yobu.lnk", p); CoTaskMemFree(p); return ok; }

/// Ends the programs of Yobu that run from this folder, but not this one. `apart`: only when one of them belongs to another desktop. `keep`: what
/// an update has put aside stays.
static void stop(bool apart, bool keep) {
    if (!here()) return;
    size_t n = wcslen(dir); HANDLE all = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0); if (all == INVALID_HANDLE_VALUE) return;
    PROCESSENTRY32W e = { sizeof e }; HANDLE left[32]; DWORD k = 0, mine = 0; bool other = false;
    ProcessIdToSessionId(GetCurrentProcessId(), &mine);
    for (BOOL more = Process32FirstW(all, &e); more; more = Process32NextW(all, &e)) {
        if (_wcsnicmp(e.szExeFile, L"yobu", 4) || e.th32ProcessID == GetCurrentProcessId()) continue;
        HANDLE p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_TERMINATE | SYNCHRONIZE, FALSE, e.th32ProcessID); if (!p) continue;
        wchar_t at[MAX_PATH]; DWORD room = MAX_PATH; bool ours = QueryFullProcessImageNameW(p, 0, at, &room) && !_wcsnicmp(at, dir, n) && at[n] == L'\\' && _wcsnicmp(at + n + 1, L"yobu-setup", 10);
        DWORD its = mine; ProcessIdToSessionId(e.th32ProcessID, &its); if (ours && its != mine) other = true;
        if (ours && k < 32) left[k++] = p; else CloseHandle(p);
    }
    CloseHandle(all); bool go = other || !apart;
    if (go) for (DWORD i = 0; i < k; i++) TerminateProcess(left[i], 0);
    if (go && k) WaitForMultipleObjects(k, left, TRUE, 3000); while (k) CloseHandle(left[--k]);
    if (apart || keep) return;
    // What an update has put aside, because it still ran.
    wchar_t old[MAX_PATH]; swprintf(old, MAX_PATH, L"%ls\\*.old", dir); WIN32_FIND_DATAW f; HANDLE h = FindFirstFileW(old, &f);
    if (h != INVALID_HANDLE_VALUE) { do { swprintf(old, MAX_PATH, L"%ls\\%ls", dir, f.cFileName); DeleteFileW(old); } while (FindNextFileW(h, &f)); FindClose(h); }
}

extern "C" void yobu_home_stop(int keep) { stop(false, keep); }
/// The same person can sign in twice, here and from another computer. The history has room for one Yobu: it goes where they are now.
extern "C" void yobu_home_follow(void) { stop(true, true); }

/// Makes Yobu one of the person's programs: started when they sign in, in the Start menu, and in the list that takes programs away again.
extern "C" int yobu_home_add(const char *version, u64 n) {
    wchar_t line[MAX_PATH + 40], number[40] = L"", at[MAX_PATH]; HKEY k; if (!here()) return 0;
    MultiByteToWideChar(CP_UTF8, 0, version, n < 39 ? (int)n : 39, number, 39);
    if (RegCreateKeyExW(HKEY_CURRENT_USER, RUN, 0, nullptr, 0, KEY_SET_VALUE, nullptr, &k, nullptr)) return 0;
    swprintf(line, MAX_PATH + 40, L"\"%ls\\yobu-shelf.exe\" start", dir); set(k, L"Yobu", line); RegCloseKey(k);
    if (RegCreateKeyExW(HKEY_CURRENT_USER, ENTRY, 0, nullptr, 0, KEY_SET_VALUE, nullptr, &k, nullptr)) return 0;
    set(k, L"DisplayName", L"Yobu"); set(k, L"DisplayVersion", number); set(k, L"Publisher", L"Yobu"); set(k, L"InstallLocation", dir);
    swprintf(line, MAX_PATH + 40, L"%ls\\yobu-shelf.exe", dir); set(k, L"DisplayIcon", line);
    swprintf(line, MAX_PATH + 40, L"\"%ls\\yobu-shelf.exe\" uninstall", dir); set(k, L"UninstallString", line);
    DWORD one = 1; RegSetValueExW(k, L"NoModify", 0, REG_DWORD, (BYTE *)&one, 4); RegSetValueExW(k, L"NoRepair", 0, REG_DWORD, (BYTE *)&one, 4); RegCloseKey(k);
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED); IShellLinkW *s = nullptr; IPersistFile *f = nullptr; int ok = 0;
    if (link_path(at) && SUCCEEDED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER, __uuidof(IShellLinkW), (void **)&s))) {
        swprintf(line, MAX_PATH + 40, L"%ls\\yobu-shelf.exe", dir); s->SetPath(line); s->SetArguments(L"open"); s->SetWorkingDirectory(dir); s->SetDescription(L"Launcher and clipboard history");
        if (SUCCEEDED(s->QueryInterface(__uuidof(IPersistFile), (void **)&f))) { ok = SUCCEEDED(f->Save(at, TRUE)); f->Release(); }
        s->Release();
    }
    return ok;
}

/// A folder of the person's own, with all that is in it. No link is followed.
static void take_away(const wchar_t *at) {
    DWORD kind = GetFileAttributesW(at); if (kind == INVALID_FILE_ATTRIBUTES) return;
    if (kind & FILE_ATTRIBUTE_REPARSE_POINT) { kind & FILE_ATTRIBUTE_DIRECTORY ? RemoveDirectoryW(at) : DeleteFileW(at); return; }
    if (!(kind & FILE_ATTRIBUTE_DIRECTORY)) { DeleteFileW(at); return; }
    wchar_t *p = (wchar_t *)malloc(65536); if (!p) return;
    WIN32_FIND_DATAW f; swprintf(p, 32768, L"%ls\\*", at); HANDLE h = FindFirstFileW(p, &f);
    if (h != INVALID_HANDLE_VALUE) { do { if (wcscmp(f.cFileName, L".") && wcscmp(f.cFileName, L"..")) { swprintf(p, 32768, L"%ls\\%ls", at, f.cFileName); take_away(p); } } while (FindNextFileW(h, &f)); FindClose(h); }
    free(p); RemoveDirectoryW(at);
}
/// Asks in one of Windows' own windows of today. Which one a program gets, and how its buttons look, hangs on version 6 of a library that
/// is there only by a manifest: the one that the system's own shell32.dll carries. 1: all goes, 2: the history stays, 0: nothing happens.
static int ask() {
    wchar_t shell[MAX_PATH]; GetSystemDirectoryW(shell, MAX_PATH - 14); wcscat_s(shell, L"\\shell32.dll");
    ACTCTXW c = { sizeof c }; c.dwFlags = ACTCTX_FLAG_RESOURCE_NAME_VALID; c.lpSource = shell; c.lpResourceName = MAKEINTRESOURCEW(124);
    HANDLE ctx = CreateActCtxW(&c); ULONG_PTR was = 0; bool in = ctx != INVALID_HANDLE_VALUE && ActivateActCtx(ctx, &was);
    HMODULE lib = LoadLibraryW(L"comctl32.dll"); auto dialog = lib ? (decltype(&TaskDialogIndirect))(void *)GetProcAddress(lib, "TaskDialogIndirect") : nullptr;
    int said = 0;
    const TASKDIALOG_BUTTON ways[] = { { 102, L"Remove Yobu\nKeeps your clipboard history and settings for later." }, { 101, L"Remove Yobu and my history\nDeletes everything that Yobu has kept." } };
    TASKDIALOGCONFIG d = { sizeof d }; d.hInstance = GetModuleHandleW(nullptr); d.dwFlags = TDF_USE_COMMAND_LINKS | TDF_ALLOW_DIALOG_CANCELLATION;
    d.dwCommonButtons = TDCBF_CANCEL_BUTTON; d.pszWindowTitle = L"Yobu"; d.pszMainInstruction = L"Remove Yobu from this computer?"; d.pButtons = ways; d.cButtons = 2; d.nDefaultButton = IDCANCEL;
    if (dialog && SUCCEEDED(dialog(&d, &said, nullptr, nullptr))) said = said == 101 ? 1 : said == 102 ? 2 : 0;
    else { said = MessageBoxW(nullptr, L"Delete your clipboard history and settings as well?", L"Remove Yobu", MB_YESNOCANCEL | MB_ICONQUESTION | MB_DEFBUTTON2 | MB_SETFOREGROUND); said = said == IDYES ? 1 : said == IDNO ? 2 : 0; }
    if (in) DeactivateActCtx(0, was);
    return said;
}
/// Asks, and then takes Yobu away. What the person has copied stays unless they say that it goes as well.
extern "C" void yobu_home_remove(void) {
    if (!here()) return;
    int say = ask(); if (!say) return;
    yobu_home_stop(0);
    wchar_t at[MAX_PATH + 80]; HKEY k;
    if (!RegOpenKeyExW(HKEY_CURRENT_USER, RUN, 0, KEY_SET_VALUE, &k)) { RegDeleteValueW(k, L"Yobu"); RegCloseKey(k); }
    RegDeleteKeyW(HKEY_CURRENT_USER, ENTRY);
    if (link_path(at)) DeleteFileW(at);
    DeleteAppContainerProfile(L"Yobu.Plugin");                    // pkg/daemon/native/wall.cpp
    if (say == 1) {
        const KNOWNFOLDERID all[] = { FOLDERID_LocalAppData, FOLDERID_RoamingAppData };
        for (const KNOWNFOLDERID &id : all) { PWSTR p = nullptr; if (SUCCEEDED(SHGetKnownFolderPath(id, 0, nullptr, &p))) { swprintf(at, MAX_PATH, L"%ls\\Yobu", p); take_away(at); } CoTaskMemFree(p); }
        CredDeleteW(L"Yobu history", CRED_TYPE_GENERIC, 0);
    }
    // Only a folder that an installation has made. This program is in it and still runs: another one takes it away in a moment.
    size_t n = wcslen(dir); if (n < 14 || _wcsicmp(dir + n - 14, L"\\Programs\\Yobu")) return;
    wchar_t cmd[MAX_PATH], line[MAX_PATH * 2]; GetSystemDirectoryW(cmd, MAX_PATH - 10); wcscat_s(cmd, L"\\cmd.exe");
    swprintf(line, MAX_PATH * 2, L"\"%ls\" /d /c ping -n 3 127.0.0.1 >nul & rmdir /s /q \"%ls\"", cmd, dir);
    STARTUPINFOW s = { sizeof s }; PROCESS_INFORMATION p; wchar_t root[4] = { cmd[0], L':', L'\\', 0 };
    if (CreateProcessW(cmd, line, nullptr, nullptr, FALSE, CREATE_NO_WINDOW, nullptr, root, &s, &p)) { CloseHandle(p.hThread); CloseHandle(p.hProcess); }
}
/// The window that comes next may be another program's.
extern "C" void yobu_home_front(void) { AllowSetForegroundWindow(ASFW_ANY); }
