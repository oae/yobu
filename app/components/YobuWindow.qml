import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

PanelWindow {
    id: root

    required property var theme
    required property var yobuData
    property bool overlayVisible: false
    property string targetMonitor: ""
    property string requestedProvider: "clipboard"
    property string category: "all"
    property var selectedIds: ({})
    property var currentItem: null
    property bool inspectorVisible: false
    property bool surfacePresented: false
    property real revealProgress: 0
    readonly property bool overlayActive: overlayVisible && (!targetMonitor || targetMonitor === screen.name)
    readonly property bool clipboardMode: yobuData.provider === "clipboard"
    readonly property var filteredItems: category === "all" ? yobuData.items : (category === "favorite" ? yobuData.items.filter(item => item.favorite) : yobuData.items.filter(item => item.kind === category))
    readonly property var clipboardItems: filteredItems.filter(item => item.provider === "clipboard")
    readonly property var applicationItems: filteredItems.filter(item => item.provider === "applications")
    readonly property var activeItem: currentItem || (filteredItems.length > 0 ? filteredItems[0] : null)

    signal closeRequested

    function open(provider) {
        requestedProvider = provider || "clipboard";
        const providerChanged = yobuData.provider !== requestedProvider;
        yobuData.provider = requestedProvider;
        yobuData.query = "";
        category = "all";
        currentItem = null;
        inspectorVisible = false;
        selectedIds = ({});
        searchInput.text = "";
        pasteSearchInput.text = "";
        if (!providerChanged)
            yobuData.queryNow();
        Qt.callLater(() => (clipboardMode ? clipboardList : searchInput).forceActiveFocus());
    }

    function setProvider(provider) {
        category = "all";
        currentItem = null;
        inspectorVisible = false;
        yobuData.provider = provider;
        Qt.callLater(() => (clipboardMode ? clipboardList : searchInput).forceActiveFocus());
    }

    function toggleSelection(id) {
        const updated = Object.assign({}, selectedIds);
        if (updated[id])
            delete updated[id];
        else
            updated[id] = true;
        selectedIds = updated;
    }

    function activate(item, action) {
        if (!item)
            return;
        const resolvedAction = action || (item.provider === "applications" ? "launch" : "paste");
        yobuData.activate(item, resolvedAction);
        if (item.provider === "applications" || resolvedAction === "open" || (resolvedAction === "paste" && yobuData.directPaste))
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
        currentItem = null;
        ensureSelection();
    }

    function toggleFavorite(item) {
        if (item?.provider === "clipboard")
            activate(item, item.favorite ? "unfavorite" : "favorite");
    }

    function deleteActiveItem() {
        const item = activeItem;
        if (item?.provider !== "clipboard")
            return false;
        yobuData.activate(item, "delete");
        return true;
    }

    function ensureSelection() {
        const selectionExists = currentItem && filteredItems.some(item => item.id === currentItem.id && item.provider === currentItem.provider);
        if (!selectionExists)
            currentItem = filteredItems.length > 0 ? filteredItems[0] : null;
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
        openTimer.start();
    }

    function dismissSurface() {
        openTimer.stop();
        revealProgress = 0;
        closeTimer.restart();
    }

    visible: true
    color: "transparent"
    mask: overlayActive ? null : emptyRegion
    implicitWidth: surfacePresented ? (clipboardMode ? screen.width : Math.min(screen.width - 72, 3000)) : 1
    implicitHeight: surfacePresented ? (clipboardMode ? Math.min(screen.height - 40, 460) : Math.min(screen.height - 56, 1600)) : 1
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "yobu"
    WlrLayershell.keyboardFocus: overlayActive ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    anchors.bottom: true
    anchors.right: !clipboardMode
    margins.bottom: clipboardMode ? 0 : 28
    margins.right: clipboardMode ? 0 : 28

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
            if (!root.overlayActive)
                root.surfacePresented = false;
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

    Shortcut {
        sequence: "Escape"
        enabled: root.overlayActive
        context: Qt.ApplicationShortcut
        onActivated: {
            if (root.inspectorVisible)
                root.inspectorVisible = false;
            else
                root.closeRequested();
        }
    }

    Shortcut { sequence: "Ctrl+F"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: (root.clipboardMode ? pasteSearchInput : searchInput).forceActiveFocus() }
    Shortcut { sequence: "Tab"; enabled: root.overlayActive && root.clipboardMode; context: Qt.ApplicationShortcut; onActivated: root.cycleCategory(1) }
    Shortcut { sequence: "Shift+Tab"; enabled: root.overlayActive && root.clipboardMode; context: Qt.ApplicationShortcut; onActivated: root.cycleCategory(-1) }
    Shortcut { sequence: "Ctrl+S"; enabled: root.overlayActive && root.clipboardMode && root.activeItem !== null; context: Qt.ApplicationShortcut; onActivated: root.toggleFavorite(root.activeItem) }
    Shortcut { sequence: "Ctrl+1"; enabled: root.overlayActive && root.clipboardMode; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(0) }
    Shortcut { sequence: "Ctrl+2"; enabled: root.overlayActive && root.clipboardMode; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(1) }
    Shortcut { sequence: "Ctrl+3"; enabled: root.overlayActive && root.clipboardMode; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(2) }
    Shortcut { sequence: "Ctrl+4"; enabled: root.overlayActive && root.clipboardMode; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(3) }
    Shortcut { sequence: "Ctrl+5"; enabled: root.overlayActive && root.clipboardMode; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(4) }
    Shortcut { sequence: "Ctrl+6"; enabled: root.overlayActive && root.clipboardMode; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(5) }
    Shortcut { sequence: "Ctrl+7"; enabled: root.overlayActive && root.clipboardMode; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(6) }
    Shortcut { sequence: "Ctrl+8"; enabled: root.overlayActive && root.clipboardMode; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(7) }
    Shortcut { sequence: "Ctrl+9"; enabled: root.overlayActive && root.clipboardMode; context: Qt.ApplicationShortcut; onActivated: root.quickActivate(8) }

    Rectangle {
        id: panel
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: parent.height
        anchors.bottomMargin: (-height - 5) * (1 - root.revealProgress)
        visible: root.surfacePresented
        opacity: root.revealProgress
        topLeftRadius: 30
        topRightRadius: 30
        bottomLeftRadius: root.clipboardMode ? 0 : 30
        bottomRightRadius: root.clipboardMode ? 0 : 30
        color: Qt.rgba(root.theme.background.r, root.theme.background.g, root.theme.background.b, 0.78)
        border.width: 0
        clip: true

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: root.clipboardMode ? 14 : 22
            spacing: root.clipboardMode ? 8 : 16

            RowLayout {
                Layout.fillWidth: true
                spacing: 14
                visible: !root.clipboardMode

                Rectangle {
                    width: 38
                    height: 38
                    radius: 14
                    color: root.theme.primary
                    Text { anchors.centerIn: parent; text: "よ"; color: root.theme.primaryText; font.pixelSize: 19; font.weight: Font.Bold }
                }
                Text { text: "Yobu"; color: root.theme.text; font.pixelSize: 22; font.weight: Font.DemiBold }
                Rectangle { width: 1; height: 28; color: root.theme.outline }

                ProviderChip { theme: root.theme; label: "◎  All"; selected: root.yobuData.provider === "all"; onClicked: root.setProvider("all") }
                ProviderChip { theme: root.theme; label: "▣  Clipboard"; selected: root.yobuData.provider === "clipboard"; onClicked: root.setProvider("clipboard") }
                ProviderChip { theme: root.theme; label: "⌘  Apps"; selected: root.yobuData.provider === "applications"; onClicked: root.setProvider("applications") }
                ProviderChip { theme: root.theme; label: "⌁  Commands"; selected: false }
                ProviderChip { theme: root.theme; label: "♙  Vault"; selected: false }
                Item { Layout.fillWidth: true }

                Rectangle {
                    width: 38
                    height: 38
                    radius: 19
                    color: closeMouse.containsMouse ? root.theme.surfaceHigh : "transparent"
                    Text { anchors.centerIn: parent; text: "×"; color: root.theme.text; font.pixelSize: 24 }
                    MouseArea { id: closeMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.closeRequested() }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                visible: !root.clipboardMode

                Rectangle {
                    Layout.preferredWidth: root.clipboardMode ? Math.min(900, panel.width * 0.42) : -1
                    Layout.fillWidth: !root.clipboardMode
                    implicitHeight: 52
                    radius: 18
                    color: root.theme.surface
                    border.width: searchInput.activeFocus ? 2 : 1
                    border.color: searchInput.activeFocus ? root.theme.primary : root.theme.outline

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 13
                        spacing: 10
                        Text { text: "⌕"; color: root.theme.primary; font.pixelSize: 24 }

                        TextInput {
                            id: searchInput
                            Layout.fillWidth: true
                            color: root.theme.text
                            selectionColor: root.theme.primary
                            selectedTextColor: root.theme.primaryText
                            font.pixelSize: 16
                            clip: true
                            text: root.yobuData.query
                            onTextChanged: root.yobuData.query = text
                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Delete && root.deleteActiveItem()) {
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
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
                            Text { anchors.fill: parent; visible: !searchInput.text; text: root.clipboardMode ? "Search clipboard" : "Search everything"; color: root.theme.muted; font: searchInput.font }
                        }
                        Text { text: root.yobuData.loading ? "···" : `${root.filteredItems.length}`; color: root.theme.muted; font.pixelSize: 10 }
                    }
                }

                RowLayout {
                    visible: root.clipboardMode
                    spacing: 6
                    Repeater {
                        model: [{ id: "all", name: "All" }, { id: "text", name: "Text" }, { id: "image", name: "Images" }, { id: "code", name: "Code" }, { id: "url", name: "Links" }, { id: "color", name: "Colors" }, { id: "emoji", name: "Emoji" }, { id: "file", name: "Files" }]
                        ProviderChip {
                            required property var modelData
                            theme: root.theme
                            label: modelData.name
                            selected: root.category === modelData.id
                            onClicked: root.category = modelData.id
                        }
                    }
                }
                Item { visible: root.clipboardMode; Layout.fillWidth: true }
                ProviderChip { visible: root.clipboardMode; theme: root.theme; label: "Ⅱ"; selected: false }
            }

            RowLayout {
                Layout.fillWidth: true
                implicitHeight: 46
                spacing: 10
                visible: root.clipboardMode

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
                                root.currentItem = null;
                            }
                        }
                    }
                }

                Rectangle {
                    width: 42
                    height: 42
                    radius: 14
                    color: addMouse.containsMouse ? root.theme.surfaceHigh : "transparent"
                    Text { anchors.centerIn: parent; text: "+"; color: root.theme.text; font.pixelSize: 21 }
                    MouseArea { id: addMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor }
                }

                Item { Layout.fillWidth: true }

                ProviderChip { theme: root.theme; label: "All providers"; selected: false; onClicked: root.setProvider("all") }

                Rectangle {
                    width: 42
                    height: 42
                    radius: 21
                    color: pasteCloseMouse.containsMouse ? root.theme.surfaceHigh : "transparent"
                    Text { anchors.centerIn: parent; text: "×"; color: root.theme.text; font.pixelSize: 22 }
                    MouseArea { id: pasteCloseMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.closeRequested() }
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

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 16
                visible: root.clipboardMode

                ListView {
                    id: clipboardList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    orientation: ListView.Horizontal
                    spacing: 5
                    leftMargin: 2
                    rightMargin: 2
                    topMargin: 2
                    bottomMargin: 2
                    clip: true
                    model: root.filteredItems
                    currentIndex: count > 0 ? 0 : -1
                    boundsBehavior: Flickable.StopAtBounds
                    cacheBuffer: width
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
                        required property var modelData
                        required property int index
                        width: Math.min(350, clipboardList.height * 0.92)
                        height: clipboardList.height - clipboardList.topMargin - clipboardList.bottomMargin

                        ClipboardCard {
                            anchors.fill: parent
                            anchors.margins: 5
                            theme: root.theme
                            item: modelData
                            loadPreview: root.overlayActive && root.clipboardMode
                            urlPreviewEnabled: root.yobuData.urlPreviewEnabled
                            urlPreviewShowRawUrl: root.yobuData.urlPreviewShowRawUrl
                            urlPreviewShowSiteBadge: root.yobuData.urlPreviewShowSiteBadge
                            urlPreviewNetworkEnabled: root.yobuData.urlPreviewNetworkEnabled
                            current: root.activeItem?.id === modelData.id && root.activeItem?.provider === modelData.provider
                            selected: root.selectedIds[modelData.id] ?? false
                            onSelectedItem: {
                                root.currentItem = modelData;
                                clipboardList.currentIndex = index;
                                clipboardList.forceActiveFocus();
                            }
                            onActivated: action => { root.currentItem = modelData; root.activate(modelData, action); }
                            onSelectionToggled: root.toggleSelection(modelData.id)
                            onInspected: {
                                root.currentItem = modelData;
                                root.inspectorVisible = true;
                            }
                        }
                    }

                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                            currentIndex = Math.min(count - 1, currentIndex + 1);
                            root.currentItem = root.filteredItems[currentIndex];
                            positionViewAtIndex(currentIndex, ListView.Contain);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                            if (currentIndex <= 0)
                                pasteSearchInput.forceActiveFocus();
                            else {
                                currentIndex--;
                                root.currentItem = root.filteredItems[currentIndex];
                                positionViewAtIndex(currentIndex, ListView.Contain);
                            }
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            root.activate(root.activeItem, (event.modifiers & Qt.ControlModifier) && root.activeItem?.kind === "url" ? "open" : undefined);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Space) {
                            root.inspectorVisible = !root.inspectorVisible;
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
                            root.currentItem = null;
                            root.ensureSelection();
                            event.accepted = true;
                        }
                    }

                    Text { anchors.centerIn: parent; visible: clipboardList.count === 0 && !root.yobuData.loading; text: root.yobuData.query ? "Nothing found" : "Your clipboard history will appear here"; color: root.theme.muted; font.pixelSize: 14 }
                }

            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 16
                visible: !root.clipboardMode

                Rectangle {
                    Layout.preferredWidth: 260
                    Layout.fillHeight: true
                    radius: 22
                    color: root.theme.surfaceLow
                    border.width: 1
                    border.color: root.theme.outline

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8
                        Text { text: "PROVIDERS"; color: root.theme.muted; font.pixelSize: 9; font.weight: Font.Bold; leftPadding: 10 }

                        Repeater {
                            model: [{ id: "all", label: "◎   All", count: root.yobuData.items.length }, { id: "clipboard", label: "▣   Clipboard", count: root.clipboardItems.length }, { id: "applications", label: "⌘   Applications", count: root.applicationItems.length }]
                            Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 48
                                radius: 15
                                color: root.yobuData.provider === modelData.id ? root.theme.surfaceHigh : (navMouse.containsMouse ? root.theme.surface : "transparent")
                                border.width: root.yobuData.provider === modelData.id ? 1 : 0
                                border.color: root.yobuData.provider === modelData.id ? root.theme.primary : "transparent"
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 13
                                    anchors.rightMargin: 12
                                    Text { Layout.fillWidth: true; text: modelData.label; color: root.theme.text; font.pixelSize: 12; font.weight: Font.DemiBold }
                                    Text { text: modelData.count; color: root.theme.muted; font.pixelSize: 10 }
                                }
                                MouseArea { id: navMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.setProvider(modelData.id) }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: root.theme.outline }
                        Text { text: "COMING NEXT"; color: root.theme.muted; font.pixelSize: 9; font.weight: Font.Bold; leftPadding: 10 }
                        Text { text: "⌁   Commands"; color: root.theme.muted; font.pixelSize: 12; leftPadding: 10 }
                        Text { text: "♙   Vault"; color: root.theme.muted; font.pixelSize: 12; leftPadding: 10 }
                        Item { Layout.fillHeight: true }
                        Text { text: "Encrypted on this device"; color: root.theme.muted; font.pixelSize: 9; leftPadding: 10 }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 12
                    Text { visible: root.clipboardItems.length > 0; text: "Clipboard"; color: root.theme.text; font.pixelSize: 14; font.weight: Font.DemiBold }

                    ListView {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.clipboardItems.length > 0 ? 380 : 0
                        visible: root.clipboardItems.length > 0
                        orientation: ListView.Horizontal
                        spacing: 12
                        clip: true
                        model: root.clipboardItems
                        boundsBehavior: Flickable.StopAtBounds
                        delegate: ClipboardCard {
                            required property var modelData
                            required property int index
                            width: 400
                            height: ListView.view.height
                            theme: root.theme
                            item: modelData
                            loadPreview: root.overlayActive && !root.clipboardMode
                            urlPreviewEnabled: root.yobuData.urlPreviewEnabled
                            urlPreviewShowRawUrl: root.yobuData.urlPreviewShowRawUrl
                            urlPreviewShowSiteBadge: root.yobuData.urlPreviewShowSiteBadge
                            urlPreviewNetworkEnabled: root.yobuData.urlPreviewNetworkEnabled
                            current: root.activeItem?.id === modelData.id && root.activeItem?.provider === modelData.provider
                            selected: root.selectedIds[modelData.id] ?? false
                            onSelectedItem: root.currentItem = modelData
                            onActivated: action => { root.currentItem = modelData; root.activate(modelData, action); }
                            onSelectionToggled: root.toggleSelection(modelData.id)
                            onInspected: root.currentItem = modelData
                        }
                    }

                    Text { visible: root.applicationItems.length > 0; text: "Applications"; color: root.theme.text; font.pixelSize: 14; font.weight: Font.DemiBold }

                    GridView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: root.applicationItems.length > 0
                        model: root.applicationItems
                        cellWidth: 460
                        cellHeight: 210
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        delegate: Rectangle {
                            required property var modelData
                            width: 444
                            height: 194
                            radius: 18
                            color: appMouse.containsMouse || (root.activeItem?.id === modelData.id && root.activeItem?.provider === modelData.provider) ? root.theme.surfaceHigh : root.theme.surface
                            border.width: root.activeItem?.id === modelData.id && root.activeItem?.provider === modelData.provider ? 2 : 1
                            border.color: root.activeItem?.id === modelData.id && root.activeItem?.provider === modelData.provider ? root.theme.primary : root.theme.outline
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 12
                                Rectangle {
                                    width: 72
                                    height: 72
                                    radius: 20
                                    color: root.theme.surfaceLow
                                    Image { anchors.centerIn: parent; width: 48; height: 48; source: Quickshell.iconPath(modelData.icon, "application-x-executable"); sourceSize.width: 48; sourceSize.height: 48 }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    Text { Layout.fillWidth: true; text: modelData.title; textFormat: Text.PlainText; color: root.theme.text; font.pixelSize: 17; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                    Text { Layout.fillWidth: true; text: modelData.subtitle; textFormat: Text.PlainText; color: root.theme.muted; font.pixelSize: 13; elide: Text.ElideRight }
                                    Text { text: "Applications"; color: root.theme.primary; font.pixelSize: 11; font.weight: Font.DemiBold }
                                }
                            }
                            MouseArea {
                                id: appMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.currentItem = modelData
                                onDoubleClicked: root.activate(modelData, "launch")
                            }
                        }
                    }

                    Text { Layout.fillWidth: true; Layout.fillHeight: true; visible: root.filteredItems.length === 0 && !root.yobuData.loading; text: root.yobuData.query ? "Nothing found" : "Providers will appear here"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; color: root.theme.muted; font.pixelSize: 14 }
                }

                InspectorPane { Layout.preferredWidth: 520; Layout.fillHeight: true; theme: root.theme; yobuData: root.yobuData; item: root.activeItem; onCloseRequested: root.closeRequested() }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 48
                radius: 16
                color: root.theme.surfaceLow
                border.width: 1
                border.color: root.theme.outline
                visible: !root.clipboardMode
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 10
                    Text { text: Object.keys(root.selectedIds).length > 0 ? `${Object.keys(root.selectedIds).length} in Paste Stack` : "Enter"; color: Object.keys(root.selectedIds).length > 0 ? root.theme.primary : root.theme.text; font.pixelSize: 10; font.weight: Font.DemiBold }
                    Text { text: root.clipboardMode ? "Paste" : "Action"; color: root.theme.muted; font.pixelSize: 10 }
                    Item { Layout.fillWidth: true }
                    Text { text: "Shift + Enter   Plain"; color: root.theme.muted; font.pixelSize: 10 }
                    Text { text: "Tab   Providers"; color: root.theme.muted; font.pixelSize: 10 }
                    Text { text: "Esc   Close"; color: root.theme.muted; font.pixelSize: 10 }
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            visible: root.clipboardMode && root.inspectorVisible
            color: Qt.rgba(0, 0, 0, 0.34)
            z: 20

            MouseArea {
                anchors.fill: parent
                onClicked: root.inspectorVisible = false
            }

            InspectorPane {
                width: Math.min(560, parent.width * 0.32)
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                anchors.margins: 18
                theme: root.theme
                yobuData: root.yobuData
                item: root.activeItem
                onCloseRequested: root.closeRequested()

                Rectangle {
                    width: 34
                    height: 34
                    radius: 17
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 12
                    color: inspectorCloseMouse.containsMouse ? root.theme.surfaceHigh : root.theme.surface
                    Text { anchors.centerIn: parent; text: "×"; color: root.theme.text; font.pixelSize: 21 }
                    MouseArea { id: inspectorCloseMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.inspectorVisible = false }
                }
            }
        }
    }
}
