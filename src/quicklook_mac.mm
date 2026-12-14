// Apple's own Quick Look panel, the one Finder opens with the space bar: it
// shows every page of a document and every sheet of a spreadsheet, sharp,
// which no picture of a first page does. Folio leads it: the panel shows the
// item selected, and its arrow keys move Folio's selection.
#import <AppKit/AppKit.h>
#import <Quartz/Quartz.h>
#include <objc/runtime.h>

#include <QString>
#include <functional>

static std::function<void(int, int)> s_arrow;
static std::function<void()> s_closed;

@interface FolioQuickLook : NSObject <QLPreviewPanelDataSource, QLPreviewPanelDelegate>
@property(retain) NSURL *url;
- (void)panelClosing:(NSNotification *)note;
@end

static FolioQuickLook *s_look = nil;

static void closed() {
    if (!s_look.url)
        return;
    s_look.url = nil;
    // The answer may end this panel's use here: take it first.
    const auto done = std::move(s_closed);
    s_closed = nullptr;
    s_arrow = nullptr;
    if (done)
        done();
}

@implementation FolioQuickLook
- (NSInteger)numberOfPreviewItemsInPreviewPanel:(QLPreviewPanel *)panel {
    (void)panel;
    return self.url ? 1 : 0;
}

- (id<QLPreviewItem>)previewPanel:(QLPreviewPanel *)panel previewItemAtIndex:(NSInteger)index {
    (void)panel;
    (void)index;
    return self.url;
}

// The keys the panel has no use for itself: the arrows move the selection
// in Folio, as they do in Finder, and the space bar closes the panel.
- (BOOL)previewPanel:(QLPreviewPanel *)panel handleEvent:(NSEvent *)event {
    if (event.type != NSEventTypeKeyDown)
        return NO;
    switch (event.keyCode) {
    case 126: if (s_arrow) s_arrow(0, -1); return YES; // Up
    case 125: if (s_arrow) s_arrow(0, 1); return YES;  // Down
    case 123: if (s_arrow) s_arrow(-1, 0); return YES; // Left
    case 124: if (s_arrow) s_arrow(1, 0); return YES;  // Right
    case 49: [panel close]; return YES;                // Space
    default: return NO;
    }
}

- (void)panelClosing:(NSNotification *)note {
    (void)note;
    closed();
}
@end

// Qt keeps the application's delegate, which the panel asks, at the end of
// the responder chain, whether anything here leads it.
static BOOL acceptsPanel(id, SEL, QLPreviewPanel *) {
    return s_look && s_look.url;
}

static void beginPanel(id, SEL, QLPreviewPanel *panel) {
    panel.dataSource = s_look;
    panel.delegate = s_look;
}

static void endPanel(id, SEL, QLPreviewPanel *panel) {
    if (panel.dataSource == s_look) {
        panel.dataSource = nil;
        panel.delegate = nil;
    }
    // Let go because it closed, by a way that sent no word of it.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (s_look.url && ![[QLPreviewPanel sharedPreviewPanel] isVisible])
            closed();
    });
}

static void setUp() {
    if (s_look)
        return;
    s_look = [[FolioQuickLook alloc] init];
    if (id delegate = [NSApp delegate]) {
        Class kind = [delegate class];
        const char *asks = [[NSString stringWithFormat:@"%s@:@", @encode(BOOL)] UTF8String];
        class_addMethod(kind, @selector(acceptsPreviewPanelControl:), (IMP)acceptsPanel, asks);
        class_addMethod(kind, @selector(beginPreviewPanelControl:), (IMP)beginPanel, "v@:@");
        class_addMethod(kind, @selector(endPreviewPanelControl:), (IMP)endPanel, "v@:@");
    }
}

bool folioMacQuickLookOpen() {
    return s_look && s_look.url && [QLPreviewPanel sharedPreviewPanelExists]
        && [[QLPreviewPanel sharedPreviewPanel] isVisible];
}

// Shows `path` in the Quick Look panel, opening it if it's closed. `arrow`
// hears the arrow keys pressed in it (across, down); `closed` hears it close
// by any way but folioMacQuickLookClose().
void folioMacQuickLook(const QString &path, std::function<void(int, int)> arrow, std::function<void()> closedHere) {
    @autoreleasepool {
        setUp();
        // Another window's panel becomes this one's.
        if (s_look.url && s_closed) {
            const auto before = std::move(s_closed);
            s_closed = nullptr;
            before();
        }
        s_arrow = std::move(arrow);
        s_closed = std::move(closedHere);
        s_look.url = [NSURL fileURLWithPath:path.toNSString()];
        QLPreviewPanel *panel = [QLPreviewPanel sharedPreviewPanel];
        [[NSNotificationCenter defaultCenter] removeObserver:s_look name:NSWindowWillCloseNotification object:panel];
        [[NSNotificationCenter defaultCenter] addObserver:s_look
                                                 selector:@selector(panelClosing:)
                                                     name:NSWindowWillCloseNotification
                                                   object:panel];
        if (![panel isVisible])
            [panel makeKeyAndOrderFront:nil];
        // Nothing in the responder chain took it: lead it directly.
        if (panel.dataSource != s_look) {
            panel.dataSource = s_look;
            panel.delegate = s_look;
        }
        [panel reloadData];
    }
}

// Shows another item in the panel while it's open.
void folioMacQuickLookShow(const QString &path) {
    @autoreleasepool {
        if (!folioMacQuickLookOpen())
            return;
        s_look.url = [NSURL fileURLWithPath:path.toNSString()];
        [[QLPreviewPanel sharedPreviewPanel] reloadData];
    }
}

void folioMacQuickLookClose() {
    @autoreleasepool {
        if (!s_look || !s_look.url)
            return;
        s_look.url = nil;
        s_closed = nullptr;
        s_arrow = nullptr;
        if ([QLPreviewPanel sharedPreviewPanelExists])
            [[QLPreviewPanel sharedPreviewPanel] orderOut:nil];
    }
}
