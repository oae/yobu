import QtQuick
import QtQuick.Layouts
import Quickshell

Rectangle {
    id: root
    required property var theme
    required property var item
    property bool current: false
    property bool selected: false
    signal activated(string action)
    signal selectionToggled
    signal quickLook

    implicitHeight: item.kind === "image" ? 132 : 104
    radius: 18
    color: current ? Qt.alpha(theme.primary, 0.18) : (hover.containsMouse ? theme.surfaceHigh : theme.surface)
    border.width: current ? 2 : 1
    border.color: current ? theme.primary : Qt.alpha(theme.outline, 0.55)

    RowLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 13

        Rectangle {
            Layout.alignment: Qt.AlignTop
            width: 42
            height: 42
            radius: 14
            color: item.kind === "color" ? item.title : Qt.alpha(root.theme.primary, 0.13)
            border.width: item.kind === "color" ? 1 : 0
            border.color: root.theme.outline

            Image {
                anchors.centerIn: parent
                width: 22
                height: 22
                source: item.kind === "color" ? "" : Quickshell.iconPath(item.icon, "edit-paste")
                sourceSize.width: 22
                sourceSize.height: 22
            }

            Text {
                anchors.centerIn: parent
                visible: item.placeholder
                text: "!"
                color: root.theme.error
                font.pixelSize: 20
                font.weight: Font.Bold
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 5

            RowLayout {
                Layout.fillWidth: true
                spacing: 7

                Text {
                    Layout.fillWidth: true
                    text: item.title
                    textFormat: Text.PlainText
                    color: root.theme.text
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    visible: item.favorite
                    text: "★"
                    color: root.theme.tertiary
                    font.pixelSize: 14
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.fillHeight: true
                text: item.preview
                textFormat: Text.PlainText
                color: root.theme.muted
                font.pixelSize: 12
                maximumLineCount: item.kind === "image" ? 3 : 2
                wrapMode: Text.Wrap
                elide: Text.ElideRight
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Image {
                    width: 15
                    height: 15
                    visible: item.source !== null
                    source: item.source ? Quickshell.iconPath(item.source.icon, "application-x-executable") : ""
                    sourceSize.width: 15
                    sourceSize.height: 15
                }

                Text {
                    Layout.fillWidth: true
                    text: item.source ? item.source.name : item.subtitle
                    textFormat: Text.PlainText
                    color: root.theme.muted
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }

                Text {
                    text: item.kind.toUpperCase()
                    color: root.theme.primary
                    font.pixelSize: 9
                    font.weight: Font.Bold
                }
            }
        }

        Rectangle {
            width: 28
            height: 28
            radius: 10
            color: root.selected ? root.theme.primary : "transparent"
            border.width: 1
            border.color: root.selected ? root.theme.primary : root.theme.outline

            Text {
                anchors.centerIn: parent
                visible: root.selected
                text: "✓"
                color: root.theme.primaryText
                font.pixelSize: 13
                font.weight: Font.Bold
            }

            MouseArea {
                anchors.fill: parent
                onClicked: root.selectionToggled()
            }
        }
    }

    MouseArea {
        id: hover
        anchors.fill: parent
        anchors.rightMargin: 44
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: event => {
            if (event.button === Qt.RightButton)
                root.quickLook();
            else
                root.activated(item.provider === "applications" ? "launch" : "paste");
        }
    }

    Behavior on color { ColorAnimation { duration: root.theme.fast } }
}
