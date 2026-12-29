import QtQuick
import QtQuick.Layouts

// Folio Dual: the list's headings, over its columns. A click sorts by one:
// the name, the size (biggest first), the kind, or the date, which a second
// click turns from newest first to oldest first.
Item {
    id: header

    // The pane's backend, and the list's size step (the picture's width).
    required property var target
    property real zoom: 1
    readonly property string mode: target.folder.sortMode

    // As FileRow lays a row out, so the headings sit over what they name.
    readonly property bool tree: target.folder.expandable
    readonly property int picture: Math.round(20 * zoom * theme.textScale)
    readonly property int metaWidth: Math.round(96 * theme.textScale)
    readonly property int leadingWidth: (tree ? 4 + Math.round(18 * theme.textScale) + 4 : 14) + picture + 12
    readonly property int minWidthForSize: leadingWidth + 120 + (12 + metaWidth) + 14
    readonly property int minWidthForDate: minWidthForSize + (24 + metaWidth)
    readonly property int kindWidth: Math.round(140 * theme.textScale)
    readonly property int minWidthForKind: minWidthForDate + (24 + kindWidth)
    readonly property bool showKind: width >= Math.max(Math.round(640 * theme.textScale), minWidthForKind)
    readonly property bool showDate: width >= Math.max(Math.round(480 * theme.textScale), minWidthForDate)
    readonly property bool showSize: width >= Math.max(Math.round(380 * theme.textScale), minWidthForSize)

    implicitHeight: Math.round(26 * theme.textScale * theme.density)

    component Heading: Item {
        id: heading
        property string label
        // The orders this heading stands for; a click takes the next one.
        property var modes: []
        property bool alignRight: false
        // The order in use, and the backend to ask for another.
        property string mode
        property var target
        readonly property bool sorted: modes.indexOf(mode) >= 0
        Accessible.role: Accessible.ColumnHeader
        Accessible.name: label
        Row {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: heading.alignRight ? parent.right : undefined
            anchors.left: heading.alignRight ? undefined : parent.left
            spacing: 2
            FolioText {
                text: heading.label
                size: 10.5
                font.letterSpacing: 0.8
                font.capitalization: Font.AllUppercase
                font.weight: heading.sorted ? Font.DemiBold : Font.Normal
                color: heading.sorted ? theme.foreground : headingHover.hovered ? theme.foreground : theme.secondaryForeground
            }
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                visible: heading.sorted
                name: heading.mode === "oldest" ? "sort-up" : "sort-down"
                size: 11
                color: theme.accent
            }
        }
        HoverHandler { id: headingHover; cursorShape: Qt.PointingHandCursor }
        TapHandler {
            onTapped: {
                const i = heading.modes.indexOf(mode)
                heading.target.chooseSort(heading.modes[(i + 1) % heading.modes.length])
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: header.leadingWidth
        anchors.rightMargin: 14
        spacing: 12
        Heading {
            objectName: "headingName"
            Layout.fillHeight: true
            mode: header.mode
            target: header.target
            Layout.fillWidth: true
            Layout.minimumWidth: 120
            label: qsTr("Name")
            modes: ["name"]
        }
        Heading {
            objectName: "headingSize"
            Layout.fillHeight: true
            mode: header.mode
            target: header.target
            visible: header.showSize
            Layout.preferredWidth: header.metaWidth
            alignRight: true
            label: qsTr("Size")
            modes: ["size"]
        }
        Heading {
            objectName: "headingKind"
            Layout.fillHeight: true
            mode: header.mode
            target: header.target
            visible: header.showKind
            Layout.preferredWidth: header.kindWidth
            Layout.leftMargin: 12
            label: qsTr("Kind")
            modes: ["kind"]
        }
        Heading {
            objectName: "headingModified"
            Layout.fillHeight: true
            mode: header.mode
            target: header.target
            visible: header.showDate
            Layout.preferredWidth: header.metaWidth
            Layout.leftMargin: 12
            label: qsTr("Modified")
            modes: ["modified", "oldest"]
        }
    }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.hairline }
}
