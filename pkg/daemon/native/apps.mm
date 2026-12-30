// The applications of this Mac, read from the folders where they are put. That takes a moment, so a thread does it, and its last answer
// is kept until something is installed or removed. `apps.cpp` is the same for Windows.
//
// The id of one is the name that the system knows it by, or where it lies, when that name belongs to another copy.
#import <AppKit/AppKit.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>

typedef unsigned long long u64;
struct Text { char *b; size_t n, room; };
static void add(Text &t, const char *s) { if (!s) s = ""; size_t k = strlen(s) + 1; if (t.n + k > t.room) { t.room = (t.n + k) * 2; t.b = (char *)realloc(t.b, t.room); if (!t.b) abort(); } memcpy(t.b + t.n, s, k); t.n += k; }

static pthread_mutex_t gate = PTHREAD_MUTEX_INITIALIZER; static pthread_cond_t fresh = PTHREAD_COND_INITIALIZER;
/// What was read last; `read_n` counts how often. `again`: something changed while it was being read.
static Text list; static u64 read_n; static bool busy, again; static FSEventStreamRef watch;

static void one(Text &out, NSString *at, NSMutableSet *been) {
    NSBundle *b = [NSBundle bundleWithPath:at]; NSString *id = b.bundleIdentifier; NSDictionary *i = b.infoDictionary; if (!i[@"CFBundleExecutable"] || [been containsObject:at]) return;
    // What only works in the background is no application that anybody opens.
    if ([i[@"LSBackgroundOnly"] respondsToSelector:@selector(boolValue)] && [i[@"LSBackgroundOnly"] boolValue]) return;
    [been addObject:at]; NSString *first = id.length ? [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:id].path : nil; if (![first isEqualToString:at]) id = at;
    NSString *name = [NSFileManager.defaultManager displayNameAtPath:at]; if ([name hasSuffix:@".app"]) name = name.stringByDeletingPathExtension;
    add(out, id.UTF8String); add(out, name.UTF8String); add(out, at.fileSystemRepresentation); add(out, "");
}
static void folder(Text &out, NSString *dir, int deep, NSMutableSet *been) {
    for (NSString *n in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil]) @autoreleasepool {
        if ([n hasPrefix:@"."] || been.count > 5000) continue;
        NSString *at = [dir stringByAppendingPathComponent:n]; BOOL is = NO; if (![NSFileManager.defaultManager fileExistsAtPath:at isDirectory:&is] || !is) continue;
        if ([n.pathExtension isEqualToString:@"app"]) one(out, at, been); else if (deep && !n.pathExtension.length) folder(out, at, deep - 1, been);
    }
}
static NSArray *places() { return @[@"/Applications", [NSHomeDirectory() stringByAppendingPathComponent:@"Applications"], @"/System/Applications", @"/System/Volumes/Preboot/Cryptexes/App/System/Applications"]; }
static void look() {
    for (bool more = true; more;) @autoreleasepool {
        Text now = {}; NSMutableSet *been = [NSMutableSet set]; for (NSString *p in places()) folder(now, p, 2, been);
        one(now, @"/System/Library/CoreServices/Finder.app", been);
        pthread_mutex_lock(&gate); void *old = list.b; list = now; read_n++; more = again; again = false; busy = more; pthread_cond_broadcast(&fresh); pthread_mutex_unlock(&gate); free(old);
    }
}
static dispatch_queue_t beside() { static dispatch_queue_t q; static dispatch_once_t once; dispatch_once(&once, ^{ q = dispatch_queue_create("yobu.apps", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0)); }); return q; }
extern "C" void yobu_apps_look(void);
static void changed(ConstFSEventStreamRef, void *, size_t, void *, const FSEventStreamEventFlags *, const FSEventStreamEventId *) { yobu_apps_look(); }
extern "C" void yobu_apps_look(void) {
    pthread_mutex_lock(&gate); bool begin = !busy; if (busy) again = true; else busy = true; pthread_mutex_unlock(&gate); if (!begin) return;
    dispatch_async(beside(), ^{
        // Before they are read, or what changes meanwhile would be missed. Many changes at once count as one.
        if (!watch) @autoreleasepool { watch = FSEventStreamCreate(nullptr, changed, nullptr, (__bridge CFArrayRef)[places() subarrayWithRange:NSMakeRange(0, 2)], kFSEventStreamEventIdSinceNow, 3, kFSEventStreamCreateFlagNone); if (watch) { FSEventStreamSetDispatchQueue(watch, beside()); FSEventStreamStart(watch); } }
        look();
    });
}
extern "C" void yobu_apps_first(void) { pthread_mutex_lock(&gate); bool never = !read_n && !busy; pthread_mutex_unlock(&gate); if (never) yobu_apps_look(); }
/// The last answer: its length, and itself when it has room there. The first one of all is waited for.
extern "C" long long yobu_apps_list(char *out, u64 room) {
    yobu_apps_first(); struct timeval t; gettimeofday(&t, nullptr); struct timespec until = { t.tv_sec + 3, t.tv_usec * 1000 };
    pthread_mutex_lock(&gate); while (!read_n) if (pthread_cond_timedwait(&fresh, &gate, &until)) break;
    long long n = (long long)list.n; if (list.n && list.n <= room) memcpy(out, list.b, list.n);
    pthread_mutex_unlock(&gate); return n;
}

/// 0 none, 1 it is being started, 2 it was, 3 it was not.
static _Atomic int begun;
extern "C" int yobu_apps_start(const char *id, u64 n) {
    if (!n || n > 2000 || __c11_atomic_exchange(&begun, 1, __ATOMIC_SEQ_CST) == 1) return 0;
    @autoreleasepool {
        NSString *s = [[[NSString alloc] initWithBytes:id length:n encoding:NSUTF8StringEncoding] autorelease]; NSURL *u = [s hasPrefix:@"/"] ? [NSURL fileURLWithPath:s] : s ? [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:s] : nil;
        if (!u) { begun = 3; return 1; }
        // The system starts it, as a click in the Dock does: so it gets nothing of Yobu's.
        [NSWorkspace.sharedWorkspace openApplicationAtURL:u configuration:NSWorkspaceOpenConfiguration.configuration completionHandler:^(NSRunningApplication *a, NSError *e) { begun = a && !e ? 2 : 3; }];
    }
    return 1;
}
/// How that went: -1 nobody knows yet, else 0 or 1.
extern "C" int yobu_apps_begun(void) { int b = begun; return b == 1 ? -1 : b == 2; }
