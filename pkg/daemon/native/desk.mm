// What the daemon asks of macOS: the clipboard, the shortcut, the picture in the menu bar, which application is in front, and the key
// of the history. `desk.cpp` is the same for Windows and says what each function is for.
//
// The clipboard and the shortcut speak the messages of `clip.blood` over a pair, as a compositor does. That part runs on the first
// thread of the program, the only one that AppKit takes. The other functions answer at once, on the daemon's thread.
#define __STDC_WANT_LIB_EXT1__ 1
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <Security/Security.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <unistd.h>
#include "rules.h"

typedef unsigned int u32;
typedef unsigned char u8;
typedef unsigned long long u64;

extern "C" {
int yobu_pair(int *ends);
int yobu_main_beside(void);
int yobu_shut(int fd);
int yobu_dial(const char *path, u64 n);
long long yobu_send(int fd, const char *b, u64 n);
long long yobu_recv(int fd, char *b, u64 n, int now);
int yobu_start(const char *words, u64 size, int end);
void yobu_leave(int process, int now);
}

struct Lock { pthread_mutex_t &m; Lock(pthread_mutex_t &m) : m(m) { pthread_mutex_lock(&m); } ~Lock() { pthread_mutex_unlock(&m); } };
/// Text with its room, to which more is added.
struct Out { char *b; size_t n, room; };
static void put(Out &o, const void *b, size_t n) { if (o.n + n + 1 > o.room) { o.room = (o.n + n + 1) * 2; o.b = (char *)realloc(o.b, o.room); if (!o.b) abort(); } memcpy(o.b + o.n, b, n); o.n += n; o.b[o.n] = 0; }
static void put(Out &o, const char *s) { put(o, s, strlen(s)); }
static long long give_out(Out &o, char *out, u64 room) { size_t k = o.n < room ? o.n : 0; memcpy(out, o.b, k); free(o.b); return (long long)k; }
/// Waits up to `ms` for each piece.
static bool all_of(int to, const void *b, size_t n, int ms = 10000) {
    for (size_t at = 0; at < n;) { long long k = yobu_send(to, (const char *)b + at, n - at); if (k == -EAGAIN) { struct pollfd p = { to, POLLOUT, 0 }; if (poll(&p, 1, ms) > 0) continue; } if (k <= 0) return false; at += (size_t)k; }
    return true;
}
/// All that comes until the end, no more than `most`.
static NSData *all_from(int fd, size_t most) {
    NSMutableData *all = [NSMutableData data]; static const size_t STEP = 1 << 18; char *some = (char *)malloc(STEP); if (!some) abort();
    for (;;) { long long k = yobu_recv(fd, some, STEP, 1); if (k == -EAGAIN) { struct pollfd p = { fd, POLLIN, 0 }; if (poll(&p, 1, 10000) > 0) continue; } if (k <= 0) { if (k < 0) all = nil; break; } [all appendBytes:some length:(size_t)k]; if (all.length > most) { all = nil; break; } }
    memset_s(some, STEP, 0, STEP); free(some); return all;
}

// ---------------------------------------------------------------------------------------------------------------- applications in front

