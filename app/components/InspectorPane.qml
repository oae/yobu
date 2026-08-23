import QtQuick
import QtQuick.Layouts
import Quickshell

Rectangle {
    id: root

    required property var theme
    required property var yobuData
    property var item: null

    signal closeRequested

    radius: 24
    color: theme.surfaceLow
    border.width: 1
    border.color: theme.outline

    function formatBytes(value) {
        if (!value)
            return "—";
        if (value < 1024)
            return `${value} B`;
        if (value < 1024 * 1024)
            return `${(value / 1024).toFixed(1)} KiB`;
        return `${(value / 1024 / 1024).toFixed(1)} MiB`;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 9

            Rectangle {
                width: 32
                height: 32
                radius: 12
                color: root.theme.surfaceHigh

                Image {
                    anchors.centerIn: parent
                    width: 19
                    height: 19
                    source: Quickshell.iconPath(root.item?.icon ?? "edit-paste", "edit-paste")
                    sourceSize.width: 19
                    sourceSize.height: 19
                }
            }

            Text {
                Layout.fillWidth: true
                text: root.item ? (root.item.kind.charAt(0).toUpperCase() + root.item.kind.slice(1)) : "Inspector"
                color: root.theme.text
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }

            Text {
                text: root.item?.sensitive ? "Protected" : "Local only"
                color: root.item?.sensitive ? root.theme.tertiary : root.theme.primary
                font.pixelSize: 11
                font.weight: Font.DemiBold
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 210
            radius: 16
            color: root.theme.background
            border.width: 1
            border.color: root.theme.outline
            clip: true

            Flickable {
                anchors.fill: parent
                anchors.margins: 14
                contentHeight: inspectorText.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                Text {
                    id: inspectorText
                    width: parent.width
                    text: root.item?.preview ?? "Select an item to inspect its content and metadata."
                    textFormat: Text.PlainText
                    color: root.item ? root.theme.text : root.theme.muted
                    font.pixelSize: 15
                    font.family: root.item?.kind === "code" ? "monospace" : "sans-serif"
                    wrapMode: Text.WrapAnywhere
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 7

            RowLayout {
                Layout.fillWidth: true
                Text { text: "Source"; color: root.theme.muted; font.pixelSize: 12 }
                Item { Layout.fillWidth: true }
                Image {
                    width: 15
                    height: 15
                    visible: root.item?.source !== null && root.item?.source !== undefined
                    source: root.item?.source ? Quickshell.iconPath(root.item.source.icon, "application-x-executable") : ""
                    sourceSize.width: 15
                    sourceSize.height: 15
                }
                Text {
                    text: root.item?.source?.name ?? root.item?.provider ?? "—"
                    color: root.theme.text
                    font.pixelSize: 12
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: root.theme.outline }

            RowLayout {
                Layout.fillWidth: true
                Text { text: "Type"; color: root.theme.muted; font.pixelSize: 12 }
                Item { Layout.fillWidth: true }
                Text { text: root.item?.kind ?? "—"; color: root.theme.text; font.pixelSize: 12 }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: root.theme.outline }

            RowLayout {
                Layout.fillWidth: true
                Text { text: "Size"; color: root.theme.muted; font.pixelSize: 12 }
                Item { Layout.fillWidth: true }
                Text { text: root.formatBytes(root.item?.size ?? 0); color: root.theme.text; font.pixelSize: 12 }
            }
        }

        Item { Layout.fillHeight: true }

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 8
            rowSpacing: 8

            ActionButton {
                Layout.fillWidth: true
                theme: root.theme
                label: root.item?.provider === "applications" ? "Launch" : "Paste"
                primary: true
                enabled: root.item !== null && !(root.item?.placeholder ?? true)
                onClicked: {
                    root.yobuData.activate(root.item, root.item.provider === "applications" ? "launch" : "paste");
                    root.closeRequested();
                }
            }

            ActionButton {
                Layout.fillWidth: true
                visible: root.item?.provider === "clipboard"
                theme: root.theme
                label: "Copy"
                enabled: root.item !== null && !(root.item?.placeholder ?? true)
                onClicked: root.yobuData.activate(root.item, "copy")
            }

            ActionButton {
                Layout.fillWidth: true
                visible: root.item?.provider === "clipboard"
                theme: root.theme
                label: root.item?.favorite ? "Unpin" : "Pin"
                onClicked: root.yobuData.activate(root.item, root.item.favorite ? "unfavorite" : "favorite")
            }

            ActionButton {
                Layout.fillWidth: true
                visible: root.item?.provider === "clipboard"
                theme: root.theme
                label: "Delete"
                destructive: true
                onClicked: root.yobuData.activate(root.item, "delete")
            }
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 6
            Text { text: "▣"; color: root.theme.primary; font.pixelSize: 10 }
            Text { text: "Encrypted · Local only"; color: root.theme.muted; font.pixelSize: 9 }
        }
    }
}
