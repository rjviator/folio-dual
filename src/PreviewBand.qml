import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Format.js" as Format

// The preview pane: under both folder panes, a look at the file selected in
// whichever was used last. A slim bar names the file and opens it; the top
// edge drags to make the pane taller or shorter.
Rectangle {
    id: band
    color: theme.darkBackground

    signal resized(real height)
    signal closeRequested()

    readonly property var item: previewer.item
    readonly property bool hasItem: !!item && item.path !== undefined

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Math.round(40 * theme.textScale)
            color: theme.background
            Rectangle { width: parent.width; height: 1; color: Qt.alpha(theme.foreground, 0.12) }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.alpha(theme.foreground, 0.08) }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 6
                spacing: 10

                Glyph {
                    visible: band.hasItem
                    name: band.hasItem ? Format.itemGlyph(band.item) : "file"
                    size: 16
                    color: theme.secondaryForeground
                }
                FolioText {
                    Layout.maximumWidth: Math.round(parent.width * 0.5)
                    text: band.hasItem ? band.item.name : qsTr("Preview")
                    color: theme.brightForeground
                    size: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideMiddle
                }
                FolioText {
                    Layout.fillWidth: true
                    visible: band.hasItem
                    text: {
                        translator.language
                        return band.hasItem ? Format.summary(band.item, previewer.type) : ""
                    }
                    color: theme.secondaryForeground
                    size: 12
                    elide: Text.ElideRight
                }
                Item { Layout.fillWidth: true; visible: !band.hasItem }
                IconButton {
                    glyph: "open"
                    text: qsTr("Open")
                    visible: band.hasItem
                    enabled: band.hasItem && !band.item.invalidLink
                    onClicked: previewer.open()
                }
                IconButton { glyph: "close"; text: qsTr("Hide the preview (Ctrl+Shift+P)"); onClicked: band.closeRequested() }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Made only while there's something to show, and made again for
            // each kind of file, as the preview window's is.
            Loader {
                anchors.fill: parent
                active: band.visible && band.hasItem
                sourceComponent: PreviewBody {}
            }
            FolioText {
                anchors.centerIn: parent
                visible: !band.hasItem
                text: qsTr("Select a file to see it here.")
                color: theme.secondaryForeground
            }
        }
    }

    // The top edge drags, by a grip that shows where. Double-clicked, it
    // goes between a short pane and a tall one.
    signal tallRequested()
    Item {
        id: grip
        anchors.left: parent.left
        anchors.right: parent.right
        y: -6
        height: 16
        z: 10

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 9
            width: 56
            height: 4
            radius: 2
            color: Qt.alpha(theme.foreground, gripArea.containsMouse || gripArea.pressed ? 0.55 : 0.25)
        }
        Rectangle {
            visible: gripArea.containsMouse || gripArea.pressed
            y: 6
            width: parent.width
            height: 2
            color: Qt.alpha(theme.accent, 0.7)
        }
        MouseArea {
            id: gripArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.SizeVerCursor
            preventStealing: true
            property real startY: 0
            property real startHeight: 0
            onPressed: mouse => { startY = mapToItem(null, mouse.x, mouse.y).y; startHeight = band.height }
            onPositionChanged: mouse => {
                if (pressed)
                    band.resized(Math.max(160, startHeight - (mapToItem(null, mouse.x, mouse.y).y - startY)))
            }
            onDoubleClicked: band.tallRequested()
        }
    }
}
