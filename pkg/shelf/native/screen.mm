// What puts the shelf on the screen of a Mac, and tells it of keys, the mouse and the trackpad.
//
// The shelf speaks to a compositor in the messages of Wayland. Here a part of the same program is one to it, for the messages that
// `stage.blood` and `clip.blood` use: each window is one of AppKit, each part of it a layer that the system's own compositor moves,
// crops, scales and fades. So the shelf is the same on every system, and so are its tests.
//
// All of it runs on the program's first thread, the only one that AppKit takes. The shelf's own thread is at the other end of a
// pair (`yobu_pair`).
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <IOSurface/IOSurface.h>
#import <QuartzCore/QuartzCore.h>
#include <errno.h>
#include <math.h>
#include <mach/mach_time.h>
#include <poll.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef unsigned int u32;
typedef unsigned char u8;

extern "C" {
int yobu_pair(int *ends);
int yobu_main_beside(void);
int yobu_shut(int fd);
long long yobu_send(int fd, const char *b, unsigned long long n);
long long yobu_recv(int fd, char *b, unsigned long long n, int now);
void *yobu_room_at(void);
}

template <class T> static T *fresh() { T *p = (T *)calloc(1, sizeof(T)); if (!p) abort(); return p; }

// ---------------------------------------------------------------------------------------------------------------- objects

enum Kind { NONE, DISPLAY, REGISTRY, COMPOSITOR, SUBCOMPOSITOR, SHM, POOL, BUFFER, SURFACE, SUBSURFACE, REGION, LAYERS, LAYER, VIEWER, VIEW, FADER, FADE, SCALING, SCALER, SHAPES, SHAPE, GRABS, GRAB, SEAT, POINTER, KEYBOARD, OUTPUT, BASES, BASE, TOP, IMES, IME, DEVICES, DEVICE, SOURCE, OFFER, LEAVERS, LEFT };

