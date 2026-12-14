// The name Finder shows for a path, which for some of the Mac's own folders
// (iCloud Drive, an app's iCloud folder) isn't the name on disk.
#import <Foundation/Foundation.h>
#include <QString>

QString folioMacDisplayName(const QString &path) {
    @autoreleasepool {
        NSString *name = [[NSFileManager defaultManager] displayNameAtPath:path.toNSString()];
        return name ? QString::fromNSString(name) : QString();
    }
}
