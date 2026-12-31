import QtQuick
import QtQuick.Pdf
import "Format.js" as Format

// Every page, scrolling, fitted to a comfortable reading width. Loaded on
// its own so a missing Qt PDF module only costs PDF previews.
Item {
    id: pdf

    // ↑ and ↓ move between the pages, or with only one, to the next item.
    readonly property bool scrolls: doc.pageCount > 1

    property var activeSelection: null
    property int activeSelectionPage: -1
    // The items in the view whose children and selections are watched. A
    // plain Set, made anew on every walk so it holds only what's there: a
    // WeakSet crashes Qt once pages it held have been destroyed and collected,
    // as they are whenever another document or page is shown.
    property var tracked: new Set()

    // A spreadsheet's PDF has one sheet to a page, each named in its outline:
    // the sheets are offered as tabs along the bottom, as in a spreadsheet.
    readonly property bool sheets: previewer.sheets && sheetTabs.count > 0
    // The document and its view, by name for whoever looks in (the tests);
    // fitted once the document has been fitted to a usable size, which it
    // waits for if it's ready first.
    readonly property alias doc: pdfDoc
    readonly property alias view: pdfView
    property bool fitted: false
    readonly property bool hasFitSize: width > 48 && height > 0
    onHasFitSizeChanged: if (hasFitSize && !fitted && doc.status === PdfDocument.Ready) Qt.callLater(() => pdf.fitPage(0))
    // A sheet is as wide as its columns, so it gets the whole width: shrunk
    // to fit when that takes only a little, and never enlarged past twice
    // its size. A big sheet shrunk to fit would be too small to read, so it's
    // shown at its own size instead, from its top left corner, to be scrolled.
    function sheetScale(page) {
        const wide = doc.pagePointSize(page).width
        const room = pdf.width - 48
        if (!(wide > 0) || room <= 0)
            return 1
        const fits = room / wide
        return fits >= 0.75 ? Math.min(fits, 2) : 1
    }
    // Fitted to the view, from the page shown (fit) or a given one.
    function fit() { fitPage() }
    function fitPage(page) {
        if (!hasFitSize)
            return
        fitted = true
        const shown = page === undefined ? Math.max(0, view.currentPage) : page
        if (previewer.sheets)
            view.renderScale = pdf.sheetScale(shown)
        else
            view.scaleToWidth(Math.min(width - 48, 960), height)
        Qt.callLater(() => { pdf.settle(); pdf.place(shown) })
    }
    // A sheet has a size of its own, and is shown from its top.
    function showSheet(page) {
        view.goToLocation(page, Qt.point(0, 0), pdf.sheetScale(page))
        Qt.callLater(() => { pdf.settle(); pdf.place(page, true) })
    }
    // Qt's view centres every page in a column as wide as the widest: a
    // sheet wider than the view is put with its left edge in sight, and a
    // narrower one in the middle.
    function place(page, fromTop) {
        const table = pdf.table()
        if (!table)
            return
        // A document's pages are centred in the column as wide as its widest,
        // and the column in the view, as Qt doesn't do as it opens (#509).
        if (!previewer.sheets) {
            table.contentX = table.originX + Math.max(0, (table.contentWidth - table.width) / 2)
            return
        }
        if (fromTop)
            table.positionViewAtRow(page, Qt.AlignTop)
        const wide = doc.pagePointSize(page).width * view.renderScale
        const column = table.contentWidth
        const room = table.width
        const x = wide > room - 24 ? (column - wide) / 2 - 12 : (column - room) / 2
        table.contentX = table.originX + Math.max(0, Math.min(x, column - room))
    }
    // Qt's view puts a page it has scrolled past by, to use again for
    // another: one used again while its picture is still being made keeps
    // showing the page it had, under the other's tab. So pages aren't put
    // by, and each is made for the page it shows.
    function table() {
        const children = view.children || []
        for (let i = 0; i < children.length; ++i)
            if (typeof children[i].forceLayout === "function") {
                if (children[i].reuseItems)
                    children[i].reuseItems = false
                return children[i]
            }
        return null
    }
    function zoomBy(factor) {
        view.renderScale = Math.max(0.1, Math.min(10, view.renderScale * factor))
        Qt.callLater(pdf.settle)
    }
    // Qt's view lays its pages out again when the scale changes, but by the
    // width they had before it did: a sheet wider than the window, shrunk to
    // fit, is left centred in a column as wide as it was, off to the side
    // where nobody sees it. Its table is asked again once the scale is in.
    function settle() {
        // (And by the widest page of the document shown before, which it
        // only looks up again when the scale changes: so it's changed, and back.)
        const scale = view.renderScale
        view.renderScale = scale * 1.001
        view.renderScale = scale
        const table = pdf.table()
        if (table)
            table.forceLayout()
    }
    function scroll(direction) { page(direction) }
    function page(direction) {
        const to = Math.max(0, Math.min(doc.pageCount - 1, view.currentPage + direction))
        if (previewer.sheets)
            pdf.showSheet(to)
        else
            view.goToPage(to)
    }
    function isVisibleInView(item) {
        if (!item || !item.visible)
            return false
        const bounds = item.mapToItem(view, 0, 0, item.width, item.height)
        return bounds.y + bounds.height > 0 && bounds.y < view.height
            && bounds.x + bounds.width > 0 && bounds.x < view.width
    }
    function trackSelections() {
        const known = pdf.tracked
        const seen = new Set()
        function walk(item) {
            if (!item)
                return
            if (item.contentItem) {
                if (!known.has(item.contentItem))
                    item.contentItem.childrenChanged.connect(pdf.trackSelections)
                seen.add(item.contentItem)
            }
            const selects = typeof item.copyToClipboard === "function"
            if (selects)
                seen.add(item)
            if (selects && !known.has(item)) {
                item.textChanged.connect(() => {
                    if (item.text.length > 0) {
                        const previous = pdf.activeSelection
                        pdf.activeSelection = item
                        pdf.activeSelectionPage = item.page
                        if (previous && previous !== item)
                            previous.clear()
                    } else if (pdf.activeSelection === item) {
                        pdf.activeSelection = null
                        pdf.activeSelectionPage = -1
                    }
                })
            }
            const children = item.children || []
            for (let i = 0; i < children.length; ++i)
                walk(children[i])
        }
        walk(view)
        pdf.tracked = seen
    }
    function copy() {
        previewer.suppressCopyRelease(pdf.Window.window)
        const selection = pdf.activeSelection
        if (selection && selection.page === pdf.activeSelectionPage
                && selection.text.length > 0 && pdf.isVisibleInView(selection))
            selection.copyToClipboard()
    }

    PdfDocument {
        id: pdfDoc
        source: previewer.url
        onSourceChanged: {
            pdf.fitted = false
            pdf.activeSelection = null
            pdf.activeSelectionPage = -1
            view.selectedText = ""
        }
        onStatusChanged: if (doc.status === PdfDocument.Ready) Qt.callLater(() => { pdf.fitPage(0); pdf.trackSelections() })
    }

    PdfMultiPageView {
        id: pdfView
        anchors.fill: parent
        anchors.bottomMargin: pdf.sheets ? sheetBar.height : 0
        document: doc
        visible: doc.status === PdfDocument.Ready
        Component.onCompleted: { pdf.table(); pdf.trackSelections() }
    }

    FolioText {
        anchors.centerIn: parent
        visible: doc.status === PdfDocument.Error
        text: qsTr("Couldn't open this PDF: %1").arg(doc.error)
        color: theme.foreground
    }

    Rectangle {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 16
        visible: doc.pageCount > 1 && !pdf.sheets
        width: pageLabel.implicitWidth + 20
        height: pageLabel.implicitHeight + 10
        radius: Math.min(4, theme.radius)
        color: theme.background
        FolioText {
            id: pageLabel
            anchors.centerIn: parent
            text: {
                translator.language
                return qsTr("Page %1 of %2").arg(Format.integer(view.currentPage + 1))
                                            .arg(Format.integer(doc.pageCount))
            }
            color: theme.secondaryForeground
            size: 12
        }
    }

    Rectangle {
        id: sheetBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        visible: pdf.sheets
        height: Math.round(38 * theme.textScale)
        color: theme.chrome
        Rectangle { width: parent.width; height: 1; color: theme.hairline }

        ListView {
            id: sheetList
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            orientation: ListView.Horizontal
            spacing: 2
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            currentIndex: view.currentPage
            model: PdfBookmarkModel { id: sheetModel; document: doc }
            delegate: Item {
                id: tab
                required property string title
                required property int page
                readonly property bool current: view.currentPage === page
                width: Math.min(260, label.implicitWidth + 28)
                height: sheetList.height
                Rectangle {
                    anchors.fill: parent
                    anchors.topMargin: 5
                    anchors.bottomMargin: 5
                    radius: Math.min(6, theme.radius)
                    color: tab.current ? theme.accent
                         : hover.hovered ? Qt.alpha(theme.foreground, 0.07) : "transparent"
                }
                FolioText {
                    id: label
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, 232)
                    elide: Text.ElideRight
                    text: tab.title
                    size: 13
                    color: tab.current ? theme.accentForeground : theme.secondaryForeground
                    font.weight: tab.current ? Font.DemiBold : Font.Normal
                }
                HoverHandler { id: hover }
                TapHandler { onTapped: pdf.showSheet(tab.page) }
            }
        }
        // Counted apart from the list, which makes its tabs only once shown.
        Repeater { id: sheetTabs; model: sheetModel; Item {} }
    }
}
