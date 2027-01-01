// Where Yobu lives on a Mac: what starts it when the person signs in, and how it goes again. `home.cpp` is the same for Windows.
//
// The daemon always belongs to launchd, never to the program that wanted it: so macOS knows it as Yobu, whoever began it, and what the
// person has allowed Yobu holds.
#import <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <libproc.h>
#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>

typedef unsigned long long u64;
static NSString *const NAME = @"io.github.oae.yobu";
static NSString *programs() { return NSBundle.mainBundle.executablePath.stringByResolvingSymlinksInPath.stringByDeletingLastPathComponent; }
static NSString *plist() { return [NSHomeDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"Library/LaunchAgents/%@.plist", NAME]]; }
static bool launchctl(NSArray *words) {
    char *argv[8] = { (char *)"launchctl" }; int n = 1; for (NSString *w in words) if (n < 7) argv[n++] = (char *)w.fileSystemRepresentation;
    posix_spawn_file_actions_t a; posix_spawn_file_actions_init(&a); for (int i = 0; i < 3; i++) posix_spawn_file_actions_addopen(&a, i, "/dev/null", O_RDWR, 0);
    char *env[] = { nullptr }; pid_t p; int end = 1; bool ok = !posix_spawn(&p, "/bin/launchctl", &a, nullptr, argv, env) && waitpid(p, &end, 0) == p && WIFEXITED(end) && !WEXITSTATUS(end); posix_spawn_file_actions_destroy(&a); return ok;
}
static NSString *domain() { return [NSString stringWithFormat:@"gui/%d", getuid()]; }
static NSString *service() { return [NSString stringWithFormat:@"%@/%@", domain(), NAME]; }

/// Starts the daemon, now and whenever the person signs in. 0: it cannot be from here.
extern "C" int yobu_home_begin(void) {
    @autoreleasepool {
        // Opened out of the disk image, or where the browser put it, it runs from a place that is gone tomorrow.
        NSString *in = programs(); if ([in containsString:@"/AppTranslocation/"] || [in hasPrefix:@"/Volumes/"]) {
            CFOptionFlags said; CFUserNotificationDisplayAlert(0, kCFUserNotificationNoteAlertLevel, nullptr, nullptr, nullptr, CFSTR("Move Yobu to Applications"), CFSTR("Drag Yobu into your Applications folder, and open it from there."), CFSTR("OK"), nullptr, nullptr, &said); return 0;
        }
        NSDictionary *want = @{ @"Label": NAME, @"ProgramArguments": @[[in stringByAppendingPathComponent:@"yobu"], @"daemon"], @"RunAtLoad": @YES, @"KeepAlive": @{ @"SuccessfulExit": @NO }, @"ProcessType": @"Interactive", @"LimitLoadToSessionType": @"Aqua", @"AssociatedBundleIdentifiers": NAME };
        if (![[NSDictionary dictionaryWithContentsOfFile:plist()] isEqualToDictionary:want]) {
            launchctl(@[@"bootout", service()]);
            [NSFileManager.defaultManager createDirectoryAtPath:plist().stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]; if (![want writeToFile:plist() atomically:YES]) return 0;
        }
        // It may be known already and have been ended. One that runs goes on.
        for (int i = 0; i < 20; i++) { if (launchctl(@[@"kickstart", service()])) return 1; launchctl(@[@"bootstrap", domain(), plist()]); usleep(100000); }
        return 0;
    }
}
/// Ends the programs of Yobu that run from this folder, but not this one.
extern "C" void yobu_home_stop(int keep) { (void)keep;
    @autoreleasepool {
        launchctl(@[@"bootout", service()]); const char *in = programs().fileSystemRepresentation; size_t n = strlen(in); pid_t all[4096]; int k = proc_listpids(PROC_UID_ONLY, getuid(), all, sizeof all) / (int)sizeof *all;
        for (int i = 0; i < k; i++) { char at[PROC_PIDPATHINFO_MAXSIZE]; if (all[i] > 1 && all[i] != getpid() && proc_pidpath(all[i], at, sizeof at) > 0 && !strncmp(at, in, n) && at[n] == '/' && !strncmp(at + n + 1, "yobu", 4)) kill(all[i], SIGTERM); }
    }
}
extern "C" void yobu_home_follow(void) {}
extern "C" int yobu_home_add(const char *, u64) { return 1; }
extern "C" void yobu_home_front(void) {}

/// Asks, and then takes Yobu away. What the person has copied stays unless they say that it goes as well.
extern "C" void yobu_home_remove(void) {
    @autoreleasepool {
        CFOptionFlags said = 0; if (CFUserNotificationDisplayAlert(0, kCFUserNotificationCautionAlertLevel, nullptr, nullptr, nullptr, CFSTR("Remove Yobu from this Mac?"), CFSTR("Your clipboard history and settings can stay for later, or go as well."), CFSTR("Cancel"), CFSTR("Remove Yobu"), CFSTR("Remove Yobu and My History"), &said)) return;
        said &= 3; if (said != kCFUserNotificationAlternateResponse && said != kCFUserNotificationOtherResponse) return;
        NSFileManager *f = NSFileManager.defaultManager; NSString *home = NSHomeDirectory(), *app = programs().stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
        yobu_home_stop(0); [f removeItemAtPath:plist() error:nil];
        if (said == kCFUserNotificationOtherResponse) {
            for (NSString *p in @[@"Library/Application Support/Yobu", @"Library/Caches/Yobu"]) [f removeItemAtPath:[home stringByAppendingPathComponent:p] error:nil];
            SecItemDelete((CFDictionaryRef) @{ (id)kSecClass: (id)kSecClassGenericPassword, (id)kSecAttrService: @"Yobu history", (id)kSecAttrAccount: @"sqlcipher" });
        }
        if ([app.pathExtension isEqualToString:@"app"]) [f trashItemAtURL:[NSURL fileURLWithPath:app] resultingItemURL:nil error:nil];
    }
}
