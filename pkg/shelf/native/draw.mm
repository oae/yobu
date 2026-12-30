// Yobu's drawing on a Mac. `canvas.blood` draws with a small part of cairo and pango; this file gives it functions of the same
// names that draw with Core Graphics and lay out text with Core Text. Only what Yobu calls is here, and only as Yobu calls it.
//
// As in cairo, a path is kept in pixels of the drawing, so a move or a stretch between its points and its use changes only the
// pen; a colour that changes from place to place stands where it was when it was set; a clip only ever becomes smaller.
#import <AppKit/AppKit.h>
#include <CoreText/CoreText.h>
#include <math.h>
#include <os/lock.h>
#include <stdlib.h>
#include <string.h>

typedef CGAffineTransform Mat;
typedef unsigned long long u64;
typedef unsigned int u32;
typedef unsigned char u8;

#define API extern "C"
static const double PANGO = 1024.0;

template <class T> struct List {
    T *at; int n, room;
    T *more(int by) {
        if (n + by > room) { room = (n + by) * 2; if (room < 16) room = 16; at = (T *)realloc(at, room * sizeof(T)); if (!at) abort(); }
        T *p = at + n; n += by; return p;
    }
    void add(T v) { *more(1) = v; }
    void end() { free(at); at = nullptr; n = room = 0; }
};
template <class T> static T *fresh() { T *p = (T *)calloc(1, sizeof(T)); if (!p) abort(); return p; }
/// Given back at the end of its block.
template <class T> struct Held { T is; Held(T v) : is(v) {} Held(const Held &) = delete; ~Held() { if (is) CFRelease(is); } operator T() const { return is; } };

static CGColorSpaceRef space() { static CGColorSpaceRef s = CGColorSpaceCreateWithName(kCGColorSpaceSRGB); return s; }

// ---------------------------------------------------------------------------------------------------------------- pictures

