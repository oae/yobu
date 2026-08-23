import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Rectangle {
    id: root

    required property var theme
    required property var item
    property bool current: false
    property bool selected: false
    property bool loadPreview: false
    property int ordinal: 0
    property string previewSource: ""
    readonly property color accent: {
        if (item.kind === "url")
            return root.shiftedColour(0.50);
        if (item.kind === "image")
            return root.shiftedColour(0.10);
        if (item.kind === "code")
            return root.shiftedColour(0.76);
        if (item.kind === "file")
            return root.shiftedColour(0.34);
        if (item.kind === "color")
            return item.title;
        return root.shiftedColour(0);
    }

    signal selectedItem
    signal activated(string action)
    signal selectionToggled
    signal inspected

    function shiftedColour(offset) {
        const hue = (theme.primary.hslHue + offset) % 1.0;
        return Qt.hsla(hue, Math.max(0.50, theme.primary.hslSaturation), 0.69, 1);
    }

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

    function requestThumbnail() {
        if (thumbnailProcess.running)
            thumbnailProcess.running = false;
        previewSource = "";
        if (!loadPreview || item.kind !== "image" || item.placeholder)
            return;
        thumbnailProcess.command = ["yobu", "thumbnail", item.id];
        thumbnailProcess.running = true;
    }

    Component.onCompleted: requestThumbnail()
    onItemChanged: requestThumbnail()
    onLoadPreviewChanged: requestThumbnail()

    Process {
        id: thumbnailProcess
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const response = JSON.parse(text);
                    root.previewSource = `file://${response.path}`;
                } catch (error) {
                    root.previewSource = "";
                }
            }
        }
    }

    radius: 28
    color: Qt.tint(theme.surfaceLow, Qt.alpha(accent, 0.10))
    border.width: current ? 5 : 1
    border.color: current ? theme.primary : theme.outline
    clip: true

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 108
            color: root.accent

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 22
                anchors.rightMargin: 18
                spacing: 14

                Text {
                    text: `${root.ordinal + 1}`
                    color: root.theme.background
                    font.pixelSize: 18
                    font.weight: Font.Bold
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        text: root.item.kind.charAt(0).toUpperCase() + root.item.kind.slice(1)
                        color: root.theme.background
                        font.pixelSize: 24
                        font.weight: Font.Bold
                    }
                    Text {
                        text: root.relativeTime(root.item.createdAt)
                        color: Qt.alpha(root.theme.background, 0.72)
                        font.pixelSize: 17
                    }
                }

                Rectangle {
                    width: 68
                    height: 68
                    radius: 20
                    color: Qt.alpha(root.theme.background, 0.16)

                    Image {
                        anchors.centerIn: parent
                        width: 42
                        height: 42
                        source: root.item.source ? Quickshell.iconPath(root.item.source.icon, "application-x-executable") : Quickshell.iconPath(root.item.icon, "edit-paste")
                        sourceSize.width: 42
                        sourceSize.height: 42
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: root.item.kind === "color" ? root.item.title : Qt.tint(root.theme.surfaceLow, Qt.alpha(root.accent, 0.13))
            clip: true

            Image {
                anchors.fill: parent
                visible: root.item.kind === "image" && root.previewSource !== ""
                source: root.previewSource
                sourceSize.width: width
                sourceSize.height: height
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 24
                spacing: 20
                visible: !(root.item.kind === "image" && root.previewSource !== "")

                Image {
                    Layout.alignment: Qt.AlignHCenter
                    width: root.item.kind === "image" ? 104 : (root.item.kind === "url" ? 82 : 72)
                    height: width
                    source: Quickshell.iconPath(root.item.icon, "edit-paste")
                    sourceSize.width: width
                    sourceSize.height: height
                    visible: root.item.kind === "image" || root.item.kind === "file" || root.item.kind === "application" || root.item.kind === "url"
                }

                Text {
                    Layout.fillWidth: true
                    text: root.item.kind === "url" ? root.item.title : root.item.preview
                    textFormat: Text.PlainText
                    color: root.theme.text
                    font.pixelSize: root.item.kind === "code" ? 24 : 25
                    font.family: root.item.kind === "code" ? "monospace" : "sans-serif"
                    font.weight: root.item.kind === "url" ? Font.DemiBold : Font.Normal
                    maximumLineCount: root.item.kind === "image" ? 2 : 9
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
                    font.pixelSize: 19
                    wrapMode: Text.WrapAnywhere
                    elide: Text.ElideRight
                }

                Item { Layout.fillHeight: root.item.kind !== "url" }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 88
            color: Qt.tint(root.theme.surface, Qt.alpha(root.accent, 0.08))

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 16
                spacing: 12

                Image {
                    width: 34
                    height: 34
                    source: root.item.source ? Quickshell.iconPath(root.item.source.icon, "application-x-executable") : Quickshell.iconPath(root.item.icon, "edit-paste")
                    sourceSize.width: 34
                    sourceSize.height: 34
                }

                Text {
                    Layout.fillWidth: true
                    text: root.item.source ? root.item.source.name : root.item.title
                    textFormat: Text.PlainText
                    color: root.theme.text
                    font.pixelSize: 19
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    text: root.item.size ? `${root.item.size} B` : ""
                    color: root.theme.muted
                    font.pixelSize: 15
                }

                Rectangle {
                    width: 42
                    height: 42
                    radius: 14
                    color: root.selected ? root.theme.primary : (selectMouse.containsMouse ? root.theme.surfaceHigh : "transparent")
                    border.width: root.selected ? 0 : 1
                    border.color: root.theme.outline

                    Text {
                        anchors.centerIn: parent
                        text: root.selected ? "✓" : "+"
                        color: root.selected ? root.theme.primaryText : root.theme.muted
                        font.pixelSize: 19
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
        anchors.bottomMargin: 88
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