struct Surface;
struct Buffer { u32 id; int at, w, h, stride; Surface *on; };
/// A window, for a surface that has one. What is kept of AppKit is counted by hand: this file is built without ARC.
struct Win {
    NSWindow *h; NSView *view; CALayer *all; CADisplayLink *beat; Surface *s; CGDirectDisplayID on; double scale;
    bool docked, shown, listens, through, resized; int want_w, want_h, anchor, margin[4], screen; u32 role, base, grab;
    double left, top;    // where its own first point lies in the window
    bool hover; u32 title;
};
struct Surface {
    u32 id; CALayer *v; int px_w, px_h; bool has;
    Win *win; Surface *in; int x, y;
    Buffer *next; bool attached;   // what the next commit brings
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
static Surface *surfaces;

// ---------------------------------------------------------------------------------------------------------------- what is said to the shelf

static int line = -1;     // our end
static u32 count;         // of keys and clicks
static u8 *out; static size_t out_n, out_room;

static void put(const void *b, size_t n) { if (out_n + n > out_room) { out_room = (out_n + n) * 2; out = (u8 *)realloc(out, out_room); if (!out) abort(); } memcpy(out + out_n, b, n); out_n += n; }
static void flush() {
    size_t at = 0;
    while (at < out_n) {
        long long k = yobu_send(line, (char *)out + at, out_n - at);
        if (k == -EAGAIN) { struct pollfd p = { line, POLLOUT, 0 }; poll(&p, 1, 1000); continue; }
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
static u32 ms(double seconds) { return (u32)(unsigned long long)(seconds * 1000.0); }
static void gone(u32 id) { obj(id) = {}; if (id < 0xff000000) Say(1, 1).n(id); }

/// Stands at the beginning of whatever AppKit calls: at its end the shelf hears of it.
struct Turn { ~Turn(); };

// ---------------------------------------------------------------------------------------------------------------- screens

struct Mon { CGDirectDisplayID h; u32 name; char text[96]; double x, y, w, hi, scale; int hz; };
static Mon mons[16]; static int mons_n; static u32 names = 100;
/// How high the first screen is: AppKit counts from its lower edge upwards, the shelf from the upper one downwards.
static double ground() { NSScreen *s = NSScreen.screens.firstObject; return s ? NSMaxY(s.frame) : 0; }
static CGDirectDisplayID id_of(NSScreen *s) { return [s.deviceDescription[@"NSScreenNumber"] unsignedIntValue]; }
static void look_at_screens() {
    mons_n = 0; double top = ground();
    for (NSScreen *s in NSScreen.screens) {
        if (mons_n == 16) break;
        // Without the menu bar and the Dock, as a bar of the desktop keeps its place on Linux.
        NSRect r = s.visibleFrame; Mon &m = mons[mons_n++]; m = {}; m.h = id_of(s); m.name = names++; m.x = r.origin.x; m.y = top - NSMaxY(r); m.w = r.size.width; m.hi = r.size.height; m.scale = s.backingScaleFactor; m.hz = (int)s.maximumFramesPerSecond; if (m.hz < 1) m.hz = 60;
        // Two of the same make get a number, as in `desk.mm`.
        const char *text = s.localizedName.UTF8String; int same = 1; for (int i = 0; i < mons_n - 1; i++) if (!strncmp(mons[i].text, text ?: "", strlen(text ?: "")) ) same++;
        if (same > 1) snprintf(m.text, sizeof m.text, "%s %d", text, same); else snprintf(m.text, sizeof m.text, "%s", text && *text ? text : "Display");
    }
}
static Mon *mon_of(CGDirectDisplayID h) { for (int i = 0; i < mons_n; i++) if (mons[i].h == h) return &mons[i]; return mons_n ? &mons[0] : nullptr; }
static Mon *mon_with_pointer() { NSPoint p = NSEvent.mouseLocation; for (NSScreen *s in NSScreen.screens) if (NSMouseInRect(p, s.frame, NO)) return mon_of(id_of(s)); return mons_n ? &mons[0] : nullptr; }
static void tell_screens(u32 registry) { for (int i = 0; i < mons_n; i++) Say(registry, 0).n(mons[i].name).t("wl_output").n(4); }
static void screens_changed() { u32 r = first(REGISTRY); for (int i = 0; i < mons_n; i++) if (r) Say(r, 1).n(mons[i].name); look_at_screens(); if (r) tell_screens(r); }

// ---------------------------------------------------------------------------------------------------------------- drawing

/// The window that a part is in.
static Win *win_of(Surface *s) { while (s && !s->win) s = s->in; return s ? s->win : nullptr; }
/// A layer that is where it was put at once. The shelf moves everything itself.
static CALayer *still() {
    static NSDictionary *none; if (!none) { NSNull *n = NSNull.null; none = [@{ @"position": n, @"bounds": n, @"contents": n, @"contentsRect": n, @"opacity": n, @"hidden": n, @"sublayers": n, @"onOrderIn": n, @"onOrderOut": n, @"transform": n, @"contentsScale": n } retain]; }
    CALayer *l = [CALayer new]; l.actions = none; l.anchorPoint = CGPointZero; return l;
}
static void lay(Surface *s) {
    Win *w = win_of(s); if (!w || !s->has) return;
    // In pixels, and at the end in points.
    double k = w->scale, sw = s->sw > 0 ? s->sw : s->px_w, sh = s->sh > 0 ? s->sh : s->px_h, dw = (s->dw > 0 ? s->dw : sw) * k, dh = (s->dh > 0 ? s->dh : sh) * k, sx = s->sx, sy = s->sy;
    // As good as pixel for pixel is that.
    if (fabs(dw - sw) < 1) { double e = round(sx + sw); sx = round(sx); sw = dw = e - sx; }
    if (fabs(dh - sh) < 1) { double e = round(sy + sh); sy = round(sy); sh = dh = e - sy; }
    s->v.contentsRect = CGRectMake(sx / s->px_w, sy / s->px_h, sw / s->px_w, sh / s->px_h);
    s->v.bounds = CGRectMake(0, 0, dw / k, dh / k); s->v.position = CGPointMake(round(s->x * k) / k, round(s->y * k) / k); s->v.opacity = s->share;
}
static void take_picture(Surface *s, Buffer *b) {
    if (b->on == s && s->has && s->px_w == b->w && s->px_h == b->h) return;
    // A new one each time: the system may still show the last one, and lets go of it when it does not.
    static CFTypeRef colors; if (!colors) { CGColorSpaceRef c = CGColorSpaceCreateWithName(kCGColorSpaceSRGB); colors = CGColorSpaceCopyPropertyList(c); CGColorSpaceRelease(c); }
    IOSurfaceRef px = IOSurfaceCreate((__bridge CFDictionaryRef) @{ (id)kIOSurfaceWidth: @(b->w), (id)kIOSurfaceHeight: @(b->h), (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfacePixelFormat: @((u32)'BGRA') }); if (!px) return;
    IOSurfaceSetValue(px, kIOSurfaceColorSpace, colors);
    IOSurfaceLock(px, 0, nullptr); u8 *to = (u8 *)IOSurfaceGetBaseAddress(px), *from = (u8 *)yobu_room_at() + b->at; size_t step = IOSurfaceGetBytesPerRow(px);
    if (step == (size_t)b->stride) memcpy(to, from, step * b->h); else for (int y = 0; y < b->h; y++) memcpy(to + step * y, from + (size_t)b->stride * y, (size_t)b->w * 4);
    IOSurfaceUnlock(px, 0, nullptr); s->v.contents = (__bridge id)px; CFRelease(px); s->px_w = b->w; s->px_h = b->h; s->has = true; b->on = s;
}
static void configure(Win *w);
static void show(Win *w);
/// The bar with the title has the colour of what is under it.
static void paint_title(Surface *s, Buffer *b) {
    // Its ground can be a single pixel, laid out over all of it.
    Win *w = s->win; if (!w || w->docked) return;
    int i = (b->w < b->h ? b->w : b->h) - 1; if (i > 2) i = 2;
    u32 c; memcpy(&c, (u8 *)yobu_room_at() + b->at + i * b->stride + i * 4, 4);
    if (c >> 24 != 255 || c == w->title) return;
    w->title = c; int r = c >> 16 & 255, g = c >> 8 & 255, l = c & 255;
    w->h.backgroundColor = [NSColor colorWithSRGBRed:r / 255.0 green:g / 255.0 blue:l / 255.0 alpha:1]; w->h.appearance = [NSAppearance appearanceNamed:r * 3 + g * 6 + l < 1280 ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
}

static void send_frames(double at) { Turn t; for (Surface *s = surfaces; s; s = s->more) if (s->frame) { u32 f = s->frame; s->frame = 0; Say(f, 0).n(ms(at)); Say(1, 1).n(f); } }
static bool frames_wanted() { for (Surface *s = surfaces; s; s = s->more) if (s->frame) return true; return false; }
/// Has the next frame of the screen tell the shelf to draw. No clock runs while nobody asks.
static void wake(Win *w) {
    bool runs = w && w->beat && w->h.visible;
    if (runs) w->beat.paused = NO;
    // A window that nobody sees has no frames: it is told all the same, after a while.
    static bool waits; if (waits) return;
    waits = true; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (runs ? 100 : 16) * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ static u32 last; waits = false; u32 now = 0; for (Surface *s = surfaces; s; s = s->more) if (s->frame > now) now = s->frame; if (!now) return; if (!runs || now == last) send_frames(CACurrentMediaTime()); else { last = now; Surface *s = surfaces; while (s && !s->frame) s = s->more; wake(win_of(s)); } });
}
static void commit(Surface *s) {
    if (s->attached) {
        s->attached = false;
        if (s->next) { Buffer *b = s->next; take_picture(s, b); paint_title(s, b); Say(b->id, 0); s->changed = true; }
        else if (s->has) { s->v.contents = nil; s->has = false; s->px_w = s->px_h = 0; }
        s->next = nullptr;
    }
    if (s->changed) { lay(s); s->changed = false; }
    if (s->win) { if (!s->has) { if (!s->win->shown) configure(s->win); } else show(s->win); if (s->frame) wake(s->win); }
}

// ---------------------------------------------------------------------------------------------------------------- windows

/// Where a docked window lies: `x`, `y`, `w`, `h` in points, from the corner of its screen.
static void dock(Win *w, double *x, double *y, double *wide, double *high) {
    Mon *m = mon_of(w->on); double W = m->w, H = m->hi;
    *wide = w->want_w ? w->want_w : W - w->margin[1] - w->margin[3]; *high = w->want_h ? w->want_h : H - w->margin[0] - w->margin[2];
    // 1 top, 2 bottom, 4 left, 8 right
    *x = w->anchor & 4 ? w->margin[3] : W - *wide - w->margin[1]; *y = w->anchor & 1 ? w->margin[0] : H - *high - w->margin[2];
}
static void say_scale(Win *w) { for (u32 i = 2; i < objs_n; i++) if (objs[i].kind == SCALER && objs[i].p == w->s) Say(i, 0).n((u32)lround(w->scale * 120)); }
static void configure(Win *w) {
    if (w->docked) {
        Mon *m = nullptr; for (int i = 0; i < mons_n; i++) if ((int)mons[i].name == w->screen) m = &mons[i];
        if (!m) m = mon_with_pointer();
        if (!m) return;
        w->on = m->h; w->scale = m->scale; double x, y, wide, high; dock(w, &x, &y, &wide, &high); say_scale(w);
        Say(w->role, 0).n(++count).n((u32)lround(wide)).n((u32)lround(high));
    } else {
        NSSize r = w->view.bounds.size; if (w->h.screen) w->on = id_of(w->h.screen);
        w->scale = w->h.backingScaleFactor; say_scale(w);
        Say(w->role, 0).n((u32)lround(r.width)).n((u32)lround(r.height)).n(0); Say(w->base, 0).n(++count);
    }
    w->all.contentsScale = w->scale;
    for (int i = 0; i < mons_n; i++) if (mons[i].h == w->on) for (u32 k = 2; k < objs_n; k++) if (objs[k].kind == OUTPUT && (u32)(size_t)objs[k].p == mons[i].name) Say(w->s->id, 0).n(k);
}
static void place(Win *w) {
    double x, y, wide, high; dock(w, &x, &y, &wide, &high); Mon *m = mon_of(w->on);
    double l = m->x + x, t = m->y + y, r = l + wide, b = t + high;
    // What reaches over the screen would show on the one next to it.
    double cl = fmax(l, m->x), ct = fmax(t, m->y), cr = fmin(r, m->x + m->w), cb = fmin(b, m->y + m->hi);
    w->left = l - cl; w->top = t - ct; w->all.position = CGPointMake(w->left, w->top);
    [w->h setFrame:NSMakeRect(cl, ground() - cb, cr - cl, cb - ct) display:NO];
}
static void show(Win *w) {
    if (w->shown) return;
    w->shown = true;
    // A panel takes the keys and leaves the program in front that had them: that is where a clip goes afterwards.
    if (w->docked) { place(w); [w->h orderFrontRegardless]; if (w->listens) [w->h makeKeyWindow]; }
    else { [NSApp activateIgnoringOtherApps:YES]; [w->h makeKeyAndOrderFront:nil]; }
}
/// The keys go back to where they were, and the window stays.
static void give_back(Win *w) { if (w->shown && w->docked && w->h.keyWindow) { [w->h orderOut:nil]; [w->h orderFrontRegardless]; } }
static void let_go_of(Win *w) { if (w->grab) { Say(w->grab, 0); w->grab = 0; } }

@interface YobuView : NSView <NSTextInputClient> { @public Win *w; }
@end
@interface YobuPanel : NSPanel { @public Win *w; }
@end
@implementation YobuPanel
- (BOOL)canBecomeKeyWindow { return w && w->listens; }
- (BOOL)canBecomeMainWindow { return NO; }
// It lies where it was put, also over the menu bar.
- (NSRect)constrainFrameRect:(NSRect)r toScreen:(NSScreen *)s { return r; }
@end
@interface YobuTold : NSObject <NSWindowDelegate>
@end

static Win *new_win(Surface *s, bool docked) {
    Win *w = fresh<Win>(); w->s = s; s->win = w; w->docked = docked; w->scale = 1;
    static YobuTold *told; if (!told) told = [YobuTold new];
    if (docked) {
        YobuPanel *p = [[YobuPanel alloc] initWithContentRect:NSMakeRect(0, 0, 1, 1) styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
        p->w = w; w->h = p; p.level = NSStatusWindowLevel; p.hidesOnDeactivate = NO; p.becomesKeyOnlyIfNeeded = NO; p.opaque = NO; p.backgroundColor = NSColor.clearColor; p.hasShadow = NO; p.animationBehavior = NSWindowAnimationBehaviorNone;
        p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorStationary | NSWindowCollectionBehaviorIgnoresCycle;
    } else {
        // As wide as the pages are, in the middle of the screen with the pointer.
        Mon *m = mon_with_pointer(); double wide = 1060, high = 720; if (m) { wide = fmin(wide, m->w * .9); high = fmin(high, m->hi * .9); }
        w->h = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, wide, high) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
        w->h.titlebarAppearsTransparent = YES; w->h.title = @"Yobu"; w->h.tabbingMode = NSWindowTabbingModeDisallowed;
        if (m) { NSRect r = w->h.frame; [w->h setFrameOrigin:NSMakePoint(m->x + (m->w - r.size.width) / 2, ground() - m->y - (m->hi + r.size.height) / 2)]; }
    }
    w->h.releasedWhenClosed = NO; w->h.delegate = told; w->h.acceptsMouseMovedEvents = YES; w->h.colorSpace = NSColorSpace.sRGBColorSpace;
    YobuView *v = [[YobuView alloc] initWithFrame:NSMakeRect(0, 0, 1, 1)]; v->w = w; CALayer *root = still(); root.geometryFlipped = YES; v.layer = root; v.wantsLayer = YES; [root release];
    w->view = v; w->h.contentView = v; w->all = still(); [root addSublayer:w->all];
    // Its own drawing lies among its parts, so that one of them can go below it.
    [w->all addSublayer:s->v]; [w->h makeFirstResponder:v];
    w->beat = [[v displayLinkWithTarget:v selector:@selector(beat:)] retain]; w->beat.paused = YES; [w->beat addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    return w;
}
static void end_win(Win *w) {
    if (!w) return;
    [w->beat invalidate]; [w->beat release]; ((YobuView *)w->view)->w = nullptr; if (w->docked) ((YobuPanel *)w->h)->w = nullptr;
    [w->s->v removeFromSuperlayer]; w->h.delegate = nil; [w->h orderOut:nil]; [w->h close];
    // AppKit may be in the middle of telling it something.
    [w->view autorelease]; [w->h autorelease]; [w->all release];
    // The program that was in front before the settings came gets its place again.
    bool other = false; for (Surface *s = surfaces; s; s = s->more) if (s->win && s->win != w && !s->win->docked) other = true;
    if (!w->docked && !other) [NSApp hide:nil];
    if (w->s) w->s->win = nullptr;
    free(w);
}

// ---------------------------------------------------------------------------------------------------------------- the mouse

static u32 hand;
static NSCursor *cursor() { return hand == 4 ? NSCursor.pointingHandCursor : hand == 9 ? NSCursor.IBeamCursor : hand == 26 ? NSCursor.resizeLeftRightCursor : hand == 27 ? NSCursor.resizeUpDownCursor : hand == 16 ? NSCursor.openHandCursor : hand == 17 ? NSCursor.closedHandCursor : NSCursor.arrowCursor; }
static void moved(Win *w, NSEvent *e) {
    u32 p = first(POINTER); if (!p) return;
    // An event may be from before the window went to where it is now. Only where the pointer was on the screen counts.
    CGPoint g = e.CGEvent ? CGEventGetLocation(e.CGEvent) : CGPointMake(e.locationInWindow.x + w->h.frame.origin.x, ground() - e.locationInWindow.y - w->h.frame.origin.y);
    NSPoint q = [w->view convertPoint:NSMakePoint(g.x - w->h.frame.origin.x, ground() - g.y - w->h.frame.origin.y) fromView:nil]; double x = q.x - w->left, y = q.y - w->top;
    if (!w->hover) { w->hover = true; Say(p, 0).n(++count).n(w->s->id).f(x).f(y); } else Say(p, 2).n(ms(e.timestamp)).f(x).f(y);
    Say(p, 5);
}
static void clicked(Win *w, u32 button, bool down, NSEvent *e) { moved(w, e); u32 p = first(POINTER); if (!p) return; Say(p, 3).n(++count).n(ms(e.timestamp)).n(button).n(down); Say(p, 5); }
static void wheeled(NSEvent *e) {
    u32 p = first(POINTER); if (!p) return;
    double by[2] = { -e.scrollingDeltaY, -e.scrollingDeltaX }; bool any = false;
    if (e.hasPreciseScrollingDeltas) {
        // The shelf lets the row run on by itself, so the system's own running on is not for it.
        if (e.momentumPhase != NSEventPhaseNone) return;
        for (int i = 0; i < 2; i++) if (by[i] != 0) { if (!any) Say(p, 6).n(1); any = true; Say(p, 4).n(ms(e.timestamp)).n(i).f(by[i]); }
        if (e.phase & (NSEventPhaseEnded | NSEventPhaseCancelled)) { if (!any) Say(p, 6).n(1); any = true; for (u32 i = 0; i < 2; i++) Say(p, 7).n(ms(e.timestamp)).n(i); }
    } else for (int i = 0; i < 2; i++) if (by[i] != 0) {
        // A wheel that is turned fast counts for more lines than notches.
        double k = fmin(fmax(fabs(by[i]), 1), 4) * (by[i] < 0 ? -1 : 1); if (!any) Say(p, 6).n(0);
        any = true; Say(p, 9).n(i).n((u32)(int)lround(k * 120)); Say(p, 4).n(ms(e.timestamp)).n(i).f(k * 15);
    }
    if (any) Say(p, 5);
}

// ---------------------------------------------------------------------------------------------------------------- the keyboard

/// The shelf knows keys by the names of X11. Those that write something have the number of their letter.
static u32 name_of(unsigned short c) {
    switch (c) {
        case kVK_Escape: return 0xff1b; case kVK_Return: return 0xff0d; case kVK_ANSI_KeypadEnter: return 0xff8d; case kVK_Tab: return 0xff09; case kVK_Delete: return 0xff08; case kVK_ForwardDelete: return 0xffff;
        case kVK_Help: return 0xff63; case kVK_Home: return 0xff50; case kVK_LeftArrow: return 0xff51; case kVK_UpArrow: return 0xff52; case kVK_RightArrow: return 0xff53; case kVK_DownArrow: return 0xff54; case kVK_PageUp: return 0xff55; case kVK_PageDown: return 0xff56; case kVK_End: return 0xff57;
        case kVK_Option: return 0xffe9; case kVK_RightOption: return 0xffea; case kVK_Shift: return 0xffe1; case kVK_RightShift: return 0xffe2; case kVK_Control: return 0xffe3; case kVK_RightControl: return 0xffe4; case kVK_Command: return 0xffeb; case kVK_RightCommand: return 0xffec; case kVK_CapsLock: return 0xffe5; case kVK_ANSI_KeypadClear: return 0xff0b;
    }
    static const unsigned short f[] = { kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20 };
    for (u32 i = 0; i < sizeof f / sizeof *f; i++) if (f[i] == c) return 0xffbe + i;
    return 0;
}
static u32 name_of_letter(u32 c) { return c < 0x100 ? c : 0x01000000 + c; }
static u32 letter_of(NSString *s) { if (!s.length) return 0; u32 c = [s characterAtIndex:0]; if (c >= 0xd800 && c < 0xdc00 && s.length > 1) c = 0x10000 + ((c - 0xd800) << 10) + ([s characterAtIndex:1] - 0xdc00); return c; }
static bool one_letter(NSString *s) { return s.length == 1 || (s.length == 2 && ([s characterAtIndex:0] & 0xfc00) == 0xd800); }
/// What this key writes with nothing held, in the letters that shortcuts are made of: a layout without Latin ones has those of its Latin half.
static u32 bare(unsigned short code) {
    TISInputSourceRef from[2] = { TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource() }; u32 out = 0;
    for (TISInputSourceRef s : from) {
        CFDataRef d = s && !out ? (CFDataRef)TISGetInputSourceProperty(s, kTISPropertyUnicodeKeyLayoutData) : nullptr; UniChar c[4]; UniCharCount n = 0; UInt32 dead = 0;
        if (d && !UCKeyTranslate((const UCKeyboardLayout *)CFDataGetBytePtr(d), code, kUCKeyActionDown, 0, LMGetKbdType(), kUCKeyTranslateNoDeadKeysMask, &dead, 4, &n, c) && n == 1 && c[0] > 32 && c[0] < 0x7f) out = c[0];
        if (s) CFRelease(s);
    }
    return out;
}
enum { SHIFT = 1, CTRL = 2, ALT = 4, LOGO = 8 };
/// `typing`: a field has the keys. `choosing`: the next keys are to be a shortcut, and count as what they are.
static bool typing, choosing;
/// The key's name and letter go ahead of it, where a compositor says which other keys are held.
/// People of a Mac have ⌘ where others have Ctrl, ⌥ goes a word further, and ⌘ to the end of the line.
static void key(Win *w, NSEvent *e, bool down, u32 letter) {
    u32 k = first(KEYBOARD); if (!k) return;
    u32 code = e.keyCode, sym = name_of(e.keyCode), plain = sym ? sym : bare(e.keyCode); NSEventModifierFlags f = e.modifierFlags;
    bool cmd = f & NSEventModifierFlagCommand, ctrl = f & NSEventModifierFlagControl, alt = f & NSEventModifierFlagOption, shift = f & NSEventModifierFlagShift, signs = e.type != NSEventTypeFlagsChanged;
    if (e.keyCode == kVK_Space) plain = ' ';
    if (choosing) letter = 0;
    else if (cmd && (sym == 0xff51 || sym == 0xff53)) { sym = sym == 0xff51 ? 0xff50 : 0xff57; cmd = false; }
    else if (typing && alt && (sym == 0xff51 || sym == 0xff53 || sym == 0xff08 || sym == 0xffff)) { alt = false; ctrl = true; }
    if (!sym && signs) {
        // ⌥ with a number or A is one of Yobu's own; with anything else it writes the third sign of a key.
        bool own = alt && ((plain >= '0' && plain <= '9') || plain == 'a');
        if (choosing || cmd || ctrl || own) { sym = plain; letter = 0; if (shift && plain >= 'a' && plain <= 'z' && !choosing) sym = plain - 32; }
        else { u32 c = letter ? letter : letter_of(e.characters); sym = c ? name_of_letter(c) : name_of_letter(plain); alt = false; }
    }
    if (sym == 0xff09 && shift) sym = 0xfe20;
    if (!down || letter < 32 || letter == 127 || (letter >= 0xf700 && letter < 0xf900)) letter = 0;
    u32 mods = (shift ? SHIFT : 0) | (ctrl || (cmd && !choosing) ? CTRL : 0) | (alt ? ALT : 0) | (cmd && choosing ? LOGO : 0);
    Say(k, 4).n(++count).n(mods | plain << 8).n(sym).n(letter).n(code + 1);
    Say(k, 3).n(++count).n(ms(e.timestamp)).n(code + 1).n(down);
}
static void focus(Win *w, bool on) {
    u32 k = first(KEYBOARD); if (!k) return;
    if (on) Say(k, 1).n(++count).n(w->s->id).n(0); else Say(k, 2).n(++count).n(w->s->id);
}

/// Text that an input method, or the system's list of emoji, writes.
static u32 told; static NSRect caret; static NSEvent *pressed; static bool taken; static NSString *half;
static void wrote(NSString *done, NSString *part) {
    u32 i = first(IME); if (!i) return;
    if (part.length) { const char *t = part.UTF8String; Say(i, 2).t(t).n((u32)strlen(t)).n((u32)strlen(t)); }
    if (done.length) Say(i, 3).t(done.UTF8String);
    Say(i, 5).n(told);
}
static void set_half(NSString *s) { [half release]; half = s.length ? [s copy] : nil; }

// ---------------------------------------------------------------------------------------------------------------- the clipboard

static u32 offers = 0xff000000, offer; static NSInteger seen = -1;
/// Tells the shelf whether the clipboard has text for its own fields. Which kinds there are may be asked; what it is only when it is wanted.
static void tell_clipboard() {
    u32 d = first(DEVICE); NSPasteboard *b = NSPasteboard.generalPasteboard; if (!d || b.changeCount == seen) return;
    seen = b.changeCount;
    if ([b availableTypeFromArray:@[NSPasteboardTypeString]]) { offer = offers++; if (offers == 0xffffffff) offers = 0xff000000; Say(d, 0).n(offer); Say(offer, 0).t("text/plain;charset=utf-8"); Say(d, 5).n(offer); }
    else if (offer) { offer = 0; Say(d, 5).n(0); }
}
static void read_clipboard(int to) {
    NSData *s = [[([NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString] ?: @"") dataUsingEncoding:NSUTF8StringEncoding] retain];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        size_t n = s.length, at = 0; while (at < n) { long long k = yobu_send(to, (const char *)s.bytes + at, n - at); if (k == -EAGAIN) { struct pollfd p = { to, POLLOUT, 0 }; if (poll(&p, 1, 5000) > 0) continue; } if (k <= 0) break; at += (size_t)k; }
        yobu_shut(to); [s release];
    });
}
static void set_clipboard(u32 source) {
    int e[2]; if (yobu_pair(e)) return;
    give(e[1]); Say(source, 1).t("text/plain;charset=utf-8"); flush();
    NSMutableData *all = [NSMutableData data]; char some[65536];
    for (;;) { long long k = yobu_recv(e[0], some, sizeof some, 0); if (k == -EAGAIN) { struct pollfd p = { e[0], POLLIN, 0 }; if (poll(&p, 1, 5000) > 0) continue; } if (k <= 0) break; [all appendBytes:some length:(size_t)k]; }
    yobu_shut(e[0]);
    NSString *s = [[[NSString alloc] initWithData:all encoding:NSUTF8StringEncoding] autorelease]; NSPasteboard *b = NSPasteboard.generalPasteboard;
    if (s) { [b clearContents]; [b setString:s forType:NSPasteboardTypeString]; }
    // The system keeps it from now on, also when this program has ended.
    Say(source, 2);
}

// ---------------------------------------------------------------------------------------------------------------- what AppKit says

@implementation YobuView
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas]; for (NSTrackingArea *a in self.trackingAreas) [self removeTrackingArea:a];
    [self addTrackingArea:[[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingCursorUpdate | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil] autorelease]];
}
- (void)beat:(CADisplayLink *)l { if (frames_wanted()) send_frames(l.targetTimestamp); else l.paused = YES; }
- (void)cursorUpdate:(NSEvent *)e { [cursor() set]; }
- (void)mouseEntered:(NSEvent *)e { Turn t; if (w) moved(w, e); }
- (void)mouseExited:(NSEvent *)e { Turn t; if (w && w->hover) { w->hover = false; u32 p = first(POINTER); if (p) { Say(p, 1).n(++count).n(w->s->id); Say(p, 5); } } }
- (void)mouseMoved:(NSEvent *)e { Turn t; if (w) moved(w, e); }
- (void)mouseDragged:(NSEvent *)e { Turn t; if (w) moved(w, e); }
- (void)rightMouseDragged:(NSEvent *)e { Turn t; if (w) moved(w, e); }
- (void)otherMouseDragged:(NSEvent *)e { Turn t; if (w) moved(w, e); }
// ⌃ and a click is the right button of a mouse that has one.
static bool second;
- (void)mouseDown:(NSEvent *)e { Turn t; second = e.modifierFlags & NSEventModifierFlagControl; if (w) clicked(w, second ? 0x111 : 0x110, true, e); }
- (void)mouseUp:(NSEvent *)e { Turn t; if (w) clicked(w, second ? 0x111 : 0x110, false, e); }
- (void)rightMouseDown:(NSEvent *)e { Turn t; if (w) clicked(w, 0x111, true, e); }
- (void)rightMouseUp:(NSEvent *)e { Turn t; if (w) clicked(w, 0x111, false, e); }
- (void)otherMouseDown:(NSEvent *)e { Turn t; if (w && e.buttonNumber == 2) clicked(w, 0x112, true, e); }
- (void)otherMouseUp:(NSEvent *)e { Turn t; if (w && e.buttonNumber == 2) clicked(w, 0x112, false, e); }
- (void)scrollWheel:(NSEvent *)e { Turn t; if (w) wheeled(e); }
- (void)keyDown:(NSEvent *)e {
    Turn t; if (!w) return;
    bool held = e.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl);
    if (half || (typing && !choosing && !held)) {
        // The input method first: it says what it takes for itself, and what has been written.
        pressed = half ? nil : e; taken = false; [self.inputContext handleEvent:e]; pressed = nil;
        if (taken) return;
    }
    // The shelf repeats a held key itself.
    if (!e.ARepeat) key(w, e, true, held ? 0 : letter_of(e.characters));
}
- (void)keyUp:(NSEvent *)e { Turn t; if (w) key(w, e, false, 0); }
- (void)flagsChanged:(NSEvent *)e {
    static const struct { unsigned short code; NSEventModifierFlags bit; } all[] = { { kVK_Shift, NSEventModifierFlagShift }, { kVK_RightShift, NSEventModifierFlagShift }, { kVK_Control, NSEventModifierFlagControl }, { kVK_RightControl, NSEventModifierFlagControl }, { kVK_Option, NSEventModifierFlagOption }, { kVK_RightOption, NSEventModifierFlagOption }, { kVK_Command, NSEventModifierFlagCommand }, { kVK_RightCommand, NSEventModifierFlagCommand } };
    Turn t; if (w) for (auto &a : all) if (a.code == e.keyCode) key(w, e, (e.modifierFlags & a.bit) != 0, 0);
}
- (void)insertText:(id)s replacementRange:(NSRange)r {
    Turn t; NSString *x = [s isKindOfClass:NSAttributedString.class] ? [s string] : s; bool was = half != nil; taken = true; set_half(nil);
    if (!was && pressed && w && one_letter(x)) { if (!pressed.ARepeat) key(w, pressed, true, letter_of(x)); } else wrote(x, nil);
}
- (void)setMarkedText:(id)s selectedRange:(NSRange)a replacementRange:(NSRange)b { Turn t; NSString *x = [s isKindOfClass:NSAttributedString.class] ? [s string] : s; taken = true; set_half(x); wrote(nil, x); }
- (void)unmarkText { Turn t; if (half) { NSString *x = [half autorelease]; half = nil; wrote(x, nil); } }
- (void)doCommandBySelector:(SEL)a {}
- (BOOL)hasMarkedText { return half != nil; }
- (NSRange)markedRange { return half ? NSMakeRange(0, half.length) : NSMakeRange(NSNotFound, 0); }
- (NSRange)selectedRange { return NSMakeRange(half.length, 0); }
- (NSArray *)validAttributesForMarkedText { return @[]; }
- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)r actualRange:(NSRangePointer)a { return nil; }
- (NSUInteger)characterIndexForPoint:(NSPoint)p { return NSNotFound; }
- (NSRect)firstRectForCharacterRange:(NSRange)r actualRange:(NSRangePointer)a { return w ? [self.window convertRectToScreen:[self convertRect:NSOffsetRect(caret, w->left, w->top) toView:nil]] : NSZeroRect; }
@end

