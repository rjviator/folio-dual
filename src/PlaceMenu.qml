import QtQuick

// The menu of a folder in the sidebar's Home or Pinned section: Rename…,
// Hide (taking it out of Home, until Show in Home in its own menu puts it
// back) or Unpin, and Trash, which with Shift held becomes Delete… (for
// good, after asking).
FolioMenu {
    id: menu
    trackShift: true

    // The sidebar's row for the folder: {name, path}, and whether it's
    // pinned rather than one of home's own.
    property var place: ({})
    property bool pinned: false
    readonly property int pinIndex: pinned ? places.pinned.findIndex(pin => pin.path === place.path) : -1

    signal renameRequested(string path)
    signal newTabRequested(string path)
    signal trashRequested(string path)
    signal deleteRequested(string path)
    signal movePinRequested(string path, string destination)
    signal openRequested(var place)
    signal showRequested(var place)

    // Opens at the pointer (`at`, in the window), or (from the keyboard)
    // beside the row, with its first entry already highlighted. When opened
    // via Shift+F10, ignore the Shift key that opened the menu until it is
    // released and pressed again.
    function show(row, isPinned, near, at, ignoreInitialShift) {
        place = row
        pinned = isPinned
        syncShift(ignoreInitialShift)
        openAt(near, at)
        // The first entry shown: a folder's menu has no Open.
        currentIndex = 0
        for (let i = 0; i < count; ++i)
            if (itemAt(i) && itemAt(i).visible) {
                currentIndex = i
                break
            }
    }

    // A place the system keeps (iCloud Drive) is only opened from here.
    readonly property bool fixed: !!place.fixed
    // A pinned file: opened, shown in its folder, moved among the other
    // pinned files, or unpinned.
    readonly property bool file: !!place.file
    function sameKind(at) { const pin = places.pinned[at]; return !!pin && !!pin.file === menu.file }

    FolioMenuItem {
        shown: menu.file
        text: qsTr("Open")
        onTriggered: menu.openRequested(menu.place)
    }
    FolioMenuItem {
        shown: menu.file
        text: qsTr("Show in Folder")
        onTriggered: menu.showRequested(menu.place)
    }
    FolioMenuItem {
        shown: !menu.fixed && !menu.file
        text: qsTr("Rename…")
        onTriggered: menu.renameRequested(menu.place.path)
    }
    FolioMenuItem {
        shown: !menu.fixed
        text: menu.pinned ? qsTr("Unpin") : qsTr("Hide")
        onTriggered: menu.pinned ? places.unpin(menu.place.path) : places.hideFromHome(menu.place.path)
    }
    FolioMenuItem {
        shown: menu.pinned && places.pinned.length > 1
        enabled: menu.pinIndex > 0 && menu.sameKind(menu.pinIndex - 1)
        text: qsTr("Move Up")
        onTriggered: menu.movePinRequested(menu.place.path, places.pinned[menu.pinIndex - 1].path)
    }
    FolioMenuItem {
        shown: menu.pinned && places.pinned.length > 1
        enabled: menu.pinIndex >= 0 && menu.pinIndex < places.pinned.length - 1 && menu.sameKind(menu.pinIndex + 1)
        text: qsTr("Move Down")
        onTriggered: menu.movePinRequested(menu.place.path, places.pinned[menu.pinIndex + 1].path)
    }
    FolioMenuItem {
        shown: (typeof chooser === "undefined" || !chooser) && !menu.file
        text: qsTr("Open in New Tab")
        onTriggered: menu.newTabRequested(menu.place.path)
    }
    MenuLine { shown: !menu.fixed && !menu.file }
    FolioMenuItem {
        shown: !menu.fixed && !menu.file
        text: menu.shifted ? qsTr("Delete…") : qsTr("Trash")
        onTriggered: menu.shifted ? menu.deleteRequested(menu.place.path) : menu.trashRequested(menu.place.path)
    }
}
