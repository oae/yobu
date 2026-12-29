// The picture of an application on Windows, as its Start menu shows it.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#define UNICODE
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <stdlib.h>
#include <string.h>

/// Puts it into `to`, `side` times `side` pixels of blue, green, red and how much of it covers, which the others are multiplied with. 0: it has none.
extern "C" int lens_app_icon(const char *id, unsigned long long n, unsigned char *to, int side) {
    static const wchar_t FOLDER[] = L"shell:AppsFolder\\"; size_t f = sizeof FOLDER / sizeof *FOLDER - 1;
    if (!n || n > 4096 || side < 1 || side > 1024) return 0;
    wchar_t *w = (wchar_t *)calloc(f + n + 1, sizeof *w); if (!w) return 0;
    memcpy(w, FOLDER, sizeof FOLDER); MultiByteToWideChar(CP_UTF8, 0, id, (int)n, w + f, (int)n);
    int ok = 0; bool com = SUCCEEDED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE));
    IShellItemImageFactory *i = nullptr; HBITMAP h = nullptr; SIZE s = { side, side };
    if (!SHCreateItemFromParsingName(w, nullptr, IID_PPV_ARGS(&i))) {
        if (!i->GetImage(s, SIIGBF_ICONONLY | SIIGBF_BIGGERSIZEOK, &h) && h) {
            DIBSECTION d = {}; HDC dc = CreateCompatibleDC(nullptr); BITMAPINFO b = {}; b.bmiHeader.biSize = sizeof b.bmiHeader; b.bmiHeader.biPlanes = 1; b.bmiHeader.biBitCount = 32; b.bmiHeader.biWidth = side; b.bmiHeader.biHeight = -side;
            if (GetObjectW(h, sizeof d, &d) && d.dsBm.bmBitsPixel == 32 && d.dsBm.bmWidth == side && abs(d.dsBm.bmHeight) == side) ok = GetDIBits(dc, h, 0, side, to, &b, DIB_RGB_COLORS) == side;
            DeleteDC(dc); DeleteObject(h);
        }
        i->Release();
    }
    if (com) CoUninitialize();
    free(w); return ok;
}