@implementation YobuTold
static Win *of(NSNotification *n) { NSView *v = ((NSWindow *)n.object).contentView; return [v isKindOfClass:YobuView.class] ? ((YobuView *)v)->w : nullptr; }
- (void)windowDidBecomeKey:(NSNotification *)n { Turn t; Win *w = of(n); if (w) { tell_clipboard(); focus(w, true); } }
- (void)windowDidResignKey:(NSNotification *)n { Turn t; Win *w = of(n); if (w) { focus(w, false); if (w->shown) let_go_of(w); } }
- (void)windowDidResize:(NSNotification *)n { Turn t; Win *w = of(n); if (w && !w->docked && w->shown) configure(w); }
- (void)windowDidChangeBackingProperties:(NSNotification *)n { Turn t; Win *w = of(n); if (w && !w->docked && w->shown) configure(w); }
- (BOOL)windowShouldClose:(NSWindow *)h { Turn t; Win *w = ((YobuView *)h.contentView)->w; if (w) Say(w->role, 1); return NO; }
- (void)screens:(NSNotification *)n { Turn t; screens_changed(); for (Surface *s = surfaces; s; s = s->more) if (s->win && s->win->docked && s->win->shown) configure(s->win); }
@end

@interface YobuApp : NSApplication
@end
@implementation YobuApp
// Keys go straight to the shelf. AppKit would look for a menu with them first, and never say that one was let go while ⌘ is held.
- (void)sendEvent:(NSEvent *)e {
    NSView *v = self.keyWindow.contentView;
    if ([v isKindOfClass:YobuView.class]) {
        // ⌘W closes a window, which a menu does elsewhere. The shelf is none.
        Win *w = ((YobuView *)v)->w; NSEventModifierFlags held = e.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagShift);
        if (e.type == NSEventTypeKeyDown && !e.ARepeat && w && !w->docked && !choosing && held == NSEventModifierFlagCommand && bare(e.keyCode) == 'w') { [self.keyWindow performClose:nil]; return; }
        if (e.type == NSEventTypeKeyDown) { [v keyDown:e]; return; } if (e.type == NSEventTypeKeyUp) { [v keyUp:e]; return; } if (e.type == NSEventTypeFlagsChanged) { [v flagsChanged:e]; return; }
    }
    [super sendEvent:e];
}
@end

