import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "Format.js" as Format

// The large look at one file (Space in Folio, or `folio preview FILE`):
// pictures at full size, video and audio playing, PDFs to scroll through,
// text to read. Arrows step through the folder, Enter opens the file in its
// app, Space or Escape closes.
ApplicationWindow {
    id: win
    // Never bigger than the screen it opens on: smaller screens keep a margin
    // all around, the bar included.
    width: Math.min(1100, Math.round(Screen.width * 0.85))
    height: Math.min(760, Math.round(Screen.height * 0.85))
    minimumWidth: 480
    minimumHeight: 360
    visible: true
    title: Format.shown(previewer.item.name, previewer.item.kind) || qsTr("Files")
    color: theme.darkBackground

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.foreground: theme.foreground
    Material.background: theme.background
    Material.roundedScale: theme.radius

    // Right-to-left languages mirror the window, its menus and tooltips
    // included: they live in the window's overlay, outside its other items.
    // The Translator sets the application's layout direction.
    LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    property bool helpVisible: false

    readonly property bool rtl: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property var item: previewer.item
    readonly property bool invalidLink: !!item && !!item.invalidLink
    readonly property string viewer: previewer.viewer
    // Whatever is showing; zooming, scrolling and playback keys go to it when
    // it knows how.
    readonly property var view: body.view

    function call(name, arg) {
        if (win.view && typeof win.view[name] === "function")
            win.view[name](arg)
    }

    // Opened in its app, the file needs no preview: the window closes, as Quick Look's does.
    Connections {
        target: previewer
        function onOpened() { Qt.quit() }
    }

    Shortcut { sequences: ["Space", "Escape"]; context: Qt.ApplicationShortcut; onActivated: win.helpVisible ? win.helpVisible = false : Qt.quit() }
    Shortcut { sequence: "?"; context: Qt.ApplicationShortcut; onActivated: win.helpVisible = !win.helpVisible }
    // The folder's files run right to left when mirrored, so Left is next.
    Shortcut { sequence: "Left"; enabled: !win.helpVisible; context: Qt.ApplicationShortcut; onActivated: win.rtl ? previewer.next() : previewer.previous() }
    Shortcut { sequence: "Right"; enabled: !win.helpVisible; context: Qt.ApplicationShortcut; onActivated: win.rtl ? previewer.previous() : previewer.next() }
    Shortcut { objectName: "openShortcut"; sequences: ["Return", "Enter"]; enabled: !win.helpVisible && !win.invalidLink; context: Qt.ApplicationShortcut; onActivated: previewer.open() }
    // ↑ and ↓ scroll what's taller than the window (a long text, a zoomed
    // picture, a PDF); anything that fits moves to the item above or below,
    // as the arrows do in the folder.
    function upDown(direction) {
        // A text still being read looks short; stepping past it then would
        // skip a long one. The next press, once it's in, knows which.
        if (previewer.readingText)
            return
        const v = win.view
        const scrolls = v && typeof v.scroll === "function"
            && (v.scrolls !== undefined ? v.scrolls : v.contentHeight > v.height + 1)
        if (scrolls)
            v.scroll(direction)
        else
            previewer.stepRow(direction)
    }
    Shortcut { sequences: ["Up"]; enabled: !win.helpVisible; context: Qt.ApplicationShortcut; onActivated: win.upDown(-1) }
    Shortcut { sequences: ["Down"]; enabled: !win.helpVisible; context: Qt.ApplicationShortcut; onActivated: win.upDown(1) }
    Shortcut { sequences: [StandardKey.MoveToPreviousPage]; enabled: !win.helpVisible; context: Qt.ApplicationShortcut; onActivated: win.call("page", -1) }
    Shortcut { sequences: [StandardKey.MoveToNextPage]; enabled: !win.helpVisible; context: Qt.ApplicationShortcut; onActivated: win.call("page", 1) }
    Shortcut { sequences: [StandardKey.ZoomIn, "Ctrl+="]; enabled: !win.helpVisible; context: Qt.ApplicationShortcut; onActivated: win.call("zoomBy", 1.25) }
    Shortcut { sequences: [StandardKey.ZoomOut]; enabled: !win.helpVisible; context: Qt.ApplicationShortcut; onActivated: win.call("zoomBy", 0.8) }
    Shortcut { sequence: "Ctrl+0"; enabled: !win.helpVisible; context: Qt.ApplicationShortcut; onActivated: win.call("fit") }
    Shortcut { sequence: "K"; enabled: !win.helpVisible; context: Qt.ApplicationShortcut; onActivated: win.call("toggle") }
    Shortcut { sequence: "Shift+Left"; enabled: !win.helpVisible; context: Qt.ApplicationShortcut; onActivated: win.call("seek", -5) }
    Shortcut { sequence: "Shift+Right"; enabled: !win.helpVisible; context: Qt.ApplicationShortcut; onActivated: win.call("seek", 5) }
    Shortcut { sequences: [StandardKey.Copy]; enabled: !win.helpVisible; context: Qt.ApplicationShortcut; onActivated: win.call("copy") }

    Item {
        anchors.fill: parent

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // What it is, where it sits in the folder, and the way out.
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: Math.max(Math.round(60 * theme.textScale), Math.ceil(headerRow.implicitHeight) + 12)
                color: theme.background

                RowLayout {
                    id: headerRow
                    anchors.fill: parent
                    anchors.leftMargin: 24
                    anchors.rightMargin: 12
                    spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 2
                        // Aligned explicitly, so that they're mirrored: left
                        // as they are, a Latin name would stay on the left.
                        FolioText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignLeft
                            text: Format.shown(win.item.name, win.item.kind)
                            color: theme.brightForeground
                            size: 15
                            font.weight: Font.DemiBold
                            elide: Text.ElideMiddle
                        }
                        FolioText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignLeft
                            text: {
                                translator.language // Re-read when the language (and so its units, digits, and type name) changes.
                                return Format.summary(win.item, previewer.type)
                            }
                            color: theme.secondaryForeground
                            size: 12
                            elide: Text.ElideRight
                        }
                    }

                    FolioText {
                        // Hide the counter in very narrow windows at large text
                        // scales so the title and action buttons never collide.
                        visible: previewer.count > 1
                            && implicitWidth + 4 * openButton.implicitWidth + 5 * headerRow.spacing + 100 <= headerRow.width
                        text: {
                            translator.language
                            return qsTr("%1 of %2").arg(Format.integer(previewer.index + 1))
                                                   .arg(Format.integer(previewer.count))
                        }
                        color: theme.secondaryForeground
                        size: 12
                    }
                    // Mirrored, Next sits left of Previous; each points away
                    // from the other, at the key that does the same.
                    IconButton {
                        glyph: win.rtl ? "forward" : "back"
                        text: qsTr("Previous (%1)").arg(win.rtl ? "→" : "←")
                        enabled: previewer.index > 0
                        onClicked: previewer.previous()
                    }
                    IconButton {
                        glyph: win.rtl ? "back" : "forward"
                        text: qsTr("Next (%1)").arg(win.rtl ? "←" : "→")
                        enabled: previewer.index + 1 < previewer.count
                        onClicked: previewer.next()
                    }
                    IconButton { id: openButton; objectName: "openButton"; glyph: "open"; text: qsTr("Open (⏎)"); enabled: !win.invalidLink; onClicked: previewer.open() }
                    IconButton { glyph: "close"; text: qsTr("Close"); onClicked: Qt.quit() }
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.alpha(theme.foreground, 0.12) }
            }

            PreviewBody {
                id: body
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
        }

        // The mouse's back and forward thumb buttons step through the folder.
        MouseArea {
            anchors.fill: parent
            enabled: !win.helpVisible
            acceptedButtons: Qt.BackButton | Qt.ForwardButton
            onPressed: mouse => mouse.button === Qt.BackButton ? previewer.previous() : previewer.next()
        }

        Loader {
            id: helpLoader
            anchors.fill: parent
            active: win.helpVisible
            visible: active
            source: "HelpOverlay.qml"
            onLoaded: {
                item.groups = Qt.binding(() => [{ title: qsTr("Preview"), shortcuts: [
                    [qsTr("Previous / next file"), (win.rtl ? [["→"], ["←"]] : [["←"], ["→"]]).concat([["↑"], ["↓"]])],
                    [qsTr("Open in its app"), [["⏎"]]],
                    [qsTr("Scroll"), [["↑", "↓"], ["Page Up"], ["Page Down"]]],
                    [qsTr("Zoom in / out"), [["Ctrl", "="], ["Ctrl", "-"]]],
                    [qsTr("Fit to the window"), [["Ctrl", "0"]]],
                    [qsTr("Play or pause"), [["K"]]],
                    [qsTr("Back / ahead 5 seconds"), [["Shift", "←"], ["Shift", "→"]]],
                    [qsTr("Close"), [["Space"], ["Escape"]]]
                ]}])
                item.forceActiveFocus()
            }
        }
        Connections {
            target: helpLoader.item
            function onDismissed() { win.helpVisible = false }
        }
    }
}
