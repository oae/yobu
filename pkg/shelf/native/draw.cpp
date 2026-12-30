// Yobu's drawing on Windows. `canvas.blood` draws with a small part of cairo and pango; this file gives it functions of the same
// names that draw with Direct2D and lay out text with DirectWrite. Only what Yobu calls is here, and only as Yobu calls it.
//
// As in cairo, a path is kept in pixels of the drawing, so a move or a stretch between its points and its use changes only the
// pen; a colour that changes from place to place stands where it was when it was set; a clip only ever becomes smaller.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <d2d1_3.h>
#include <dwrite_3.h>
#include <wincodec.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <new>

typedef D2D1_MATRIX_3X2_F Mat;
typedef unsigned long long u64;
typedef unsigned int u32;
typedef unsigned char u8;

#define API extern "C"
static const float PANGO = 1024.0f;

template <class T> static void drop(T *&p) { if (p) { p->Release(); p = nullptr; } }

// ---------------------------------------------------------------------------------------------------------------- memory

template <class T> struct List {
    T *at; int n, room;
    T *more(int by) {
        if (n + by > room) { room = (n + by) * 2; if (room < 16) room = 16; at = (T *)realloc(at, room * sizeof(T)); if (!at) abort(); }
        T *p = at + n; n += by; return p;
    }
    void add(T v) { *more(1) = v; }
    void end() { free(at); at = nullptr; n = room = 0; }
};

// ---------------------------------------------------------------------------------------------------------------- matrices

static const Mat ONE = { 1, 0, 0, 1, 0, 0 };
/// First `a`, then `b`.
static Mat both(const Mat &a, const Mat &b) {
    return { a._11 * b._11 + a._12 * b._21, a._11 * b._12 + a._12 * b._22, a._21 * b._11 + a._22 * b._21, a._21 * b._12 + a._22 * b._22,
             a._31 * b._11 + a._32 * b._21 + b._31, a._31 * b._12 + a._32 * b._22 + b._32 };
}
static bool back(const Mat &m, Mat *out) {
    float d = m._11 * m._22 - m._12 * m._21;
    if (!(fabsf(d) > 1e-12f)) return false;
    float i = 1 / d;
    *out = { m._22 * i, -m._12 * i, -m._21 * i, m._11 * i, (m._21 * m._32 - m._22 * m._31) * i, (m._12 * m._31 - m._11 * m._32) * i };
    return true;
}
static D2D1_POINT_2F put(const Mat &m, double x, double y) { return { (float)(x * m._11 + y * m._21 + m._31), (float)(x * m._12 + y * m._22 + m._32) }; }

// ---------------------------------------------------------------------------------------------------------------- the system's parts

struct Parts { ID2D1Factory1 *d2d; IDWriteFactory6 *write; ID2D1StrokeStyle *round, *flat; };
static Parts parts;
static INIT_ONCE parts_once = INIT_ONCE_STATIC_INIT;
static BOOL CALLBACK load_parts(PINIT_ONCE, void *, void **) {
    D2D1_FACTORY_OPTIONS o = {};
    if (FAILED(D2D1CreateFactory(D2D1_FACTORY_TYPE_MULTI_THREADED, __uuidof(ID2D1Factory1), &o, (void **)&parts.d2d))) return FALSE;
    if (FAILED(DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory6), (IUnknown **)&parts.write))) return FALSE;
    D2D1_STROKE_STYLE_PROPERTIES p = { D2D1_CAP_STYLE_ROUND, D2D1_CAP_STYLE_ROUND, D2D1_CAP_STYLE_ROUND, D2D1_LINE_JOIN_MITER_OR_BEVEL, 10, D2D1_DASH_STYLE_SOLID, 0 };
    parts.d2d->CreateStrokeStyle(&p, nullptr, 0, &parts.round);
    p.startCap = p.endCap = p.dashCap = D2D1_CAP_STYLE_FLAT;
    parts.d2d->CreateStrokeStyle(&p, nullptr, 0, &parts.flat);
    return TRUE;
}
static Parts &sys() { if (!InitOnceExecuteOnce(&parts_once, load_parts, nullptr, nullptr)) abort(); return parts; }

// ---------------------------------------------------------------------------------------------------------------- pictures

struct Ctx;
/// Pixels in memory. Direct2D sees them as a bitmap of Windows' imaging, of which it needs no more than where the bytes are.
struct Surface : IWICBitmap, IWICBitmapLock {
    long refs; u8 *px; bool own; int w, h, stride; bool fine; Ctx *drawn;

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void **out) override {
        if (id == __uuidof(IUnknown) || id == __uuidof(IWICBitmapSource) || id == __uuidof(IWICBitmap)) *out = static_cast<IWICBitmap *>(this);
        else if (id == __uuidof(IWICBitmapLock)) *out = static_cast<IWICBitmapLock *>(this);
        else { *out = nullptr; return E_NOINTERFACE; }
        AddRef(); return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return InterlockedIncrement(&refs); }
    ULONG STDMETHODCALLTYPE Release() override {
        long left = InterlockedDecrement(&refs);
        if (!left) { if (own) free(px); free(this); }
        return left;
    }
    HRESULT STDMETHODCALLTYPE GetSize(UINT *a, UINT *b) override { *a = w; *b = h; return S_OK; }
    HRESULT STDMETHODCALLTYPE GetPixelFormat(WICPixelFormatGUID *f) override { *f = fine ? GUID_WICPixelFormat128bppPRGBAFloat : GUID_WICPixelFormat32bppPBGRA; return S_OK; }
    HRESULT STDMETHODCALLTYPE GetResolution(double *x, double *y) override { *x = *y = 96; return S_OK; }
    HRESULT STDMETHODCALLTYPE CopyPalette(IWICPalette *) override { return WINCODEC_ERR_PALETTEUNAVAILABLE; }
    HRESULT STDMETHODCALLTYPE CopyPixels(const WICRect *r, UINT step, UINT size, BYTE *to) override {
        WICRect all = { 0, 0, w, h }; if (!r) r = &all;
        int one = fine ? 16 : 4;
        if (r->X < 0 || r->Y < 0 || r->X + r->Width > w || r->Y + r->Height > h || step < (UINT)(r->Width * one) || (u64)step * (r->Height - 1) + r->Width * one > size) return E_INVALIDARG;
        for (int y = 0; y < r->Height; y++) memcpy(to + (size_t)y * step, px + (size_t)(r->Y + y) * stride + r->X * one, r->Width * one);
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE Lock(const WICRect *r, DWORD, IWICBitmapLock **out) override {
        if (r && (r->X || r->Y || r->Width != w || r->Height != h)) return E_INVALIDARG;
        AddRef(); *out = this; return S_OK;
    }
    HRESULT STDMETHODCALLTYPE SetPalette(IWICPalette *) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE SetResolution(double, double) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE GetStride(UINT *s) override { *s = stride; return S_OK; }
    HRESULT STDMETHODCALLTYPE GetDataPointer(UINT *size, WICInProcPointer *at) override { *size = (UINT)stride * h; *at = px; return S_OK; }
};

static Surface *surface(u8 *px, bool fine, int w, int h, int stride) {
    void *room = calloc(1, sizeof(Surface)); if (!room) abort();
    Surface *s = new (room) Surface;
    s->refs = 1; s->fine = fine; s->w = w; s->h = h; s->drawn = nullptr;
    s->own = !px; s->stride = px ? stride : w * (fine ? 16 : 4);
    s->px = px ? px : (u8 *)calloc((size_t)s->stride * h, 1);
    if (!s->px) abort();
    return s;
}

API Surface *cairo_image_surface_create_for_data(u8 *data, int format, int w, int h, int stride) { return surface(data, format == 7, w, h, stride); }
API Surface *cairo_image_surface_create(int format, int w, int h) { return surface(nullptr, format == 7, w, h, 0); }
API u8 *cairo_image_surface_get_data(Surface *s) { return s->px; }
API int cairo_image_surface_get_width(Surface *s) { return s->w; }
API int cairo_image_surface_get_height(Surface *s) { return s->h; }

// ---------------------------------------------------------------------------------------------------------------- the state of a drawing

