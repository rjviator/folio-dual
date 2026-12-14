// What Finder knows that a folder listing doesn't: the name it shows for a
// path (iCloud Drive, an app's iCloud folder), an app's icon, and how to
// start an app.
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <QImage>
#include <QString>

QString folioMacDisplayName(const QString &path) {
    @autoreleasepool {
        NSString *name = [[NSFileManager defaultManager] displayNameAtPath:path.toNSString()];
        return name ? QString::fromNSString(name) : QString();
    }
}

// The icon Finder shows for `path`, `pixels` square.
QImage folioMacIcon(const QString &path, int pixels) {
    if (pixels <= 0)
        return {};
    @autoreleasepool {
        NSImage *icon = [[NSWorkspace sharedWorkspace] iconForFile:path.toNSString()];
        if (!icon)
            return {};
        QImage image(pixels, pixels, QImage::Format_ARGB32_Premultiplied);
        image.fill(Qt::transparent);
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef cg = CGBitmapContextCreate(image.bits(), pixels, pixels, 8, image.bytesPerLine(), space,
                                                kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
        CGColorSpaceRelease(space);
        if (!cg)
            return {};
        NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithCGContext:cg flipped:NO];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:context];
        [icon drawInRect:NSMakeRect(0, 0, pixels, pixels)
                fromRect:NSZeroRect
               operation:NSCompositingOperationSourceOver
                fraction:1.0];
        [NSGraphicsContext restoreGraphicsState];
        CGContextRelease(cg);
        return image;
    }
}

// Starts the app at `path`, or brings it forward when it's running.
bool folioMacOpenApp(const QString &path) {
    @autoreleasepool {
        return [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:path.toNSString()]];
    }
}