/// As the class of a window is on Linux: letters, digits, `.`, `-` and `_`.
static void put_class(Out &o, NSRunningApplication *a) {
    const char *s = a.bundleIdentifier.UTF8String; if (!s || !*s) s = a.executableURL.lastPathComponent.UTF8String;
    for (; s && *s; s++) { char c = *s == ' ' ? '-' : *s; if ((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '.' || c == '-' || c == '_') put(o, &c, 1); }
}
/// An application stands for its windows: macOS gives the keys to the one that had them last. Its number is the one of its process.
static void put_app(Out &o, NSRunningApplication *a, int order) {
    char t[100]; put(o, "{\"class\":\""); if (a) put_class(o, a);
    snprintf(t, sizeof t, "\",\"address\":\"0x%x\",\"focusHistoryID\":%d,\"workspace\":{\"name\":\"1\"}}", a ? (unsigned)a.processIdentifier : 0, order); put(o, t);
}
static NSRunningApplication *in_front() { return NSWorkspace.sharedWorkspace.frontmostApplication; }

/// The screens, as they were when AppKit last spoke of them: only the first thread may ask it.
struct Mon { double x, y, w, h, vx, vy, vw, vh, scale; char name[96]; };
static Mon mons[16]; static int mons_n; static pthread_mutex_t mons_lock = PTHREAD_MUTEX_INITIALIZER;
static void look_at_screens() {
    Mon all[16] = {}; int n = 0; NSScreen *first = NSScreen.screens.firstObject; double top = first ? NSMaxY(first.frame) : 0;
    for (NSScreen *s in NSScreen.screens) {
        if (n == 16) break;
        NSRect f = s.frame, v = s.visibleFrame; Mon &m = all[n++]; m = { f.origin.x, top - NSMaxY(f), f.size.width, f.size.height, v.origin.x, top - NSMaxY(v), v.size.width, v.size.height, s.backingScaleFactor, "" };
        // As `screen.mm` names them: two of the same make get a number.
        const char *text = s.localizedName.UTF8String ?: ""; int same = 1; for (int i = 0; i < n - 1; i++) if (!strncmp(all[i].name, text, strlen(text))) same++;
        if (same > 1) snprintf(m.name, sizeof m.name, "%s %d", text, same); else snprintf(m.name, sizeof m.name, "%s", *text ? text : "Display");
    }
    Lock l(mons_lock); memcpy(mons, all, sizeof mons); mons_n = n;
}
/// The screen with the pointer, and where it is there. Over the menu bar or the Dock it counts as at the end of what is beside that.
static bool pointer(Mon &m, double &x, double &y) {
    CGEventRef e = CGEventCreate(nullptr); CGPoint p = e ? CGEventGetLocation(e) : CGPointZero; if (e) CFRelease(e);
    Lock l(mons_lock); if (!mons_n) return false;
    m = mons[0]; for (int i = 0; i < mons_n; i++) if (p.x >= mons[i].x && p.x < mons[i].x + mons[i].w && p.y >= mons[i].y && p.y < mons[i].y + mons[i].h) m = mons[i];
    x = fmin(fmax(p.x - m.vx, 0), m.vw - 1); y = fmin(fmax(p.y - m.vy, 0), m.vh - 1); return true;
}

extern "C" long long yobu_desk_ask(const char *what, u64 n, char *out, u64 room) {
    @autoreleasepool {
        Out o = {}; put(o, ""); auto is = [&](const char *s) { return n == strlen(s) && !memcmp(what, s, n); }; Mon m; double x, y;
        if (is("j/activewindow") || is("j/copier")) { NSRunningApplication *a = in_front(); if (a) put_app(o, a, 0); else put(o, "{}"); }
        else if (is("j/clients")) {
            NSRunningApplication *front = in_front(); int k = 0; put(o, "[");
            // Those that the Dock shows.
            for (NSRunningApplication *a in NSWorkspace.sharedWorkspace.runningApplications) if (a.activationPolicy == NSApplicationActivationPolicyRegular && !a.terminated && k < 200) { if (k++) put(o, ","); put_app(o, a, [a isEqual:front] ? 0 : k); }
            put(o, "]");
        } else if (is("j/monitors") && pointer(m, x, y)) {
            put(o, "[{\"focused\":true,\"name\":\""); for (const char *c = m.name; *c; c++) if (*c != '"' && *c != '\\' && (u8)*c >= 32) put(o, c, 1);
            char t[160]; snprintf(t, sizeof t, "\",\"x\":0,\"y\":0,\"width\":%d,\"height\":%d,\"scale\":%.4f}]", (int)(m.vw * m.scale), (int)(m.vh * m.scale), m.scale); put(o, t);
        } else if (is("j/cursorpos") && pointer(m, x, y)) { char t[80]; snprintf(t, sizeof t, "{\"x\":%d,\"y\":%d}", (int)x, (int)y); put(o, t); }
        else put(o, "{}");
        return give_out(o, out, room);
    }
}
extern "C" long long yobu_desk_name(const char *cls, u64 n, char *out, u64 room) {
    @autoreleasepool {
        Out o = {}; put(o, ""); NSString *id = [[[NSString alloc] initWithBytes:cls length:n encoding:NSUTF8StringEncoding] autorelease];
        NSString *at = id.length ? [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:id].path : nil;
        if (at) { NSString *name = [NSFileManager.defaultManager displayNameAtPath:at]; if ([name hasSuffix:@".app"]) name = name.stringByDeletingPathExtension; put(o, name.UTF8String); put(o, "\n"); put(o, at.fileSystemRepresentation); }
        return give_out(o, out, room);
    }
}
extern "C" int yobu_desk_front(u64 window) {
    @autoreleasepool {
        NSRunningApplication *a = [NSRunningApplication runningApplicationWithProcessIdentifier:(pid_t)window]; if (!a || a.terminated) return 0;
        if (a.active) return 1;
        // As a click in the Dock does it, which also brings back a window that was put away.
        if (!a.bundleURL) return [a activateWithOptions:NSApplicationActivateAllWindows];
        NSWorkspaceOpenConfiguration *c = NSWorkspaceOpenConfiguration.configuration; [NSWorkspace.sharedWorkspace openApplicationAtURL:a.bundleURL configuration:c completionHandler:nil]; return 1;
    }
}

/// The key that writes this letter in the layout in use, or in the Latin one beside it. -1: none does. Only on the first thread.
static int key_with(UniChar want) {
    TISInputSourceRef from[2] = { TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource() }; int at = -1;
    for (TISInputSourceRef s : from) {
        CFDataRef d = s ? (CFDataRef)TISGetInputSourceProperty(s, kTISPropertyUnicodeKeyLayoutData) : nullptr;
        for (int i = 0; d && at < 0 && i < 128; i++) { UniChar c[4]; UniCharCount n = 0; UInt32 dead = 0; if ((i < 64 || i > 92) && !UCKeyTranslate((const UCKeyboardLayout *)CFDataGetBytePtr(d), (UInt16)i, kUCKeyActionDown, 0, LMGetKbdType(), kUCKeyTranslateNoDeadKeysMask, &dead, 4, &n, c) && n == 1 && c[0] == want) at = i; }
        if (s) CFRelease(s);
    }
    return at;
}
static _Atomic int key_v = kVK_ANSI_V;
/// Whether Yobu may press keys. macOS asks the person once, and shows them where.
static bool may_press() {
    if (AXIsProcessTrusted()) return true;
    static bool asked; if (!asked) { asked = true; dispatch_async(dispatch_get_main_queue(), ^{ AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef) @{ (__bridge id)kAXTrustedCheckOptionPrompt: @YES }); }); }
    return false;
}
extern "C" int yobu_desk_paste(u64 window, int) {
    @autoreleasepool {
        NSRunningApplication *a = in_front(); if (!a || a.processIdentifier != (pid_t)window || !may_press()) return 0;
        // Only ⌘ counts as held, whatever the person still holds.
        CGEventSourceRef s = CGEventSourceCreate(kCGEventSourceStatePrivate); int code = key_v; bool ok = false;
        for (int down = 1; down >= 0; down--) { CGEventRef e = CGEventCreateKeyboardEvent(s, (CGKeyCode)code, down); if (e) { CGEventSetFlags(e, kCGEventFlagMaskCommand); CGEventPost(kCGSessionEventTap, e); CFRelease(e); ok = true; } }
        if (s) CFRelease(s);
        return ok;
    }
}
extern "C" int yobu_desk_dark(void) {
    CFPreferencesAppSynchronize(kCFPreferencesAnyApplication); CFPropertyListRef v = CFPreferencesCopyAppValue(CFSTR("AppleInterfaceStyle"), kCFPreferencesAnyApplication); if (!v) return 0;
    int dark = CFGetTypeID(v) == CFStringGetTypeID() && CFStringCompare((CFStringRef)v, CFSTR("Dark"), 0) == kCFCompareEqualTo; CFRelease(v); return dark;
}
extern "C" int yobu_desk_open(const char *url, u64 n) {
    @autoreleasepool {
        bool thread = n > 17 && !memcmp(url, "t3code://threads/", 17); if (!thread && (n < 8 || (strncasecmp(url, "http://", 7) && strncasecmp(url, "https://", 8)))) return 0;
        NSString *s = [[[NSString alloc] initWithBytes:url length:n encoding:NSUTF8StringEncoding] autorelease]; NSURL *u = s ? [NSURL URLWithString:s] : nil;
        return u && [NSWorkspace.sharedWorkspace URLForApplicationToOpenURL:u] && [NSWorkspace.sharedWorkspace openURL:u];
    }
}
extern "C" int yobu_desk_opened(void) { return getppid() == 1; }
/// The lock goes with the process, however it ends.
extern "C" int yobu_desk_only(const char *name, u64 n) {
    char at[1100]; if (n > 1000) return 0;
    snprintf(at, sizeof at, "%.*s/daemon.lock", (int)n, name); int fd = open(at, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600); if (fd < 0) return 0;
    if (!flock(fd, LOCK_EX | LOCK_NB)) return 1;
    close(fd); return 0;
}

