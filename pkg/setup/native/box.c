// The files of Yobu inside its setup, as scripts/build-windows.sh has packed them, and the little that Windows has to be asked for.
#define UNICODE
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <stdlib.h>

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
/// Runs `program install` and waits for its end. 1: all went well.
int yobu_box_run(const char *program, size_t n) {
	wchar_t *w = wide(program, n), line[] = L"yobu-shelf install";
	STARTUPINFOW s = { sizeof s };
	PROCESS_INFORMATION p;
	DWORD end = 1;
	AllowSetForegroundWindow(ASFW_ANY);
	if (w && CreateProcessW(w, line, nullptr, nullptr, FALSE, 0, nullptr, nullptr, &s, &p)) {
		if (WaitForSingleObject(p.hProcess, 30000) || !GetExitCodeProcess(p.hProcess, &end)) end = 1;
		CloseHandle(p.hThread); CloseHandle(p.hProcess);
	}
	free(w);
	return end == 0;
}
