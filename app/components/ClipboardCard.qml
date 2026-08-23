import QtQuick
import QtQuick.Layouts
import Quickshell

Rectangle {
    id: root

    required property var theme
    required property var item
    property bool current: false
    property bool selected: false
    property int ordinal: 0
    readonly property color accent: {
        if (item.kind === "url")
            return theme.secondary;
        if (item.kind === "image")
            return theme.error;
        if (item.kind === "code")
            return theme.tertiary;
        if (item.kind === "color")
            return item.title;
        return theme.primary;
    }

    signal selectedItem
    signal activated(string action)
    signal selectionToggled
    signal inspected

    function relativeTime(epoch) {
        if (!epoch)
            return "";
        const seconds = Math.max(0, Math.floor(Date.now() / 1000 - epoch));
        if (seconds < 60)
            return "just now";
        if (seconds < 3600)
            return `${Math.floor(seconds / 60)}m ago`;
        if (seconds < 86400)
            return `${Math.floor(seconds / 3600)}h ago`;
        return `${Math.floor(seconds / 86400)}d ago`;
    }

    radius: 22
    color: theme.surfaceLow
    border.width: current ? 4 : 1
    border.color: current ? theme.primary : theme.outline
    clip: true

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 70
            color: root.accent

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 12
                spacing: 9

                Text {
                    text: `${root.ordinal + 1}`
                    color: root.theme.background
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        text: root.item.kind.charAt(0).toUpperCase() + root.item.kind.slice(1)
                        color: root.theme.background
                        font.pixelSize: 15
                        font.weight: Font.Bold
                    }
                    Text {
                        text: root.relativeTime(root.item.createdAt)
                        color: Qt.alpha(root.theme.background, 0.72)
                        font.pixelSize: 11
                    }
                }

                Rectangle {
                    width: 44
                    height: 44
                    radius: 14
                    color: Qt.alpha(root.theme.background, 0.16)

                    Image {
                        anchors.centerIn: parent
                        width: 28
                        height: 28
                        source: root.item.source ? Quickshell.iconPath(root.item.source.icon, "application-x-executable") : Quickshell.iconPath(root.item.icon, "edit-paste")
                        sourceSize.width: 28
                        sourceSize.height: 28
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: root.item.kind === "color" ? root.item.title : root.theme.surfaceLow

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 17
                spacing: 12

                Image {
                    Layout.alignment: Qt.AlignHCenter
                    width: root.item.kind === "image" ? 58 : 36
                    height: width
                    source: Quickshell.iconPath(root.item.icon, "edit-paste")
                    sourceSize.width: width
                    sourceSize.height: height
                    visible: root.item.kind === "image" || root.item.kind === "file" || root.item.kind === "application"
                }

                Text {
                    Layout.fillWidth: true
                    text: root.item.kind === "url" ? root.item.title : root.item.preview
                    textFormat: Text.PlainText
                    color: root.theme.text
                    font.pixelSize: root.item.kind === "code" ? 16 : 15
                    font.family: root.item.kind === "code" ? "monospace" : "sans-serif"
                    font.weight: root.item.kind === "url" ? Font.DemiBold : Font.Normal
                    maximumLineCount: root.item.kind === "image" ? 2 : 8
                    wrapMode: Text.WrapAnywhere
                    elide: Text.ElideRight
                    horizontalAlignment: root.item.kind === "image" ? Text.AlignHCenter : Text.AlignLeft
                }

                Text {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: root.item.kind === "url"
                    text: root.item.preview
                    textFormat: Text.PlainText
                    color: root.theme.muted
                    font.pixelSize: 12
                    wrapMode: Text.WrapAnywhere
                    elide: Text.ElideRight
                }

                Item { Layout.fillHeight: root.item.kind !== "url" }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 58
            color: root.theme.surface

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 12
                spacing: 8

                Image {
                    width: 22
                    height: 22
                    source: root.item.source ? Quickshell.iconPath(root.item.source.icon, "application-x-executable") : Quickshell.iconPath(root.item.icon, "edit-paste")
                    sourceSize.width: 22
                    sourceSize.height: 22
                }

                Text {
                    Layout.fillWidth: true
                    text: root.item.source ? root.item.source.name : root.item.title
                    textFormat: Text.PlainText
                    color: root.theme.text
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    text: root.item.size ? `${root.item.size} B` : ""
                    color: root.theme.muted
                    font.pixelSize: 10
                }

                Rectangle {
                    width: 28
                    height: 28
                    radius: 10
                    color: root.selected ? root.theme.primary : (selectMouse.containsMouse ? root.theme.surfaceHigh : "transparent")
                    border.width: root.selected ? 0 : 1
                    border.color: root.theme.outline

                    Text {
                        anchors.centerIn: parent
                        text: root.selected ? "✓" : "+"
                        color: root.selected ? root.theme.primaryText : root.theme.muted
                        font.pixelSize: 13
                        font.weight: Font.Bold
                    }

                    MouseArea {
                        id: selectMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.selectionToggled()
                    }
                }
            }
        }
    }

    MouseArea {
        id: cardMouse
        anchors.fill: parent
        anchors.bottomMargin: 58
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: event => {
            if (event.button === Qt.RightButton)
                root.inspected();
            else
                root.selectedItem();
        }
        onDoubleClicked: root.activated(root.item.provider === "applications" ? "launch" : "paste")
    }

    Behavior on border.color { ColorAnimation { duration: root.theme.fast } }
}
