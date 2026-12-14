import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Window
import "Format.js" as Format

// The look at one file itself, whatever shows it: a picture at full size, a
// video or audio playing, a PDF (or the one LibreOffice made of an office
// file) to scroll through, text to read. The preview window fills itself
// with one, and so does the preview pane under the folders.
Item {
    id: win
    clip: true

    readonly property var item: previewer.item
    readonly property bool invalidLink: !!item && !!item.invalidLink
    readonly property string viewer: previewer.viewer
    readonly property bool external: viewer === "video" || viewer === "audio" || viewer === "pdf"
    // Whatever is showing; zooming, scrolling and playback keys go to it when
    // it knows how.
    readonly property var view: external ? externalView.item : inlineView.item

    function call(name, arg) {
        if (win.view && typeof win.view[name] === "function")
            win.view[name](arg)
    }

    Loader {
        id: inlineView
        anchors.fill: parent
        active: !win.external
        sourceComponent: win.viewer === "image" || win.viewer === "animated" ? imageView
                       : win.viewer === "text" || win.viewer === "markdown" || win.viewer === "archive" ? textView
                       : win.viewer === "folder" ? folderView
                       : win.viewer === "office" ? officeView
                       : win.viewer === "native" ? nativeView
                       : otherView
    }

    // Apple's own Quick Look view of the file, on a Mac.
    Component {
        id: nativeView
        Loader {
            source: "qrc:/FolioUI/MacLook.qml"
            onLoaded: item.path = Qt.binding(() => win.viewer === "native" && previewer.item.path ? previewer.item.path : "")
        }
    }

    // Media and PDFs come from optional Qt modules; if one is
    // missing, the window says which package to install.
    Loader {
        id: externalView
        anchors.fill: parent
        active: win.external
        source: win.viewer === "pdf" ? "qrc:/FolioUI/PdfPreview.qml" : win.external ? "qrc:/FolioUI/MediaPreview.qml" : ""
    }

    FolioText {
        anchors.centerIn: parent
        width: parent.width - 96
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        visible: externalView.status === Loader.Error
        text: win.viewer === "pdf" ? qsTr("Previewing PDFs needs Qt PDF, from the qt6-webengine package.")
                                   : qsTr("Playing video and audio needs Qt Multimedia, from the qt6-multimedia package.")
        color: theme.foreground
    }

    // Pictures fit the window (never enlarged past their own size until
    // asked); Ctrl+scroll or Ctrl+= zooms, double-click flips between fit and
    // actual size, and a zoomed picture drags around.
    Component {
        id: imageView

        Flickable {
            id: flick
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            readonly property bool animated: win.viewer === "animated"
            readonly property var source: animated ? moving : still
            readonly property bool canZoom: animated || still.status === Image.Ready
            readonly property size natural: source.status === Image.Ready ? Qt.size(source.implicitWidth, source.implicitHeight)
                                            : quick.visible ? Qt.size(quick.implicitWidth, quick.implicitHeight) : Qt.size(1, 1)
            readonly property real fitScale: Math.min(1, (width - 48) / natural.width, (height - 48) / natural.height)
            property real zoom: fitScale

            onFitScaleChanged: if (!zoomed) zoom = fitScale
            property bool zoomed: false

            function zoomBy(factor) {
                if (!canZoom)
                    return
                zoomed = true
                zoom = Math.max(0.05, Math.min(16, zoom * factor))
            }
            function fit() { zoomed = false; zoom = fitScale }
            function scroll(direction) { contentY = Math.max(0, Math.min(contentHeight - height, contentY + direction * 80)) }
            function loadStill() {
                headStart.stop()
                still.source = ""
                const item = previewer.item
                quick.source = previewer.viewer === "image" && item.path && !item.mime.startsWith("image/svg")
                               && !/@[2-9]x\.[^.]+$/.test(item.path)
                               ? Format.cachedPreview(item.path, item.modified, win.Window.width, win.Window.height) : ""
                if (quick.status === Image.Loading)
                    headStart.start()
                else
                    showStill()
            }
            function showStill() {
                headStart.stop()
                if (previewer.viewer === "image")
                    still.source = previewer.url
            }

            contentWidth: Math.max(width, natural.width * zoom)
            contentHeight: Math.max(height, natural.height * zoom)

            Component.onCompleted: loadStill()
            Connections {
                target: previewer
                function onChanged() {
                    flick.loadStill()
                    flick.fit()
                }
            }

            // Qt delivers both images on one reader thread. Give a warm thumb
            // a chance to arrive before the full decode occupies that thread.
            Timer {
                id: headStart
                interval: 50
                onTriggered: flick.showStill()
            }

            Image {
                id: quick
                objectName: "previewThumbnail"
                anchors.fill: still
                asynchronous: true
                cache: false
                fillMode: Image.PreserveAspectFit
                visible: !flick.animated && status === Image.Ready
                         && still.status !== Image.Ready && still.status !== Image.Error
                onStatusChanged: if (headStart.running && (status === Image.Ready || status === Image.Error)) flick.showStill()
            }
            Image {
                id: still
                // Share the in-flight decode across scale reloads. The hidden
                // child uses the same window/DPR and releases its pixels at Ready.
                property Image keeper: Image {
                    parent: still
                    visible: false
                    asynchronous: true
                    autoTransform: true
                    source: still.status === Image.Loading ? still.source : ""
                }
                visible: !flick.animated
                width: flick.natural.width * flick.zoom
                height: flick.natural.height * flick.zoom
                x: (flick.contentWidth - width) / 2
                y: (flick.contentHeight - height) / 2
                asynchronous: true
                autoTransform: true
                smooth: true
                mipmap: true
                onStatusChanged: if (status === Image.Ready || status === Image.Error) quick.source = ""
            }
            AnimatedImage {
                id: moving
                visible: flick.animated
                width: flick.natural.width * flick.zoom
                height: flick.natural.height * flick.zoom
                x: (flick.contentWidth - width) / 2
                y: (flick.contentHeight - height) / 2
                smooth: true
                source: flick.animated ? previewer.url : ""
            }

            TapHandler {
                enabled: flick.canZoom
                onDoubleTapped: flick.zoomed && Math.abs(flick.zoom - 1) < 0.01 ? flick.fit() : (flick.zoomed = true, flick.zoom = 1)
            }
            WheelHandler {
                acceptedModifiers: Qt.ControlModifier
                onWheel: event => flick.zoomBy(event.angleDelta.y > 0 ? 1.1 : 1 / 1.1)
            }

            FolioText {
                anchors.centerIn: parent
                visible: flick.source.status === Image.Error
                text: qsTr("Couldn't read this picture.")
                color: theme.foreground
            }

            ScrollBar.vertical: FolioScrollBar { }
            ScrollBar.horizontal: FolioScrollBar { }
        }
    }

    // Text to read, Markdown rendered, an archive's names; selectable, never editable.
    Component {
        id: textView

        Flickable {
            id: flick
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: body.implicitHeight + 72

            function scroll(direction) { contentY = Math.max(0, Math.min(contentHeight - height, contentY + direction * 60)) }
            function page(direction) { contentY = Math.max(0, Math.min(contentHeight - height, contentY + direction * (height - 60))) }
            function copy() { if (body.selectionStart !== body.selectionEnd) body.copy() }

            Connections {
                target: previewer
                function onChanged() { flick.contentY = 0 }
            }

            TextEdit {
                id: body
                objectName: "previewText"
                width: Math.min(flick.width - 96, win.viewer === "markdown" ? 820 : 1200)
                x: (flick.width - width) / 2
                y: 36
                readOnly: true
                selectByMouse: true
                activeFocusOnPress: false
                wrapMode: TextEdit.Wrap
                textFormat: win.viewer === "markdown" ? TextEdit.MarkdownText : TextEdit.PlainText
                text: previewer.text
                color: theme.foreground
                selectionColor: theme.accent
                selectedTextColor: theme.accentForeground
                font.family: theme.fontFamily
                font.pixelSize: Math.round(13 * theme.textScale)
            }

            ScrollBar.vertical: FolioScrollBar { }
        }
    }

    // A folder: what's inside, at a glance.
    Component {
        id: folderView

        ColumnLayout {
            spacing: 18
            Item { Layout.fillHeight: true }
            Row {
                Layout.alignment: Qt.AlignHCenter
                spacing: 16
                visible: (win.item.peek || []).length > 0
                Repeater {
                    model: win.item.peek || []
                    Image {
                        required property string modelData
                        width: 220
                        height: 165
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        source: Format.thumb(modelData, "image/*", 256)
                    }
                }
            }
            Glyph {
                Layout.alignment: Qt.AlignHCenter
                visible: (win.item.peek || []).length === 0
                name: "folder"
                size: 120
                scaled: false
                stroke: 1.1
                color: theme.accent
            }
            FolioText {
                Layout.alignment: Qt.AlignHCenter
                text: {
                    translator.language
                    return Format.count(win.item.itemCount)
                }
                color: theme.secondaryForeground
            }
            Item { Layout.fillHeight: true }
        }
    }

    // A Word, Excel or PowerPoint file while LibreOffice renders it to the
    // PDF the window then shows, or the reason it couldn't.
    Component {
        id: officeView

        Item {
            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(parent.width - 96, 520)
                spacing: 16
                Spinner {
                    Layout.alignment: Qt.AlignHCenter
                    visible: previewer.rendering
                    size: 28
                    color: theme.secondaryForeground
                }
                Glyph {
                    Layout.alignment: Qt.AlignHCenter
                    visible: !previewer.rendering
                    name: Format.itemGlyph(win.item)
                    size: 72
                    scaled: false
                    stroke: 1.1
                    color: theme.secondaryForeground
                }
                FolioText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: previewer.rendering ? qsTr("Making a preview…") : previewer.renderError
                    color: theme.secondaryForeground
                }
            }
        }
    }

    // Anything without a viewer of its own: the largest thumbnail the
    // installed thumbnailers can make (HEIC, office files, fonts…), or the
    // file's type and a pointer to its app.
    Component {
        id: otherView

        Item {
            id: otherRoot
            Image {
                id: thumb
                anchors.fill: parent
                anchors.margins: 32
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                source: win.item.path && !win.invalidLink ? Format.thumb(win.item.path, win.item.mime, 1024, win.item.modified) : ""
                visible: status === Image.Ready
            }
            ColumnLayout {
                anchors.centerIn: parent
                visible: !thumb.visible
                spacing: 14
                Glyph {
                    Layout.alignment: Qt.AlignHCenter
                    name: Format.itemGlyph(win.item)
                    size: Math.min(120, Math.max(48, Math.floor(otherRoot.height * 0.25)))
                    scaled: false
                    stroke: 1.1
                    color: theme.secondaryForeground
                }
                FolioText {
                    Layout.alignment: Qt.AlignHCenter
                    text: {
                        translator.language
                        return win.invalidLink ? Format.summary(win.item, previewer.type) : (win.item.extension || "")
                    }
                    visible: text.length > 0
                    color: theme.accent
                    font.weight: Font.DemiBold
                }
                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.maximumWidth: Math.max(0, Math.min(otherRoot.width - 96, 640))
                    visible: win.invalidLink && (win.item.linkTarget || "").length > 0
                    spacing: 8
                    //: Where a symbolic link points.
                    FolioText {
                        text: qsTr("Target")
                        color: theme.secondaryForeground
                    }
                    FolioText {
                        Layout.fillWidth: true
                        text: Format.homeless(win.item.linkTarget, previewer.home)
                        elide: Text.ElideMiddle
                        color: theme.foreground
                    }
                }
                FolioText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.maximumWidth: Math.max(0, otherRoot.width - 48)
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    visible: !win.invalidLink
                    text: thumb.status === Image.Loading ? qsTr("Making a preview…") : qsTr("No preview for this type. Press ⏎ to open it.")
                    color: theme.secondaryForeground
                }
            }
        }
    }
}
