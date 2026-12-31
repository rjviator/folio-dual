// Files dragged out of Folio Dual the Mac's own way. Qt writes a dragged
// file's address as bare data, which sandboxed apps (Messages, Mail, Notes)
// aren't allowed to open, so they take nothing. Written as NSURLs, the files
// carry the access those apps need, as a drag from Finder does. Folio's own
// panes and sidebar take the drag as they take one from Finder.
#import <AppKit/AppKit.h>

#include <algorithm>

#include <QCoreApplication>
#include <QCursor>
#include <QMouseEvent>
#include <QPointer>
#include <QStringList>
#include <QWindow>

@interface FolioDragSource : NSObject <NSDraggingSource>
@property(nonatomic) QPointer<QWindow> window;
@end

@implementation FolioDragSource
- (NSDragOperation)draggingSession:(NSDraggingSession *)session
    sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    (void)session;
    (void)context;
    // As Folio's Qt drag: copied or linked, never moved by another app.
    return NSDragOperationCopy | NSDragOperationLink;
}

- (void)draggingSession:(NSDraggingSession *)session
           endedAtPoint:(NSPoint)screenPoint
              operation:(NSDragOperation)operation {
    (void)session;
    (void)screenPoint;
    (void)operation;
    // The drag took the button's release; the view that began it still
    // holds it down until it's told.
    QWindow *window = self.window.data();
    if (!window)
        return;
    const QPointF local = window->mapFromGlobal(QCursor::pos());
    QMouseEvent release(QEvent::MouseButtonRelease, local, local, QCursor::pos(), Qt::LeftButton, Qt::NoButton,
                        Qt::NoModifier);
    QCoreApplication::sendEvent(window, &release);
}
@end

static FolioDragSource *s_source = nil;

bool folioMacDragFiles(QWindow *window, const QStringList &paths) {
    if (!window || paths.isEmpty())
        return false;
    @autoreleasepool {
        NSView *view = reinterpret_cast<NSView *>(window->winId());
        NSWindow *nsWindow = view.window;
        if (!view || !nsWindow)
            return false;
        const NSPoint inWindow = [nsWindow mouseLocationOutsideOfEventStream];
        const NSPoint at = [view convertPoint:inWindow fromView:nil];

        NSEvent *event = [NSApp currentEvent];
        if (!event || event.window != nsWindow
            || (event.type != NSEventTypeLeftMouseDragged && event.type != NSEventTypeLeftMouseDown)) {
            event = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDragged
                                       location:inWindow
                                  modifierFlags:[NSEvent modifierFlags]
                                      timestamp:[[NSProcessInfo processInfo] systemUptime]
                                   windowNumber:nsWindow.windowNumber
                                        context:nil
                                    eventNumber:0
                                     clickCount:1
                                       pressure:1];
        }

        // Each file under the pointer as its Finder icon, a few fanned out.
        const CGFloat side = 48;
        NSMutableArray<NSDraggingItem *> *items = [NSMutableArray arrayWithCapacity:paths.size()];
        for (qsizetype i = 0; i < paths.size(); ++i) {
            NSString *path = paths.at(i).toNSString();
            NSURL *url = [NSURL fileURLWithPath:path];
            NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:url];
            const CGFloat shift = std::min<qsizetype>(i, 4) * 6;
            const CGFloat down = view.isFlipped ? shift : -shift;
            NSImage *icon = [[NSWorkspace sharedWorkspace] iconForFile:path];
            [item setDraggingFrame:NSMakeRect(at.x - side / 2 + shift, at.y - side / 2 + down, side, side)
                          contents:icon];
            [items addObject:item];
        }
        if (!s_source)
            s_source = [[FolioDragSource alloc] init];
        s_source.window = window;
        NSDraggingSession *session = [view beginDraggingSessionWithItems:items event:event source:s_source];
        if (!session)
            return false;
        session.animatesToStartingPositionsOnCancelOrFail = YES;
        session.draggingFormation = NSDraggingFormationNone;
        return true;
    }
}