// ---------------------------------------------------------------------------------------------------------------- what the shelf says

static int fds[64], fds_n;
static int take_fd() { if (!fds_n) return -1; int f = fds[0]; memmove(fds, fds + 1, --fds_n * sizeof *fds); return f; }
static void unlink_part(Surface *s) { if (s->in) { [s->v removeFromSuperlayer]; s->in = nullptr; } }

static const struct { const char *name; Kind kind; u32 version; } GLOBALS[] = {
    { "wl_compositor", COMPOSITOR, 6 }, { "wl_subcompositor", SUBCOMPOSITOR, 1 }, { "wl_shm", SHM, 1 }, { "zwlr_layer_shell_v1", LAYERS, 4 }, { "wp_viewporter", VIEWER, 1 }, { "wp_alpha_modifier_v1", FADER, 1 },
    { "wp_fractional_scale_manager_v1", SCALING, 1 }, { "wp_cursor_shape_manager_v1", SHAPES, 1 }, { "hyprland_focus_grab_manager_v1", GRABS, 1 }, { "zwp_text_input_manager_v3", IMES, 1 }, { "wl_data_device_manager", DEVICES, 3 }, { "xdg_wm_base", BASES, 1 }, { "wl_seat", SEAT, 8 },
    { "zwp_keyboard_shortcuts_inhibit_manager_v1", LEAVERS, 1 } };