/// What fills a shape: one colour, a run of colours, or a picture.
struct Source {
    long refs; int kind;   // 0 one colour, 1 along a line, 2 outwards, 3 a picture
    D2D1_COLOR_F color; float from[2], to[2], r; List<D2D1_GRADIENT_STOP> stops; Surface *of; Mat at;
};
static Source *hold(Source *s) { InterlockedIncrement(&s->refs); return s; }
static void let_go(Source *s) { if (s && !InterlockedDecrement(&s->refs)) { s->stops.end(); if (s->of) s->of->Release(); free(s); } }
static Source *source(int kind) { Source *s = (Source *)calloc(1, sizeof(Source)); if (!s) abort(); s->refs = 1; s->kind = kind; s->at = ONE; return s; }

struct Op { char kind; D2D1_POINT_2F p[3]; };   // m l c z
struct Path { List<Op> ops; };

/// Everything outside of `r` and, when there is one, of `shape` stays as it is.
struct Clip { long refs; D2D1_RECT_F r; ID2D1Geometry *shape; };
static Clip *hold(Clip *c) { if (c) InterlockedIncrement(&c->refs); return c; }
static void let_go(Clip *c) { if (c && !InterlockedDecrement(&c->refs)) { drop(c->shape); free(c); } }

struct State { Mat m; Source *source; Clip *clip; float line; int cap, op, rule; };

struct Ctx {
    Surface *s; ID2D1RenderTarget *rt; ID2D1DeviceContext *dc; ID2D1SolidColorBrush *solid;
    bool open; Clip *held; bool layer;     // what Direct2D was told of the clip
    State now; List<State> kept; Path path; D2D1_POINT_2F at, begin; bool has;
};

