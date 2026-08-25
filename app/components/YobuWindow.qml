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
    property bool keepOpen: false
    property string targetMonitor: ""
    property string category: "all"
    property string selectedId: ""
    property bool surfacePresented: false
    property real revealProgress: 0
    readonly property bool panelLoaded: panelLoader.status === Loader.Ready
    readonly property string panelGeometry: panelLoader.item ? `${panelLoader.item.width}x${panelLoader.item.height}@${panelLoader.item.x},${panelLoader.item.y}` : "none"
    readonly property bool overlayActive: overlayVisible && (!targetMonitor || targetMonitor === screen.name)
    readonly property bool verticalEdge: yobuData.edge === "left" || yobuData.edge === "right"
    readonly property var categories: [
        { id: "all", name: "Clipboard History", shortName: "All", dot: theme.primary },
        { id: "favorite", name: "Favorites", shortName: "Favorites", dot: theme.tertiary },
        { id: "url", name: "Useful Links", shortName: "Links", dot: theme.secondary },
        { id: "image", name: "Images", shortName: "Images", dot: theme.error },
        { id: "code", name: "Code Snippets", shortName: "Code", dot: theme.primary },
        { id: "color", name: "Colors", shortName: "Colors", dot: theme.tertiary },
        { id: "emoji", name: "Emoji", shortName: "Emoji", dot: theme.secondary },
        { id: "file", name: "Files", shortName: "Files", dot: theme.primary }
    ]
    readonly property var filteredItems: category === "all" ? yobuData.items : (category === "favorite" ? yobuData.items.filter(item => item.favorite) : yobuData.items.filter(item => item.kind === category))
    readonly property int activeIndex: selectedId === "" ? (filteredItems.length > 0 ? 0 : -1) : filteredItems.findIndex(item => item.id === selectedId)
    readonly property var activeItem: activeIndex >= 0 ? filteredItems[activeIndex] : null

    signal closeRequested
    signal settingsRequested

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
        return categories.map(entry => entry.id);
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
    implicitWidth: surfacePresented ? (verticalEdge ? Math.min(screen.width - 40, 460) : screen.width) : 1
    implicitHeight: surfacePresented ? (verticalEdge ? screen.height : Math.min(screen.height - 40, 460)) : 1
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "yobu"
    WlrLayershell.keyboardFocus: overlayActive && !keepOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    anchors.left: yobuData.edge === "left"
    anchors.right: yobuData.edge === "right"
    anchors.top: yobuData.edge === "top"
    anchors.bottom: yobuData.edge === "bottom"

    Region { id: emptyRegion }

    HyprlandFocusGrab {
        windows: [root]
        active: root.overlayActive && !root.keepOpen && root.surfacePresented && root.revealProgress > 0.98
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
    Shortcut { sequence: "Tab"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: panelLoader.item?.toggleKeyboardFocus() }
    Shortcut { sequence: "Shift+Tab"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: panelLoader.item?.toggleKeyboardFocus() }
    Shortcut { sequence: "Ctrl+Tab"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.cycleCategory(1) }
    Shortcut { sequence: "Ctrl+Shift+Tab"; enabled: root.overlayActive; context: Qt.ApplicationShortcut; onActivated: root.cycleCategory(-1) }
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
      Item {
        id: panel
        readonly property real shoulder: 30
        readonly property color surfaceColor: Qt.rgba(root.theme.background.r, root.theme.background.g, root.theme.background.b, 0.78)
        function prepare() {
            pasteSearchInput.text = "";
            Qt.callLater(() => clipboardList.forceActiveFocus());
        }
        function focusSearch() { pasteSearchInput.forceActiveFocus(); }
        function toggleKeyboardFocus() {
            if (pasteSearchInput.activeFocus) {
                root.ensureSelection();
                clipboardList.forceActiveFocus();
            } else {
                pasteSearchInput.forceActiveFocus();
            }
        }
        anchors.fill: parent
        opacity: root.revealProgress
        transform: Translate {
            x: root.yobuData.edge === "left" ? -(panel.width + 5) * (1 - root.revealProgress)
               : root.yobuData.edge === "right" ? (panel.width + 5) * (1 - root.revealProgress) : 0
            y: root.yobuData.edge === "top" ? -(panel.height + 5) * (1 - root.revealProgress)
               : root.yobuData.edge === "bottom" ? (panel.height + 5) * (1 - root.revealProgress) : 0
        }
        layer.enabled: root.revealProgress > 0 && root.revealProgress < 1
        layer.smooth: true

        Canvas {
            id: edgeShoulders
            anchors.fill: parent

            function drawWedge(context, points, control, end) {
                context.beginPath();
                context.moveTo(points[0], points[1]);
                context.lineTo(points[2], points[3]);
                context.lineTo(points[4], points[5]);
                context.quadraticCurveTo(control[0], control[1], end[0], end[1]);
                context.closePath();
                context.fill();
            }

            onPaint: {
                const context = getContext("2d");
                const width = edgeShoulders.width;
                const height = edgeShoulders.height;
                const radius = panel.shoulder;
                context.clearRect(0, 0, width, height);
                context.fillStyle = panel.surfaceColor;
                if (root.yobuData.edge === "bottom") {
                    drawWedge(context, [0, height, radius, height, radius, height - radius], [radius, height], [0, height]);
                    drawWedge(context, [width, height, width - radius, height, width - radius, height - radius], [width - radius, height], [width, height]);
                } else if (root.yobuData.edge === "top") {
                    drawWedge(context, [0, 0, radius, 0, radius, radius], [radius, 0], [0, 0]);
                    drawWedge(context, [width, 0, width - radius, 0, width - radius, radius], [width - radius, 0], [width, 0]);
                } else if (root.yobuData.edge === "left") {
                    drawWedge(context, [0, 0, 0, radius, radius, radius], [0, radius], [0, 0]);
                    drawWedge(context, [0, height, 0, height - radius, radius, height - radius], [0, height - radius], [0, height]);
                } else {
                    drawWedge(context, [width, 0, width, radius, width - radius, radius], [width, radius], [width, 0]);
                    drawWedge(context, [width, height, width, height - radius, width - radius, height - radius], [width, height - radius], [width, height]);
                }
            }

            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            Connections {
                target: root.yobuData
                function onEdgeChanged() { edgeShoulders.requestPaint(); }
            }
            Connections {
                target: panel
                function onSurfaceColorChanged() { edgeShoulders.requestPaint(); }
            }
        }

        Rectangle {
            id: panelBody
            x: root.verticalEdge ? 0 : panel.shoulder
            y: root.verticalEdge ? panel.shoulder : 0
            width: root.verticalEdge ? panel.width : panel.width - panel.shoulder * 2
            height: root.verticalEdge ? panel.height - panel.shoulder * 2 : panel.height
            topLeftRadius: root.yobuData.edge === "right" || root.yobuData.edge === "bottom" ? panel.shoulder : 0
            topRightRadius: root.yobuData.edge === "left" || root.yobuData.edge === "bottom" ? panel.shoulder : 0
            bottomLeftRadius: root.yobuData.edge === "right" || root.yobuData.edge === "top" ? panel.shoulder : 0
            bottomRightRadius: root.yobuData.edge === "left" || root.yobuData.edge === "top" ? panel.shoulder : 0
            color: panel.surfaceColor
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
                    id: searchBox
                    readonly property bool expanded: root.verticalEdge || pasteSearchInput.activeFocus || pasteSearchInput.text !== ""
                    Layout.fillWidth: root.verticalEdge
                    Layout.preferredWidth: root.verticalEdge ? 1 : (expanded ? 520 : 44)
                    implicitHeight: 44
                    radius: 15
                    color: root.theme.surface
                    border.width: pasteSearchInput.activeFocus ? 2 : 1
                    border.color: pasteSearchInput.activeFocus ? root.theme.primary : root.theme.outline

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 13
                        anchors.rightMargin: 13
                        spacing: 9
                        Text {
                            Layout.preferredWidth: 18
                            Layout.alignment: Qt.AlignVCenter
                            text: "⌕"
                            color: root.theme.primary
                            font.pixelSize: 21
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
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
                            visible: searchBox.expanded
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

                Rectangle { width: 1; height: 32; visible: !root.verticalEdge; color: root.theme.outline }

                Repeater {
                    model: root.categories
                    Rectangle {
                        required property var modelData
                        visible: !root.verticalEdge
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
                    color: settingsMouse.containsMouse ? root.theme.surfaceHigh : "transparent"
                    Image { anchors.centerIn: parent; width: 18; height: 18; source: Quickshell.iconPath("settings-configure", "preferences-system"); sourceSize.width: 18; sourceSize.height: 18 }
                    MouseArea { id: settingsMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.settingsRequested() }
                }

                Rectangle {
                    width: 42
                    height: 42
                    radius: 21
                    color: closeMouse.containsMouse ? root.theme.surfaceHigh : "transparent"
                    Text { anchors.centerIn: parent; text: "×"; color: root.theme.text; font.pixelSize: 22 }
                    MouseArea { id: closeMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.closeRequested() }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                visible: root.verticalEdge
                columns: 4
                rowSpacing: 5
                columnSpacing: 5

                Repeater {
                    model: root.categories
                    Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 38
                        radius: 13
                        color: root.category === modelData.id ? root.theme.surfaceHigh : (verticalTabMouse.containsMouse ? root.theme.surface : "transparent")
                        border.width: root.category === modelData.id ? 1 : 0
                        border.color: root.theme.outline
                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 6
                            Rectangle { width: 7; height: 7; radius: 4; color: modelData.dot }
                            Text { text: modelData.shortName; color: root.theme.text; font.pixelSize: 10; font.weight: root.category === modelData.id ? Font.DemiBold : Font.Normal }
                        }
                        MouseArea {
                            id: verticalTabMouse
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
                orientation: root.verticalEdge ? ListView.Vertical : ListView.Horizontal
                spacing: 8
                leftMargin: 2
                rightMargin: 2
                topMargin: 2
                bottomMargin: 2
                clip: true
                model: clipboardModel
                currentIndex: -1
                boundsBehavior: Flickable.StopAtBounds
                boundsMovement: Flickable.StopAtBounds
                reuseItems: true
                property real delegateWidth: Math.min(350, height * 0.92)
                property real delegateHeight: Math.min(430, width * 1.12)
                cacheBuffer: (root.verticalEdge ? delegateHeight : delegateWidth) + spacing
                maximumFlickVelocity: 3000
                property real wheelDestination: contentX
                property real verticalWheelDestination: contentY

                function leadingBound() {
                    return root.verticalEdge ? originY - topMargin : originX - leftMargin;
                }
                function trailingBound() {
                    const leading = leadingBound();
                    const origin = root.verticalEdge ? originY : originX;
                    const extent = root.verticalEdge ? contentHeight : contentWidth;
                    const viewport = root.verticalEdge ? height : width;
                    const margin = root.verticalEdge ? bottomMargin : rightMargin;
                    return Math.max(leading, origin + Math.max(0, extent) - viewport + margin);
                }
                function synchronizeWheelTarget() {
                    const leading = leadingBound();
                    const trailing = trailingBound();
                    if (root.verticalEdge) {
                        contentY = Math.max(leading, Math.min(trailing, contentY));
                        verticalWheelDestination = contentY;
                    } else {
                        contentX = Math.max(leading, Math.min(trailing, contentX));
                        wheelDestination = contentX;
                    }
                }
                function animateIndexIntoView(index) {
                    if (index < 0 || index >= count) return;

                    const vertical = root.verticalEdge;
                    const item = itemAtIndex(index);
                    const extent = item ? (vertical ? item.height : item.width) : (vertical ? delegateHeight : delegateWidth);
                    const origin = vertical ? originY : originX;
                    const start = item ? (vertical ? item.y : item.x) : origin + index * (extent + spacing);
                    const position = vertical ? contentY : contentX;
                    const viewport = vertical ? height : width;
                    const leadingMargin = vertical ? topMargin : leftMargin;
                    const trailingMargin = vertical ? bottomMargin : rightMargin;
                    let destination = position;

                    if (start < position + leadingMargin)
                        destination = start - leadingMargin;
                    else if (start + extent > position + viewport - trailingMargin)
                        destination = start + extent - viewport + trailingMargin;

                    destination = Math.max(leadingBound(), Math.min(trailingBound(), destination));
                    wheelScrollAnimation.stop();
                    verticalWheelScrollAnimation.stop();
                    if (Math.abs(destination - position) < 0.5) {
                        synchronizeWheelTarget();
                        return;
                    }
                    if (vertical) {
                        verticalWheelDestination = destination;
                        verticalWheelScrollAnimation.to = destination;
                        verticalWheelScrollAnimation.start();
                    } else {
                        wheelDestination = destination;
                        wheelScrollAnimation.to = destination;
                        wheelScrollAnimation.start();
                    }
                }

                onMovementStarted: {
                    wheelScrollAnimation.stop();
                    verticalWheelScrollAnimation.stop();
                    synchronizeWheelTarget();
                }
                onMovementEnded: synchronizeWheelTarget()
                onContentWidthChanged: Qt.callLater(synchronizeWheelTarget)
                onContentHeightChanged: Qt.callLater(synchronizeWheelTarget)
                onOriginXChanged: Qt.callLater(synchronizeWheelTarget)
                onOriginYChanged: Qt.callLater(synchronizeWheelTarget)

                NumberAnimation {
                    id: wheelScrollAnimation
                    target: clipboardList
                    property: "contentX"
                    duration: 180
                    easing.type: Easing.OutCubic
                }

                NumberAnimation {
                    id: verticalWheelScrollAnimation
                    target: clipboardList
                    property: "contentY"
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
                        const origin = clipboardList.leadingBound();
                        const current = root.verticalEdge ? clipboardList.contentY : clipboardList.contentX;
                        const maximum = clipboardList.trailingBound();
                        if (hasPixels) {
                            wheelScrollAnimation.stop();
                            verticalWheelScrollAnimation.stop();
                            const destination = Math.max(origin, Math.min(maximum, current - delta));
                            if (root.verticalEdge) {
                                clipboardList.contentY = destination;
                                clipboardList.verticalWheelDestination = destination;
                            } else {
                                clipboardList.contentX = destination;
                                clipboardList.wheelDestination = destination;
                            }
                        } else {
                            const step = (root.verticalEdge ? clipboardList.delegateHeight : clipboardList.delegateWidth) + clipboardList.spacing;
                            if (root.verticalEdge) {
                                if (!verticalWheelScrollAnimation.running)
                                    clipboardList.verticalWheelDestination = clipboardList.contentY;
                                const destination = Math.max(origin, Math.min(maximum, clipboardList.verticalWheelDestination - Math.sign(delta) * step));
                                if (Math.abs(destination - clipboardList.contentY) < 0.5) {
                                    clipboardList.verticalWheelDestination = clipboardList.contentY;
                                    event.accepted = true;
                                    return;
                                }
                                clipboardList.verticalWheelDestination = destination;
                                verticalWheelScrollAnimation.stop();
                                verticalWheelScrollAnimation.to = clipboardList.verticalWheelDestination;
                                verticalWheelScrollAnimation.start();
                            } else {
                                if (!wheelScrollAnimation.running)
                                    clipboardList.wheelDestination = clipboardList.contentX;
                                const destination = Math.max(origin, Math.min(maximum, clipboardList.wheelDestination - Math.sign(delta) * step));
                                if (Math.abs(destination - clipboardList.contentX) < 0.5) {
                                    clipboardList.wheelDestination = clipboardList.contentX;
                                    event.accepted = true;
                                    return;
                                }
                                clipboardList.wheelDestination = destination;
                                wheelScrollAnimation.stop();
                                wheelScrollAnimation.to = clipboardList.wheelDestination;
                                wheelScrollAnimation.start();
                            }
                        }
                        event.accepted = true;
                    }
                }

                delegate: Item {
                    id: delegateRoot
                    required property var modelData
                    required property int index
                    readonly property bool previewActive: root.surfacePresented && (root.verticalEdge
                        ? y + height >= clipboardList.contentY - height && y <= clipboardList.contentY + clipboardList.height + height
                        : x + width >= clipboardList.contentX - width && x <= clipboardList.contentX + clipboardList.width + width)
                    width: root.verticalEdge ? clipboardList.width - clipboardList.leftMargin - clipboardList.rightMargin : clipboardList.delegateWidth
                    height: root.verticalEdge ? clipboardList.delegateHeight : clipboardList.height - clipboardList.topMargin - clipboardList.bottomMargin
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
                        onVisionDetailsRequested: {
                            root.selectedId = modelData.id;
                            root.yobuData.requestVisionDetails(modelData);
                        }
                    }
                }

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                        if (count === 0) {
                            event.accepted = true;
                            return;
                        }
                        const nextIndex = Math.min(count - 1, root.activeIndex + 1);
                        root.selectedId = root.filteredItems[nextIndex].id;
                        animateIndexIntoView(nextIndex);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                        if (root.activeIndex <= 0)
                            pasteSearchInput.forceActiveFocus();
                        else {
                            const nextIndex = root.activeIndex - 1;
                            root.selectedId = root.filteredItems[nextIndex].id;
                            animateIndexIntoView(nextIndex);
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

            Rectangle {
                anchors.fill: parent
                z: 20
                visible: root.yobuData.visionDetails !== null
                color: Qt.rgba(root.theme.background.r, root.theme.background.g, root.theme.background.b, 0.96)

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 24
                spacing: 12
                RowLayout {
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: "Image analysis"; color: root.theme.text; font.pixelSize: 22; font.weight: Font.Bold }
                    Text { text: root.yobuData.visionDetails?.state ?? ""; color: root.theme.primary; font.pixelSize: 12; font.weight: Font.DemiBold }
                    Rectangle {
                        width: 40; height: 40; radius: 20; color: detailsClose.containsMouse ? root.theme.surfaceHigh : "transparent"
                        Text { anchors.centerIn: parent; text: "×"; color: root.theme.text; font.pixelSize: 22 }
                        MouseArea { id: detailsClose; anchors.fill: parent; hoverEnabled: true; onClicked: root.yobuData.visionDetails = null }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: `OCR: ${root.yobuData.visionDetails?.ocrModel || "disabled"} · Objects: ${root.yobuData.visionDetails?.objectModel || "disabled"}`
                    color: root.theme.muted; font.pixelSize: 10; elide: Text.ElideRight
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 7
                    Repeater {
                        model: root.yobuData.visionDetails?.labels ?? []
                        Rectangle {
                            required property var modelData
                            implicitWidth: detailLabel.implicitWidth + 20; implicitHeight: 30; radius: 11
                            color: root.theme.surfaceHigh; border.width: 1; border.color: root.theme.outline
                            Text { id: detailLabel; anchors.centerIn: parent; text: `${modelData.label}${modelData.count > 1 ? ` ×${modelData.count}` : ""} · ${Math.round(modelData.confidence * 100)}%`; color: root.theme.text; font.pixelSize: 11 }
                        }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true; radius: 14
                    color: root.theme.surface; border.width: 1; border.color: root.theme.outline
                    Flickable {
                        anchors.fill: parent; anchors.margins: 12; contentHeight: ocrDetails.implicitHeight; clip: true
                        Text { id: ocrDetails; width: parent.width; text: root.yobuData.visionDetails?.ocrText || "No searchable text detected."; textFormat: Text.PlainText; color: root.theme.text; font.pixelSize: 13; font.family: "monospace"; wrapMode: Text.Wrap }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: root.yobuData.visionDetails?.errorCode ? `Status: ${root.yobuData.visionDetails.errorCode}` : "Derived metadata is encrypted with clipboard history."; color: root.theme.muted; font.pixelSize: 10 }
                    Rectangle {
                        implicitWidth: reanalyzeText.implicitWidth + 24; implicitHeight: 36; radius: 12; color: reanalyzeMouse.containsMouse ? root.theme.surfaceHigh : root.theme.surface
                        Text { id: reanalyzeText; anchors.centerIn: parent; text: "Reanalyze"; color: root.theme.text; font.pixelSize: 12; font.weight: Font.DemiBold }
                        MouseArea { id: reanalyzeMouse; anchors.fill: parent; hoverEnabled: true; onClicked: root.yobuData.visionItemCommand("reanalyze") }
                    }
                    Rectangle {
                        implicitWidth: deleteAnalysisText.implicitWidth + 24; implicitHeight: 36; radius: 12; color: deleteAnalysisMouse.containsMouse ? Qt.alpha(root.theme.error, 0.22) : root.theme.surface
                        Text { id: deleteAnalysisText; anchors.centerIn: parent; text: "Delete analysis"; color: root.theme.error; font.pixelSize: 12; font.weight: Font.DemiBold }
                        MouseArea { id: deleteAnalysisMouse; anchors.fill: parent; hoverEnabled: true; onClicked: root.yobuData.visionItemCommand("clear") }
                    }
                }
            }
            }
        }
    }
}
}
