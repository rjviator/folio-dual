import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtCore

// The window: one bar across the top, under it the sidebar, one folder pane
// or two side by side (Ctrl+Alt+N splits, Ctrl+W closes the right one).
// Each pane's path sits in the bar above its files; the sidebar follows
// the pane used last.
ApplicationWindow {
    id: win
    // A file chooser's window is a dialog, the size of GTK's.
    width: chooser ? 875 : 1280
    height: chooser ? 600 : 800
    minimumWidth: 720
    minimumHeight: 460
    visible: true
    // The backend's title (Home, Trash) is translated in C++, which
    // retranslating QML doesn't redo, so the language is read here too.
    title: {
        translator.language
        if (chooser && chooser.title.length > 0)
            return chooser.title
        return activePane && activePane.paneBackend.title.length > 0 ? activePane.paneBackend.title : qsTr("Files")
    }
    color: theme.background

    // Rows and tiles start their drags through this.
    readonly property alias drags: drags
    FileDrag { id: drags }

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

    // Hyprland sizes a new window only once it's on screen: the first frames
    // are drawn at the size asked for above (or the compositor's first
    // guess), then the real size arrives and everything moves. The contents
    // stay hidden until that size is in, or until it's clear none is coming,
    // so they first appear where they'll stay. Until then they take no
    // clicks or keys either, so nothing acts on files no one can see yet.
    property bool settled: false
    onSettledChanged: { restoreSession(); activePane.focusView() }
    property bool drawn: false
    onFrameSwapped: if (!drawn) { drawn = true; settleTimer.start() }
    onWidthChanged: if (drawn) settled = true
    onHeightChanged: if (drawn) settled = true
    Timer { id: settleTimer; interval: 150; onTriggered: win.settled = true }

    property bool helpVisible: false
    // The shortcuts take the keyboard while they're shown, and give it back
    // to the files.
    onHelpVisibleChanged: {
        if (helpVisible) {
            if (help.item)
                help.item.forceActiveFocus()
        } else {
            activePane.focusView()
        }
    }
    // Columns on a first launch; after that, whichever view was used last.
    property string viewMode: "columns"
    property real zoom: 1

    // The pane keys, the sidebar and the details go to.
    property var activePane: leftPane
    // Each side's tabs: folder panes with their own folder, history and
    // selection, one shown at a time. The left side always has one; the
    // right side has none until the window is split.
    property var leftTabs: [leftPane]
    property var rightTabs: []
    property int leftIndex: 0
    property int rightIndex: 0
    readonly property var leftCurrent: leftTabs[Math.min(leftIndex, leftTabs.length - 1)] || leftPane
    // The right side's pane while the window is split.
    readonly property var rightPane: rightTabs.length > 0 ? rightTabs[Math.min(rightIndex, rightTabs.length - 1)] : null
    readonly property bool split: rightPane !== null
    // The window's own pane can't be let go as the tabs made later can: once
    // its tab is closed it waits out of sight for the next tab on the left.
    property bool leftPaneSpare: false
    readonly property int tabStripHeight: chooser ? 0 : Math.round(38 * theme.textScale)
    // Exposed separately from `typing` so FolderPane can read chooser state
    // without a circular binding back through `activePane.typing`.
    readonly property bool chooserTyping: !!chooserBar.item && chooserBar.item.typing
    readonly property bool chooserAsking: !!chooserBar.item && chooserBar.item.asking
    // Whether keys are going into a text field. The right pane can go before
    // the window does when it closes, leaving activePane null.
    readonly property bool typing: (!!activePane && activePane.typing) || chooserTyping

    // The process works in the folder the window used last shows, in the
    // pane used last, for Omarchy's terminal key to open there.
    onActiveChanged: if (active && activePane) activePane.paneBackend.keepWorkingDirectory()
    onActivePaneChanged: if (active && activePane) activePane.paneBackend.keepWorkingDirectory()

    // The preview pane: a look at the selected file under both folder panes,
    // following whichever was used last. Ctrl+Shift+P shows and hides it.
    property bool previewShown: false
    property real previewHeight: 420
    readonly property string lookPath: previewShown && !chooser && activePane && activePane.current
                                       && activePane.current.path ? activePane.current.path : ""
    // Arrowing down a folder passes files by; only the one stopped on is read.
    onLookPathChanged: lookTimer.restart()
    Timer { id: lookTimer; interval: 70; onTriggered: previewer.look(win.lookPath) }
    Shortcut { sequence: "Ctrl+Shift+P"; enabled: !win.typing && !chooser; onActivated: win.previewShown = !win.previewShown }

    // Remembers the view between launches (~/.config/folio/folio.conf).
    Settings {
        property alias viewMode: win.viewMode
        property alias zoom: win.zoom
        property alias previewShown: win.previewShown
        property alias previewHeight: win.previewHeight
        property alias tabSets: win.tabSetsJson
        property alias session: win.sessionJson
    }

    function sideOf(pane) { return rightTabs.indexOf(pane) >= 0 ? "right" : "left" }
    readonly property string activeSide: sideOf(activePane)

    function adopt(pane, side) {
        const host = side === "right" ? splitHost : leftHost
        pane.parent = host
        pane.anchors.fill = host
        pane.closable = false
        pane.topInset = Qt.binding(() => win.tabStripHeight)
        if (side === "left")
            pane.barLeft = Qt.binding(() => sidebar.width + 1)
        pane.visible = Qt.binding(() => side === "right" ? win.rightPane === pane : win.leftCurrent === pane)
    }
    // Ctrl+T: another tab on a side, starting at `folder`.
    function newTab(side, folder, from) {
        let pane
        if (side === "left" && leftPaneSpare) {
            pane = leftPane
            leftPaneSpare = false
            pane.paneBackend.navigate(folder)
        } else {
            pane = windows.openTab(win, folder)
            if (!pane)
                return null
            adopt(pane, side)
        }
        if (from) {
            pane.viewMode = from.viewMode
            pane.zoom = from.zoom
        }
        if (side === "right") {
            rightTabs = rightTabs.concat([pane])
            rightIndex = rightTabs.length - 1
        } else {
            leftTabs = leftTabs.concat([pane])
            leftIndex = leftTabs.length - 1
        }
        activePane = pane
        pane.focusView()
        return pane
    }
    function selectTab(side, index) {
        const tabs = side === "right" ? rightTabs : leftTabs
        if (index < 0 || index >= tabs.length)
            return
        if (side === "right")
            rightIndex = index
        else
            leftIndex = index
        activePane = tabs[index]
        tabs[index].focusView()
    }
    // Ctrl+W. The last tab on the left stays; the last on the right closes the split.
    function closeTabAt(side, index) {
        const tabs = side === "right" ? rightTabs : leftTabs
        const pane = tabs[index]
        if (!pane || (side === "left" && tabs.length === 1))
            return
        const wasActive = activePane === pane
        const rest = tabs.filter(p => p !== pane)
        const current = side === "right" ? rightIndex : leftIndex
        const next = Math.max(0, Math.min(current > index || current >= rest.length ? current - 1 : current, rest.length - 1))
        if (side === "right") {
            rightTabs = rest
            rightIndex = next
        } else {
            leftTabs = rest
            leftIndex = next
        }
        if (wasActive)
            activePane = (side === "right" ? rightPane : null) || leftCurrent
        if (pane === leftPane)
            leftPaneSpare = true
        else
            windows.closeTab(win, pane)
        activePane.focusView()
    }
    function stepTab(step) {
        const side = activeSide
        const tabs = side === "right" ? rightTabs : leftTabs
        const current = side === "right" ? rightIndex : leftIndex
        selectTab(side, (current + step + tabs.length) % tabs.length)
    }
    // Ctrl+Alt+N: a second pane on the right, starting where the active
    // one is. Pressed again, it moves the keyboard there.
    function openSplit() {
        if (!split)
            newTab("right", activePane.paneBackend.path, activePane)
        else
            rightPane.focusView()
    }
    function closeSplit() {
        while (rightTabs.length > 0)
            closeTabAt("right", rightTabs.length - 1)
    }

    // What's open, to keep as a tab set or for the next launch.
    function snapshot() {
        const tab = p => ({ path: p.paneBackend.path, view: p.viewMode })
        return { left: leftTabs.map(tab), leftIndex: leftIndex, right: rightTabs.map(tab), rightIndex: rightIndex,
                 preview: previewShown }
    }
    function restore(snap) {
        if (!snap || !snap.left)
            return
        closeSplit()
        selectTab("left", 0)
        while (leftTabs.length > 1)
            closeTabAt("left", leftTabs.length - 1)
        const left = snap.left.length > 0 ? snap.left : [{ path: places.home }]
        leftCurrent.paneBackend.navigate(left[0].path)
        if (left[0].view)
            leftCurrent.viewMode = left[0].view
        const add = (side, t) => {
            const pane = newTab(side, t.path, leftCurrent)
            if (pane && t.view)
                pane.viewMode = t.view
        }
        for (let i = 1; i < left.length; ++i)
            add("left", left[i])
        for (const t of (snap.right || []))
            add("right", t)
        if (rightTabs.length > 0)
            rightIndex = Math.max(0, Math.min(snap.rightIndex || 0, rightTabs.length - 1))
        previewShown = !!snap.preview
        selectTab("left", Math.max(0, Math.min(snap.leftIndex || 0, leftTabs.length - 1)))
    }
    // Tab sets: named snapshots, kept with the settings.
    property string tabSetsJson: "[]"
    property string sessionJson: ""
    readonly property var tabSets: {
        try { return JSON.parse(tabSetsJson) || [] } catch (e) { return [] }
    }
    function saveTabSet(name) {
        const clean = name.trim()
        if (clean.length === 0)
            return
        const sets = tabSets.filter(s => s.name !== clean)
        sets.push({ name: clean, tabs: snapshot() })
        sets.sort((a, b) => a.name.localeCompare(b.name))
        tabSetsJson = JSON.stringify(sets)
    }
    function removeTabSet(name) { tabSetsJson = JSON.stringify(tabSets.filter(s => s.name !== name)) }
    function openTabSet(name) {
        const set = tabSets.find(s => s.name === name)
        if (set)
            restore(set.tabs)
    }
    // The tabs open when the window closed come back with the next launch
    // that names no folder.
    property bool sessionRestored: false
    function restoreSession() {
        if (sessionRestored || chooser)
            return
        sessionRestored = true
        if (!windows.takeRestore() || sessionJson.length === 0)
            return
        try { restore(JSON.parse(sessionJson)) } catch (e) { }
    }
    onClosing: if (!chooser) sessionJson = JSON.stringify(snapshot())

    Shortcut { sequence: "?"; enabled: !win.typing || win.helpVisible; onActivated: win.helpVisible = !win.helpVisible }
    Shortcut { sequence: "Escape"; enabled: win.helpVisible; onActivated: win.helpVisible = false }
    Shortcut { sequence: "Ctrl+Alt+N"; enabled: !win.typing; onActivated: win.openSplit() }
    readonly property bool tabKeys: !chooser && !!activePane && !activePane.modalOpen
    Shortcut {
        sequence: "Ctrl+W"
        enabled: win.tabKeys && (win.activeSide === "right" || win.leftTabs.length > 1)
        onActivated: win.closeTabAt(win.activeSide, win.activeSide === "right" ? win.rightIndex : win.leftIndex)
    }
    Shortcut { sequence: "Ctrl+T"; enabled: win.tabKeys && !win.typing; onActivated: win.newTab(win.activeSide, win.activePane.paneBackend.path, win.activePane) }
    Shortcut { sequence: "Ctrl+Tab"; enabled: win.tabKeys; onActivated: win.stepTab(1) }
    Shortcut { sequence: "Ctrl+Shift+Tab"; enabled: win.tabKeys; onActivated: win.stepTab(-1) }
    Shortcut { sequence: "Ctrl+Shift+Backtab"; enabled: win.tabKeys; onActivated: win.stepTab(-1) }
    Repeater {
        model: 9
        Item {
            required property int index
            Shortcut { sequence: "Alt+" + (index + 1); enabled: win.tabKeys && !win.typing; onActivated: win.selectTab(win.activeSide, index) }
        }
    }
    // Tab moves the keyboard: sidebar, left pane and its details column
    // (while there's an app to pick there), right pane and its details, and
    // around. Shift+Tab goes back.
    Shortcut { sequence: "Tab"; enabled: !win.typing; onActivated: win.moveKeyboard(1) }
    Shortcut { sequence: "Shift+Backtab"; enabled: !win.typing; onActivated: win.moveKeyboard(-1) }
    function moveKeyboard(step) {
        // A file chooser's bar is the last stop: its name, or its answer.
        const bar = chooserBar.item
        // Each pane, then its details, the same way round whichever has the
        // keyboard.
        const stops = [sidebar]
        const details = []
        for (const pane of split ? [leftCurrent, rightPane] : [leftCurrent]) {
            stops.push(pane)
            if (pane.details && pane.details.takesKeyboard) {
                stops.push(pane.details)
                details.push(pane.details)
            }
        }
        if (bar)
            stops.push(bar)
        const here = sidebar.activeFocus ? sidebar : details.find(d => d.hasKeyboard)
                     ?? (bar && bar.hasKeyboard ? bar : activePane)
        const next = stops[(stops.indexOf(here) + step + stops.length) % stops.length]
        if (next === sidebar)
            sidebar.focusSidebar()
        else if (details.includes(next))
            next.focusKeyboard()
        else if (next === bar)
            bar.focusKeyboard()
        else
            next.focusView()
    }

    Item {
        anchors.fill: parent
        id: content
        enabled: win.settled
        opacity: win.settled ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 100 } }
        // A file chooser cancels on Escape that nothing inside wanted.
        Keys.enabled: !!chooser
        Keys.onEscapePressed: chooser.cancel()

        // The bar across the top; the panes' path bars draw over it.
        readonly property int barHeight: Math.round(60 * theme.textScale)
        Rectangle {
            width: parent.width
            height: parent.barHeight
            color: theme.background
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.alpha(theme.foreground, 0.12) }
        }

        RowLayout {
            anchors.fill: parent
            anchors.bottomMargin: chooserBar.item ? chooserBar.item.barHeight : 0
            spacing: 0

            Sidebar {
                id: sidebar
                pane: win.activePane
                Layout.topMargin: parent.parent.barHeight
                Layout.preferredWidth: Math.round(190 * theme.textScale)
                Layout.fillHeight: true
            }
            Rectangle { Layout.topMargin: parent.parent.barHeight; Layout.fillHeight: true; implicitWidth: 1; color: Qt.alpha(theme.foreground, 0.12) }

            // The panes, and under them the preview pane.
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 0

                    Item {
                        id: leftHost
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1

                        FolderPane {
                            id: leftPane
                            anchors.fill: parent
                            barLeft: sidebar.width + 1
                            topInset: win.tabStripHeight
                            visible: win.leftCurrent === leftPane
                            focus: true
                        }
                        TabStrip {
                            side: "left"
                            y: content.barHeight
                            width: parent.width
                            z: 5
                        }
                    }

                    // openSplit() puts the right pane of a split here. Between the
                    // panes the divider runs up through the top bar, so each path
                    // reads as belonging to the files below it.
                    Rectangle { visible: win.split; Layout.fillHeight: true; implicitWidth: 1; color: Qt.alpha(theme.foreground, 0.12) }
                    Item {
                        id: splitHost
                        visible: win.split
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1

                        TabStrip {
                            side: "right"
                            y: content.barHeight
                            width: parent.width
                            z: 5
                        }
                    }
                }

                // Made only once it's shown.
                Loader {
                    id: previewBand
                    active: win.previewShown && !chooser
                    visible: active
                    Layout.fillWidth: true
                    Layout.preferredHeight: active ? Math.max(160, Math.min(win.previewHeight, win.height - Math.round(260 * theme.textScale))) : 0
                    sourceComponent: PreviewBand {
                        onResized: height => win.previewHeight = height
                        onCloseRequested: win.previewShown = false
                    }
                }
            }
        }

        Loader {
            id: chooserBar
            anchors.fill: parent
            active: !!chooser
            sourceComponent: ChooserBar { pane: win.activePane }
        }

        Loader {
            id: help
            anchors.fill: parent
            active: win.helpVisible
            visible: active
            source: "HelpOverlay.qml"
            onLoaded: item.forceActiveFocus()
        }
        Connections {
            target: help.item
            function onDismissed() { win.helpVisible = false }
        }
    }
}
