// What macOS knows that a folder listing doesn't: the name Finder shows for a
// path (iCloud Drive, an app's iCloud folder), an app's icon, a file's
// Quick Look picture, and which apps open what.
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#import <QuickLookThumbnailing/QuickLookThumbnailing.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <QImage>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <atomic>
#include <memory>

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

static QImage imageFrom(CGImageRef picture) {
    const int width = int(CGImageGetWidth(picture)), height = int(CGImageGetHeight(picture));
    if (width <= 0 || height <= 0)
        return {};
    QImage image(width, height, QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(image.bits(), width, height, 8, image.bytesPerLine(), space,
                                            kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGColorSpaceRelease(space);
    if (!cg)
        return {};
    CGContextDrawImage(cg, CGRectMake(0, 0, width, height), picture);
    CGContextRelease(cg);
    return image;
}

// The picture Quick Look makes of a file (a PDF's or document's first page,
// a video's frame), no larger than `pixels` on a side; null when it has
// none of its own. Waits for it, so never from the main thread.
QImage folioMacThumbnail(const QString &path, int pixels) {
    if (pixels <= 0)
        return {};
    @autoreleasepool {
        NSURL *url = [NSURL fileURLWithPath:path.toNSString()];
        QLThumbnailGenerationRequest *request =
            [[[QLThumbnailGenerationRequest alloc] initWithFileAtURL:url
                                                                size:CGSizeMake(pixels, pixels)
                                                               scale:1.0
                                                 representationTypes:QLThumbnailGenerationRequestRepresentationTypeThumbnail]
                autorelease];
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        // Shared with the answer, which may come after the wait is given up.
        struct Answer {
            std::atomic<CGImageRef> picture{nullptr};
            std::atomic<bool> gone{false};
        };
        auto answer = std::make_shared<Answer>();
        [[QLThumbnailGenerator sharedGenerator]
            generateBestRepresentationForRequest:request
                               completionHandler:^(QLThumbnailRepresentation *made, NSError *) {
                                   if (made && made.CGImage && !answer->gone)
                                       answer->picture = CGImageRetain(made.CGImage);
                                   dispatch_semaphore_signal(done);
                               }];
        const bool answered = dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0;
        dispatch_release(done);
        if (!answered) {
            answer->gone = true;
            [[QLThumbnailGenerator sharedGenerator] cancelRequest:request];
        }
        CGImageRef picture = answer->picture.exchange(nullptr);
        if (!picture)
            return {};
        const QImage image = imageFrom(picture);
        CGImageRelease(picture);
        return image;
    }
}

static QString appName(NSURL *app) {
    QString name = QString::fromNSString([[NSFileManager defaultManager] displayNameAtPath:app.path]);
    if (name.endsWith(QLatin1String(".app"), Qt::CaseInsensitive))
        name.chop(4);
    return name;
}

// Opens a file in the app macOS has for it, or starts an app (bringing it
// forward when it's running). False when there's no app for it.
bool folioMacOpen(const QString &path) {
    @autoreleasepool {
        return [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:path.toNSString()]];
    }
}

// Opens a file in the app at `app`.
void folioMacOpenWith(const QString &path, const QString &app) {
    @autoreleasepool {
        [[NSWorkspace sharedWorkspace] openURLs:@[[NSURL fileURLWithPath:path.toNSString()]]
                           withApplicationAtURL:[NSURL fileURLWithPath:app.toNSString()]
                                  configuration:[NSWorkspaceOpenConfiguration configuration]
                              completionHandler:nil];
    }
}

static UTType *typeFor(const QString &path, const QString &mime) {
    if (!path.isEmpty()) {
        UTType *type = nil;
        if ([[NSURL fileURLWithPath:path.toNSString()] getResourceValue:&type forKey:NSURLContentTypeKey error:nil] && type)
            return type;
    }
    return mime.isEmpty() ? nil : [UTType typeWithMIMEType:mime.toNSString()];
}

// The apps that open a file (or, with no file, a type): {id, name,
// isDefault}, the default first. An app's id is where it is.
QVariantList folioMacAppsFor(const QString &path, const QString &mime) {
    @autoreleasepool {
        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        NSArray<NSURL *> *apps = nil;
        NSURL *usual = nil;
        if (!path.isEmpty() && [[NSFileManager defaultManager] fileExistsAtPath:path.toNSString()]) {
            NSURL *url = [NSURL fileURLWithPath:path.toNSString()];
            apps = [workspace URLsForApplicationsToOpenURL:url];
            usual = [workspace URLForApplicationToOpenURL:url];
        } else if (UTType *type = typeFor({}, mime)) {
            apps = [workspace URLsForApplicationsToOpenContentType:type];
            usual = [workspace URLForApplicationToOpenContentType:type];
        }
        QVariantList list;
        const QString usualPath = usual ? QString::fromNSString(usual.path) : QString();
        if (usual)
            list << QVariantMap{{"id", usualPath}, {"name", appName(usual)}, {"isDefault", true}};
        for (NSURL *app in apps) {
            const QString id = QString::fromNSString(app.path);
            if (id != usualPath)
                list << QVariantMap{{"id", id}, {"name", appName(app)}, {"isDefault", false}};
        }
        return list;
    }
}

// The name of the app a type opens with, or nothing.
QString folioMacDefaultAppName(const QString &mime) {
    @autoreleasepool {
        UTType *type = typeFor({}, mime);
        // A type macOS has only made up from the name has no app of its own.
        if (!type || type.dynamic)
            return {};
        NSURL *app = [[NSWorkspace sharedWorkspace] URLForApplicationToOpenContentType:type];
        return app ? appName(app) : QString();
    }
}

// Makes the app at `app` what the file's type opens with. False when the
// file's type can't be told.
bool folioMacSetDefaultApp(const QString &path, const QString &app) {
    @autoreleasepool {
        UTType *type = typeFor(path, {});
        if (!type)
            return false;
        [[NSWorkspace sharedWorkspace] setDefaultApplicationAtURL:[NSURL fileURLWithPath:app.toNSString()]
                                                toOpenContentType:type
                                                completionHandler:nil];
        return true;
    }
}
