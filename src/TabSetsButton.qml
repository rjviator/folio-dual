import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Folio Dual: the tab sets, named groups of a pane's tabs to come back to.
// One opens in the pane in use, in place of its tabs.
IconButton {
    id: sets

    property var host
    // (A window without tab sets, a file chooser's, has none to show.)
    readonly property var list: host && host.tabSets ? host.tabSets : []

    glyph: "tabset"
    active: setsMenu.visible
    text: qsTr("Tab sets")
    onClicked: setsMenu.popup(sets, 0, sets.height + 2)

    FolioMenu {
        id: setsMenu
        Instantiator {
            model: sets.list
            delegate: FolioMenuItem {
                required property var modelData
                text: modelData.name
                onTriggered: sets.host.openTabSet(modelData.name)
            }
            onObjectAdded: (index, object) => setsMenu.insertItem(index, object)
            onObjectRemoved: (index, object) => setsMenu.removeItem(object)
        }
        MenuSeparator { visible: sets.list.length > 0; height: visible ? implicitHeight : 0 }
        FolioMenuItem {
            text: qsTr("Save These Tabs as a Set…")
            onTriggered: namePrompt.ask()
        }
        FolioMenu {
            id: removeMenu
            title: qsTr("Remove a Set")
            enabled: sets.list.length > 0
            Instantiator {
                model: sets.list
                delegate: FolioMenuItem {
                    required property var modelData
                    text: modelData.name
                    onTriggered: sets.host.removeTabSet(modelData.name)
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
            sets.host.saveTabSet(nameField.text)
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
                text: qsTr("Keeps the tabs of the pane you're using. A name already in use replaces that set.")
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