static void unclip(Ctx *c) {
    if (!c->held) return;
    if (c->layer) c->dc->PopLayer();
    c->dc->PopAxisAlignedClip();
    let_go(c->held); c->held = nullptr; c->layer = false;
}
/// Everything drawn so far is in the memory of the picture.
static void finish(Ctx *c) {
    if (!c || !c->open) return;
    unclip(c);
    c->rt->EndDraw(); c->open = false;
}
/// Ready to draw within the clip. `layered`: Direct2D holds the shape of it; otherwise the caller keeps to it.
static void start(Ctx *c, bool layered) {
    if (!c->open) { c->rt->BeginDraw(); c->open = true; }
    Clip *k = c->now.clip;
    bool want = layered && k && k->shape;
    if (c->held != k || c->layer != want) {
        unclip(c);
        if (k) {
            c->dc->SetTransform(ONE);
            c->dc->PushAxisAlignedClip(k->r, D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
            if (want) {
                D2D1_LAYER_PARAMETERS1 p = { k->r, k->shape, D2D1_ANTIALIAS_MODE_PER_PRIMITIVE, ONE, 1.0f, nullptr, D2D1_LAYER_OPTIONS1_NONE };
                c->dc->PushLayer(&p, nullptr);
            }
            c->held = hold(k); c->layer = want;
        }
    }
}

API Ctx *cairo_create(Surface *s) {
    Ctx *c = (Ctx *)calloc(1, sizeof(Ctx)); if (!c) abort();
    c->s = s; s->AddRef(); s->drawn = c;
    D2D1_RENDER_TARGET_PROPERTIES p = {};
    p.type = D2D1_RENDER_TARGET_TYPE_DEFAULT; p.dpiX = p.dpiY = 96;
    p.pixelFormat = { s->fine ? DXGI_FORMAT_R32G32B32A32_FLOAT : DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED };
    if (FAILED(sys().d2d->CreateWicBitmapRenderTarget(s, &p, &c->rt)) || FAILED(c->rt->QueryInterface(&c->dc))) abort();
    c->dc->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
    D2D1_COLOR_F black = { 0, 0, 0, 1 };
    c->dc->CreateSolidColorBrush(&black, nullptr, &c->solid);
    c->now.m = ONE; c->now.line = 2; c->now.op = 2;
    c->now.source = source(0); c->now.source->color = black;
    return c;
}
API void cairo_destroy(Ctx *c) {
    finish(c);
    while (c->kept.n) { State &k = c->kept.at[--c->kept.n]; let_go(k.source); let_go(k.clip); }
    c->kept.end(); let_go(c->now.source); let_go(c->now.clip); c->path.ops.end();
    drop(c->solid); drop(c->dc); drop(c->rt);
    if (c->s->drawn == c) c->s->drawn = nullptr;
    c->s->Release(); free(c);
}
API void cairo_surface_flush(Surface *s) { finish(s->drawn); }
API void cairo_surface_destroy(Surface *s) { s->Release(); }

API void cairo_scale(Ctx *c, double x, double y) { Mat m = { (float)x, 0, 0, (float)y, 0, 0 }; c->now.m = both(m, c->now.m); }
API void cairo_translate(Ctx *c, double x, double y) { Mat m = { 1, 0, 0, 1, (float)x, (float)y }; c->now.m = both(m, c->now.m); }
API void cairo_rotate(Ctx *c, double by) { float s = (float)sin(by), k = (float)cos(by); Mat m = { k, s, -s, k, 0, 0 }; c->now.m = both(m, c->now.m); }
API void cairo_identity_matrix(Ctx *c) { c->now.m = ONE; }
API void cairo_save(Ctx *c) { State s = c->now; hold(s.source); hold(s.clip); c->kept.add(s); }
API void cairo_restore(Ctx *c) { if (!c->kept.n) return; let_go(c->now.source); let_go(c->now.clip); c->now = c->kept.at[--c->kept.n]; }
API void cairo_user_to_device(Ctx *c, double *x, double *y) { const Mat &m = c->now.m; double a = *x, b = *y; *x = a * m._11 + b * m._21 + m._31; *y = a * m._12 + b * m._22 + m._32; }
API void cairo_device_to_user(Ctx *c, double *x, double *y) {
    const Mat &m = c->now.m; double d = (double)m._11 * m._22 - (double)m._12 * m._21; if (d == 0) return;
    double a = *x - m._31, b = *y - m._32; *x = (a * m._22 - b * m._21) / d; *y = (b * m._11 - a * m._12) / d;
}
API void cairo_set_operator(Ctx *c, int op) { c->now.op = op; }
API void cairo_set_line_width(Ctx *c, double w) { c->now.line = (float)w; }
API void cairo_set_line_cap(Ctx *c, int cap) { c->now.cap = cap; }
API void cairo_set_fill_rule(Ctx *c, int rule) { c->now.rule = rule; }

// ---------------------------------------------------------------------------------------------------------------- paths

static void add(Ctx *c, char kind, D2D1_POINT_2F a, D2D1_POINT_2F b = {}, D2D1_POINT_2F d = {}) {
    // A move after a move takes its place.
    if (kind == 'm' && c->path.ops.n && c->path.ops.at[c->path.ops.n - 1].kind == 'm') c->path.ops.n--;
    Op *o = c->path.ops.more(1); o->kind = kind; o->p[0] = a; o->p[1] = b; o->p[2] = d;
}
API void cairo_new_path(Ctx *c) { c->path.ops.n = 0; c->has = false; }
API void cairo_new_sub_path(Ctx *c) { c->has = false; }
API void cairo_move_to(Ctx *c, double x, double y) { c->at = c->begin = put(c->now.m, x, y); c->has = true; add(c, 'm', c->at); }
API void cairo_line_to(Ctx *c, double x, double y) { if (!c->has) { cairo_move_to(c, x, y); return; } c->at = put(c->now.m, x, y); add(c, 'l', c->at); }
API void cairo_curve_to(Ctx *c, double ax, double ay, double bx, double by, double x, double y) {
    if (!c->has) cairo_move_to(c, ax, ay);
    c->at = put(c->now.m, x, y); add(c, 'c', put(c->now.m, ax, ay), put(c->now.m, bx, by), c->at);
}
API void cairo_close_path(Ctx *c) { if (!c->has) return; add(c, 'z', c->begin); c->at = c->begin; add(c, 'm', c->at); }
API void cairo_rectangle(Ctx *c, double x, double y, double w, double h) { cairo_move_to(c, x, y); cairo_line_to(c, x + w, y); cairo_line_to(c, x + w, y + h); cairo_line_to(c, x, y + h); cairo_close_path(c); }
API void cairo_arc(Ctx *c, double x, double y, double r, double from, double to) {
    const double PI = 3.14159265358979323846;
    while (to < from) to += 2 * PI;
    cairo_line_to(c, x + r * cos(from), y + r * sin(from));
    if (r <= 0) return;
    int n = (int)ceil((to - from) / (PI / 2) - 1e-9); if (n < 1) return;
    double step = (to - from) / n, k = 4.0 / 3.0 * tan(step / 4);
    for (int i = 0; i < n; i++) {
        double a = from + step * i, b = a + step;
        cairo_curve_to(c, x + r * (cos(a) - k * sin(a)), y + r * (sin(a) + k * cos(a)), x + r * (cos(b) + k * sin(b)), y + r * (sin(b) - k * cos(b)), x + r * cos(b), y + r * sin(b));
    }
}
API Path *cairo_copy_path(Ctx *c) {
    Path *p = (Path *)calloc(1, sizeof(Path)); if (!p) abort();
    Mat i; if (!back(c->now.m, &i)) return p;
    Op *to = p->ops.more(c->path.ops.n);
    for (int n = 0; n < c->path.ops.n; n++) { to[n] = c->path.ops.at[n]; for (auto &q : to[n].p) q = put(i, q.x, q.y); }
    return p;
}
API void cairo_append_path(Ctx *c, Path *p) {
    Op *to = c->path.ops.more(p->ops.n);
    for (int n = 0; n < p->ops.n; n++) {
        to[n] = p->ops.at[n]; for (auto &q : to[n].p) q = put(c->now.m, q.x, q.y);
        c->has = true;
        if (to[n].kind == 'm') c->begin = to[n].p[0];
        c->at = to[n].p[to[n].kind == 'c' ? 2 : 0];
    }
}
API void cairo_path_destroy(Path *p) { p->ops.end(); free(p); }

/// The path as a shape of Direct2D, with `m` applied. `filled`: every part of it counts as closed.
static ID2D1PathGeometry *shape_of(Ctx *c, const Mat &m, bool filled) {
    ID2D1PathGeometry *g = nullptr; ID2D1GeometrySink *k = nullptr;
    if (FAILED(sys().d2d->CreatePathGeometry(&g)) || FAILED(g->Open(&k))) abort();
    k->SetFillMode(c->now.rule ? D2D1_FILL_MODE_ALTERNATE : D2D1_FILL_MODE_WINDING);
    bool open = false; D2D1_POINT_2F from = {};
    for (int i = 0; i < c->path.ops.n; i++) {
        const Op &o = c->path.ops.at[i];
        if (o.kind == 'm') { if (open) k->EndFigure(filled ? D2D1_FIGURE_END_CLOSED : D2D1_FIGURE_END_OPEN); open = false; from = put(m, o.p[0].x, o.p[0].y); continue; }
        if (o.kind == 'z') { if (open) k->EndFigure(D2D1_FIGURE_END_CLOSED); open = false; continue; }
        if (!open) { k->BeginFigure(from, D2D1_FIGURE_BEGIN_FILLED); open = true; }
        if (o.kind == 'l') k->AddLine(put(m, o.p[0].x, o.p[0].y));
        else { D2D1_BEZIER_SEGMENT b = { put(m, o.p[0].x, o.p[0].y), put(m, o.p[1].x, o.p[1].y), put(m, o.p[2].x, o.p[2].y) }; k->AddBezier(&b); }
    }
    if (open) k->EndFigure(filled ? D2D1_FIGURE_END_CLOSED : D2D1_FIGURE_END_OPEN);
    k->Close(); k->Release();
    return g;
}
/// Whether the path is one upright rectangle.
static bool upright(Ctx *c, D2D1_RECT_F *r) {
    const List<Op> &o = c->path.ops;
    int n = o.n; if (n == 6 && o.at[5].kind == 'm') n = 5;
    if (n != 5 || o.at[0].kind != 'm' || o.at[1].kind != 'l' || o.at[2].kind != 'l' || o.at[3].kind != 'l' || o.at[4].kind != 'z') return false;
    D2D1_POINT_2F a = o.at[0].p[0], b = o.at[1].p[0], d = o.at[2].p[0], e = o.at[3].p[0];
    if (!(a.y == b.y && b.x == d.x && d.y == e.y && e.x == a.x) && !(a.x == b.x && b.y == d.y && d.x == e.x && e.y == a.y)) return false;
    r->left = fminf(a.x, d.x); r->right = fmaxf(a.x, d.x); r->top = fminf(a.y, d.y); r->bottom = fmaxf(a.y, d.y);
    return true;
}

API void cairo_clip(Ctx *c) {
    Clip *k = (Clip *)calloc(1, sizeof(Clip)); if (!k) abort();
    Clip *was = c->now.clip;
    k->refs = 1; k->r = was ? was->r : D2D1_RECT_F{ 0, 0, (float)c->s->w, (float)c->s->h };
    if (was && was->shape) { k->shape = was->shape; k->shape->AddRef(); }
    D2D1_RECT_F r;
    ID2D1PathGeometry *g = nullptr;
    if (!upright(c, &r)) {
        g = shape_of(c, ONE, true);
        if (FAILED(g->GetBounds(nullptr, &r)) || !(r.left <= r.right)) r = {};
        r = { floorf(r.left), floorf(r.top), ceilf(r.right), ceilf(r.bottom) };
    }
    k->r = { fmaxf(k->r.left, r.left), fmaxf(k->r.top, r.top), fminf(k->r.right, r.right), fminf(k->r.bottom, r.bottom) };
    if (k->r.right < k->r.left) k->r.right = k->r.left;
    if (k->r.bottom < k->r.top) k->r.bottom = k->r.top;
    if (g && k->shape) {
        ID2D1PathGeometry *both = nullptr; ID2D1GeometrySink *to = nullptr;
        sys().d2d->CreatePathGeometry(&both); both->Open(&to);
        k->shape->CombineWithGeometry(g, D2D1_COMBINE_MODE_INTERSECT, nullptr, 0.05f, to);
        to->Close(); to->Release(); k->shape->Release(); g->Release(); k->shape = both;
    } else if (g) k->shape = g;
    let_go(was); c->now.clip = k;
    cairo_new_path(c);
}

// ---------------------------------------------------------------------------------------------------------------- colours

static void use(Ctx *c, Source *s) { let_go(c->now.source); c->now.source = s; }
API void cairo_set_source_rgba(Ctx *c, double r, double g, double b, double a) { Source *s = source(0); s->color = { (float)r, (float)g, (float)b, (float)a }; use(c, s); }
API void cairo_set_source_surface(Ctx *c, Surface *of, double x, double y) {
    Source *s = source(3); s->of = of; of->AddRef(); finish(of->drawn);
    Mat m = { 1, 0, 0, 1, (float)x, (float)y }; s->at = both(m, c->now.m); use(c, s);
}
API void cairo_set_source(Ctx *c, Source *p) {
    Source *s = source(p->kind);
    memcpy(s->from, p->from, sizeof s->from); memcpy(s->to, p->to, sizeof s->to); s->r = p->r;
    memcpy(s->stops.more(p->stops.n), p->stops.at, p->stops.n * sizeof(D2D1_GRADIENT_STOP));
    s->at = c->now.m; use(c, s);
}
API Source *cairo_pattern_create_linear(double ax, double ay, double bx, double by) { Source *s = source(1); s->from[0] = (float)ax; s->from[1] = (float)ay; s->to[0] = (float)bx; s->to[1] = (float)by; return s; }
API Source *cairo_pattern_create_radial(double, double, double, double x, double y, double r) { Source *s = source(2); s->from[0] = (float)x; s->from[1] = (float)y; s->r = (float)r; return s; }
API void cairo_pattern_add_color_stop_rgba(Source *s, double at, double r, double g, double b, double a) { D2D1_GRADIENT_STOP t = { (float)at, { (float)r, (float)g, (float)b, (float)a } }; s->stops.add(t); }
API void cairo_pattern_destroy(Source *s) { let_go(s); }

/// The source as a brush for drawing that has `m` applied.
static ID2D1Brush *brush(Ctx *c, const Mat &m, float share) {
    Source *s = c->now.source;
    if (s->kind == 0) { D2D1_COLOR_F k = s->color; k.a *= share; c->solid->SetColor(&k); c->solid->AddRef(); return c->solid; }
    Mat i; if (!back(m, &i)) return nullptr;
    D2D1_BRUSH_PROPERTIES p = { share, both(s->at, i) };
    if (s->kind == 3) {
        ID2D1Bitmap *b = nullptr; ID2D1BitmapBrush *out = nullptr;
        D2D1_BITMAP_PROPERTIES bp = { { s->of->fine ? DXGI_FORMAT_R32G32B32A32_FLOAT : DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED }, 96, 96 };
        if (FAILED(c->rt->CreateBitmap({ (UINT)s->of->w, (UINT)s->of->h }, s->of->px, s->of->stride, &bp, &b))) return nullptr;
        D2D1_BITMAP_BRUSH_PROPERTIES bb = { D2D1_EXTEND_MODE_CLAMP, D2D1_EXTEND_MODE_CLAMP, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR };
        c->rt->CreateBitmapBrush(b, &bb, &p, &out); b->Release();
        return out;
    }
    if (!s->stops.n) return nullptr;
    ID2D1GradientStopCollection1 *g = nullptr;
    if (FAILED(c->dc->CreateGradientStopCollection(s->stops.at, s->stops.n, D2D1_COLOR_SPACE_SRGB, D2D1_COLOR_SPACE_SRGB, D2D1_BUFFER_PRECISION_16BPC_FLOAT, D2D1_EXTEND_MODE_CLAMP, D2D1_COLOR_INTERPOLATION_MODE_STRAIGHT, &g))) return nullptr;
    ID2D1Brush *out = nullptr;
    if (s->kind == 1) {
        D2D1_LINEAR_GRADIENT_BRUSH_PROPERTIES l = { { s->from[0], s->from[1] }, { s->to[0], s->to[1] } };
        ID2D1LinearGradientBrush *b = nullptr; c->dc->CreateLinearGradientBrush(&l, &p, g, &b); out = b;
    } else {
        D2D1_RADIAL_GRADIENT_BRUSH_PROPERTIES l = { { s->from[0], s->from[1] }, { 0, 0 }, s->r, s->r };
        ID2D1RadialGradientBrush *b = nullptr; c->dc->CreateRadialGradientBrush(&l, &p, g, &b); out = b;
    }
    g->Release();
    return out;
}

// ---------------------------------------------------------------------------------------------------------------- filling

static D2D1_RECT_F whole(Ctx *c) { return c->now.clip ? c->now.clip->r : D2D1_RECT_F{ 0, 0, (float)c->s->w, (float)c->s->h }; }
/// Direct2D draws a picture over what is there. The two other ways that Yobu uses are done here, pixel by pixel: `from` is what
/// would have been drawn. 7: it goes below what is there. 8: of what is there, only as much stays as it covers.
static void combine(Ctx *c, Surface *from, int op) {
    D2D1_RECT_F r = whole(c);
    int x0 = (int)floorf(r.left), y0 = (int)floorf(r.top), x1 = (int)ceilf(r.right), y1 = (int)ceilf(r.bottom);
    for (int y = y0; y < y1; y++) {
        u32 *d = (u32 *)(c->s->px + (size_t)y * c->s->stride) + x0; const u32 *s = (const u32 *)(from->px + (size_t)y * from->stride) + x0;
        for (int x = x0; x < x1; x++, d++, s++) {
            u32 k = op == 8 ? *s >> 24 : 255 - (*d >> 24);
            if (op == 8 && k == 255) continue;
            u32 v = op == 8 ? *d : *s;
            u32 lo = (v & 0x00ff00ff) * k + 0x00800080, hi = ((v >> 8) & 0x00ff00ff) * k + 0x00800080;
            lo = ((lo + ((lo >> 8) & 0x00ff00ff)) >> 8) & 0x00ff00ff; hi = (hi + ((hi >> 8) & 0x00ff00ff)) & 0xff00ff00;
            *d = op == 8 ? (lo | hi) : *d + (lo | hi);
        }
    }
}
/// Draws with `how` over a picture of its own, for `combine`.
template <class F> static void aside(Ctx *c, F how) {
    int op = c->now.op;
    finish(c);
    if (c->s->fine) return;
    Surface *s = surface(nullptr, false, c->s->w, c->s->h, 0);
    Ctx *t = cairo_create(s);
    let_go(t->now.source); let_go(t->now.clip);
    t->now = c->now; hold(t->now.source); hold(t->now.clip); t->now.op = 2;
    how(t);
    cairo_destroy(t);
    combine(c, s, op);
    s->Release();
}

static void paint(Ctx *c, float share) {
    Source *s = c->now.source;
    if (s->kind == 3) {
        start(c, true);
        ID2D1Bitmap *b = nullptr;
        D2D1_BITMAP_PROPERTIES bp = { { s->of->fine ? DXGI_FORMAT_R32G32B32A32_FLOAT : DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED }, 96, 96 };
        if (FAILED(c->rt->CreateBitmap({ (UINT)s->of->w, (UINT)s->of->h }, s->of->px, s->of->stride, &bp, &b))) return;
        const Mat &m = s->at;
        D2D1_RECT_F r = { 0, 0, (float)s->of->w, (float)s->of->h };
        // Pixel for pixel nothing has to be worked out between them.
        bool exact = fabsf(m._11 - 1) < 1e-4f && fabsf(m._22 - 1) < 1e-4f && m._12 == 0 && m._21 == 0 && fabsf(m._31 - roundf(m._31)) < 1e-3f && fabsf(m._32 - roundf(m._32)) < 1e-3f;
        float size = sqrtf(fabsf(m._11 * m._22 - m._12 * m._21));
        c->dc->SetTransform(m);
        c->dc->DrawBitmap(b, &r, share, exact ? D2D1_INTERPOLATION_MODE_NEAREST_NEIGHBOR : size < 0.75f ? D2D1_INTERPOLATION_MODE_HIGH_QUALITY_CUBIC : D2D1_INTERPOLATION_MODE_LINEAR, nullptr, nullptr);
        b->Release();
        return;
    }
    start(c, true);
    ID2D1Brush *b = brush(c, ONE, share); if (!b) return;
    D2D1_RECT_F r = whole(c);
    c->dc->SetTransform(ONE); c->dc->FillRectangle(&r, b); b->Release();
}
API void cairo_paint_with_alpha(Ctx *c, double share) {
    if (c->now.op == 7 || c->now.op == 8) aside(c, [&](Ctx *t) { paint(t, (float)share); });
    else paint(c, (float)share);
}

static void fill(Ctx *c, Path *p) {
    start(c, true);
    ID2D1Brush *b = brush(c, ONE, 1); if (!b) return;
    c->dc->SetTransform(ONE);
    Path was = c->path; c->path = *p;
    D2D1_RECT_F r;
    if (upright(c, &r)) c->dc->FillRectangle(&r, b);
    else { ID2D1PathGeometry *g = shape_of(c, ONE, true); c->dc->FillGeometry(g, b); g->Release(); }
    c->path = was; b->Release();
}
API void cairo_fill(Ctx *c) {
    D2D1_RECT_F r;
    if (c->now.op == 0) {
        // Yobu wipes only upright rectangles.
        if (upright(c, &r)) {
            start(c, false); c->dc->SetTransform(ONE);
            c->dc->PushAxisAlignedClip(r, D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
            D2D1_COLOR_F none = {}; c->dc->Clear(&none); c->dc->PopAxisAlignedClip();
        }
    } else if (c->now.op == 7 || c->now.op == 8) aside(c, [&](Ctx *t) { fill(t, &c->path); });
    else fill(c, &c->path);
    cairo_new_path(c);
}
API void cairo_stroke(Ctx *c) {
    Mat i;
    if (back(c->now.m, &i)) {
        start(c, true);
        ID2D1Brush *b = brush(c, c->now.m, 1);
        if (b) {
            ID2D1PathGeometry *g = shape_of(c, i, false);
            c->dc->SetTransform(c->now.m);
            c->dc->DrawGeometry(g, b, c->now.line, c->now.cap == 1 ? sys().round : sys().flat);
            g->Release(); b->Release();
        }
    }
    cairo_new_path(c);
}

// ---------------------------------------------------------------------------------------------------------------- text

/// As in pango: the bytes that it covers stand behind the first pointer.
struct Attr { void *kind; u32 from, to; int what; u32 value; };   // 1 colour, 2 ground, 3 underline, 4 sign by sign, 0 nothing
struct Attrs { long refs; List<Attr *> all; };
struct Font { int refs; bool mono; float size; int weight; };

/// A colour that DirectWrite carries along with a part of the text.
struct Ink : IUnknown {
    long refs; u32 color;
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void **out) override { if (id == __uuidof(IUnknown)) { *out = this; AddRef(); return S_OK; } *out = nullptr; return E_NOINTERFACE; }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++refs; }
    ULONG STDMETHODCALLTYPE Release() override { long n = --refs; if (!n) free(this); return n; }
};

