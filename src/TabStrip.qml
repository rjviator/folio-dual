import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// One side's tabs, under its path bar: a tab per folder pane, a button for
// another, and the tab sets (named groups of tabs, both sides', to come back
// to). The tab shown is filled in; the side with the keyboard has the accent.
Rectangle {
    id: strip

    property string side: "left"
    readonly property var host: ApplicationWindow.window
    readonly property var tabs: !host ? [] : side === "right" ? host.rightTabs : host.leftTabs
    readonly property int current: !host ? 0 : side === "right" ? host.rightIndex : host.leftIndex
    readonly property bool activeSide: !!host && host.activeSide === side
    // The last tab on the left can't be closed; the last on the right closes the split.
    readonly property bool closable: side === "right" || tabs.length > 1
    // The tab sets' button sits once, at the far end: on the right side's
    // strip while there is one. (Split and preview are on the path bar.)
    readonly property bool last: !!host && (side === "right" || !host.split)
    // The tab being dragged, by where it is now.
    property int dragIndex: -1

    // The tab at a point of the window, for a tab dropped from the other side.
    function indexAtScene(x, y) {
        const p = list.mapFromItem(null, x, y)
        if (p.y < 0 || p.y >= list.height)
            return -1
        return list.indexAt(p.x + list.contentX, list.height / 2)
    }

    height: host ? host.tabStripHeight : 0
    visible: height > 0
    color: theme.chrome
    Rectangle { width: parent.width; height: 1; color: theme.hairline }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.hairline }

    function label(pane) {
        const backend = pane ? pane.paneBackend : null
        if (!backend)
            return ""
        if (backend.title && backend.title.length > 0)
            return backend.title
        const parts = backend.path.split("/").filter(s => s.length > 0)
        return parts.length > 0 ? parts[parts.length - 1] : "/"
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 0
        anchors.rightMargin: 6
        spacing: 2

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // A tab drags along the strip to change the order, and off it
            // to the other side. It's the strip's drag, not the tab's: the
            // tabs are made again each time the order changes.
            DragHandler {
                id: tabDrag
                target: null
                acceptedButtons: Qt.LeftButton
                cursorShape: active ? Qt.ClosedHandCursor : Qt.ArrowCursor
                property point scenePoint
                onActiveChanged: {
                    if (active) {
                        strip.dragIndex = list.indexAt(centroid.pressPosition.x + list.contentX, list.height / 2)
                        if (strip.dragIndex >= 0)
                            strip.host.selectTab(strip.side, strip.dragIndex)
                        return
                    }
                    const index = strip.dragIndex
                    const to = strip.host.tabDropSide
                    strip.dragIndex = -1
                    strip.host.tabDropSide = ""
                    if (index >= 0 && to.length > 0 && to !== strip.side) {
                        const other = strip.host.stripFor(to)
                        strip.host.moveTabAcross(strip.side, index, strip.host.split && other ? other.indexAtScene(scenePoint.x, scenePoint.y) : -1)
                    }
                }
                onCentroidChanged: {
                    if (!active || strip.dragIndex < 0)
                        return
                    scenePoint = centroid.scenePosition
                    const to = strip.host.tabDropTarget(strip.side, scenePoint.x, scenePoint.y)
                    strip.host.tabDropSide = to
                    if (to.length > 0)
                        return
                    const over = list.indexAt(centroid.position.x + list.contentX, list.height / 2)
                    if (over >= 0 && over !== strip.dragIndex) {
                        strip.host.moveTab(strip.side, strip.dragIndex, over)
                        strip.dragIndex = over
                    }
                }
            }
            WheelHandler {
                onWheel: wheel => {
                    const by = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x
                    list.contentX = Math.max(0, Math.min(list.contentX - by / 2, Math.max(0, list.contentWidth - list.width)))
                }
            }

        ListView {
            id: list
            anchors.fill: parent
            interactive: false
            orientation: ListView.Horizontal
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            spacing: 0
            model: strip.tabs
            currentIndex: strip.current
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

            readonly property real tabWidth: {
                const n = Math.max(1, strip.tabs.length)
                return Math.max(Math.round(64 * theme.textScale),
                                Math.min(Math.round(220 * theme.textScale), Math.floor((width - (n - 1) * spacing) / n)))
            }

            delegate: Item {
                id: tab
                required property var modelData
                required property int index
                readonly property bool shown: index === strip.current
                width: list.tabWidth
                height: list.height

                // The tab shown is a card of the files' own ground, open
                // to them below, under an edge in the accent on the side
                // with the keyboard and in grey on the other. The rest
                // stay on the strip, a line between them.
                Rectangle {
                    objectName: "tabCard"
                    anchors.fill: parent
                    anchors.topMargin: 1
                    color: drop.lit ? Qt.tint(theme.background, Qt.alpha(theme.accent, 0.30))
                         : tab.shown ? theme.background
                         : hover.hovered ? Qt.alpha(theme.foreground, 0.07) : "transparent"
                    border.width: drop.lit || tab.index === strip.dragIndex ? 2 : 0
                    border.color: theme.accent
                    Rectangle {
                        objectName: "tabEdge"
                        visible: tab.shown
                        width: parent.width
                        height: 3
                        color: strip.activeSide ? theme.accent : Qt.alpha(theme.foreground, 0.42)
                    }
                }
                Rectangle {
                    anchors.right: parent.right
                    y: tab.shown ? 1 : 7
                    width: 1
                    height: tab.shown ? parent.height - 1 : parent.height - 14
                    color: theme.hairline
                }
                Rectangle {
                    visible: tab.shown && tab.index > 0
                    y: 1
                    width: 1
                    height: parent.height - 1
                    color: theme.hairline
                }
                // Files dropped on a tab land in its folder; held over it,
                // they bring the tab forward.
                ItemDrop {
                    id: drop
                    folder: tab.modelData && tab.modelData.paneBackend && tab.modelData.paneBackend.path.startsWith("/")
                            ? tab.modelData.paneBackend.path : ""
                    ops: tab.modelData ? tab.modelData.paneFileOps : null
                    springs: !tab.shown
                    onOpened: strip.host.selectTab(strip.side, tab.index)
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 4
                    anchors.topMargin: 3
                    anchors.bottomMargin: 3
                    spacing: 6
                    Glyph {
                        name: "folder"
                        size: 14
                        color: tab.shown && strip.activeSide ? theme.accent : theme.secondaryForeground
                        fill: tab.shown && strip.activeSide ? Qt.alpha(theme.accent, 0.25) : "transparent"
                    }
                    FolioText {
                        Layout.fillWidth: true
                        text: strip.label(tab.modelData)
                        size: 13
                        elide: Text.ElideRight
                        color: tab.shown ? theme.brightForeground : Qt.tint(theme.secondaryForeground, Qt.alpha(theme.foreground, 0.35))
                        font.weight: tab.shown ? Font.DemiBold : Font.Normal
                    }
                    IconButton {
                        implicitWidth: Math.round(22 * theme.textScale)
                        implicitHeight: Math.round(22 * theme.textScale)
                        glyph: "close"
                        glyphSize: 12
                        quiet: true
                        opacity: strip.closable && (hover.hovered || tab.shown) ? 1 : 0
                        enabled: strip.closable
                        text: qsTr("Close tab (Ctrl+W)")
                        onClicked: strip.host.closeTabAt(strip.side, tab.index)
                    }
                }
                HoverHandler { id: hover }
                TapHandler { onTapped: strip.host.selectTab(strip.side, tab.index) }
                TapHandler {
                    acceptedButtons: Qt.MiddleButton
                    onTapped: if (strip.closable) strip.host.closeTabAt(strip.side, tab.index)
                }
            }
        }
        }

        IconButton {
            implicitWidth: Math.round(30 * theme.textScale)
            implicitHeight: Math.round(30 * theme.textScale)
            glyph: "plus"
            glyphSize: 15
            quiet: true
            text: qsTr("New tab (Ctrl+T)")
            onClicked: {
                const from = strip.tabs[strip.current]
                strip.host.newTab(strip.side, from ? from.paneBackend.path : places.home, from)
            }
        }
        IconButton {
            id: setsButton
            visible: strip.last
            implicitWidth: Math.round(30 * theme.textScale)
            implicitHeight: Math.round(30 * theme.textScale)
            glyph: "tabset"
            glyphSize: 15
            quiet: true
            active: setsMenu.visible
            text: qsTr("Tab sets")
            onClicked: setsMenu.popup(setsButton, 0, setsButton.height + 2)
        }
    }

    FolioMenu {
        id: setsMenu
        Instantiator {
            model: strip.host ? strip.host.tabSets : []
            delegate: FolioMenuItem {
                required property var modelData
                text: modelData.name
                onTriggered: strip.host.openTabSet(modelData.name)
            }
            onObjectAdded: (index, object) => setsMenu.insertItem(index, object)
            onObjectRemoved: (index, object) => setsMenu.removeItem(object)
        }
        MenuSeparator { visible: !!strip.host && strip.host.tabSets.length > 0; height: visible ? implicitHeight : 0 }
        FolioMenuItem {
            text: qsTr("Save These Tabs as a Set…")
            onTriggered: namePrompt.ask()
        }
        FolioMenu {
            id: removeMenu
            title: qsTr("Remove a Set")
            enabled: !!strip.host && strip.host.tabSets.length > 0
            Instantiator {
                model: strip.host ? strip.host.tabSets : []
                delegate: FolioMenuItem {
                    required property var modelData
                    text: modelData.name
                    onTriggered: strip.host.removeTabSet(modelData.name)
                }
                onObjectAdded: (index, object) => removeMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => removeMenu.removeItem(object)
            }
        }
    }

    // Asks what to call a tab set. A name already in use replaces that set.
    Popup {
        id: namePrompt
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        focus: true
        padding: 20
        width: Math.round(380 * theme.textScale)
        enter: null
        exit: null
        function ask() { nameField.text = ""; open(); nameField.forceActiveFocus() }
        function accept() {
            if (nameField.text.trim().length === 0)
                return
            strip.host.saveTabSet(nameField.text)
            close()
        }
        background: Rectangle {
            color: theme.background
            radius: theme.radius
            border.width: 1
            border.color: Qt.alpha(theme.foreground, 0.18)
        }
        contentItem: ColumnLayout {
            spacing: 14
            FolioText {
                text: qsTr("Name this tab set")
                color: theme.brightForeground
                size: 15
                font.weight: Font.DemiBold
            }
            FolioText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("Keeps the tabs open on both sides. A name already in use replaces that set.")
                color: theme.secondaryForeground
                size: 12
            }
            PlainField {
                id: nameField
                Layout.fillWidth: true
                placeholderText: qsTr("Name")
                onAccepted: namePrompt.accept()
                Keys.onEscapePressed: namePrompt.close()
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 8
                PlainButton { text: qsTr("Cancel"); onClicked: namePrompt.close() }
                PlainButton { text: qsTr("Save"); enabled: nameField.text.trim().length > 0; onClicked: namePrompt.accept() }
            }
        }
    }
}
