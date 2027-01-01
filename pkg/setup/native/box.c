// The files of Yobu inside its setup, as scripts/build-windows.sh has packed them, and the little that Windows has to be asked for.
#define UNICODE
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <tlhelp32.h>
#include <stdint.h>
#include <stdlib.h>
#include <wchar.h>

// A setup is started from the folder of downloads, where anything may lie: the libraries it needs come from Windows' own folder only.
extern uintptr_t __security_cookie;
const IMAGE_LOAD_CONFIG_DIRECTORY64 _load_config_used = {
	.Size = sizeof _load_config_used, .SecurityCookie = (ULONGLONG)&__security_cookie, .DependentLoadFlags = LOAD_LIBRARY_SEARCH_SYSTEM32,
};

static const unsigned char box[] = {
#embed "files.zst"
};
const unsigned char *yobu_box(size_t *len) { *len = sizeof box; return box; }

static wchar_t *wide(const char *s, size_t n) {
	int k = MultiByteToWideChar(CP_UTF8, 0, s, (int)n, nullptr, 0);
	wchar_t *w = calloc((size_t)k + 1, sizeof *w);
	if (w) MultiByteToWideChar(CP_UTF8, 0, s, (int)n, w, k);
	return w;
}
/// Says why it did not work.
void yobu_box_say(const char *text, size_t n) {
	wchar_t *w = wide(text, n);
	if (w) MessageBoxW(nullptr, w, L"Yobu Setup", MB_OK | MB_ICONWARNING | MB_SETFOREGROUND);
	free(w);
}
/// Runs `yobu-shelf WHAT` and waits for its end, no longer than `most` milliseconds. 1: all went well.
int yobu_box_run(const char *program, size_t n, const char *what, size_t what_n, uint32_t most) {
	wchar_t *w = wide(program, n), *to = wide(what, what_n), line[64] = L"yobu-shelf ";
	if (to) wcsncat(line, to, 40);
	free(to);
	STARTUPINFOW s = { sizeof s };
	PROCESS_INFORMATION p;
	DWORD end = 1;
	AllowSetForegroundWindow(ASFW_ANY);
	if (w && CreateProcessW(w, line, nullptr, nullptr, FALSE, 0, nullptr, nullptr, &s, &p)) {
		if (WaitForSingleObject(p.hProcess, most) || !GetExitCodeProcess(p.hProcess, &end)) end = 1;
		CloseHandle(p.hThread); CloseHandle(p.hProcess);
	}
	free(w);
	return end == 0;
}
/// Has Windows run `this setup mend` when the person signs in the next time, or not any more. With the ! it stays until that has ended.
void yobu_box_mend(int on) {
	static const wchar_t key[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\RunOnce";
	wchar_t me[MAX_PATH], line[MAX_PATH + 16];
	if (!on) { RegDeleteKeyValueW(HKEY_CURRENT_USER, key, L"!Yobu"); return; }
	DWORD n = GetModuleFileNameW(nullptr, me, MAX_PATH);
	if (!n || n >= MAX_PATH) return;
	swprintf(line, MAX_PATH + 16, L"\"%ls\" mend", me);
	if (!RegSetKeyValueW(HKEY_CURRENT_USER, key, L"!Yobu", REG_SZ, line, (DWORD)((wcslen(line) + 1) * sizeof *line))) {
		HKEY k;
		if (!RegOpenKeyExW(HKEY_CURRENT_USER, key, 0, KEY_WRITE, &k)) { RegFlushKey(k); RegCloseKey(k); }
	}
}
/// Ends every program of Yobu that runs from this folder.
void yobu_box_end(const char *folder, size_t n) {
	wchar_t *in = wide(folder, n);
	HANDLE all = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0), left[32];
	PROCESSENTRY32W e = { sizeof e };
	DWORD k = 0;
	if (in) for (wchar_t *c = in; *c; c++) if (*c == L'/') *c = L'\\';
	size_t long_ = in ? wcslen(in) : 0;
	if (in && all != INVALID_HANDLE_VALUE) for (BOOL more = Process32FirstW(all, &e); more; more = Process32NextW(all, &e)) {
		if (_wcsnicmp(e.szExeFile, L"yobu", 4)) continue;
		HANDLE p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_TERMINATE | SYNCHRONIZE, FALSE, e.th32ProcessID);
		if (!p) continue;
		wchar_t at[MAX_PATH]; DWORD room = MAX_PATH;
		if (k < 32 && QueryFullProcessImageNameW(p, 0, at, &room) && !_wcsnicmp(at, in, long_) && at[long_] == L'\\') { TerminateProcess(p, 0); left[k++] = p; }
		else CloseHandle(p);
	}
	if (all != INVALID_HANDLE_VALUE) CloseHandle(all);
	if (k) WaitForMultipleObjects(k, left, TRUE, 3000);
	while (k) CloseHandle(left[--k]);
	free(in);
}