// ---------------------------------------------------------------------------------------------------------------- plugins

/// The rules of a plugin's process (rules.h) in the kernel's own form, as hex. 0 until they are made, which the first call
/// begins: until then each process makes them for itself.
extern "C" long long yobu_wall_rules(char *out, u64 room) {
    static char *_Atomic made; static dispatch_once_t once;
    dispatch_once(&once, ^{ dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        void *lib = dlopen("/usr/lib/libsandbox.1.dylib", RTLD_NOW | RTLD_LOCAL); if (!lib) return;
        auto compile = (yobu_rules *(*)(const char *, u64, char **))dlsym(lib, "sandbox_compile_string"); auto drop = (void (*)(yobu_rules *))dlsym(lib, "sandbox_free_profile");
        char *why = nullptr; yobu_rules *r = compile && drop ? compile(YOBU_RULES, 0, &why) : nullptr; if (!r) return;
        char *hex = (char *)malloc(2 * r->n + 1); if (hex) { for (size_t i = 0; i < r->n; i++) snprintf(hex + 2 * i, 3, "%02x", r->bytes[i]); made = hex; }
        drop(r);
    }); });
    const char *hex = made; const u64 n = hex ? strlen(hex) : 0; if (n > room) return 0;
    memcpy(out, hex, n); return (long long)n;
}