struct Run { IDWriteFontFace *face; float size, x, y; int from, n, line, level; bool colored, own; u32 color; };
struct Rule { float x, y, w, thick; int line; bool own; u32 color; };
/// Begins as pango's: the text it is of, then the first byte and how many.
struct Line { void *of; int start, length; u32 from, to; float x, y, w, h, base, shift; };

struct Layout {
    long refs; char *text; int n; Font font; int width, height, wrap, cut, align; float spacing; bool one, turns; Attrs *attrs;
    bool ready; IDWriteTextLayout3 *is; wchar_t *wide; u32 *byte; int wn;
    List<Line> lines; float w, h;
    bool drawn; List<Run> runs; List<Rule> rules; List<UINT16> glyphs; List<float> steps; List<DWRITE_GLYPH_OFFSET> moves;
};
struct Lines { Layout *l; int i; };

static int object;   // what stands for the font map, the context, the language: Windows has its own
API void *pango_cairo_font_map_new() { return &object; }
API void *pango_font_map_create_context(void *) { return &object; }
API void pango_context_set_round_glyph_positions(void *, int) {}
API void pango_context_set_base_dir(void *, int) {}

API Font *pango_font_description_new() { Font *f = (Font *)calloc(1, sizeof(Font)); if (!f) abort(); f->size = 16; f->weight = 400; return f; }
API void pango_font_description_set_family_static(Font *f, const char *name) { f->mono = !strcmp(name, "monospace"); }
API void pango_font_description_set_absolute_size(Font *f, double size) { f->size = (float)(size / PANGO); }
API void pango_font_description_set_weight(Font *f, int w) { f->weight = w; }
API void pango_font_description_free(Font *f) { free(f); }