static const u32 GLOBALS_N = sizeof GLOBALS / sizeof *GLOBALS;
/// Tells the daemon that the keys which call the shelf are pressed only to be chosen now, or no more.
static void choose(bool on) { choosing = on; [NSDistributedNotificationCenter.defaultCenter postNotificationName:@"io.github.oae.yobu.choosing" object:on ? [NSString stringWithFormat:@"%d", getpid()] : @"0" userInfo:nil deliverImmediately:YES]; }
static YobuView *front() { NSView *v = NSApp.keyWindow.contentView; return [v isKindOfClass:YobuView.class] ? (YobuView *)v : nil; }

static void heard(u32 id, u32 op, const u32 *a, u32 n) {
    auto arg = [&](u32 i) { return i < n ? a[i] : 0u; };
    Obj o = obj(id);
    switch (o.kind) {
        case DISPLAY:
            if (op == 0) { Say(arg(0), 0).n(0); Say(1, 1).n(arg(0)); }
            else if (op == 1) { obj(arg(0)) = { REGISTRY, nullptr }; for (u32 i = 0; i < GLOBALS_N; i++) Say(arg(0), 0).n(i + 1).t(GLOBALS[i].name).n(GLOBALS[i].version); tell_screens(arg(0)); }
            break;
        case REGISTRY: {
            u32 k = 2 + (arg(1) + 3) / 4, made = arg(k + 1), name = arg(0);
            if (name >= 100) {
                obj(made) = { OUTPUT, (void *)(size_t)name };
                for (int i = 0; i < mons_n; i++) if (mons[i].name == name) { Say(made, 1).n(3).n((u32)mons[i].w).n((u32)mons[i].hi).n(mons[i].hz * 1000); Say(made, 4).t(mons[i].text); Say(made, 2); }
            } else if (name >= 1 && name <= GLOBALS_N) { obj(made) = { GLOBALS[name - 1].kind, nullptr }; if (GLOBALS[name - 1].kind == SEAT) Say(made, 0).n(3); }
            break; }
        case COMPOSITOR:
            if (op == 0) { Surface *s = fresh<Surface>(); s->id = arg(0); s->share = 1; s->v = still(); s->more = surfaces; surfaces = s; obj(arg(0)) = { SURFACE, s }; }
            else if (op == 1) obj(arg(0)) = { REGION, nullptr };  // With `p` it has an area.
            break;
        case SUBCOMPOSITOR: if (op == 1) {
            Surface *s = (Surface *)obj(arg(1)).p, *in = (Surface *)obj(arg(2)).p; if (!s || !in || !in->win) break;
            unlink_part(s); s->in = in; s->x = s->y = 0; [in->win->all addSublayer:s->v]; obj(arg(0)) = { SUBSURFACE, s }; } break;
        case SHM: if (op == 0) { obj(arg(0)) = { POOL, nullptr }; take_fd(); } break;
        case POOL: if (op == 0) { Buffer *b = fresh<Buffer>(); b->id = arg(0); b->at = (int)arg(1); b->w = (int)arg(2); b->h = (int)arg(3); b->stride = (int)arg(4); obj(arg(0)) = { BUFFER, b }; } break;
        case BUFFER: if (op == 0) { for (Surface *s = surfaces; s; s = s->more) if (s->next == o.p) { s->next = nullptr; s->attached = false; } free(o.p); gone(id); } break;
        case SURFACE: {
            Surface *s = (Surface *)o.p;
            if (op == 0) {
                unlink_part(s); if (s->win) end_win(s->win);
                for (Surface *k = surfaces; k; k = k->more) if (k->in == s) { [k->v removeFromSuperlayer]; k->in = nullptr; }
                for (u32 i = 2; i < objs_n; i++) { if ((objs[i].kind == VIEW || objs[i].kind == FADE || objs[i].kind == SCALER || objs[i].kind == SUBSURFACE || objs[i].kind == LAYER || objs[i].kind == BASE || objs[i].kind == TOP || objs[i].kind == LEFT || objs[i].kind == GRAB) && objs[i].p == s) objs[i].p = nullptr; if (objs[i].kind == BUFFER && ((Buffer *)objs[i].p)->on == s) ((Buffer *)objs[i].p)->on = nullptr; }
                for (Surface **k = &surfaces; *k; k = &(*k)->more) if (*k == s) { *k = s->more; break; }
                [s->v release]; free(s); gone(id);
            } else if (op == 1) { s->attached = true; s->next = arg(0) && obj(arg(0)).kind == BUFFER ? (Buffer *)obj(arg(0)).p : nullptr; }
            else if (op == 3) s->frame = arg(0);
            else if (op == 5) { if (s->win) { bool t = arg(0) != 0 && !obj(arg(0)).p; if (t != s->win->through) { s->win->through = t; s->win->h.ignoresMouseEvents = t; } } }
            else if (op == 6) commit(s);
            break; }
        case SUBSURFACE: {
            Surface *s = (Surface *)o.p;
            if (op == 0) { if (s) unlink_part(s); gone(id); }
            else if (op == 1 && s) { s->x = (int)arg(0); s->y = (int)arg(1); lay(s); }
            else if (op == 3 && s) { Surface *r = (Surface *)obj(arg(0)).p; Win *w = win_of(s); if (r && w && r->v.superlayer == w->all) { [s->v removeFromSuperlayer]; [w->all insertSublayer:s->v below:r->v]; } }
            break; }
        case REGION: if (op == 0) gone(id); else if (op == 1) obj(id).p = (void *)1; break;
        case LAYERS: if (op == 0) { Surface *s = (Surface *)obj(arg(1)).p; if (!s) break; Win *w = new_win(s, true); w->role = arg(0); w->screen = arg(2) ? (int)(size_t)obj(arg(2)).p : 0; obj(arg(0)) = { LAYER, s }; } break;
        case LAYER: {
            Surface *s = (Surface *)o.p; Win *w = s ? s->win : nullptr;
            if (op == 7) { if (w) end_win(w); gone(id); }
            else if (!w) break;
            else if (op == 0) { w->want_w = (int)arg(0); w->want_h = (int)arg(1); w->resized = w->shown; } else if (op == 1) w->anchor = (int)arg(0);
            else if (op == 3) { for (int i = 0; i < 4; i++) w->margin[i] = (int)arg(i); w->resized = w->shown; }
            else if (op == 4) { bool was = w->listens; w->listens = arg(0) != 0; if (w->shown && w->listens && !was) [w->h makeKeyWindow]; if (was && !w->listens) { let_go_of(w); give_back(w); } }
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
        case SHAPE: if (op == 1) { hand = arg(1); for (Surface *s = surfaces; s; s = s->more) if (s->win && s->win->hover) { [cursor() set]; break; } } break;
        case GRABS: if (op == 0) obj(arg(0)) = { GRAB, nullptr }; break;
        case GRAB:
            if (op == 0) obj(id).p = obj(arg(0)).p;
            else if (op == 2) { Surface *s = (Surface *)o.p; if (s && s->win) { s->win->grab = id; if (s->win->shown && s->win->listens) [s->win->h makeKeyWindow]; } }
            else if (op == 3) { for (Surface *s = surfaces; s; s = s->more) if (s->win && s->win->grab == id) s->win->grab = 0; gone(id); }
            break;
        case SEAT:
            if (op == 0) obj(arg(0)) = { POINTER, nullptr };
            else if (op == 1) {
                obj(arg(0)) = { KEYBOARD, nullptr }; double every = NSEvent.keyRepeatInterval, wait = NSEvent.keyRepeatDelay;
                // The map of the keys is the system's own (`xkb_keymap_new_from_buffer` below). No repeating is said by a very long time.
                give(-1); Say(arg(0), 0).n(1).n(0); Say(arg(0), 5).n(every > 0 && every < 2 ? (u32)lround(1 / every) : 0).n((u32)lround(wait * 1000));
            }
            break;
        case POINTER: case KEYBOARD: gone(id); break;
        case BASES: if (op == 2) { Surface *s = (Surface *)obj(arg(1)).p; if (!s) break; Win *w = new_win(s, false); w->base = arg(0); obj(arg(0)) = { BASE, s }; } break;
        case BASE: if (op == 0) gone(id); else if (op == 1) { Surface *s = (Surface *)o.p; if (s && s->win) s->win->role = arg(0); obj(arg(0)) = { TOP, s }; } break;
        case TOP: {
            Surface *s = (Surface *)o.p; Win *w = s ? s->win : nullptr;
            if (op == 0) { if (w) end_win(w); gone(id); }
            else if (op == 2 && w && n > 1) { NSString *t = [NSString stringWithUTF8String:(const char *)(a + 1)]; if (t) w->h.title = t; }
            else if (op == 8 && w) w->h.contentMinSize = NSMakeSize(arg(0), arg(1));
            break; }
        case IMES: if (op == 1) obj(arg(0)) = { IME, nullptr }; break;
        case IME:
            if (op == 1) typing = true; else if (op == 2) typing = false;
            else if (op == 6) { caret = NSMakeRect((int)arg(0), (int)arg(1), (int)arg(2), (int)arg(3)); [front().inputContext invalidateCharacterCoordinates]; }
            else if (op == 7) { told++; if (!typing && half) { set_half(nil); [front().inputContext discardMarkedText]; } }
            break;
        case DEVICES: if (op == 0) obj(arg(0)) = { SOURCE, nullptr }; else if (op == 1) { obj(arg(0)) = { DEVICE, nullptr }; tell_clipboard(); } break;
        case DEVICE: if (op == 1 && arg(0)) set_clipboard(arg(0)); break;
        case SOURCE: if (op == 1) gone(id); break;
        case LEAVERS: if (op == 1) { obj(arg(0)) = { LEFT, obj(arg(1)).p }; choose(true); } break;
        case LEFT: if (op == 0) { choose(false); gone(id); } break;
        default: if (id >= 0xff000000 && op == 1) { int to = take_fd(); if (to >= 0) read_clipboard(to); } break;
    }
}

static void said() { for (Surface *s = surfaces; s; s = s->more) if (s->win && s->win->resized) { s->win->resized = false; place(s->win); } }
Turn::~Turn() { said(); flush(); }

static dispatch_source_t ear;
static void hear() {
    static size_t n, room; static u8 *in; Turn t;
    for (;;) {
        if (n + 65536 > room) { room = room ? room * 2 : 1 << 18; in = (u8 *)realloc(in, room); if (!in) abort(); }
        long long k = yobu_recv(line, (char *)in + n, 65536, 1);
        if (k == -EAGAIN) return;
        if (k <= 0) { dispatch_source_cancel(ear); for (Surface *s = surfaces; s; s = s->more) if (s->win) [s->win->h orderOut:nil]; return; }
        n += (size_t)k; size_t at = 0;
        while (n - at >= 8) {
            u32 h[2]; memcpy(h, in + at, 8); u32 size = h[1] >> 16; if (size < 8) size = 8; if (n - at < size) break;
            if (!h[0]) { if (fds_n < 64) fds[fds_n++] = *(int *)(in + at + 8); } else heard(h[0], h[1] & 0xffff, (u32 *)(in + at + 8), (size - 8) / 4);
            at += size;
        }
        memmove(in, in + at, n - at); n -= at;
    }
}

// ---------------------------------------------------------------------------------------------------------------- the first thread

static dispatch_semaphore_t wanted;
static void *beside(void *) { exit(yobu_main_beside()); }
/// AppKit takes only the thread that a program begins with. So everything else goes on one of its own, which ends the program when it
/// is done, and this one waits until there is something to show.
extern "C" void yobu_first_thread(void) {
    wanted = dispatch_semaphore_create(0);
    pthread_attr_t a; pthread_t t; pthread_attr_init(&a); pthread_attr_setstacksize(&a, 8 << 20); pthread_attr_set_qos_class_np(&a, QOS_CLASS_USER_INTERACTIVE, 0);
    if (pthread_create(&t, &a, beside, nullptr)) abort();
    dispatch_semaphore_wait(wanted, DISPATCH_TIME_FOREVER);
    @autoreleasepool {
        [NSUserDefaults.standardUserDefaults registerDefaults:@{ @"ApplePressAndHoldEnabled": @NO }];
        [YobuApp sharedApplication]; [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSNotificationCenter.defaultCenter addObserver:[YobuTold new] selector:@selector(screens:) name:NSApplicationDidChangeScreenParametersNotification object:nil];
        // Whoever clicks somewhere else is done with the shelf, also where nothing takes the keys.
        [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown handler:^(NSEvent *) { Turn t; for (Surface *s = surfaces; s; s = s->more) if (s->win && s->win->shown) let_go_of(s->win); }];
        look_at_screens(); obj(1) = { DISPLAY, nullptr };
        ear = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, line, 0, dispatch_get_main_queue()); dispatch_source_set_event_handler(ear, ^{ hear(); }); dispatch_resume(ear);
        [NSApp run];
    }
}
/// Begins, and answers the end that the shelf talks through.
extern "C" int yobu_screen_open(void) {
    int e[2]; int bad = yobu_pair(e); if (bad) return bad;
    line = e[1]; if (!wanted) { yobu_shut(e[0]); yobu_shut(e[1]); return -ENXIO; }
    dispatch_semaphore_signal(wanted); return e[0];
}