// ---------------------------------------------------------------------------------------------------------------- the key of the history

static NSMutableDictionary *entry() { return [NSMutableDictionary dictionaryWithDictionary:@{ (id)kSecClass: (id)kSecClassGenericPassword, (id)kSecAttrService: @"Yobu history", (id)kSecAttrAccount: @"sqlcipher" }]; }
extern "C" int yobu_desk_key(u8 *key) {
    @autoreleasepool {
        NSMutableDictionary *q = entry(); q[(id)kSecReturnData] = @YES; CFTypeRef d = nullptr; OSStatus r = SecItemCopyMatching((CFDictionaryRef)q, &d);
        if (r == errSecItemNotFound) return 0;
        if (r || !d) return -1;
        int ok = -1; if (CFDataGetLength((CFDataRef)d) == 32) { memcpy(key, CFDataGetBytePtr((CFDataRef)d), 32); ok = 1; } CFRelease(d); return ok;
    }
}
extern "C" int yobu_desk_keep(const u8 *key) {
    @autoreleasepool {
        NSMutableDictionary *q = entry(); q[(id)kSecValueData] = [NSData dataWithBytes:key length:32]; q[(id)kSecAttrLabel] = @"Yobu history"; q[(id)kSecAttrDescription] = @"Key of Yobu's clipboard history";
        return SecItemAdd((CFDictionaryRef)q, nullptr) == errSecSuccess;
    }
}

// ---------------------------------------------------------------------------------------------------------------- the clipboard

enum Kind : u8 { NONE, DISPLAY, REGISTRY, CONTROL, SEAT, SHORTCUTS, DEVICE, SOURCE, OFFER, SHORTCUT };
struct Source { char *mimes[16]; int n; };
struct Obj { Kind kind; Source *s; };
static Obj objs[4096]; static int line = -1; static Out out; static u32 device, shortcut, owned, offer, offers = 0xff000000; static NSInteger seen = -1, mine = -1;
static const char CLIP_MARK[] = "application/x-yobu-clip", SECRET[] = "x-kde-passwordManagerHint", TEXT_[] = "text/plain;charset=utf-8";
static NSPasteboardType const MARK = @"io.github.oae.yobu.clip", CONCEALED = @"org.nspasteboard.ConcealedType", TRANSIENT = @"org.nspasteboard.TransientType", JPEG = @"public.jpeg";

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

