// The Mac's own Trash, asked of the system: it finds the right one for the
// drive the item is on, and says where in it the item went.
#import <Foundation/Foundation.h>

#include <QString>

QString folioMacTrash(const QString &path, QString *error) {
    @autoreleasepool {
        NSURL *item = [NSURL fileURLWithPath:path.toNSString()];
        NSURL *went = nil;
        NSError *problem = nil;
        if (![[NSFileManager defaultManager] trashItemAtURL:item resultingItemURL:&went error:&problem] || !went) {
            if (error)
                *error = problem ? QString::fromNSString(problem.localizedDescription) : QString();
            return {};
        }
        return QString::fromNSString(went.path);
    }
}