// ---------------------------------------------------------------------------------------------------------------- what the shelf asks of a key

// `keyboard.blood` asks xkbcommon. Here the answer came with the key (`key`), and these functions keep it.
struct Keys { u32 mods, code[8], sym[8], letter[8], plain[8]; int at; };
extern "C" {
void *xkb_context_new(int) { static int c; return &c; }
void *xkb_keymap_new_from_buffer(void *c, const char *, size_t, int, int) { return c; }
void xkb_keymap_unref(void *) {}
void *xkb_state_new(void *) { return fresh<Keys>(); }
void xkb_state_unref(void *s) { free(s); }
int xkb_state_update_mask(Keys *s, u32 mods, u32 sym, u32 letter, u32, u32, u32 code) {
    s->mods = mods & 0xff; int i = 0; while (i < 8 && s->code[i] != code) i++;
    if (i == 8) { i = s->at; s->at = (s->at + 1) % 8; }
    s->code[i] = code; s->sym[i] = sym; s->letter[i] = letter; s->plain[i] = mods >> 8; return 0;
}
static int place_of(Keys *s, u32 key) { for (int i = 0; i < 8; i++) if (s->code[i] == key - 8 && s->sym[i]) return i; return -1; }
u32 xkb_state_key_get_one_sym(Keys *s, u32 key) { int i = place_of(s, key); return i < 0 ? 0 : s->sym[i]; }
u32 yobu_key_plain(Keys *s, u32 key) { int i = place_of(s, key); return i < 0 ? 0 : s->plain[i]; }
int xkb_state_key_get_utf8(Keys *s, u32 key, char *to, size_t) {
    int i = place_of(s, key); u32 c = i < 0 ? 0 : s->letter[i]; if (!c) return 0;
    if (c < 0x80) { to[0] = (char)c; return 1; }
    if (c < 0x800) { to[0] = (char)(0xc0 | c >> 6); to[1] = (char)(0x80 | (c & 63)); return 2; }
    if (c < 0x10000) { to[0] = (char)(0xe0 | c >> 12); to[1] = (char)(0x80 | (c >> 6 & 63)); to[2] = (char)(0x80 | (c & 63)); return 3; }
    to[0] = (char)(0xf0 | c >> 18); to[1] = (char)(0x80 | (c >> 12 & 63)); to[2] = (char)(0x80 | (c >> 6 & 63)); to[3] = (char)(0x80 | (c & 63)); return 4;
}
int xkb_state_mod_name_is_active(Keys *s, const char *name, int) { return (s->mods & (*name == 'C' ? CTRL : *name == 'S' ? SHIFT : !strcmp(name, "Mod1") ? ALT : LOGO)) != 0; }
int xkb_keymap_key_repeats(void *, u32 key) { u32 n = name_of((unsigned short)(key - 9)); return !(n >= 0xffe1 && n <= 0xffee); }
void *xkb_compose_table_new_from_locale(void *, const char *, int) { return nullptr; }
void *xkb_compose_state_new(void *, int) { return nullptr; }
int xkb_compose_state_feed(void *, u32) { return 0; }
int xkb_compose_state_get_status(void *) { return 0; }
int xkb_compose_state_get_utf8(void *, char *, size_t) { return 0; }
void xkb_compose_state_reset(void *) {}
}

