import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "../services/CodePresentation.js" as CodePresentation

PanelWindow {
    id: root

    required property var theme
    required property var yobuData
    property bool overlayVisible: false
    property string targetMonitor: ""
    property string category: "all"
    property string selectedId: ""
    property bool surfacePresented: false
    property real revealProgress: 0
    readonly property bool panelLoaded: panelLoader.status === Loader.Ready
    readonly property string panelGeometry: panelLoader.item ? `${panelLoader.item.width}x${panelLoader.item.height}@${panelLoader.item.x},${panelLoader.item.y}` : "none"
    readonly property bool overlayActive: overlayVisible && (!targetMonitor || targetMonitor === screen.name)
    readonly property var filteredItems: category === "all" ? yobuData.items : (category === "favorite" ? yobuData.items.filter(item => item.favorite) : yobuData.items.filter(item => item.kind === category))
    readonly property int activeIndex: selectedId === "" ? (filteredItems.length > 0 ? 0 : -1) : filteredItems.findIndex(item => item.id === selectedId)
    readonly property var activeItem: activeIndex >= 0 ? filteredItems[activeIndex] : null

    signal closeRequested

    function open() {
        yobuData.query = "";
        category = "all";
        selectedId = "";
        if (panelLoader.item)
            panelLoader.item.prepare();
    }

    function activate(item, action) {
        if (!item)
            return;
        const resolvedAction = action || "paste";
        yobuData.activate(item, resolvedAction);
        if (resolvedAction === "open" || (resolvedAction === "paste" && yobuData.directPaste))
            closeRequested();
    }

    function clipboardCategories() {
        return ["all", "text", "image", "code", "url", "color", "emoji", "file"];
    }

    function cycleCategory(direction) {
        const categories = clipboardCategories();
        let index = categories.indexOf(category);
        if (index < 0)
            index = 0;
        category = categories[(index + direction + categories.length) % categories.length];
        selectedId = "";
        ensureSelection();
    }

    function toggleFavorite(item) {
        if (item)
            activate(item, item.favorite ? "unfavorite" : "favorite");
    }

    function deleteActiveItem() {
        if (!activeItem)
            return false;
        yobuData.activate(activeItem, "delete");
        return true;
    }

    function ensureSelection() {
        const selectionExists = selectedId !== "" && filteredItems.some(item => item.id === selectedId);
        if (!selectionExists)
            selectedId = filteredItems.length > 0 ? filteredItems[0].id : "";
    }

    function quickActivate(index) {
        if (index >= 0 && index < filteredItems.length)
            activate(filteredItems[index]);
    }

    function presentSurface() {
        closeTimer.stop();
        openTimer.stop();
        revealProgress = 0;
        surfacePresented = true;
        if (panelLoader.item) {
            panelLoader.item.prepare();
            openTimer.start();
        }
    }

    function dismissSurface() {
        openTimer.stop();
        revealProgress = 0;
        closeTimer.restart();
    }

    visible: true
    color: "transparent"
    mask: overlayActive ? null : emptyRegion
    implicitWidth: surfacePresented ? screen.width : 1
    implicitHeight: surfacePresented ? Math.min(screen.height - 40, 460) : 1
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "yobu"
    WlrLayershell.keyboardFocus: overlayActive ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    anchors.bottom: true

    Region { id: emptyRegion }

    HyprlandFocusGrab {
        windows: [root]
        active: root.overlayActive && root.surfacePresented && root.revealProgress > 0.98
        onCleared: {
            if (root.overlayActive)
                root.closeRequested();
        }
    }

    Timer {
        id: openTimer
        interval: 16
        onTriggered: {
            if (root.overlayActive)
                root.revealProgress = 1;
        }
    }

    Timer {
        id: closeTimer
        interval: 400
        onTriggered: {
            if (!root.overlayActive) {
                root.surfacePresented = false;
                CodePresentation.clear();
            }
        }
    }

    Behavior on revealProgress {
        NumberAnimation {
            duration: 375
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.38, 1.21, 0.22, 1.0, 1.0, 1.0]
        }
    }

    onFilteredItemsChanged: ensureSelection()

    ScriptModel {
        id: clipboardModel
        values: root.filteredItems
        objectProp: "id"
        comparisonMode: ObjectComparison.Structure
    }

    Connections {
        target: root
        function onOverlayActiveChanged() {
            if (root.overlayActive)
                root.presentSurface();
            else if (root.surfacePresented)
                root.dismissSurface();
        }
    }

    Connections {
        target: root.yobuData
        function onItemsChanged() { Qt.callLater(() => root.ensureSelection()); }
    }

    Shortcut { sequence: "Escape"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.closeRequested() }
    Shortcut { sequence: "Ctrl+F"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: panelLoader.item?.focusSearch() }
    Shortcut { sequence: "Tab"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.cycleCategory(1) }
    Shortcut { sequence: "Shift+Tab"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.cycleCategory(-1) }
    Shortcut { sequence: "Ctrl+S"; enabled: root.overlayActive && root.activeItem !== null; context: Qt.ApplicationShortcut; onActivated: root.toggleFavorite(root.activeItem) }
    Shortcut { sequence: "Ctrl+1"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(0) }
    Shortcut { sequence: "Ctrl+2"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(1) }
    Shortcut { sequence: "Ctrl+3"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(2) }
    Shortcut { sequence: "Ctrl+4"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(3) }
    Shortcut { sequence: "Ctrl+5"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(4) }
    Shortcut { sequence: "Ctrl+6"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(5) }
    Shortcut { sequence: "Ctrl+7"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(6) }
    Shortcut { sequence: "Ctrl+8"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(7) }
    Shortcut { sequence: "Ctrl+9"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(8) }

    Loader {
        id: panelLoader
        anchors.fill: parent
        active: root.surfacePresented
        asynchronous: true
        sourceComponent: panelComponent
        onLoaded: {
            if (root.overlayActive) {
                item.prepare();
                openTimer.start();
            }
        }
    }

    Component {
      id: panelComponent
      Rectangle {
        id: panel
        function prepare() {
            pasteSearchInput.text = "";
            Qt.callLater(() => clipboardList.forceActiveFocus());
        }
        function focusSearch() { pasteSearchInput.forceActiveFocus(); }
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: parent.height
        opacity: root.revealProgress
        transform: Translate { y: (panel.height + 5) * (1 - root.revealProgress) }
        layer.enabled: root.revealProgress > 0 && root.revealProgress < 1
        layer.smooth: true
        topLeftRadius: 30
        topRightRadius: 30
        bottomLeftRadius: 0
        bottomRightRadius: 0
        color: Qt.rgba(root.theme.background.r, root.theme.background.g, root.theme.background.b, 0.78)
        border.width: 0
        clip: true

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                implicitHeight: 46
                spacing: 10

                Rectangle {
                    width: 44
                    height: 44
                    radius: 15
                    color: root.theme.primary
                    Text { anchors.centerIn: parent; text: "よ"; color: root.theme.primaryText; font.pixelSize: 20; font.weight: Font.Bold }
                }

                Rectangle {
                    Layout.preferredWidth: pasteSearchInput.activeFocus || pasteSearchInput.text ? 520 : 44
                    implicitHeight: 44
                    radius: 15
                    color: root.theme.surface
                    border.width: pasteSearchInput.activeFocus ? 2 : 1
                    border.color: pasteSearchInput.activeFocus ? root.theme.primary : root.theme.outline

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 13
                        anchors.rightMargin: 12
                        spacing: 9
                        Text {
                            text: "⌕"
                            color: root.theme.primary
                            font.pixelSize: 21
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -12
                                cursorShape: Qt.PointingHandCursor
                                onClicked: pasteSearchInput.forceActiveFocus()
                            }
                        }
                        TextInput {
                            id: pasteSearchInput
                            Layout.fillWidth: true
                            color: root.theme.text
                            selectionColor: root.theme.primary
                            selectedTextColor: root.theme.primaryText
                            visible: activeFocus || text !== ""
                            font.pixelSize: 16
                            clip: true
                            text: root.yobuData.query
                            onTextChanged: root.yobuData.query = text
                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    root.activate(root.activeItem, (event.modifiers & Qt.ControlModifier) && root.activeItem?.kind === "url" ? "open" : undefined);
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Right) {
                                    root.ensureSelection();
                                    clipboardList.forceActiveFocus();
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Backspace && text === "" && root.category !== "all") {
                                    root.category = "all";
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Alt) {
                                    root.category = root.category === "favorite" ? "all" : "favorite";
                                    event.accepted = true;
                                }
                            }
                            Text { anchors.fill: parent; visible: !pasteSearchInput.text; text: "Search clipboard"; color: root.theme.muted; font: pasteSearchInput.font }
                        }
                    }
                }

                Rectangle { width: 1; height: 32; color: root.theme.outline }

                Repeater {
                    model: [
                        { id: "all", name: "Clipboard History", dot: root.theme.primary },
                        { id: "favorite", name: "Favorites", dot: root.theme.tertiary },
                        { id: "url", name: "Useful Links", dot: root.theme.secondary },
                        { id: "image", name: "Images", dot: root.theme.error },
                        { id: "code", name: "Code Snippets", dot: root.theme.primary },
                        { id: "color", name: "Colors", dot: root.theme.tertiary },
                        { id: "emoji", name: "Emoji", dot: root.theme.secondary },
                        { id: "file", name: "Files", dot: root.theme.primary }
                    ]
                    Rectangle {
                        required property var modelData
                        implicitWidth: pasteTabLabel.implicitWidth + 34
                        implicitHeight: 42
                        radius: 14
                        color: root.category === modelData.id ? root.theme.surfaceHigh : (pasteTabMouse.containsMouse ? root.theme.surface : "transparent")
                        border.width: root.category === modelData.id ? 1 : 0
                        border.color: root.theme.outline
                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 8
                            Rectangle { width: 9; height: 9; radius: 5; color: modelData.dot }
                            Text { id: pasteTabLabel; text: modelData.name; color: root.theme.text; font.pixelSize: 14; font.weight: root.category === modelData.id ? Font.DemiBold : Font.Normal }
                        }
                        MouseArea {
                            id: pasteTabMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.category = modelData.id;
                                root.selectedId = "";
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    width: 42
                    height: 42
                    radius: 21
                    color: closeMouse.containsMouse ? root.theme.surfaceHigh : "transparent"
                    Text { anchors.centerIn: parent; text: "×"; color: root.theme.text; font.pixelSize: 22 }
                    MouseArea { id: closeMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.closeRequested() }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: root.yobuData.warning ? 42 : 0
                visible: root.yobuData.warning !== ""
                radius: 13
                color: root.theme.surfaceHigh
                Text { anchors.fill: parent; anchors.margins: 10; text: root.yobuData.warning; color: root.theme.error; font.pixelSize: 10; wrapMode: Text.Wrap }
            }

            ListView {
                id: clipboardList
                Layout.fillWidth: true
                Layout.fillHeight: true
                orientation: ListView.Horizontal
                spacing: 8
                leftMargin: 2
                rightMargin: 2
                topMargin: 2
                bottomMargin: 2
                clip: true
                model: clipboardModel
                currentIndex: root.activeIndex
                boundsBehavior: Flickable.StopAtBounds
                reuseItems: true
                property real delegateWidth: Math.min(350, height * 0.92)
                cacheBuffer: delegateWidth + spacing
                maximumFlickVelocity: 3000
                property real wheelDestination: contentX

                NumberAnimation {
                    id: wheelScrollAnimation
                    target: clipboardList
                    property: "contentX"
                    duration: 180
                    easing.type: Easing.OutCubic
                }

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    target: null
                    onWheel: event => {
                        const hasPixels = event.pixelDelta.x !== 0 || event.pixelDelta.y !== 0;
                        const source = hasPixels ? event.pixelDelta : event.angleDelta;
                        const delta = Math.abs(source.x) > Math.abs(source.y) ? source.x : source.y;
                        const maximum = Math.max(clipboardList.originX, clipboardList.contentWidth - clipboardList.width + clipboardList.rightMargin);
                        if (hasPixels) {
                            wheelScrollAnimation.stop();
                            clipboardList.contentX = Math.max(clipboardList.originX, Math.min(maximum, clipboardList.contentX - delta));
                            clipboardList.wheelDestination = clipboardList.contentX;
                        } else {
                            if (!wheelScrollAnimation.running)
                                clipboardList.wheelDestination = clipboardList.contentX;
                            const step = (clipboardList.currentItem?.width ?? 320) + clipboardList.spacing;
                            clipboardList.wheelDestination = Math.max(clipboardList.originX, Math.min(maximum, clipboardList.wheelDestination - Math.sign(delta) * step));
                            wheelScrollAnimation.stop();
                            wheelScrollAnimation.to = clipboardList.wheelDestination;
                            wheelScrollAnimation.start();
                        }
                        event.accepted = true;
                    }
                }

                delegate: Item {
                    id: delegateRoot
                    required property var modelData
                    required property int index
                    readonly property bool previewActive: root.surfacePresented && x + width >= clipboardList.contentX - width && x <= clipboardList.contentX + clipboardList.width + width
                    width: clipboardList.delegateWidth
                    height: clipboardList.height - clipboardList.topMargin - clipboardList.bottomMargin
                    ClipboardCard {
                        anchors.fill: parent
                        anchors.margins: 4
                        theme: root.theme
                        item: modelData
                        previewBroker: root.yobuData.previewBroker
                        loadPreview: delegateRoot.previewActive
                        urlPreviewEnabled: root.yobuData.urlPreviewEnabled
                        urlPreviewShowRawUrl: root.yobuData.urlPreviewShowRawUrl
                        urlPreviewShowSiteBadge: root.yobuData.urlPreviewShowSiteBadge
                        urlPreviewNetworkEnabled: root.yobuData.urlPreviewNetworkEnabled
                        current: root.selectedId === modelData.id
                        onSelectedItem: {
                            root.selectedId = modelData.id;
                            clipboardList.forceActiveFocus();
                        }
                        onActivated: action => { root.selectedId = modelData.id; root.activate(modelData, action); }
                    }
                }

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                        const nextIndex = Math.min(count - 1, currentIndex + 1);
                        root.selectedId = root.filteredItems[nextIndex].id;
                        positionViewAtIndex(nextIndex, ListView.Contain);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                        if (currentIndex <= 0)
                            pasteSearchInput.forceActiveFocus();
                        else {
                            const nextIndex = currentIndex - 1;
                            root.selectedId = root.filteredItems[nextIndex].id;
                            positionViewAtIndex(nextIndex, ListView.Contain);
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.activate(root.activeItem, (event.modifiers & Qt.ControlModifier) && root.activeItem?.kind === "url" ? "open" : undefined);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Delete && root.deleteActiveItem()) {
                        event.accepted = true;
                    } else if (event.text && event.text.length > 0 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                        pasteSearchInput.text += event.text;
                        pasteSearchInput.forceActiveFocus();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Backspace) {
                        if (root.yobuData.query !== "") {
                            pasteSearchInput.text = root.yobuData.query.slice(0, -1);
                            pasteSearchInput.forceActiveFocus();
                        } else if (root.category !== "all") {
                            root.category = "all";
                        }
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Alt) {
                        root.category = root.category === "favorite" ? "all" : "favorite";
                        root.selectedId = "";
                        root.ensureSelection();
                        event.accepted = true;
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: clipboardList.count === 0 && !root.yobuData.loading
                    text: root.yobuData.query ? "Nothing found" : "Your clipboard history will appear here"
                    color: root.theme.muted
                    font.pixelSize: 14
                }
            }
        }
      }
    }
}