static NSPasteboard *board() { return NSPasteboard.generalPasteboard; }
/// What is there may be asked at any time. What it says is read only when the daemon wants it.
static void tell_clipboard() {
    static NSInteger bare = -1; static int looks;
    NSPasteboard *b = board(); NSInteger now = b.changeCount; if (!device || now == seen) return;
    // It is emptied first and filled some milliseconds later, and only the first counts as a change: what is empty is looked at again.
    if (!b.types.count) { if (bare != now) { bare = now; looks = 0; } if (++looks < 5) return; }
    seen = now; if (offers == 0xffffffff) offers = 0xff000000;
    NSArray *types = b.types ?: @[]; auto there = [&](NSPasteboardType t) { return (bool)[types containsObject:t]; };
    bool files = there(NSPasteboardTypeFileURL), text = there(NSPasteboardTypeString), picture = !text && !files && (there(NSPasteboardTypePNG) || there(JPEG) || there(NSPasteboardTypeTIFF));
    if (!text && !files && !picture && !there(MARK)) { offer = 0; Say(device, 1).n(0); return; }
    offer = offers++; Say(device, 0).n(offer);
    // Password managers ask in this way that nobody keeps it, and programs that only pass something through.
    if (there(CONCEALED) || there(TRANSIENT)) Say(offer, 0).t(SECRET);
    if (there(MARK) || now == mine) Say(offer, 0).t(CLIP_MARK);
    if (files) Say(offer, 0).t("text/uri-list");
    if (text) Say(offer, 0).t(TEXT_);
    if (picture) Say(offer, 0).t(!there(NSPasteboardTypePNG) && there(JPEG) ? "image/jpeg" : "image/png");
    Say(device, 1).n(offer);
}
/// A picture of another kind as a PNG. `yobu-lens` makes it: what it is made of came from anywhere, and no decoder runs in this program.
static NSData *png_of(NSData *d) {
    char lens[1200]; const char *me = NSProcessInfo.processInfo.arguments.firstObject.fileSystemRepresentation, *own = NSBundle.mainBundle.executablePath.fileSystemRepresentation ?: me, *end = own ? strrchr(own, '/') : nullptr; int e[2];
    if (!end || end - own > 1000 || !d.length || d.length > 1u << 28 || yobu_pair(e)) return nil;
    size_t k = (size_t)(end - own) + 1; memcpy(lens, own, k); memcpy(lens + k, "yobu-lens\0png", 14); int p = yobu_start(lens, k + 14, e[1]); yobu_shut(e[1]); if (p < 0) { yobu_shut(e[0]); return nil; }
    u32 n = (u32)d.length; NSData *got = all_of(e[0], &n, 4) && all_of(e[0], d.bytes, n) ? all_from(e[0], 1u << 28) : nil; yobu_shut(e[0]); yobu_leave(p, 1); return got.length ? got : nil;
}
/// Whether somebody wants that nobody keeps it. That may be said a moment after the text is there, and nothing counts it as a change.
static bool hushed(NSPasteboard *b) { NSArray *t = b.types ?: @[]; return ![t containsObject:MARK] && ([t containsObject:CONCEALED] || [t containsObject:TRANSIENT]); }
static void read_clipboard(const char *mime, int to) {
    NSPasteboard *b = board(); NSData *d = nil; bool make = false;
    // What was copied since would be read under the name of what was there before.
    if (b.changeCount == seen && !hushed(b)) {
        if (!strcmp(mime, "text/uri-list")) {
            NSMutableString *all = [NSMutableString string];
            // Finder names files by numbers, which only the system can turn into places.
            for (NSURL *u in [b readObjectsForClasses:@[NSURL.class] options:@{ NSPasteboardURLReadingFileURLsOnlyKey: @YES }]) { NSURL *at = u.filePathURL; if (at) [all appendFormat:@"%@\r\n", at.absoluteString]; }
            d = [all dataUsingEncoding:NSUTF8StringEncoding];
        } else if (!strncmp(mime, "text/", 5)) d = [[b stringForType:NSPasteboardTypeString] dataUsingEncoding:NSUTF8StringEncoding];
        else if (!strcmp(mime, "image/jpeg")) d = [b dataForType:JPEG];
        else if (!(d = [b dataForType:NSPasteboardTypePNG])) { d = [b dataForType:NSPasteboardTypeTIFF]; make = true; }
        if (b.changeCount != seen || hushed(b)) d = nil;
    }
    [d retain];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ @autoreleasepool { NSData *x = make ? png_of(d) : d; if (x.length) all_of(to, x.bytes, x.length); yobu_shut(to); [d release]; } });
}
static NSArray *urls_of(NSString *list) {
    NSMutableArray *all = [NSMutableArray array];
    for (NSString *one in [list componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) if ([one hasPrefix:@"file:///"]) { NSURL *u = [NSURL URLWithString:one]; if (u.fileURL) [all addObject:u]; }
    return all;
}
/// What the daemon puts there. It is fetched beside everything else, or the daemon and this thread could wait for each other.
static void set_clipboard(u32 id) {
    Source *s = obj(id).s; int e[2]; if (!s || !s->n) return;
    NSString *mime = @(s->mimes[0]); bool secret = false; for (int i = 0; i < s->n; i++) if (!strcmp(s->mimes[i], SECRET)) secret = true;
    if (yobu_pair(e)) { Say(id, 1); return; }
    give(e[1]); Say(id, 0).t(s->mimes[0]); flush(); [mime retain]; int from = e[0];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{ @autoreleasepool {
        NSData *d = [all_from(from, 1u << 30) retain]; yobu_shut(from);
        dispatch_async(dispatch_get_main_queue(), ^{ @autoreleasepool {
            NSPasteboard *b = board(); bool picture = [mime hasPrefix:@"image/"]; NSString *t = d && !picture ? [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] autorelease] : nil;
            // It may have been taken back meanwhile.
            if (d.length && (picture || t) && obj(id).s) {
                NSArray *files = [mime isEqualToString:@"text/uri-list"] ? urls_of(t) : nil; [b clearContents];
                if (files.count) [b writeObjects:files]; else if (picture) [b setData:d forType:[mime isEqualToString:@"image/png"] ? NSPasteboardTypePNG : [mime isEqualToString:@"image/jpeg"] ? JPEG : [mime isEqualToString:@"image/webp"] ? @"org.webmproject.webp" : mime]; else [b setString:t forType:NSPasteboardTypeString];
                [b addTypes:secret ? @[MARK, CONCEALED] : @[MARK] owner:nil]; [b setString:@"" forType:MARK]; if (secret) [b setString:@"" forType:CONCEALED];
                mine = b.changeCount; if (owned && owned != id && obj(owned).s) Say(owned, 1);
                owned = id; tell_clipboard();
            } else if (obj(id).s) Say(id, 1);
            flush(); [d release]; [mime release];
        } });
    } });
}