static Attr *attr(int what, u32 value) { Attr *a = (Attr *)calloc(1, sizeof(Attr)); if (!a) abort(); a->to = 0xffffffff; a->what = what; a->value = value; return a; }
static u32 rgb(unsigned r, unsigned g, unsigned b) { return (r >> 8) << 16 | (g >> 8) << 8 | b >> 8; }
API Attrs *pango_attr_list_new() { Attrs *a = (Attrs *)calloc(1, sizeof(Attrs)); if (!a) abort(); a->refs = 1; return a; }
API void pango_attr_list_insert(Attrs *l, Attr *a) { l->all.add(a); }
API void pango_attr_list_change(Attrs *l, Attr *a) { l->all.add(a); }
API void pango_attr_list_unref(Attrs *l) { if (!l || --l->refs) return; for (int i = 0; i < l->all.n; i++) free(l->all.at[i]); l->all.end(); free(l); }
API Attr *pango_attr_insert_hyphens_new(int) { return attr(0, 0); }
API Attr *pango_attr_font_features_new(const char *) { return attr(4, 0); }
API Attr *pango_attr_foreground_new(UINT16 r, UINT16 g, UINT16 b) { return attr(1, rgb(r, g, b)); }
API Attr *pango_attr_background_new(UINT16 r, UINT16 g, UINT16 b) { return attr(2, rgb(r, g, b)); }
API Attr *pango_attr_underline_new(int) { return attr(3, 1); }

static Attrs *hold(Attrs *a) { if (a) a->refs++; return a; }
API Layout *pango_layout_new(void *) { Layout *l = (Layout *)calloc(1, sizeof(Layout)); if (!l) abort(); l->refs = 1; l->width = l->height = -1; l->turns = true; l->font.size = 16; l->font.weight = 400; return l; }
static void forget(Layout *l) {
    drop(l->is); free(l->wide); free(l->byte); l->wide = nullptr; l->byte = nullptr; l->ready = l->drawn = false; l->lines.n = 0;
    for (int i = 0; i < l->runs.n; i++) l->runs.at[i].face->Release();
    l->runs.n = l->rules.n = l->glyphs.n = l->steps.n = l->moves.n = 0;
}
API void pango_layout_set_text(Layout *l, const char *s, int n) { forget(l); free(l->text); l->text = (char *)malloc(n + 1); if (!l->text) abort(); memcpy(l->text, s, n); l->text[n] = 0; l->n = n; }
API void pango_layout_set_font_description(Layout *l, Font *f) { forget(l); l->font = *f; }
API void pango_layout_set_width(Layout *l, int w) { forget(l); l->width = w; }
API void pango_layout_set_height(Layout *l, int h) { forget(l); l->height = h; }
API void pango_layout_set_wrap(Layout *l, int mode) { forget(l); l->wrap = mode; }
API void pango_layout_set_ellipsize(Layout *l, int mode) { forget(l); l->cut = mode; }
API void pango_layout_set_alignment(Layout *l, int mode) { forget(l); l->align = mode; }
API void pango_layout_set_line_spacing(Layout *l, float factor) { forget(l); l->spacing = factor; }
API void pango_layout_set_single_paragraph_mode(Layout *l, int on) { forget(l); l->one = on; }
API void pango_layout_set_auto_dir(Layout *l, int on) { forget(l); l->turns = on; }
API void pango_layout_set_attributes(Layout *l, Attrs *a) { forget(l); hold(a); pango_attr_list_unref(l->attrs); l->attrs = a; }
/// Yobu gives back three kinds of things with it: a text, and the two that stand for the system's fonts.
API void g_object_unref(void *o) {
    if (o == &object) return;
    Layout *l = (Layout *)o; if (--l->refs) return;
    forget(l); free(l->text); pango_attr_list_unref(l->attrs);
    l->lines.end(); l->runs.end(); l->rules.end(); l->glyphs.end(); l->steps.end(); l->moves.end(); free(l);
}

/// The families that Windows has for this, the first that is there.
static const wchar_t *family(bool mono) {
    static const wchar_t *found[2];
    if (!found[mono]) {
        static const wchar_t *const names[2][3] = { { L"Segoe UI Variable Text", L"Segoe UI", L"Arial" }, { L"Cascadia Mono", L"Consolas", L"Courier New" } };
        IDWriteFontCollection *all = nullptr; sys().write->GetSystemFontCollection(&all, FALSE);
        const wchar_t *use = names[mono][2];
        for (int i = 0; all && i < 3; i++) { UINT32 at; BOOL is = FALSE; all->FindFamilyName(names[mono][i], &at, &is); if (is) { use = names[mono][i]; break; } }
        drop(all); found[mono] = use;
    }
    return found[mono];
}
/// One for every style there is; Yobu has seven.
static IDWriteTextFormat3 *format(const Font &f) {
    struct Known { bool mono; int weight; float size; IDWriteTextFormat3 *is; };
    static Known known[16]; static int n; static SRWLOCK lock = SRWLOCK_INIT;
    AcquireSRWLockExclusive(&lock);
    IDWriteTextFormat3 *out = nullptr;
    for (int i = 0; i < n; i++) if (known[i].mono == f.mono && known[i].weight == f.weight && known[i].size == f.size) out = known[i].is;
    if (!out) {
        DWRITE_FONT_AXIS_VALUE w = { DWRITE_FONT_AXIS_TAG_WEIGHT, (float)f.weight };
        if (FAILED(sys().write->CreateTextFormat(family(f.mono), nullptr, &w, 1, f.size, L"", &out))) abort();
        if (n < 16) known[n++] = { f.mono, f.weight, f.size, out };
    }
    ReleaseSRWLockExclusive(&lock);
    return out;
}

static bool from_right(const wchar_t *s, int n) {
    // What stands between marks of its own, as a name that Yobu did not write, says nothing of the whole.
    int apart = 0;
    for (int i = 0; i < n; i++) {
        u32 c = s[i];
        if (c >= 0x2066 && c <= 0x2068) apart++; else if (c == 0x2069 && apart) apart--;
        if (apart) continue;
        if ((c >= 0x590 && c < 0x900) || (c >= 0xfb1d && c < 0xfe00) || (c >= 0xfe70 && c < 0xff00) || (c >= 0xd802 && c <= 0xd803) || (c >= 0xd83a && c <= 0xd83b)) return true;
        if ((c | 32) >= 'a' && (c | 32) <= 'z') return false;
        if (c >= 0xc0 && c < 0x2000 && c != 0xd7 && c != 0xf7) return false;
        if (c >= 0x3040 && c < 0xd800) return false;
    }
    return false;
}

