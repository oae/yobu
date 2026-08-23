import QtQuick

Rectangle {
    id: root
    required property var theme
    property string label: ""
    property string icon: ""
    property bool selected: false
    signal clicked

    implicitWidth: labelText.implicitWidth + 44
    implicitHeight: 36
    radius: 18
    color: selected ? theme.primary : (mouse.containsMouse ? theme.surfaceHigh : theme.surface)
    border.width: selected ? 0 : 1
    border.color: Qt.alpha(theme.outline, 0.7)

    Text {
        id: labelText
        anchors.centerIn: parent
        text: root.label
        color: root.selected ? root.theme.primaryText : root.theme.text
        font.pixelSize: 12
        font.weight: Font.DemiBold
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}

