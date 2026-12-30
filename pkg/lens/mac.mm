// The picture of an application on a Mac, and pictures of a kind that only macOS knows as PNG.
#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <string.h>

/// Puts it into `to`, `side` times `side` pixels of blue, green, red and how much of it covers, which the others are multiplied with.
/// `id` as in `pkg/daemon/native/apps.mm`. 0: it has none.
extern "C" int lens_app_icon(const char *id, unsigned long long n, unsigned char *to, int side) {
    if (!n || n > 4096 || side < 1 || side > 1024) return 0;
    @autoreleasepool {
        NSString *s = [[[NSString alloc] initWithBytes:id length:n encoding:NSUTF8StringEncoding] autorelease], *at = [s hasPrefix:@"/"] ? s : s ? [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:s].path : nil;
        NSImage *i = at && [NSFileManager.defaultManager fileExistsAtPath:at] ? [NSWorkspace.sharedWorkspace iconForFile:at] : nil; if (!i) return 0;
        CGColorSpaceRef c = CGColorSpaceCreateWithName(kCGColorSpaceSRGB); memset(to, 0, (size_t)side * side * 4);
        CGContextRef g = CGBitmapContextCreate(to, side, side, 8, (size_t)side * 4, c, (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little); CGColorSpaceRelease(c); if (!g) return 0;
        [NSGraphicsContext saveGraphicsState]; NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:g flipped:NO]; NSGraphicsContext.currentContext.imageInterpolation = NSImageInterpolationHigh;
        [i drawInRect:NSMakeRect(0, 0, side, side) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1]; [NSGraphicsContext restoreGraphicsState]; CGContextRelease(g); return 1;
    }
}
/// `b` as a PNG, whose length is answered, and which is put into `to` when it has room there. 0: it is no picture.
extern "C" long long lens_png(const unsigned char *b, unsigned long long n, unsigned char *to, unsigned long long room) {
    static NSMutableData *out;
    if (!out) @autoreleasepool {
        CGImageSourceRef s = CGImageSourceCreateWithData((__bridge CFDataRef)[NSData dataWithBytesNoCopy:(void *)b length:n freeWhenDone:NO], nullptr); if (!s) return 0;
        NSDictionary *is = [(NSDictionary *)CGImageSourceCopyPropertiesAtIndex(s, 0, nullptr) autorelease]; double w = [is[(id)kCGImagePropertyPixelWidth] doubleValue], h = [is[(id)kCGImagePropertyPixelHeight] doubleValue];
        // As much as `pixels` takes.
        if (w >= 1 && h >= 1 && w * h <= 1 << 26) { out = [NSMutableData new]; CGImageDestinationRef d = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)out, (__bridge CFStringRef)UTTypePNG.identifier, 1, nullptr); if (d) { CGImageDestinationAddImageFromSource(d, s, 0, nullptr); if (!CGImageDestinationFinalize(d)) out.length = 0; CFRelease(d); } }
        CFRelease(s);
    }
    if (out.length && out.length <= room) memcpy(to, out.bytes, out.length);
    return (long long)out.length;
}