static IDWriteTextLayout3 *lay(Layout *l, const wchar_t *s, int n, bool breaks) {
    IDWriteTextLayout *t = nullptr; IDWriteTextLayout3 *out = nullptr;
    float w = l->width > 0 ? l->width / PANGO : 0;
    if (FAILED(sys().write->CreateTextLayout(s, n, format(l->font), breaks ? w : 1e6f, 1e6f, &t)) || FAILED(t->QueryInterface(&out))) abort();
    t->Release();
    out->SetWordWrapping(!breaks ? DWRITE_WORD_WRAPPING_NO_WRAP : l->wrap == 1 ? DWRITE_WORD_WRAPPING_CHARACTER : DWRITE_WORD_WRAPPING_EMERGENCY_BREAK);
    // A tab goes as far as eight spaces, as on Linux and as `Rows` counts; Windows' own go by the size of the letters.
    bool tab = false; for (int i = 0; i < n && !tab; i++) tab = s[i] == L'\t';
    if (tab) {
        IDWriteTextLayout *one = nullptr; DWRITE_CLUSTER_METRICS m[2]; UINT32 k = 0;
        if (SUCCEEDED(sys().write->CreateTextLayout(L" .", 2, format(l->font), 1e6f, 1e6f, &one))) { if (SUCCEEDED(one->GetClusterMetrics(m, 2, &k)) && k && m[0].width > 0) out->SetIncrementalTabStop(8 * m[0].width); one->Release(); }
    }
    // An old sign with a skin tone, as the ball player: Windows takes the sign from another font and the rest from the one for emoji.
    for (int i = 1; i + 1 < n; i++) if (s[i] == 0xd83c && s[i + 1] >= 0xdffb && s[i + 1] <= 0xdfff && s[i - 1] >= 0x2600 && s[i - 1] < 0x27c0) {
        int to = i + 2; while (to + 1 < n && s[to] == 0x200d) { to += s[to + 1] >= 0xd800 && s[to + 1] < 0xdc00 ? 3 : 2; if (to < n && s[to] == 0xfe0f) to++; }
        out->SetFontFamilyName(L"Segoe UI Emoji", { (UINT32)(i - 1), (UINT32)((to < n ? to : n) - i + 1) }); i = to;
    }
    // Not to be taken for the text's own sizes: they are in the design of the font.
    if (l->turns && from_right(s, n)) out->SetReadingDirection(DWRITE_READING_DIRECTION_RIGHT_TO_LEFT);
    for (int i = 0; l->attrs && i < l->attrs->all.n; i++) if (l->attrs->all.at[i]->what == 4) {
        IDWriteTypography *y = nullptr; sys().write->CreateTypography(&y);
        const DWRITE_FONT_FEATURE_TAG off[4] = { DWRITE_FONT_FEATURE_TAG_STANDARD_LIGATURES, DWRITE_FONT_FEATURE_TAG_CONTEXTUAL_LIGATURES, DWRITE_FONT_FEATURE_TAG_DISCRETIONARY_LIGATURES, DWRITE_FONT_FEATURE_TAG_CONTEXTUAL_ALTERNATES };
        for (auto t : off) y->AddFontFeature({ t, 0 });
        out->SetTypography(y, { 0, (UINT32)n }); y->Release();
    }
    return out;
}
/// How wide every sign is, in the order of the text.
static void widths(IDWriteTextLayout3 *t, List<DWRITE_CLUSTER_METRICS> &out) { UINT32 n = 0; out.n = 0; t->GetClusterMetrics(nullptr, 0, &n); if (n) { t->GetClusterMetrics(out.more(n), n, &n); out.n = n; } }
static void rows(IDWriteTextLayout3 *t, List<DWRITE_LINE_METRICS> &out) { UINT32 n = 0; out.n = 0; t->GetLineMetrics((DWRITE_LINE_METRICS *)nullptr, 0, &n); if (n) { t->GetLineMetrics(out.more(n), n, &n); out.n = n; } }

/// Takes the signs `from..to` out and puts … there.
static void shorten(Layout *l, int from, int to) {
    l->wide[from] = 0x2026; memmove(l->wide + from + 1, l->wide + to, (l->wn - to) * sizeof(wchar_t)); memmove(l->byte + from + 1, l->byte + to, (l->wn - to + 1) * sizeof(u32));
    l->wn += from + 1 - to;
}

static void ready(Layout *l) {
    if (l->ready) return;
    l->ready = true;
    // One more than it can take, for the … .
    l->wide = (wchar_t *)malloc((l->n + 2) * sizeof(wchar_t)); l->byte = (u32 *)malloc((l->n + 2) * sizeof(u32));
    if (!l->wide || !l->byte) abort();
    int n = 0;
    for (int i = 0; i < l->n;) {
        const u8 *s = (const u8 *)l->text + i; u32 c = *s; int k = c < 0x80 ? 1 : c < 0xe0 ? 2 : c < 0xf0 ? 3 : 4;
        if (i + k > l->n) { c = 0xfffd; k = l->n - i; } else if (k == 2) c = (c & 31) << 6 | (s[1] & 63); else if (k == 3) c = (c & 15) << 12 | (s[1] & 63) << 6 | (s[2] & 63);
        else if (k == 4) c = (c & 7) << 18 | (s[1] & 63) << 12 | (s[2] & 63) << 6 | (s[3] & 63);
        if (l->one && (c == '\n' || c == '\r' || c == 0x2029)) c = ' ';
        l->byte[n] = i;
        if (c >= 0x10000) { l->wide[n++] = (wchar_t)(0xd800 + ((c - 0x10000) >> 10)); l->byte[n] = i; l->wide[n++] = (wchar_t)(0xdc00 + ((c - 0x10000) & 1023)); }
        else l->wide[n++] = (wchar_t)c;
        i += k;
    }
    l->byte[n] = l->n; l->wn = n;

    float room = l->width > 0 ? l->width / PANGO : 0; bool breaks = l->width > 0 && l->height > 0;
    IDWriteTextLayout3 *t = lay(l, l->wide, n, breaks);
    List<DWRITE_CLUSTER_METRICS> c = {}; List<DWRITE_LINE_METRICS> r = {};
    rows(t, r); widths(t, c);
    if (room > 0 && n) {
        float three = 0;
        // The last line there is room for, and where it begins.
        int last = 0, begin = 0;
        if (breaks) { last = (int)(l->height / PANGO / (r.at[0].height > 0 ? r.at[0].height : 1)); if (last < 1) last = 1; last--; if (last > r.n - 1) last = r.n - 1; }
        for (int i = 0; i < last; i++) begin += r.at[i].length;
        // Everything from there to the end of its paragraph has to fit on it.
        float all = 0; int end = begin, at = 0, first = 0;
        for (first = 0; first < c.n && at < begin; first++) at += c.at[first].length;
        int k = first;
        for (; k < c.n && !c.at[k].isNewline; k++) { all += c.at[k].width; end += c.at[k].length; }
        // A space at the end takes no room.
        float needed = all; for (int j = k; j > first && c.at[j - 1].isWhitespace; j--) needed -= c.at[j - 1].width;
        bool cut = false;
        if (needed > room + 0.01f) {
            IDWriteTextLayout3 *e = lay(l, L"\x2026", 1, false); DWRITE_TEXT_METRICS m; e->GetMetrics(&m); three = m.widthIncludingTrailingWhitespace; e->Release();
            float left = room - three; int a = first, from = begin, z = k, to = end; float used = 0;
            if (l->cut == 2) {
                float tail = 0; while (a < k && used + c.at[a].width <= left / 2) { used += c.at[a].width; from += c.at[a].length; a++; }
                while (z > a && used + tail + c.at[z - 1].width <= left) { z--; tail += c.at[z].width; to -= c.at[z].length; }
            } else while (a < k && used + c.at[a].width <= left) { used += c.at[a].width; from += c.at[a].length; a++; }
            if (to > from) { l->wn = l->cut == 2 ? l->wn : end; if (l->cut != 2) l->byte[end] = l->byte[l->wn]; shorten(l, from, to); cut = true; }
        }
        // What stands below the last line is not drawn.
        if (!cut && breaks && last < r.n - 1) { l->wn = end; cut = true; }
        if (cut) { t->Release(); t = lay(l, l->wide, l->wn, breaks); rows(t, r); widths(t, c); }
    }
    // A text without a width of its own stands in a box as wide as it is, or one from the right would end far away.
    float w = room;
    DWRITE_TEXT_METRICS m; t->GetMetrics(&m);
    if (!(room > 0)) { w = m.widthIncludingTrailingWhitespace; t->SetMaxWidth(w + 0.01f); } else if (!breaks) t->SetMaxWidth(room);
    if (l->align) t->SetTextAlignment(l->align == 1 ? DWRITE_TEXT_ALIGNMENT_CENTER : DWRITE_TEXT_ALIGNMENT_TRAILING);
    bool right = t->GetReadingDirection() == DWRITE_READING_DIRECTION_RIGHT_TO_LEFT;

    for (int i = 0; l->attrs && i < l->attrs->all.n; i++) {
        Attr *a = l->attrs->all.at[i]; if (a->what != 1 && a->what != 3) continue;
        int from = 0, to; while (from < l->wn && l->byte[from] < a->from) from++;
        for (to = from; to < l->wn && l->byte[to] < a->to; to++) {}
        if (from == to) continue;
        DWRITE_TEXT_RANGE where = { (UINT32)from, (UINT32)(to - from) };
        if (a->what == 3) { t->SetUnderline(TRUE, where); continue; }
        void *place = calloc(1, sizeof(Ink)); if (!place) abort();
        Ink *ink = new (place) Ink; ink->refs = 1; ink->color = a->value; t->SetDrawingEffect(ink, where); ink->Release();
    }

    l->is = t; l->w = 0;
    float y = 0, real = 0, base = 0; int at = 0, sign = 0;
    for (int i = 0; i < r.n; i++) {
        const DWRITE_LINE_METRICS &q = r.at[i];
        float wide = 0, spaces = 0; int seen = 0;
        for (; sign < c.n && seen < (int)q.length; sign++) { const auto &s = c.at[sign]; seen += s.length; if (s.isNewline) continue; wide += s.width; spaces = s.isWhitespace ? spaces + s.width : 0; }
        // Where a line was broken, the space there is not part of it.
        if (!q.newlineLength && i < r.n - 1) wide -= spaces;
        base = i && l->spacing > 0 ? base + l->spacing * q.height : y + q.baseline;
        Line *k = l->lines.more(1);
        k->of = l; k->from = at; k->to = at + q.length; k->start = l->byte[at]; k->length = l->byte[at + q.length - q.newlineLength] - k->start;
        int where = l->align == 1 ? 1 : (l->align == 2) != right ? 2 : 0;
        k->w = wide; k->h = q.height; k->base = base; k->y = base - q.baseline; k->shift = k->y - real; k->x = where == 1 ? (w - wide) / 2 : where == 2 ? w - wide : 0;
        if (wide > l->w) l->w = wide;
        y = k->y + k->h; real += q.height; at += q.length;
    }
    l->h = y;
    c.end(); r.end();
}

