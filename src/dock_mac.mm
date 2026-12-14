// The Dock's menu for Folio Dual: New Window, as Finder has, above the
// system's own entries. Qt keeps the application's delegate; its answer for
// the Dock's menu is given here.
#import <AppKit/AppKit.h>
#include <objc/runtime.h>

#include <QString>
#include <functional>

static std::function<void()> s_newWindow;
static NSMenu *s_dockMenu = nil;

@interface FolioDockTarget : NSObject
- (void)newWindow:(id)sender;
@end

@implementation FolioDockTarget
- (void)newWindow:(id)sender {
    (void)sender;
    if (s_newWindow)
        s_newWindow();
}
@end

static NSMenu *folioDockMenu(id, SEL, NSApplication *) {
    return s_dockMenu;
}

bool folioMacDockMenu(const QString &title, std::function<void()> newWindow) {
    id delegate = [NSApp delegate];
    if (!delegate)
        return false;
    s_newWindow = std::move(newWindow);
    static FolioDockTarget *target = [[FolioDockTarget alloc] init];
    s_dockMenu = [[NSMenu alloc] initWithTitle:@""];
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title.toNSString() action:@selector(newWindow:) keyEquivalent:@""];
    item.target = target;
    [s_dockMenu addItem:item];
    class_replaceMethod([delegate class], @selector(applicationDockMenu:), (IMP)folioDockMenu, "@@:@");
    return true;
}