// ---------------------------------------------------------------------------------------------------------------- the menu bar and the keys

static NSStatusItem *icon; static NSString *note; static char door[600]; static bool early; static pthread_mutex_t keys_lock = PTHREAD_MUTEX_INITIALIZER;
static void pressed() { if (!shortcut) { early = true; return; } tell_clipboard(); Say(shortcut, 0).n(0).n(0).n(0); }

/// The keys that call the shelf, `sym` as X11 calls the key and 0 for none, `held` as in `keys.blood`.
struct Chosen { u32 held, sym; char name[64]; };
static Chosen chosen; static EventHotKeyRef taken; static int others_choose;
static Chosen chosen_now() { Lock l(keys_lock); return chosen; }
static int code_of(u32 sym) {
    static const struct { u32 sym; int code; } all[] = { { 0x20, kVK_Space }, { 0xff63, kVK_Help }, { 0xffff, kVK_ForwardDelete }, { 0xff50, kVK_Home }, { 0xff57, kVK_End }, { 0xff55, kVK_PageUp }, { 0xff56, kVK_PageDown }, { 0xff51, kVK_LeftArrow }, { 0xff52, kVK_UpArrow }, { 0xff53, kVK_RightArrow }, { 0xff54, kVK_DownArrow } };
    static const int f[] = { kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20 };
    for (auto &a : all) if (a.sym == sym) return a.code;
    if (sym >= 0xffbe && sym < 0xffbe + 20) return f[sym - 0xffbe];
    return sym < 0x100 ? key_with((UniChar)sym) : -1;
}
static void take_keys() {
    if (taken) { UnregisterEventHotKey(taken); taken = nullptr; }
    Chosen c = chosen_now(); int code = c.sym && !others_choose ? code_of(c.sym) : -1; if (code < 0) return;
    UInt32 mods = (c.held & 1 ? shiftKey : 0) | (c.held & 4 ? controlKey : 0) | (c.held & 8 ? optionKey : 0) | (c.held & 64 ? cmdKey : 0);
    RegisterEventHotKey((UInt32)code, mods, { 'Yobu', 1 }, GetApplicationEventTarget(), 0, &taken);
}
static OSStatus hot(EventHandlerCallRef, EventRef, void *) { @autoreleasepool { pressed(); flush(); } return noErr; }
extern "C" int yobu_desk_keys(u32 held, u32 sym, const char *name, u64 n) {
    { Lock l(keys_lock); chosen = {}; chosen.held = held; chosen.sym = sym; snprintf(chosen.name, sizeof chosen.name, "%.*s", (int)n, name); setenv("YOBU_KEYS", chosen.name, 1); }
    dispatch_async(dispatch_get_main_queue(), ^{ take_keys(); }); return 1;
}
extern "C" long long yobu_desk_keys_now(char *out, u64 room) { Chosen c = chosen_now(); size_t k = strlen(c.name); if (k > room) k = 0; memcpy(out, c.name, k); return (long long)k; }
extern "C" void yobu_desk_note(const char *text, u64 n) { @autoreleasepool { NSString *s = [[NSString alloc] initWithBytes:text length:n encoding:NSUTF8StringEncoding]; dispatch_async(dispatch_get_main_queue(), ^{ if (![note isEqualToString:s]) { [note release]; note = [s retain]; icon.button.toolTip = note; } [s release]; }); } }
/// Says a word to the daemon's own door, as the command line does.
static void ask_door(const char *line) { int e = yobu_dial(door, strlen(door)); if (e < 0) return; all_of(e, line, strlen(line)); char b[256]; struct pollfd p = { e, POLLIN, 0 }; if (poll(&p, 1, 3000) > 0) yobu_recv(e, b, sizeof b, 0); yobu_shut(e); }