/// Writes down what DirectWrite would draw.
struct Taker : IDWriteTextRenderer {
    Layout *l;
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void **out) override {
        if (id == __uuidof(IUnknown) || id == __uuidof(IDWritePixelSnapping) || id == __uuidof(IDWriteTextRenderer)) { *out = this; return S_OK; }
        *out = nullptr; return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return 1; }
    ULONG STDMETHODCALLTYPE Release() override { return 1; }
    HRESULT STDMETHODCALLTYPE IsPixelSnappingDisabled(void *, BOOL *off) override { *off = TRUE; return S_OK; }
    HRESULT STDMETHODCALLTYPE GetCurrentTransform(void *, DWRITE_MATRIX *m) override { *m = { 1, 0, 0, 1, 0, 0 }; return S_OK; }
    HRESULT STDMETHODCALLTYPE GetPixelsPerDip(void *, float *k) override { *k = 1; return S_OK; }
    int line(float y) { int i = 0; while (i < l->lines.n - 1 && y >= l->lines.at[i + 1].y - l->lines.at[i + 1].shift) i++; return i; }
    HRESULT STDMETHODCALLTYPE DrawGlyphRun(void *, float x, float y, DWRITE_MEASURING_MODE, const DWRITE_GLYPH_RUN *g, const DWRITE_GLYPH_RUN_DESCRIPTION *, IUnknown *ink) override {
        if (!g->glyphCount) return S_OK;
        Run *r = l->runs.more(1); int i = line(y);
        IDWriteFontFace2 *face = nullptr; bool colored = false;
        if (SUCCEEDED(g->fontFace->QueryInterface(&face))) { colored = face->IsColorFont(); face->Release(); }
        g->fontFace->AddRef();
        *r = { g->fontFace, g->fontEmSize, x - l->lines.at[i].x, 0, l->glyphs.n, (int)g->glyphCount, i, (int)g->bidiLevel, colored, ink != nullptr, ink ? static_cast<Ink *>(ink)->color : 0 };
        memcpy(l->glyphs.more(g->glyphCount), g->glyphIndices, g->glyphCount * sizeof(UINT16));
        memcpy(l->steps.more(g->glyphCount), g->glyphAdvances, g->glyphCount * sizeof(float));
        DWRITE_GLYPH_OFFSET *o = l->moves.more(g->glyphCount);
        if (g->glyphOffsets) memcpy(o, g->glyphOffsets, g->glyphCount * sizeof *o); else memset(o, 0, g->glyphCount * sizeof *o);
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE DrawUnderline(void *, float x, float y, const DWRITE_UNDERLINE *u, IUnknown *ink) override {
        int i = line(y); Rule r = { x - l->lines.at[i].x, u->offset, u->width, u->thickness, i, ink != nullptr, ink ? static_cast<Ink *>(ink)->color : 0 };
        l->rules.add(r); return S_OK;
    }
    HRESULT STDMETHODCALLTYPE DrawStrikethrough(void *, float, float, const DWRITE_STRIKETHROUGH *, IUnknown *) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE DrawInlineObject(void *, float, float, IDWriteInlineObject *, BOOL, BOOL, IUnknown *) override { return S_OK; }
};

static ID2D1SolidColorBrush *tinted(Ctx *c, bool own, u32 k) {
    D2D1_COLOR_F f = c->now.source->color;
    if (own) { f.r = ((k >> 16) & 255) / 255.0f; f.g = ((k >> 8) & 255) / 255.0f; f.b = (k & 255) / 255.0f; }
    c->solid->SetColor(&f); return c->solid;
}
static D2D1_RECT_F of(const DWRITE_HIT_TEST_METRICS &m, const Line &q) { return { m.left - q.x, m.top + q.shift - q.base, m.left - q.x + m.width, m.top + q.shift - q.base + m.height }; }

