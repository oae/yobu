// The hands of a person on a Mac, for try-mac.sh: keys, the mouse, and what stands on the screen.
//   hands key ⟨number of the key⟩ [cmd shift alt ctrl]    hands type TEXT    hands click X Y [times]    hands drag X Y X Y
//   hands wheel X Y LINES    hands swipe X Y PIXELS       hands windows [PROGRAM]       hands front
#import <AppKit/AppKit.h>

static void post(CGEventRef e) { CGEventPost(kCGHIDEventTap, e); CFRelease(e); usleep(12000); }
static void mouse(CGEventType kind, CGPoint p, int click) {
    CGEventRef e = CGEventCreateMouseEvent(NULL, kind, p, kCGMouseButtonLeft);
    CGEventSetIntegerValueField(e, kCGMouseEventClickState, click); post(e);
}
int main(int n, char **a) { @autoreleasepool {
    if (n < 2) return 2;
    NSString *what = @(a[1]);
    double v[4] = { 0 }; for (int i = 0; i < 4 && i + 2 < n; i++) v[i] = atof(a[i + 2]);
    CGPoint p = CGPointMake(v[0], v[1]);
    if ([what isEqual:@"key"]) {
        CGEventFlags held = 0;
        for (int i = 3; i < n; i++) held |= !strcmp(a[i], "cmd") ? kCGEventFlagMaskCommand : !strcmp(a[i], "shift") ? kCGEventFlagMaskShift : !strcmp(a[i], "alt") ? kCGEventFlagMaskAlternate : kCGEventFlagMaskControl;
        for (int down = 1; down >= 0; down--) { CGEventRef e = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)atoi(a[2]), down); CGEventSetFlags(e, held); post(e); }
    } else if ([what isEqual:@"type"]) {
        NSString *text = @(a[2]);
        for (NSUInteger i = 0; i < text.length; i++) for (int down = 1; down >= 0; down--) {
            unichar c = [text characterAtIndex:i]; CGEventRef e = CGEventCreateKeyboardEvent(NULL, 0, down);
            CGEventSetFlags(e, 0); CGEventKeyboardSetUnicodeString(e, 1, &c); post(e);
        }
    } else if ([what isEqual:@"click"]) {
        mouse(kCGEventMouseMoved, p, 0); usleep(150000);
        for (int i = 1; i <= (n > 4 ? (int)v[2] : 1); i++) { mouse(kCGEventLeftMouseDown, p, i); mouse(kCGEventLeftMouseUp, p, i); }
    } else if ([what isEqual:@"drag"]) {
        mouse(kCGEventMouseMoved, p, 0); mouse(kCGEventLeftMouseDown, p, 1);
        for (int i = 1; i <= 20; i++) mouse(kCGEventLeftMouseDragged, CGPointMake(v[0] + (v[2] - v[0]) * i / 20, v[1] + (v[3] - v[1]) * i / 20), 1);
        mouse(kCGEventLeftMouseUp, CGPointMake(v[2], v[3]), 1);
    } else if ([what isEqual:@"wheel"] || [what isEqual:@"swipe"]) {
        mouse(kCGEventMouseMoved, p, 0);
        BOOL lines = [what isEqual:@"wheel"];
        for (int i = 0; i < 10; i++) post(CGEventCreateScrollWheelEvent(NULL, lines ? kCGScrollEventUnitLine : kCGScrollEventUnitPixel, 1, (int)(v[2] / 10)));
    } else if ([what isEqual:@"windows"]) {
        for (NSDictionary *w in CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID))) {
            NSString *owner = w[(id)kCGWindowOwnerName]; NSDictionary *b = w[(id)kCGWindowBounds];
            if (n > 2 && ![owner isEqual:@(a[2])]) continue;
            printf("%s layer %d at %d,%d size %dx%d seen %.2f\n", owner.UTF8String, [w[(id)kCGWindowLayer] intValue], [b[@"X"] intValue], [b[@"Y"] intValue], [b[@"Width"] intValue], [b[@"Height"] intValue], [w[(id)kCGWindowAlpha] doubleValue]);
        }
    } else if ([what isEqual:@"front"]) printf("%s\n", NSWorkspace.sharedWorkspace.frontmostApplication.localizedName.UTF8String);
    else return 2;
    return 0;
} }
