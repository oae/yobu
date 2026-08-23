import QtQuick

Rectangle {
    id: root
    required property var theme
    property string label: ""
    property bool primary: false
    property bool destructive: false
    property bool enabled: true
    signal clicked

    implicitWidth: labelText.implicitWidth + 28
    implicitHeight: 34
    radius: 13
    opacity: enabled ? 1 : 0.42
    color: {
        if (primary)
            return theme.primary;
        if (destructive)
            return Qt.alpha(theme.error, mouse.containsMouse ? 0.24 : 0.13);
        return mouse.containsMouse ? theme.surfaceHigh : theme.surface;
    }
    border.width: primary ? 0 : 1
    border.color: destructive ? Qt.alpha(theme.error, 0.6) : theme.outline

    Text {
        id: labelText
        anchors.centerIn: parent
        text: root.label
        color: root.primary ? root.theme.primaryText : (root.destructive ? root.theme.error : root.theme.text)
        font.pixelSize: 11
        font.weight: Font.DemiBold
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }
}