@interface YobuDesk : NSObject <NSApplicationDelegate>
@end
@implementation YobuDesk
- (void)click:(id)from {
    NSEvent *e = NSApp.currentEvent; bool second = e.type == NSEventTypeRightMouseUp || (e.modifierFlags & NSEventModifierFlagControl); if (!second) { pressed(); flush(); return; }
    NSMenu *m = [[NSMenu new] autorelease]; Chosen c = chosen_now(); NSString *open = c.sym ? [NSString stringWithFormat:@"Open Yobu  (%s)", c.name] : @"Open Yobu";
    [m addItemWithTitle:open action:@selector(open:) keyEquivalent:@""].target = self; [m addItemWithTitle:@"Settings…" action:@selector(settings:) keyEquivalent:@""].target = self; [m addItem:NSMenuItem.separatorItem]; [m addItemWithTitle:@"Quit Yobu" action:@selector(quit:) keyEquivalent:@""].target = self;
    // With its menu it opens that on every click: so only for this one.
    icon.menu = m; [icon.button performClick:nil]; icon.menu = nil;
}
- (void)open:(id)from { pressed(); flush(); }
- (void)settings:(id)from { dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ ask_door("{\"method\":\"settings\"}\n"); }); }
- (void)quit:(id)from { if (device) { Say(device, 2); flush(); } }
// When the person signs out. The daemon ends by itself, and this process with it.
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)a { [self quit:nil]; return device ? NSTerminateLater : NSTerminateNow; }
- (BOOL)applicationShouldHandleReopen:(NSApplication *)a hasVisibleWindows:(BOOL)b { pressed(); flush(); return NO; }
- (void)screens:(NSNotification *)n { look_at_screens(); }
- (void)layout:(NSNotification *)n { int v = key_with('v'); key_v = v < 0 ? kVK_ANSI_V : v; take_keys(); }
- (void)tick:(NSTimer *)t { tell_clipboard(); flush(); }
// While others are chosen in the settings the ones of now belong to those: `screen.mm` says when.
- (void)choosing:(NSNotification *)n {
    static dispatch_source_t end; pid_t who = [(NSString *)n.object intValue]; if (end) { dispatch_source_cancel(end); dispatch_release(end); end = nil; }
    others_choose = who > 0; take_keys(); if (who <= 0) return;
    end = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)who, DISPATCH_PROC_EXIT, dispatch_get_main_queue()); dispatch_source_set_event_handler(end, ^{ others_choose = 0; take_keys(); }); dispatch_resume(end);
}
@end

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
        case CONTROL: if (op == 0) { obj(arg(0)) = { SOURCE, (Source *)calloc(1, sizeof(Source)) }; } else if (op == 1) { obj(arg(0)) = { DEVICE }; device = arg(0); seen = -1; tell_clipboard(); } break;
        case DEVICE: if (op == 0 && arg(0)) set_clipboard(arg(0)); else if (op == 1) { device = 0; gone(id); } break;
        case SOURCE: { Source *s = obj(id).s; if (op == 0 && s && s->n < 16 && n > 1) s->mimes[s->n++] = strdup((const char *)(a + 1)); else if (op == 1) gone(id); break; }
        case SHORTCUTS: if (op == 0) { obj(arg(0)) = { SHORTCUT }; shortcut = arg(0); if (early) pressed(); early = false; } break;
        default: break;
    }
}
static dispatch_source_t ear;
static void hear() {
    static u8 in[1 << 17]; static size_t n;
    for (;;) {
        long long k = yobu_recv(line, (char *)in + n, sizeof in - n, 1); if (k == -EAGAIN) break;
        if (k <= 0) { dispatch_source_cancel(ear); [NSStatusBar.systemStatusBar removeStatusItem:icon]; return; }
        n += (size_t)k; size_t at = 0;
        while (n - at >= 8) {
            u32 h[2]; memcpy(h, in + at, 8); u32 size = h[1] >> 16; if (size < 8) size = 8; if (n - at < size) break;
            if (!h[0]) { if (fds_n < 64) fds[fds_n++] = *(int *)(in + at + 8); } else heard(h[0], h[1] & 0xffff, (u32 *)(in + at + 8), (size - 8) / 4);
            at += size;
        }
        memmove(in, in + at, n - at); n -= at;
    }
    flush();
}

// ---------------------------------------------------------------------------------------------------------------- the first thread