/// Pixels in memory: blue, green, red and how solid, or the same four as fractions.
struct Surface { int refs; u8 *px; bool own, fine; int w, h, stride; };
static CGBitmapInfo layout_of(const Surface *s) { return s->fine ? kCGImageAlphaPremultipliedLast | kCGBitmapFloatComponents | kCGBitmapByteOrder32Little : (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little; }

static Surface *surface(u8 *px, bool fine, int w, int h, int stride) {
    Surface *s = fresh<Surface>();
    s->refs = 1; s->fine = fine; s->w = w; s->h = h; s->own = !px; s->stride = px ? stride : w * (fine ? 16 : 4);
    s->px = px ? px : (u8 *)calloc((size_t)s->stride * h, 1);
    if (!s->px) abort();
    return s;
}
static Surface *hold(Surface *s) { __atomic_add_fetch(&s->refs, 1, __ATOMIC_RELAXED); return s; }
static void let_go(Surface *s) { if (s && !__atomic_sub_fetch(&s->refs, 1, __ATOMIC_ACQ_REL)) { if (s->own) free(s->px); free(s); } }

API Surface *cairo_image_surface_create_for_data(u8 *data, int format, int w, int h, int stride) { return surface(data, format == 7, w, h, stride); }
API Surface *cairo_image_surface_create(int format, int w, int h) { return surface(nullptr, format == 7, w, h, 0); }
API u8 *cairo_image_surface_get_data(Surface *s) { return s->px; }
API int cairo_image_surface_get_width(Surface *s) { return s->w; }
API int cairo_image_surface_get_height(Surface *s) { return s->h; }
// Core Graphics draws at once into the memory it was given.
API void cairo_surface_flush(Surface *) {}
API void cairo_surface_destroy(Surface *s) { let_go(s); }

// ---------------------------------------------------------------------------------------------------------------- the state of a drawing

/// What fills a shape: one colour, a run of colours, or a picture.
struct Source {
    int refs, kind;   // 0 one colour, 1 along a line, 2 outwards, 3 a picture
    CGFloat color[4]; CGPoint from, to; CGFloat r; List<CGFloat> stops, places; Surface *of; Mat at; CGGradientRef run;
};
static Source *hold(Source *s) { __atomic_add_fetch(&s->refs, 1, __ATOMIC_RELAXED); return s; }
static void let_go(Source *s) {
    if (!s || __atomic_sub_fetch(&s->refs, 1, __ATOMIC_ACQ_REL)) return;
    s->stops.end(); s->places.end(); let_go(s->of); if (s->run) CGGradientRelease(s->run); free(s);
}
static Source *source(int kind) { Source *s = fresh<Source>(); s->refs = 1; s->kind = kind; s->at = CGAffineTransformIdentity; return s; }

struct Op { char kind; CGPoint p[3]; };   // m l c z
struct Path { List<Op> ops; };
struct State { Mat m; Source *source; CGFloat line; int cap, op, rule; };
/// `g` measures from the top left in pixels, and its own state has nothing but the clip.
struct Ctx { Surface *s; CGContextRef g; State now; List<State> kept; Path path; CGPoint at, begin; bool has; };

API Ctx *cairo_create(Surface *s) {
    Ctx *c = fresh<Ctx>();
    c->s = hold(s); c->g = CGBitmapContextCreate(s->px, s->w, s->h, s->fine ? 32 : 8, s->stride, space(), layout_of(s)); if (!c->g) abort();
    CGContextTranslateCTM(c->g, 0, s->h); CGContextScaleCTM(c->g, 1, -1);
    CGContextSetFillColorSpace(c->g, space()); CGContextSetStrokeColorSpace(c->g, space());
    CGContextSetShouldSmoothFonts(c->g, false); CGContextSetAllowsFontSubpixelPositioning(c->g, true); CGContextSetShouldSubpixelPositionFonts(c->g, true); CGContextSetShouldSubpixelQuantizeFonts(c->g, false);
    c->now.m = CGAffineTransformIdentity; c->now.line = 2; c->now.op = 2; c->now.source = source(0); c->now.source->color[3] = 1;
    return c;
}
API void cairo_destroy(Ctx *c) {
    while (c->kept.n) let_go(c->kept.at[--c->kept.n].source);
    c->kept.end(); let_go(c->now.source); c->path.ops.end();
    CGContextFlush(c->g); CGContextRelease(c->g); let_go(c->s); free(c);
}

API void cairo_scale(Ctx *c, double x, double y) { c->now.m = CGAffineTransformScale(c->now.m, x, y); }
API void cairo_translate(Ctx *c, double x, double y) { c->now.m = CGAffineTransformTranslate(c->now.m, x, y); }
API void cairo_rotate(Ctx *c, double by) { c->now.m = CGAffineTransformRotate(c->now.m, by); }
API void cairo_identity_matrix(Ctx *c) { c->now.m = CGAffineTransformIdentity; }
API void cairo_save(Ctx *c) { hold(c->now.source); c->kept.add(c->now); CGContextSaveGState(c->g); }
API void cairo_restore(Ctx *c) { if (!c->kept.n) return; let_go(c->now.source); c->now = c->kept.at[--c->kept.n]; CGContextRestoreGState(c->g); }
static bool back(const Mat &m, Mat *out) { if (!(fabs(m.a * m.d - m.b * m.c) > 1e-12)) return false; *out = CGAffineTransformInvert(m); return true; }
static CGPoint put(const Mat &m, double x, double y) { return CGPointApplyAffineTransform(CGPointMake(x, y), m); }
API void cairo_user_to_device(Ctx *c, double *x, double *y) { CGPoint p = put(c->now.m, *x, *y); *x = p.x; *y = p.y; }
API void cairo_device_to_user(Ctx *c, double *x, double *y) { Mat i; if (!back(c->now.m, &i)) return; CGPoint p = put(i, *x, *y); *x = p.x; *y = p.y; }
API void cairo_set_operator(Ctx *c, int op) { c->now.op = op; }
API void cairo_set_line_width(Ctx *c, double w) { c->now.line = w; }
API void cairo_set_line_cap(Ctx *c, int cap) { c->now.cap = cap; }
API void cairo_set_fill_rule(Ctx *c, int rule) { c->now.rule = rule; }

// ---------------------------------------------------------------------------------------------------------------- paths

static void add(Ctx *c, char kind, CGPoint a, CGPoint b = CGPointZero, CGPoint d = CGPointZero) {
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
    while (to < from) to += 2 * M_PI;
    cairo_line_to(c, x + r * cos(from), y + r * sin(from));
    if (r <= 0) return;
    int n = (int)ceil((to - from) / (M_PI / 2) - 1e-9); if (n < 1) return;
    double step = (to - from) / n, k = 4.0 / 3.0 * tan(step / 4);
    for (int i = 0; i < n; i++) {
        double a = from + step * i, b = a + step;
        cairo_curve_to(c, x + r * (cos(a) - k * sin(a)), y + r * (sin(a) + k * cos(a)), x + r * (cos(b) + k * sin(b)), y + r * (sin(b) - k * cos(b)), x + r * cos(b), y + r * sin(b));
    }
}
API Path *cairo_copy_path(Ctx *c) {
    Path *p = fresh<Path>(); Mat i; if (!back(c->now.m, &i)) return p;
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

/// Gives the path to Core Graphics, with `m` applied.
static void trace(Ctx *c, const Mat &m) {
    CGContextBeginPath(c->g);
    for (int i = 0; i < c->path.ops.n; i++) {
        const Op &o = c->path.ops.at[i]; CGPoint a = put(m, o.p[0].x, o.p[0].y);
        if (o.kind == 'm') { if (i + 1 < c->path.ops.n) CGContextMoveToPoint(c->g, a.x, a.y); }
        else if (o.kind == 'l') CGContextAddLineToPoint(c->g, a.x, a.y);
        else if (o.kind == 'z') CGContextClosePath(c->g);
        else { CGPoint b = put(m, o.p[1].x, o.p[1].y), d = put(m, o.p[2].x, o.p[2].y); CGContextAddCurveToPoint(c->g, a.x, a.y, b.x, b.y, d.x, d.y); }
    }
}
/// Whether the path is one upright rectangle.
static bool upright(Ctx *c, CGRect *r) {
    const List<Op> &o = c->path.ops;
    int n = o.n; if (n == 6 && o.at[5].kind == 'm') n = 5;
    if (n != 5 || o.at[0].kind != 'm' || o.at[1].kind != 'l' || o.at[2].kind != 'l' || o.at[3].kind != 'l' || o.at[4].kind != 'z') return false;
    CGPoint a = o.at[0].p[0], b = o.at[1].p[0], d = o.at[2].p[0], e = o.at[3].p[0];
    if (!(a.y == b.y && b.x == d.x && d.y == e.y && e.x == a.x) && !(a.x == b.x && b.y == d.y && d.x == e.x && e.y == a.y)) return false;
    *r = CGRectMake(fmin(a.x, d.x), fmin(a.y, d.y), fabs(d.x - a.x), fabs(d.y - a.y));
    return true;
}
static void clip_to_path(Ctx *c) {
    CGRect r;
    if (upright(c, &r)) { CGContextClipToRect(c->g, r); return; }
    trace(c, CGAffineTransformIdentity);
    // Without a path everything would stay as it was, and not nothing.
    if (CGContextIsPathEmpty(c->g)) CGContextClipToRect(c->g, CGRectZero); else if (c->now.rule) CGContextEOClip(c->g); else CGContextClip(c->g);
}
API void cairo_clip(Ctx *c) { clip_to_path(c); cairo_new_path(c); }

// ---------------------------------------------------------------------------------------------------------------- colours

static void use(Ctx *c, Source *s) { let_go(c->now.source); c->now.source = s; }
API void cairo_set_source_rgba(Ctx *c, double r, double g, double b, double a) { Source *s = source(0); s->color[0] = r; s->color[1] = g; s->color[2] = b; s->color[3] = a; use(c, s); }
API void cairo_set_source_surface(Ctx *c, Surface *of, double x, double y) { Source *s = source(3); s->of = hold(of); s->at = CGAffineTransformTranslate(c->now.m, x, y); use(c, s); }
API void cairo_set_source(Ctx *c, Source *p) {
    Source *s = source(p->kind);
    if (!p->run && p->places.n) p->run = CGGradientCreateWithColorComponents(space(), p->stops.at, p->places.at, p->places.n);
    s->from = p->from; s->to = p->to; s->r = p->r; s->run = p->run ? CGGradientRetain(p->run) : nullptr; s->at = c->now.m; use(c, s);
}
API Source *cairo_pattern_create_linear(double ax, double ay, double bx, double by) { Source *s = source(1); s->from = CGPointMake(ax, ay); s->to = CGPointMake(bx, by); return s; }
API Source *cairo_pattern_create_radial(double, double, double, double x, double y, double r) { Source *s = source(2); s->from = CGPointMake(x, y); s->r = r; return s; }
API void cairo_pattern_add_color_stop_rgba(Source *s, double at, double r, double g, double b, double a) { s->places.add(at); CGFloat *p = s->stops.more(4); p[0] = r; p[1] = g; p[2] = b; p[3] = a; }
API void cairo_pattern_destroy(Source *s) { let_go(s); }

// ---------------------------------------------------------------------------------------------------------------- filling

static CGBlendMode mode(int op) { return op == 7 ? kCGBlendModeDestinationOver : op == 8 ? kCGBlendModeDestinationIn : kCGBlendModeNormal; }

/// Fills all of the clip.
static void flood(Ctx *c, CGFloat share) {
    Source *s = c->now.source; CGContextRef g = c->g;
    if (s->kind == 0) { CGFloat k[4] = { s->color[0], s->color[1], s->color[2], s->color[3] * share }; CGContextSetFillColor(g, k); CGContextFillRect(g, CGRectMake(0, 0, c->s->w, c->s->h)); return; }
    CGContextSetAlpha(g, share);
    CGContextConcatCTM(g, s->at);
    const CGGradientDrawingOptions on = kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation;
    if (s->kind == 1) { if (s->run) CGContextDrawLinearGradient(g, s->run, s->from, s->to, on); return; }
    if (s->kind == 2) { if (s->run) CGContextDrawRadialGradient(g, s->run, s->from, 0, s->from, s->r, on); return; }
    const Mat &m = s->at; Surface *of = s->of;
    // Pixel for pixel nothing has to be worked out between them.
    bool exact = fabs(m.a - 1) < 1e-4 && fabs(m.d - 1) < 1e-4 && m.b == 0 && m.c == 0 && fabs(m.tx - round(m.tx)) < 1e-3 && fabs(m.ty - round(m.ty)) < 1e-3;
    CGFloat size = sqrt(fabs(m.a * m.d - m.b * m.c));
    CGDataProviderRef from = CGDataProviderCreateWithData(nullptr, of->px, (size_t)of->stride * of->h, nullptr);
    CGImageRef i = CGImageCreate(of->w, of->h, of->fine ? 32 : 8, of->fine ? 128 : 32, of->stride, space(), layout_of(of), from, nullptr, true, kCGRenderingIntentDefault);
    CGDataProviderRelease(from); if (!i) return;
    CGContextSetInterpolationQuality(g, exact ? kCGInterpolationNone : size < 0.75 ? kCGInterpolationHigh : kCGInterpolationLow);
    CGContextTranslateCTM(g, 0, of->h); CGContextScaleCTM(g, 1, -1);
    CGContextDrawImage(g, CGRectMake(0, 0, of->w, of->h), i); CGImageRelease(i);
}
API void cairo_paint_with_alpha(Ctx *c, double share) {
    CGContextSaveGState(c->g); CGContextSetBlendMode(c->g, mode(c->now.op)); flood(c, share); CGContextRestoreGState(c->g);
}
API void cairo_fill(Ctx *c) {
    CGRect r; Source *s = c->now.source;
    // Yobu wipes only upright rectangles.
    if (c->now.op == 0) { if (upright(c, &r)) CGContextClearRect(c->g, r); cairo_new_path(c); return; }
    CGContextSaveGState(c->g); CGContextSetBlendMode(c->g, mode(c->now.op));
    if (s->kind == 0) {
        CGContextSetFillColor(c->g, s->color);
        if (upright(c, &r)) CGContextFillRect(c->g, r);
        else { trace(c, CGAffineTransformIdentity); if (c->now.rule) CGContextEOFillPath(c->g); else CGContextFillPath(c->g); }
    } else { clip_to_path(c); flood(c, 1); }
    CGContextRestoreGState(c->g); cairo_new_path(c);
}
API void cairo_stroke(Ctx *c) {
    Mat i; Source *s = c->now.source;
    if (back(c->now.m, &i)) {
        CGContextSaveGState(c->g); CGContextSetBlendMode(c->g, mode(c->now.op));
        CGContextConcatCTM(c->g, c->now.m); trace(c, i);
        CGContextSetLineWidth(c->g, c->now.line); CGContextSetLineCap(c->g, c->now.cap == 1 ? kCGLineCapRound : kCGLineCapButt); CGContextSetLineJoin(c->g, kCGLineJoinMiter); CGContextSetMiterLimit(c->g, 10);
        if (s->kind == 0) { CGContextSetStrokeColor(c->g, s->color); CGContextStrokePath(c->g); }
        else if (!CGContextIsPathEmpty(c->g)) { CGContextReplacePathWithStrokedPath(c->g); CGContextClip(c->g); CGContextConcatCTM(c->g, i); flood(c, 1); }
        CGContextRestoreGState(c->g);
    }
    cairo_new_path(c);
}

// ---------------------------------------------------------------------------------------------------------------- text

/// As in pango: the bytes that it covers stand behind the first pointer.
struct Attr { void *kind; u32 from, to; int what; u32 value; };   // 1 colour, 2 ground, 3 underline, 4 sign by sign, 0 nothing
struct Attrs { int refs; List<Attr *> all; };
struct Font { int refs; bool mono; double size; int weight; };
/// Begins as pango's: the text it is of, then the first byte and how many.
struct Line { void *of; int start, length; u32 from, to; double x, y, w, h, base, up; CTLineRef is; };
struct Layout {
    int refs; char *text; int n; Font font; int width, height, wrap, cut, align; double spacing; bool one, turns; Attrs *attrs;
    bool ready; UniChar *wide; u32 *byte; int wn; List<Line> lines; double w, h;
};
struct Lines { Layout *l; int i; };

static int object;   // what stands for the font map, the context, the language: a Mac has its own
API void *pango_cairo_font_map_new() { return &object; }
API void *pango_font_map_create_context(void *) { return &object; }
API void pango_context_set_round_glyph_positions(void *, int) {}
API void pango_context_set_base_dir(void *, int) {}

API Font *pango_font_description_new() { Font *f = fresh<Font>(); f->size = 16; f->weight = 400; return f; }
API void pango_font_description_set_family_static(Font *f, const char *name) { f->mono = !strcmp(name, "monospace"); }
API void pango_font_description_set_absolute_size(Font *f, double size) { f->size = size / PANGO; }
API void pango_font_description_set_weight(Font *f, int w) { f->weight = w; }
API void pango_font_description_free(Font *f) { free(f); }

static Attr *attr(int what, u32 value) { Attr *a = fresh<Attr>(); a->to = 0xffffffff; a->what = what; a->value = value; return a; }
static u32 rgb(unsigned r, unsigned g, unsigned b) { return (r >> 8) << 16 | (g >> 8) << 8 | b >> 8; }
API Attrs *pango_attr_list_new() { Attrs *a = fresh<Attrs>(); a->refs = 1; return a; }
API void pango_attr_list_insert(Attrs *l, Attr *a) { l->all.add(a); }
API void pango_attr_list_change(Attrs *l, Attr *a) { l->all.add(a); }
API void pango_attr_list_unref(Attrs *l) { if (!l || --l->refs) return; for (int i = 0; i < l->all.n; i++) free(l->all.at[i]); l->all.end(); free(l); }
API Attr *pango_attr_insert_hyphens_new(int) { return attr(0, 0); }
API Attr *pango_attr_font_features_new(const char *) { return attr(4, 0); }
API Attr *pango_attr_foreground_new(unsigned short r, unsigned short g, unsigned short b) { return attr(1, rgb(r, g, b)); }
API Attr *pango_attr_background_new(unsigned short r, unsigned short g, unsigned short b) { return attr(2, rgb(r, g, b)); }
API Attr *pango_attr_underline_new(int) { return attr(3, 1); }

static Attrs *hold(Attrs *a) { if (a) a->refs++; return a; }
API Layout *pango_layout_new(void *) { Layout *l = fresh<Layout>(); l->refs = 1; l->width = l->height = -1; l->turns = true; l->font.size = 16; l->font.weight = 400; return l; }
static void no_lines(Layout *l) { for (int i = 0; i < l->lines.n; i++) if (l->lines.at[i].is) CFRelease(l->lines.at[i].is); l->lines.n = 0; }
static void forget(Layout *l) { no_lines(l); free(l->wide); free(l->byte); l->wide = nullptr; l->byte = nullptr; l->ready = false; }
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
    forget(l); free(l->text); pango_attr_list_unref(l->attrs); l->lines.end(); free(l);
}

/// The system's own font, with what every line of it needs. One for every style there is; Yobu has seven.
struct Face { bool mono; int weight; double size; CTFontRef is; double up, down, eight; };
static double measure(CTLineRef t) { return CTLineGetTypographicBounds(t, nullptr, nullptr, nullptr); }
static CTLineRef plain_line(CTFontRef f, CFStringRef s) {
    const void *k[1] = { kCTFontAttributeName }, *v[1] = { f };
    Held<CFDictionaryRef> d(CFDictionaryCreate(nullptr, k, v, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks));
    Held<CFAttributedStringRef> a(CFAttributedStringCreate(nullptr, s, d)); return CTLineCreateWithAttributedString(a);
}
static Face face(const Font &f) {
    static Face known[16]; static int n; static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    os_unfair_lock_lock(&lock);
    for (int i = 0; i < n; i++) if (known[i].mono == f.mono && known[i].weight == f.weight && known[i].size == f.size) { Face out = known[i]; os_unfair_lock_unlock(&lock); return out; }
    @autoreleasepool {
        static const double how[10] = { -0.8, -0.8, -0.6, -0.4, 0, 0.23, 0.3, 0.4, 0.56, 0.62 };
        int w = f.weight / 100; if (w < 0) w = 0; if (w > 9) w = 9;
        NSFont *s = f.mono ? [NSFont monospacedSystemFontOfSize:f.size weight:how[w]] : [NSFont systemFontOfSize:f.size weight:how[w]];
        Face k = { f.mono, f.weight, f.size, (CTFontRef)CFRetain((__bridge CFTypeRef)s), 0, 0, 0 };
        k.up = CTFontGetAscent(k.is); k.down = CTFontGetDescent(k.is) + CTFontGetLeading(k.is);
        // A tab goes as far as eight spaces, as on Linux and as `Rows` counts.
        Held<CTLineRef> t(plain_line(k.is, CFSTR(" "))); k.eight = 8 * measure(t);
        // One that finds no room is made anew each time, and never let go: Yobu has fewer.
        if (n < 16) known[n++] = k;
        os_unfair_lock_unlock(&lock); return k;
    }
}

static bool from_right(const UniChar *s, int n) {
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
static CGColorRef solid(u32 k) { CGFloat v[4] = { ((k >> 16) & 255) / 255.0, ((k >> 8) & 255) / 255.0, (k & 255) / 255.0, 1 }; return CGColorCreate(space(), v); }
/// The signs that an attribute covers, among `from..to`.
static CFRange covered(const Layout *l, const Attr *a, int from, int to) {
    int k = from, e; while (k < to && l->byte[k] < a->from) k++;
    for (e = k; e < to && l->byte[e] < a->to; e++) {}
    return CFRangeMake(k, e - k);
}
/// The whole text with its fonts and colours, ready to be cut into lines.
static CTTypesetterRef setter(Layout *l, const Face &f, bool right) {
    CTWritingDirection way = right ? kCTWritingDirectionRightToLeft : kCTWritingDirectionLeftToRight; CGFloat eight = f.eight; Held<CFArrayRef> none(CFArrayCreate(nullptr, nullptr, 0, &kCFTypeArrayCallBacks)); CFArrayRef stops = none;
    CTParagraphStyleSetting how[3] = { { kCTParagraphStyleSpecifierBaseWritingDirection, sizeof way, &way }, { kCTParagraphStyleSpecifierDefaultTabInterval, sizeof eight, &eight }, { kCTParagraphStyleSpecifierTabStops, sizeof stops, &stops } };
    Held<CTParagraphStyleRef> style(CTParagraphStyleCreate(how, 3));
    const void *k[3] = { kCTFontAttributeName, kCTForegroundColorFromContextAttributeName, kCTParagraphStyleAttributeName }, *v[3] = { f.is, kCFBooleanTrue, style };
    Held<CFDictionaryRef> d(CFDictionaryCreate(nullptr, k, v, 3, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks));
    Held<CFStringRef> s(CFStringCreateWithCharacters(nullptr, l->wide, l->wn)); Held<CFAttributedStringRef> a(CFAttributedStringCreate(nullptr, s, d));
    if (!l->attrs || !l->attrs->all.n) return CTTypesetterCreateWithAttributedString(a);
    Held<CFMutableAttributedStringRef> m(CFAttributedStringCreateMutableCopy(nullptr, 0, a));
    for (int i = 0; i < l->attrs->all.n; i++) {
        Attr *t = l->attrs->all.at[i]; if (t->what != 1 && t->what != 3 && t->what != 4) continue;
        CFRange r = covered(l, t, 0, l->wn); if (!r.length) continue;
        int one = t->what == 3 ? kCTUnderlineStyleSingle : 0; Held<CFNumberRef> number(CFNumberCreate(nullptr, kCFNumberIntType, &one));
        if (t->what == 3) CFAttributedStringSetAttribute(m, r, kCTUnderlineStyleAttributeName, number);
        else if (t->what == 4) CFAttributedStringSetAttribute(m, r, kCTLigatureAttributeName, number);
        else { Held<CGColorRef> c(solid(t->value)); CFAttributedStringRemoveAttribute(m, r, kCTForegroundColorFromContextAttributeName); CFAttributedStringSetAttribute(m, r, kCTForegroundColorAttributeName, c); }
    }
    return CTTypesetterCreateWithAttributedString(m);
}
static bool ends_line(UniChar c) { return c == '\n' || c == '\r' || c == 0x2028 || c == 0x2029 || c == 0x85; }
static bool blank(UniChar c) { return c == ' ' || c == '\t' || c == 0x3000 || (c >= 0x2000 && c <= 0x200a && c != 0x2007) || c == 0x1680; }
/// Where the line ends that begins at `from`, and with `next` where the one after it begins.
static int paragraph(const Layout *l, int from, int *next) {
    int e = from; while (e < l->wn && !ends_line(l->wide[e])) e++;
    *next = e < l->wn ? e + (l->wide[e] == '\r' && e + 1 < l->wn && l->wide[e + 1] == '\n' ? 2 : 1) : e;
    return e;
}
static double wide_of(CTTypesetterRef t, int from, int to) { if (to <= from) return 0; Held<CTLineRef> k(CTTypesetterCreateLine(t, CFRangeMake(from, to - from))); return measure(k); }
/// Whether a line may be cut before this sign.
static bool whole_before(const Layout *l, CFStringRef s, int at) { return at <= 0 || at >= l->wn || CFStringGetRangeOfComposedCharactersAtIndex(s, at).location == at; }

struct Piece { int from, to, next; bool broken; };
static void pieces(Layout *l, CTTypesetterRef t, double room, List<Piece> &out) {
    out.n = 0; int at = 0; bool more = true;
    while (more) {
        int next, end = paragraph(l, at, &next); more = next > end;
        if (!(room > 0)) { out.add({ at, end, next, false }); at = next; continue; }
        while (true) {
            int n = end > at ? (int)(l->wrap == 1 ? CTTypesetterSuggestClusterBreak(t, at, room) : CTTypesetterSuggestLineBreak(t, at, room)) : 0;
            if (n < 1) n = end > at ? 1 : 0;
            if (n == 1 && at + 1 < end && (l->wide[at] & 0xfc00) == 0xd800) n = 2;
            if (at + n >= end) { out.add({ at, end, next, false }); break; }
            int stop = at + n; while (stop > at && blank(l->wide[stop - 1])) stop--;
            out.add({ at, stop, at + n, true }); at += n;
        }
        at = next;
    }
}
/// Takes the signs `from..to` out and puts … there.
static void shorten(Layout *l, int from, int to) {
    l->wide[from] = 0x2026; memmove(l->wide + from + 1, l->wide + to, (l->wn - to) * sizeof *l->wide); memmove(l->byte + from + 1, l->byte + to, (l->wn - to + 1) * sizeof(u32));
    l->wn += from + 1 - to;
}

static void ready(Layout *l) {
    if (l->ready) return;
    l->ready = true;
    // One more than it can take, for the … .
    l->wide = (UniChar *)malloc((l->n + 2) * sizeof *l->wide); l->byte = (u32 *)malloc((l->n + 2) * sizeof(u32));
    if (!l->wide || !l->byte) abort();
    int n = 0;
    for (int i = 0; i < l->n;) {
        const u8 *s = (const u8 *)l->text + i; u32 c = *s; int k = c < 0x80 ? 1 : c < 0xe0 ? 2 : c < 0xf0 ? 3 : 4;
        if (i + k > l->n) { c = 0xfffd; k = l->n - i; } else if (k == 2) c = (c & 31) << 6 | (s[1] & 63); else if (k == 3) c = (c & 15) << 12 | (s[1] & 63) << 6 | (s[2] & 63);
        else if (k == 4) c = (c & 7) << 18 | (s[1] & 63) << 12 | (s[2] & 63) << 6 | (s[3] & 63);
        if (l->one && (c == '\n' || c == '\r' || c == 0x2029)) c = ' ';
        l->byte[n] = i;
        if (c >= 0x10000) { l->wide[n++] = (UniChar)(0xd800 + ((c - 0x10000) >> 10)); l->byte[n] = i; l->wide[n++] = (UniChar)(0xdc00 + ((c - 0x10000) & 1023)); }
        else l->wide[n++] = (UniChar)c;
        i += k;
    }
    l->byte[n] = l->n; l->wn = n;

    Face f = face(l->font); double room = l->width > 0 ? l->width / PANGO : 0, high = f.up + f.down; bool breaks = l->width > 0 && l->height > 0, right = l->turns && from_right(l->wide, l->wn);
    CTTypesetterRef t = setter(l, f, right); List<Piece> p = {}; pieces(l, t, breaks ? room : 0, p);
    if (room > 0 && n) {
        // The last line there is room for. Everything from its beginning to the end of its paragraph has to fit on it.
        int last = 0; if (breaks) { last = (int)(l->height / PANGO / high); if (last < 1) last = 1; last--; if (last > p.n - 1) last = p.n - 1; }
        int begin = p.at[last].from, next, end = paragraph(l, begin, &next), seen = end; bool cut = false;
        // A space at the end takes no room.
        while (seen > begin && blank(l->wide[seen - 1])) seen--;
        if (wide_of(t, begin, seen) > room + 0.01) {
            Held<CTLineRef> dots(plain_line(f.is, CFSTR("\u2026"))); double left = room - measure(dots);
            Held<CFStringRef> s(CFStringCreateWithCharacters(nullptr, l->wide, l->wn));
            auto head = [&](double most) {
                if (!(most > 0)) return begin;
                int k = begin + (int)CTTypesetterSuggestClusterBreak(t, begin, most); if (k > end) k = end;
                // Spaces may hang over the end there.
                while (k > begin && (!whole_before(l, s, k) || wide_of(t, begin, k) > most)) k--;
                return k;
            };
            int from = l->cut == 2 ? head(left / 2) : head(left), to = end;
            if (l->cut == 2) {
                // The most of the end that has room beside the beginning.
                double rest = left - wide_of(t, begin, from); int low = from, up = end;
                while (low < up) { int k = (low + up) / 2; if (wide_of(t, k, end) <= rest) up = k; else low = k + 1; }
                to = low; while (to < end && !whole_before(l, s, to)) to++;
            }
            if (to > from) { if (l->cut != 2) { l->byte[end] = l->byte[l->wn]; l->wn = end; } shorten(l, from, to); cut = true; }
        }
        // What stands below the last line is not drawn.
        if (!cut && breaks && last < p.n - 1) { l->wn = end; cut = true; }
        if (cut) { CFRelease(t); t = setter(l, f, right); pieces(l, t, breaks ? room : 0, p); }
    }

    l->w = 0; double y = 0, base = 0, across = room;
    for (int i = 0; i < p.n; i++) {
        const Piece &q = p.at[i]; Line *k = l->lines.more(1); *k = {};
        k->of = l; k->from = q.from; k->to = q.next; k->start = l->byte[q.from]; k->length = l->byte[q.to] - k->start;
        double up = f.up, down = f.down;
        if (q.to > q.from) {
            k->is = CTTypesetterCreateLine(t, CFRangeMake(q.from, q.to - q.from)); k->w = measure(k->is);
            CFArrayRef runs = CTLineGetGlyphRuns(k->is);
            for (CFIndex j = 0; j < CFArrayGetCount(runs); j++) {
                CTRunRef r = (CTRunRef)CFArrayGetValueAtIndex(runs, j); CTFontRef of = (CTFontRef)CFDictionaryGetValue(CTRunGetAttributes(r), kCTFontAttributeName);
                // A script with taller letters gets the room for them; an emoji does not move the lines of a text.
                if (!of || of == f.is || (CTFontGetSymbolicTraits(of) & kCTFontTraitColorGlyphs)) continue;
                CGFloat a = 0, b = 0, c = 0; CTRunGetTypographicBounds(r, CFRangeMake(0, 0), &a, &b, &c); up = fmax(up, a); down = fmax(down, b + c);
            }
        }
        k->h = up + down; k->up = up; base = i && l->spacing > 0 ? base + l->spacing * k->h : y + up;
        k->base = base; k->y = base - up; y = k->y + k->h; if (k->w > l->w) l->w = k->w;
    }
    // A text without a width of its own stands in a box as wide as it is.
    if (!(room > 0)) across = l->w;
    for (int i = 0; i < l->lines.n; i++) { Line &k = l->lines.at[i]; int where = l->align == 1 ? 1 : (l->align == 2) != right ? 2 : 0; k.x = where == 1 ? (across - k.w) / 2 : where == 2 ? across - k.w : 0; }
    l->h = y; CFRelease(t); p.end();
}

/// Yobu gives every text one colour, never one that changes from place to place.
API void pango_cairo_show_layout_line(Ctx *c, Line *q) {
    Layout *l = (Layout *)q->of; Mat i; if (!q->is || c->now.source->kind || !back(c->now.m, &i)) return;
    CGPoint at = put(i, c->at.x, c->at.y); CGContextRef g = c->g; const CGFloat *ink = c->now.source->color;
    CGContextSaveGState(g); CGContextConcatCTM(g, c->now.m); CGContextTranslateCTM(g, at.x, at.y); CGContextScaleCTM(g, 1, -1);
    // For the parts with a colour of their own as well, and for emoji.
    CGContextSetAlpha(g, ink[3]);
    for (int n = 0; l->attrs && n < l->attrs->all.n; n++) {
        Attr *a = l->attrs->all.at[n]; if (a->what != 2) continue;
        CFRange r = covered(l, a, q->from, q->to); if (!r.length) continue;
        Held<CGColorRef> k(solid(a->value)); CGContextSetFillColorWithColor(g, k);
        CFArrayRef runs = CTLineGetGlyphRuns(q->is);
        for (CFIndex j = 0; j < CFArrayGetCount(runs); j++) {
            CTRunRef run = (CTRunRef)CFArrayGetValueAtIndex(runs, j); CFIndex many = CTRunGetGlyphCount(run); double low = 1e9, high = -1e9;
            for (CFIndex z = 0; z < many; z++) {
                CFIndex of; CGPoint p; CGSize w; CFRange one = CFRangeMake(z, 1); CTRunGetStringIndices(run, one, &of); if (of < r.location || of >= r.location + r.length) continue;
                CTRunGetPositions(run, one, &p); CTRunGetAdvances(run, one, &w); low = fmin(low, p.x); high = fmax(high, p.x + w.width);
            }
            if (high > low) CGContextFillRect(g, CGRectMake(low, q->up - q->h, high - low, q->h));
        }
    }
    CGFloat full[4] = { ink[0], ink[1], ink[2], 1 }; CGContextSetFillColorSpace(g, space()); CGContextSetFillColor(g, full); CGContextSetStrokeColorSpace(g, space()); CGContextSetStrokeColor(g, full);
    CGContextSetTextMatrix(g, CGAffineTransformIdentity); CGContextSetTextPosition(g, 0, 0);
    CTLineDraw(q->is, g); CGContextRestoreGState(g);
}

static int units(double v) { return (int)lround(v * PANGO); }
API void pango_layout_get_size(Layout *l, int *w, int *h) { ready(l); *w = (int)ceil(l->w * PANGO); *h = units(l->h); }
API int pango_layout_get_baseline(Layout *l) { ready(l); return units(l->lines.at[0].base); }
API void pango_layout_get_extents(Layout *l, int *ink, int *all) {
    ready(l);
    double x = 1e9; for (int i = 0; i < l->lines.n; i++) x = fmin(x, l->lines.at[i].x);
    all[0] = units(x); all[1] = 0; all[2] = units(l->w); all[3] = units(l->h);
    CGRect r = CGRectNull;
    for (int i = 0; i < l->lines.n; i++) {
        const Line &q = l->lines.at[i]; if (!q.is) continue;
        CGRect b = CTLineGetBoundsWithOptions(q.is, kCTLineBoundsUseGlyphPathBounds); if (CGRectIsNull(b) || CGRectIsEmpty(b)) continue;
        r = CGRectUnion(r, CGRectMake(q.x + b.origin.x, q.base - b.origin.y - b.size.height, b.size.width, b.size.height));
    }
    if (CGRectIsNull(r)) { memcpy(ink, all, 4 * sizeof(int)); return; }
    ink[0] = units(r.origin.x); ink[1] = units(r.origin.y); ink[2] = units(r.size.width); ink[3] = units(r.size.height);
}
API Lines *pango_layout_get_iter(Layout *l) { ready(l); Lines *i = fresh<Lines>(); i->l = l; return i; }
API void pango_layout_iter_free(Lines *i) { free(i); }
API Line *pango_layout_iter_get_line_readonly(Lines *i) { return i->l->lines.at + i->i; }
API int pango_layout_iter_next_line(Lines *i) { if (i->i + 1 >= i->l->lines.n) return 0; i->i++; return 1; }
API int pango_layout_iter_get_baseline(Lines *i) { return units(i->l->lines.at[i->i].base); }
API void pango_layout_iter_get_line_extents(Lines *i, void *, int *r) { const Line &q = i->l->lines.at[i->i]; r[0] = units(q.x); r[1] = units(q.y); r[2] = units(q.w); r[3] = units(q.h); }
API void pango_layout_get_cursor_pos(Layout *l, int index, int *r, void *) {
    ready(l);
    int at = 0, i = 0; while (at < l->wn && l->byte[at] < (u32)index) at++;
    while (i < l->lines.n - 1 && at >= (int)l->lines.at[i].to) i++;
    const Line &q = l->lines.at[i]; double x = q.is ? CTLineGetOffsetForStringIndex(q.is, at, nullptr) : 0;
    r[0] = units(q.x + x); r[1] = units(q.y); r[2] = 0; r[3] = units(q.h);
}
API int pango_layout_xy_to_index(Layout *l, int x, int y, int *index, int *after) {
    ready(l);
    double fy = y / PANGO, fx = x / PANGO; int i = 0; while (i < l->lines.n - 1 && fy >= l->lines.at[i + 1].y) i++;
    const Line &q = l->lines.at[i]; CFIndex at = q.is ? CTLineGetStringIndexForPosition(q.is, CGPointMake(fx - q.x, 0)) : (CFIndex)q.from;
    if (at == kCFNotFound || at < (CFIndex)q.from) at = q.from;
    // Core Text says already before which sign the caret goes.
    *index = l->byte[at < l->wn ? at : l->wn]; *after = 0; return fx >= q.x && fx < q.x + q.w;
}

/// How wide `s` is in the font for emoji; 0 when that has no picture for it. Several pictures next to each other count together.
API int yobu_emoji_wide(const char *s, u64 n) {
    static CTFontRef f = CTFontCreateWithName(CFSTR("AppleColorEmoji"), 16, nullptr);
    Held<CFStringRef> w(CFStringCreateWithBytes(nullptr, (const u8 *)s, n, kCFStringEncodingUTF8, false)); if (!w.is || !f) return 0;
    Held<CTLineRef> t(plain_line(f, w)); CFArrayRef runs = CTLineGetGlyphRuns(t);
    for (CFIndex j = 0; j < CFArrayGetCount(runs); j++) {
        CTRunRef r = (CTRunRef)CFArrayGetValueAtIndex(runs, j); CTFontRef of = (CTFontRef)CFDictionaryGetValue(CTRunGetAttributes(r), kCTFontAttributeName);
        if (!of || !(CTFontGetSymbolicTraits(of) & kCTFontTraitColorGlyphs)) return 0;
        for (CFIndex z = 0; z < CTRunGetGlyphCount(r); z++) { CGGlyph g; CTRunGetGlyphs(r, CFRangeMake(z, 1), &g); if (!g) return 0; }
    }
    return (int)lround(measure(t) * 100);
}