// ---------------------------------------------------------------------------------------------------------------- icons of programs

/// The icon of a program, `side` pixels wide, as premultiplied BGRA. `name`: where it lies, or the name that the system knows it by.
extern "C" int yobu_program_icon(const char *name, unsigned long long n, unsigned long long side, unsigned char *px) {
    @autoreleasepool {
        NSString *s = n && n < 1000 ? [[[NSString alloc] initWithBytes:name length:n encoding:NSUTF8StringEncoding] autorelease] : nil; if (!s.length || side < 1 || side > 1024) return 0;
        NSString *at = [s hasPrefix:@"/"] ? s : [s containsString:@"/"] ? nil : [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:s].path;
        // Only what lies on a disk of this computer: another one would be waited for while the shelf is drawn.
        if (!at || [at hasPrefix:@"/Volumes/"] || [at hasPrefix:@"/Network/"] || ![NSFileManager.defaultManager fileExistsAtPath:at]) return 0;
        NSImage *i = [NSWorkspace.sharedWorkspace iconForFile:at]; if (!i) return 0;
        CGColorSpaceRef c = CGColorSpaceCreateWithName(kCGColorSpaceSRGB); memset(px, 0, side * side * 4);
        CGContextRef g = CGBitmapContextCreate(px, side, side, 8, side * 4, c, (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little); CGColorSpaceRelease(c); if (!g) return 0;
        [NSGraphicsContext saveGraphicsState]; NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:g flipped:NO]; NSGraphicsContext.currentContext.imageInterpolation = NSImageInterpolationHigh;
        [i drawInRect:NSMakeRect(0, 0, side, side) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1]; [NSGraphicsContext restoreGraphicsState]; CGContextRelease(g); return 1;
    }
}