static dispatch_semaphore_t wanted;
static void *beside(void *) { exit(yobu_main_beside()); }
/// As in `screen.mm`: the daemon goes on a thread of its own and ends the program, and this one waits until there is a clipboard to look
/// after. On the command line there never is.
extern "C" void yobu_first_thread(void) {
    wanted = dispatch_semaphore_create(0); pthread_attr_t a; pthread_t t; pthread_attr_init(&a); pthread_attr_setstacksize(&a, 8 << 20);
    if (pthread_create(&t, &a, beside, nullptr)) abort();
    dispatch_semaphore_wait(wanted, DISPATCH_TIME_FOREVER);
    @autoreleasepool {
        [NSApplication sharedApplication]; [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory]; YobuDesk *d = [YobuDesk new]; NSApp.delegate = d; look_at_screens();
        [NSNotificationCenter.defaultCenter addObserver:d selector:@selector(screens:) name:NSApplicationDidChangeScreenParametersNotification object:nil];
        [NSDistributedNotificationCenter.defaultCenter addObserver:d selector:@selector(layout:) name:(NSString *)kTISNotifySelectedKeyboardInputSourceChanged object:nil suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
        [NSDistributedNotificationCenter.defaultCenter addObserver:d selector:@selector(choosing:) name:@"io.github.oae.yobu.choosing" object:nil suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
        EventTypeSpec kind = { kEventClassKeyboard, kEventHotKeyPressed }; InstallApplicationEventHandler(hot, 1, &kind, nullptr, nullptr); [d layout:nil];
        // assets/yobu-tray.svg
        static const char DROP[] = R"(<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128"><path fill="#a5c9d4" fill-rule="evenodd" d="M36 6H92A30 30 0 0 1 122 36V92A30 30 0 0 1 92 122H36A30 30 0 0 1 6 92V36A30 30 0 0 1 36 6ZM59.3 81.2 59.3 84.9C59.3 91.4 57.3 94.2 50.8 94.2C44.3 94.2 39.1 92.2 39.1 87.3C39.1 83.3 43.9 80.8 51.2 80.8C54.1 80.8 56.9 80.8 59.3 81.2ZM71.9 22H57.3C57.7 24.5 58.1 28.5 58.1 33.4C58.1 37.5 58.1 43.1 58.1 49.2C58.1 54.5 58.5 62.6 58.9 70.3C57.3 69.9 55.3 69.9 53.3 69.9C35.4 69.9 26.5 78 26.5 88.1C26.5 101.5 38.3 106 52 106C68.3 106 72.7 97.8 72.7 88.9L72.7 85.7C81.2 89.7 88.5 95.4 94.2 101.1L101.5 89.3C95 83.3 84.5 76.4 71.9 72.7C71.5 65.4 71.1 57.7 71.1 52C78.8 51.6 90.1 51.2 98.7 50.4L98.3 39.1C90.1 39.9 78.8 40.3 70.7 40.3L71.1 33.4C71.1 29.3 71.5 24.9 71.9 22Z"/></svg>)";
        NSImage *i = [[NSImage alloc] initWithData:[NSData dataWithBytesNoCopy:(void *)DROP length:sizeof DROP - 1 freeWhenDone:NO]]; i.size = NSMakeSize(17, 17); [i setTemplate:YES];
        icon = [[NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength] retain]; icon.button.image = i; icon.button.accessibilityTitle = @"Yobu"; icon.button.toolTip = note ?: @"Yobu"; icon.button.target = d; icon.button.action = @selector(click:); [icon.button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp];
        // macOS tells nobody when something is copied: one has to look.
        NSTimer *look = [NSTimer timerWithTimeInterval:0.5 target:d selector:@selector(tick:) userInfo:nil repeats:YES]; look.tolerance = 0.2; [NSRunLoop.mainRunLoop addTimer:look forMode:NSRunLoopCommonModes];
        objs[1] = { DISPLAY }; ear = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, line, 0, dispatch_get_main_queue()); dispatch_source_set_event_handler(ear, ^{ @autoreleasepool { hear(); } }); dispatch_resume(ear);
        [NSApp run];
    }
}
extern "C" int yobu_desk_open_line(const char *path, u64 n) {
    int e[2]; int bad = yobu_pair(e); if (bad) return bad;
    if (n < sizeof door) { memcpy(door, path, n); door[n] = 0; }
    line = e[1]; if (!wanted) { yobu_shut(e[0]); yobu_shut(e[1]); return -ENXIO; }
    dispatch_semaphore_signal(wanted); return e[0];
}