/// Draws glyphs that have colours of their own, layer by layer. A newer font has its emoji with blended colours as well: for those
/// Direct2D takes 3 ms each and 70 MB for a page of them, and leaves their edges rough.
static bool layers(Ctx *c, D2D1_POINT_2F p, const DWRITE_GLYPH_RUN &g, ID2D1Brush *plain) {
    IDWriteColorGlyphRunEnumerator1 *e = nullptr;
    if (FAILED(((IDWriteFactory4 *)sys().write)->TranslateColorGlyphRun(p, &g, nullptr, DWRITE_GLYPH_IMAGE_FORMATS_COLR | DWRITE_GLYPH_IMAGE_FORMATS_TRUETYPE | DWRITE_GLYPH_IMAGE_FORMATS_CFF, DWRITE_MEASURING_MODE_NATURAL, nullptr, 0, &e))) return false;
    D2D1_COLOR_F text = c->solid->GetColor(); BOOL more = FALSE;
    while (SUCCEEDED(e->MoveNext(&more)) && more) {
        const DWRITE_COLOR_GLYPH_RUN1 *q = nullptr; if (FAILED(e->GetCurrentRun(&q))) break;
        D2D1_COLOR_F k = q->paletteIndex == 0xffff ? text : D2D1_COLOR_F{ q->runColor.r, q->runColor.g, q->runColor.b, q->runColor.a * text.a };
        c->solid->SetColor(&k); c->dc->DrawGlyphRun({ q->baselineOriginX, q->baselineOriginY }, &q->glyphRun, nullptr, plain, DWRITE_MEASURING_MODE_NATURAL);
    }
    e->Release();
    return true;
}
/// Yobu gives every text one colour, never one that changes from place to place.
API void pango_cairo_show_layout_line(Ctx *c, Line *q) {
    Layout *l = (Layout *)q->of; int i = (int)(q - l->lines.at);
    if (!l->drawn) { l->drawn = true; Taker t; t.l = l; l->is->Draw(nullptr, &t, 0, 0); }
    if (c->now.source->kind) return;
    start(c, true);
    Mat i2; if (!back(c->now.m, &i2)) return;
    D2D1_POINT_2F at = put(i2, c->at.x, c->at.y);
    Mat m = { 1, 0, 0, 1, at.x, at.y }; c->dc->SetTransform(both(m, c->now.m));
    for (int n = 0; l->attrs && n < l->attrs->all.n; n++) {
        Attr *a = l->attrs->all.at[n]; if (a->what != 2) continue;
        u32 from = q->from, to; while (from < q->to && l->byte[from] < a->from) from++;
        for (to = from; to < q->to && l->byte[to] < a->to; to++) {}
        if (from == to) continue;
        DWRITE_HIT_TEST_METRICS k[8]; UINT32 many = 0;
        if (FAILED(l->is->HitTestTextRange(from, to - from, 0, 0, k, 8, &many))) continue;
        for (UINT32 j = 0; j < many; j++) { D2D1_RECT_F r = of(k[j], *q); c->dc->FillRectangle(&r, tinted(c, true, a->value)); }
    }
    for (int n = 0; n < l->runs.n; n++) {
        const Run &r = l->runs.at[n]; if (r.line != i) continue;
        DWRITE_GLYPH_RUN g = { r.face, r.size, (UINT32)r.n, l->glyphs.at + r.from, l->steps.at + r.from, l->moves.at + r.from, FALSE, (UINT32)r.level };
        D2D1_POINT_2F p = { r.x, 0 }; ID2D1Brush *b = tinted(c, r.own, r.color);
        if (r.colored && layers(c, p, g, b)) continue;
        c->dc->DrawGlyphRun(p, &g, nullptr, b, DWRITE_MEASURING_MODE_NATURAL);
    }
    for (int n = 0; n < l->rules.n; n++) {
        const Rule &r = l->rules.at[n]; if (r.line != i) continue;
        D2D1_RECT_F k = { r.x, r.y, r.x + r.w, r.y + r.thick }; c->dc->FillRectangle(&k, tinted(c, r.own, r.color));
    }
}

static int units(float v) { return (int)lroundf(v * PANGO); }
API void pango_layout_get_size(Layout *l, int *w, int *h) { ready(l); *w = (int)ceilf(l->w * PANGO); *h = units(l->h); }
API int pango_layout_get_baseline(Layout *l) { ready(l); return units(l->lines.at[0].base); }
API void pango_layout_get_extents(Layout *l, int *ink, int *all) {
    ready(l);
    float x = 1e9f; for (int i = 0; i < l->lines.n; i++) x = fminf(x, l->lines.at[i].x);
    all[0] = units(x); all[1] = 0; all[2] = units(l->w); all[3] = units(l->h);
    DWRITE_OVERHANG_METRICS o; float w = l->is->GetMaxWidth(), h = l->is->GetMaxHeight();
    if (FAILED(l->is->GetOverhangMetrics(&o))) { memcpy(ink, all, 4 * sizeof(int)); return; }
    ink[0] = units(-o.left); ink[1] = units(-o.top); ink[2] = units(w + o.right + o.left); ink[3] = units(h + o.bottom + o.top);
}
API Lines *pango_layout_get_iter(Layout *l) { ready(l); Lines *i = (Lines *)calloc(1, sizeof(Lines)); if (!i) abort(); i->l = l; return i; }
API void pango_layout_iter_free(Lines *i) { free(i); }
API Line *pango_layout_iter_get_line_readonly(Lines *i) { return i->l->lines.at + i->i; }
API int pango_layout_iter_next_line(Lines *i) { if (i->i + 1 >= i->l->lines.n) return 0; i->i++; return 1; }
API int pango_layout_iter_get_baseline(Lines *i) { return units(i->l->lines.at[i->i].base); }
API void pango_layout_iter_get_line_extents(Lines *i, void *, int *r) { const Line &q = i->l->lines.at[i->i]; r[0] = units(q.x); r[1] = units(q.y); r[2] = units(q.w); r[3] = units(q.h); }
API void pango_layout_get_cursor_pos(Layout *l, int index, int *r, void *) {
    ready(l);
    int at = 0, i = 0; while (at < l->wn && l->byte[at] < (u32)index) at++;
    float x = 0, y = 0; DWRITE_HIT_TEST_METRICS m = {}; l->is->HitTestTextPosition(at, FALSE, &x, &y, &m);
    while (i < l->lines.n - 1 && at >= (int)l->lines.at[i].to) i++;
    const Line &q = l->lines.at[i]; r[0] = units(x); r[1] = units(q.y); r[2] = 0; r[3] = units(q.h);
}
API int pango_layout_xy_to_index(Layout *l, int x, int y, int *index, int *after) {
    ready(l);
    float fy = y / PANGO; int i = 0; while (i < l->lines.n - 1 && fy >= l->lines.at[i + 1].y) i++;
    const Line &q = l->lines.at[i]; float own = q.y - q.shift, in = fy - q.y; if (in < 0) in = 0; if (in > q.h - 0.01f) in = q.h - 0.01f;
    BOOL late = FALSE, inside = FALSE; DWRITE_HIT_TEST_METRICS m = {}; l->is->HitTestPoint(x / PANGO, own + in, &late, &inside, &m);
    *index = l->byte[m.textPosition < (UINT32)l->wn ? m.textPosition : l->wn]; *after = 0;
    if (late) for (UINT32 k = 0; k < m.length && m.textPosition + k < (UINT32)l->wn; k++) if (l->wide[m.textPosition + k] < 0xdc00 || l->wide[m.textPosition + k] > 0xdfff) ++*after;
    return inside;
}

/// How wide `s` is in the font for emoji; 0 when that has no picture for it. Several pictures next to each other count together.
API int yobu_emoji_wide(const char *s, u64 n) {
    static IDWriteFontFace *face; static IDWriteTextAnalyzer *ask; static bool tried;
    if (!tried) {
        tried = true; IDWriteFontCollection *all = nullptr; UINT32 at; BOOL is = FALSE; sys().write->GetSystemFontCollection(&all, FALSE);
        if (all && SUCCEEDED(all->FindFamilyName(L"Segoe UI Emoji", &at, &is)) && is) {
            IDWriteFontFamily *f = nullptr; IDWriteFont *one = nullptr; all->GetFontFamily(at, &f);
            if (f && SUCCEEDED(f->GetFirstMatchingFont(DWRITE_FONT_WEIGHT_NORMAL, DWRITE_FONT_STRETCH_NORMAL, DWRITE_FONT_STYLE_NORMAL, &one))) one->CreateFontFace(&face);
            drop(one); drop(f);
        }
        drop(all); sys().write->CreateTextAnalyzer(&ask);
    }
    wchar_t w[64]; int k = MultiByteToWideChar(CP_UTF8, 0, s, (int)n, w, 64); if (!face || !ask || k <= 0) return 0;
    DWRITE_SCRIPT_ANALYSIS script = {}; UINT16 map[64], glyph[192]; DWRITE_SHAPING_TEXT_PROPERTIES tp[64]; DWRITE_SHAPING_GLYPH_PROPERTIES gp[192]; UINT32 many = 0;
    if (FAILED(ask->GetGlyphs(w, k, face, FALSE, FALSE, &script, L"", nullptr, nullptr, nullptr, 0, 192, map, tp, glyph, gp, &many))) return 0;
    DWRITE_GLYPH_METRICS m[192]; if (FAILED(face->GetDesignGlyphMetrics(glyph, many, m, FALSE))) return 0;
    int wide = 0; for (UINT32 i = 0; i < many; i++) { if (!glyph[i]) return 0; if (!gp[i].isZeroWidthSpace) wide += (int)m[i].advanceWidth; }
    return wide;
}
