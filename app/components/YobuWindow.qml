import QtQuick
import QtQuick.Layouts
import Quickshell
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
    property var quickLookItem: null
    readonly property bool overlayActive: overlayVisible && (!targetMonitor || targetMonitor === screen.name)
    readonly property bool horizontal: yobuData.edge === "top" || yobuData.edge === "bottom"
    readonly property var filteredItems: category === "all" ? yobuData.items : yobuData.items.filter(item => item.kind === category)

    signal closeRequested

    function open(provider) {
        requestedProvider = provider || "clipboard";
        yobuData.provider = requestedProvider;
        yobuData.query = "";
        category = "all";
        quickLookItem = null;
        selectedIds = ({});
        searchInput.text = "";
        Qt.callLater(() => searchInput.forceActiveFocus());
    }

    function toggleSelection(id) {
        const updated = Object.assign({}, selectedIds);
        if (updated[id])
            delete updated[id];
        else
            updated[id] = true;
        selectedIds = updated;
    }

    function activateCurrent() {
        const item = filteredItems[resultList.currentIndex];
        if (!item)
            return;
        yobuData.activate(item, item.provider === "applications" ? "launch" : "paste");
        if (item.provider === "applications" || yobuData.directPaste)
            closeRequested();
    }

    visible: true
    color: "transparent"
    mask: overlayActive ? null : emptyRegion
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: overlayActive ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    Region { id: emptyRegion }

    Shortcut {
        sequence: "Escape"
        enabled: root.overlayActive
        context: Qt.ApplicationShortcut
        onActivated: {
            if (root.quickLookItem)
                root.quickLookItem = null;
            else
                root.closeRequested();
        }
    }

    Shortcut {
        sequence: "Ctrl+F"
        enabled: root.overlayActive
        context: Qt.ApplicationShortcut
        onActivated: searchInput.forceActiveFocus()
    }

    Rectangle {
        anchors.fill: parent
        visible: root.overlayActive
        color: Qt.rgba(0, 0, 0, root.theme.transparent ? 0.36 : 0.58)

        MouseArea {
            anchors.fill: parent
            onClicked: root.closeRequested()
        }
    }

    Rectangle {
        id: drawer
        width: root.horizontal ? root.width - 56 : Math.min(820, root.width - 44)
        height: root.horizontal ? Math.min(610, root.height - 44) : root.height - 32
        x: {
            if (root.yobuData.edge === "left")
                return root.overlayActive ? 16 : -width - 24;
            if (root.yobuData.edge === "right")
                return root.overlayActive ? root.width - width - 16 : root.width + 24;
            return 28;
        }
        y: {
            if (root.yobuData.edge === "top")
                return root.overlayActive ? 16 : -height - 24;
            if (root.yobuData.edge === "bottom")
                return root.overlayActive ? root.height - height - 16 : root.height + 24;
            return 16;
        }
        radius: 28
        color: Qt.alpha(root.theme.background, root.theme.transparent ? 0.96 : 1)
        border.width: 2
        border.color: Qt.alpha(root.theme.primary, 0.36)
        clip: true

        MouseArea {
            anchors.fill: parent
            onClicked: event => event.accepted = true
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 22
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    width: 42
                    height: 42
                    radius: 15
                    color: root.theme.primary
                    Text {
                        anchors.centerIn: parent
                        text: "Y"
                        color: root.theme.primaryText
                        font.pixelSize: 20
                        font.weight: Font.Bold
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        text: "Yobu"
                        color: root.theme.text
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: "Clipboard, apps, and whatever comes next"
                        color: root.theme.muted
                        font.pixelSize: 10
                    }
                }

                Rectangle {
                    width: 38
                    height: 38
                    radius: 19
                    color: closeMouse.containsMouse ? root.theme.surfaceHigh : "transparent"
                    Text { anchors.centerIn: parent; text: "×"; color: root.theme.text; font.pixelSize: 25 }
                    MouseArea {
                        id: closeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.closeRequested()
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 52
                radius: 18
                color: root.theme.surface
                border.width: searchInput.activeFocus ? 2 : 1
                border.color: searchInput.activeFocus ? root.theme.primary : root.theme.outline

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 12
                    spacing: 10

                    Text { text: "⌕"; color: root.theme.primary; font.pixelSize: 25 }
                    TextInput {
                        id: searchInput
                        Layout.fillWidth: true
                        color: root.theme.text
                        selectionColor: root.theme.primary
                        selectedTextColor: root.theme.primaryText
                        font.pixelSize: 15
                        clip: true
                        text: root.yobuData.query
                        onTextChanged: root.yobuData.query = text
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Down) {
                                resultList.currentIndex = Math.min(resultList.count - 1, resultList.currentIndex + 1);
                                resultList.forceActiveFocus();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Up) {
                                resultList.currentIndex = Math.max(0, resultList.currentIndex - 1);
                                resultList.forceActiveFocus();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                root.activateCurrent();
                                event.accepted = true;
                            }
                        }
                        Text {
                            anchors.fill: parent
                            visible: !searchInput.text && !searchInput.activeFocus
                            text: "Search clips, applications, and providers…"
                            color: root.theme.muted
                            font: searchInput.font
                        }
                    }
                    Text {
                        text: root.yobuData.loading ? "···" : `${root.filteredItems.length}`
                        color: root.theme.muted
                        font.pixelSize: 11
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 7
                ProviderChip { theme: root.theme; label: "All"; selected: root.yobuData.provider === "all"; onClicked: root.yobuData.provider = "all" }
                ProviderChip { theme: root.theme; label: "Clipboard"; selected: root.yobuData.provider === "clipboard"; onClicked: root.yobuData.provider = "clipboard" }
                ProviderChip { theme: root.theme; label: "Applications"; selected: root.yobuData.provider === "applications"; onClicked: root.yobuData.provider = "applications" }
                Item { Layout.fillWidth: true }
                Text { text: "☷"; color: root.theme.muted; font.pixelSize: 18 }
            }

            Flickable {
                Layout.fillWidth: true
                implicitHeight: 34
                contentWidth: categoryRow.width
                clip: true

                Row {
                    id: categoryRow
                    spacing: 6
                    Repeater {
                        model: [
                            {id: "all", name: "Recent"}, {id: "text", name: "Text"},
                            {id: "image", name: "Images"}, {id: "url", name: "Links"},
                            {id: "code", name: "Code"}, {id: "color", name: "Colors"},
                            {id: "file", name: "Files"}
                        ]
                        ProviderChip {
                            required property var modelData
                            theme: root.theme
                            label: modelData.name
                            selected: root.category === modelData.id
                            implicitHeight: 30
                            onClicked: root.category = modelData.id
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: root.yobuData.warning ? 42 : 0
                visible: root.yobuData.warning !== ""
                radius: 13
                color: Qt.alpha(root.theme.error, 0.12)
                Text {
                    anchors.fill: parent
                    anchors.margins: 10
                    text: root.yobuData.warning
                    color: root.theme.error
                    font.pixelSize: 10
                    wrapMode: Text.Wrap
                }
            }

            ListView {
                id: resultList
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 9
                clip: true
                model: root.filteredItems
                currentIndex: count > 0 ? 0 : -1
                boundsBehavior: Flickable.StopAtBounds
                cacheBuffer: 500

                delegate: ItemCard {
                    required property var modelData
                    required property int index
                    width: resultList.width
                    theme: root.theme
                    item: modelData
                    current: resultList.currentIndex === index
                    selected: root.selectedIds[modelData.id] ?? false
                    onActivated: action => {
                        resultList.currentIndex = index;
                        root.yobuData.activate(modelData, action);
                        if (modelData.provider === "applications" || root.yobuData.directPaste)
                            root.closeRequested();
                    }
                    onSelectionToggled: root.toggleSelection(modelData.id)
                    onQuickLook: root.quickLookItem = modelData
                }

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Down) {
                        currentIndex = Math.min(count - 1, currentIndex + 1);
                        positionViewAtIndex(currentIndex, ListView.Contain);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Up) {
                        if (currentIndex <= 0)
                            searchInput.forceActiveFocus();
                        else
                            currentIndex--;
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.activateCurrent();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Space) {
                        root.quickLookItem = root.filteredItems[currentIndex];
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Delete) {
                        const item = root.filteredItems[currentIndex];
                        if (item?.provider === "clipboard")
                            root.yobuData.activate(item, "delete");
                        event.accepted = true;
                    } else if (event.modifiers & Qt.ControlModifier && event.key === Qt.Key_C) {
                        const item = root.filteredItems[currentIndex];
                        if (item?.provider === "clipboard")
                            root.yobuData.activate(item, "copy");
                        event.accepted = true;
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: resultList.count === 0 && !root.yobuData.loading
                    text: root.yobuData.query ? "Nothing found" : "Your history will appear here"
                    color: root.theme.muted
                    font.pixelSize: 14
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: Object.keys(root.selectedIds).length > 0 ? 48 : 0
                visible: implicitHeight > 0
                radius: 16
                color: root.theme.surfaceHigh
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 9
                    Text {
                        Layout.fillWidth: true
                        text: `${Object.keys(root.selectedIds).length} in Paste Stack`
                        color: root.theme.text
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }
                    Text { text: "Enter paste · Space preview · Ctrl+C copy"; color: root.theme.muted; font.pixelSize: 9 }
                }
            }
        }

        Behavior on x { NumberAnimation { duration: root.theme.normal; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: root.theme.normal; easing.type: Easing.OutCubic } }
    }

    Rectangle {
        id: quickLook
        visible: root.overlayActive && root.quickLookItem !== null
        width: Math.min(500, root.width - 80)
        height: Math.min(420, root.height - 80)
        anchors.centerIn: parent
        radius: 26
        color: root.theme.background
        border.width: 2
        border.color: root.theme.primary
        z: 20

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 24
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                TextInput {
                    id: quickTitle
                    Layout.fillWidth: true
                    text: root.quickLookItem?.title ?? ""
                    color: root.theme.text
                    selectionColor: root.theme.primary
                    selectedTextColor: root.theme.primaryText
                    font.pixelSize: 21
                    font.weight: Font.DemiBold
                    readOnly: root.quickLookItem?.provider !== "clipboard"
                    clip: true
                    onAccepted: {
                        if (root.quickLookItem?.provider === "clipboard" && text !== root.quickLookItem.title)
                            root.yobuData.activate(root.quickLookItem, "rename", text);
                    }
                }
                Text { text: "×"; color: root.theme.text; font.pixelSize: 25; MouseArea { anchors.fill: parent; anchors.margins: -10; onClicked: root.quickLookItem = null } }
            }
            Rectangle { Layout.fillWidth: true; height: 1; color: root.theme.outline }
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentHeight: previewText.implicitHeight
                clip: true
                Text {
                    id: previewText
                    width: parent.width
                    text: root.quickLookItem?.preview ?? ""
                    textFormat: Text.PlainText
                    color: root.theme.text
                    font.pixelSize: 14
                    wrapMode: Text.WrapAnywhere
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 7
                Text {
                    Layout.fillWidth: true
                    text: root.quickLookItem?.source ? `From ${root.quickLookItem.source.name}` : root.quickLookItem?.subtitle ?? ""
                    textFormat: Text.PlainText
                    color: root.theme.muted
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
                ActionButton {
                    visible: root.quickLookItem?.provider === "clipboard"
                    theme: root.theme
                    label: root.quickLookItem?.favorite ? "Unfavorite" : "Favorite"
                    onClicked: root.yobuData.activate(root.quickLookItem, root.quickLookItem.favorite ? "unfavorite" : "favorite")
                }
                ActionButton {
                    visible: root.quickLookItem?.provider === "clipboard"
                    theme: root.theme
                    label: "Copy"
                    enabled: !(root.quickLookItem?.placeholder ?? true)
                    onClicked: root.yobuData.activate(root.quickLookItem, "copy")
                }
                ActionButton {
                    theme: root.theme
                    label: root.quickLookItem?.provider === "applications" ? "Launch" : "Paste"
                    primary: true
                    enabled: !(root.quickLookItem?.placeholder ?? false)
                    onClicked: {
                        root.yobuData.activate(root.quickLookItem, root.quickLookItem.provider === "applications" ? "launch" : "paste");
                        root.quickLookItem = null;
                        root.closeRequested();
                    }
                }
                ActionButton {
                    visible: root.quickLookItem?.provider === "clipboard"
                    theme: root.theme
                    label: "Delete"
                    destructive: true
                    onClicked: {
                        root.yobuData.activate(root.quickLookItem, "delete");
                        root.quickLookItem = null;
                    }
                }
            }
        }
    }
}
