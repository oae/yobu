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
    property int previewWidth: 0
    property int previewHeight: 0
    property int previewBytes: 0
    property string previewMime: ""

    readonly property color accent: {
        if (item.kind === "color")
            return item.title;
        const shifts = ({ url: 0.50, image: 0.10, code: 0.76, file: 0.34 });
        return shiftedColour(shifts[item.kind] ?? 0);
    }
    readonly property color accentText: contrastText(accent)
    readonly property color bodyColour: item.kind === "color" ? item.title : Qt.tint(theme.surfaceLow, Qt.alpha(accent, 0.10))
    readonly property color bodyText: contrastText(bodyColour)
    readonly property string sourceIcon: item.source ? Quickshell.iconPath(item.source.icon, "application-x-executable") : Quickshell.iconPath(item.icon, "edit-paste")

    signal selectedItem
    signal activated(string action)
    signal selectionToggled
    signal inspected

    function shiftedColour(offset) {
        const hue = (theme.primary.hslHue + offset) % 1.0;
        return Qt.hsla(hue, Math.max(0.48, theme.primary.hslSaturation), 0.66, 1);
    }

    function linearChannel(channel) {
        return channel <= 0.04045 ? channel / 12.92 : Math.pow((channel + 0.055) / 1.055, 2.4);
    }

    function contrastText(colour) {
        const luminance = 0.2126 * linearChannel(colour.r) + 0.7152 * linearChannel(colour.g) + 0.0722 * linearChannel(colour.b);
        return luminance > 0.42 ? "#171313" : "#fffaf8";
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

    function formatBytes(bytes) {
        if (!bytes)
            return "";
        if (bytes >= 1024 * 1024)
            return `${(bytes / 1024 / 1024).toFixed(1)} MiB`;
        if (bytes >= 1024)
            return `${(bytes / 1024).toFixed(1)} KiB`;
        return `${bytes} B`;
    }

    function urlHost() {
        const raw = String(item.preview || item.title || "");
        return raw.replace(/^[a-z]+:\/\//i, "").split(/[/?#]/)[0].replace(/^www\./i, "") || String(item.title || "Link");
    }

    function siteName() {
        const host = urlHost().toLowerCase();
        const known = ({ "youtube.com": "YouTube", "youtu.be": "YouTube", "github.com": "GitHub", "x.com": "X", "twitter.com": "X", "reddit.com": "Reddit", "spotify.com": "Spotify" });
        if (known[host])
            return known[host];
        const part = host.split(".")[0] || "Link";
        return part.charAt(0).toUpperCase() + part.slice(1);
    }

    function urlDescription() {
        const raw = String(item.preview || "");
        const withoutOrigin = raw.replace(/^[a-z]+:\/\/[^/]+/i, "");
        const path = withoutOrigin.split(/[?#]/)[0].replace(/^\/+|\/+$/g, "");
        if (!path)
            return `Website · ${urlHost()}`;
        let leaf = path.split("/").filter(Boolean).pop() || "Web page";
        try { leaf = decodeURIComponent(leaf); } catch (error) {}
        leaf = leaf.replace(/[-_]+/g, " ");
        if (leaf === "watch")
            leaf = "Watch page";
        return `${leaf.charAt(0).toUpperCase() + leaf.slice(1)} · ${urlHost()}`;
    }

    function requestThumbnail() {
        if (thumbnailProcess.running)
            thumbnailProcess.running = false;
        previewSource = "";
        previewWidth = 0;
        previewHeight = 0;
        previewBytes = 0;
        previewMime = "";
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
                    root.previewWidth = response.width ?? 0;
                    root.previewHeight = response.height ?? 0;
                    root.previewBytes = response.size ?? 0;
                    root.previewMime = response.mime ?? "";
                } catch (error) {
                    root.previewSource = "";
                }
            }
        }
    }

    radius: 22
    color: theme.surfaceLow
    border.width: current ? 3 : 1
    border.color: current ? theme.primary : Qt.alpha(theme.outline, 0.75)
    clip: true

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 72
            color: root.accent

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 13
                spacing: 10

                Text {
                    text: `${root.ordinal + 1}`
                    color: Qt.alpha(root.accentText, 0.72)
                    font.pixelSize: 13
                    font.weight: Font.Bold
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: -1
                    Text {
                        text: root.item.kind.charAt(0).toUpperCase() + root.item.kind.slice(1)
                        color: root.accentText
                        font.pixelSize: 17
                        font.weight: Font.Bold
                    }
                    Text {
                        text: root.relativeTime(root.item.createdAt)
                        color: Qt.alpha(root.accentText, 0.70)
                        font.pixelSize: 12
                    }
                }

                Rectangle {
                    width: 46
                    height: 46
                    radius: 14
                    color: Qt.alpha(root.accentText, 0.15)

                    Image {
                        anchors.centerIn: parent
                        width: 29
                        height: 29
                        source: root.sourceIcon
                        sourceSize.width: 29
                        sourceSize.height: 29
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: root.bodyColour
            clip: true

            Image {
                anchors.fill: parent
                visible: root.item.kind === "image" && root.previewSource !== ""
                source: root.previewSource
                sourceSize.width: Math.min(width, 900)
                sourceSize.height: Math.min(height, 700)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
            }

            Rectangle {
                visible: root.item.kind === "image" && root.previewSource !== ""
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.margins: 12
                width: imageMeta.implicitWidth + 20
                height: 30
                radius: 11
                color: Qt.rgba(0.04, 0.04, 0.05, 0.78)
                Text {
                    id: imageMeta
                    anchors.centerIn: parent
                    text: root.previewWidth > 0 ? `${root.previewWidth}×${root.previewHeight} · ${root.formatBytes(root.previewBytes)}` : root.item.preview
                    color: "#fffaf8"
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 18
                spacing: 10
                visible: root.item.kind !== "image"

                Item { Layout.fillHeight: root.item.kind === "url" || root.item.kind === "color" }

                Text {
                    Layout.fillWidth: true
                    visible: root.item.kind === "url"
                    text: root.siteName()
                    textFormat: Text.PlainText
                    color: root.theme.text
                    font.pixelSize: 25
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: root.item.kind === "url"
                    text: root.urlDescription()
                    textFormat: Text.PlainText
                    color: root.theme.muted
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: root.item.kind === "url"
                    text: root.item.preview
                    textFormat: Text.PlainText
                    color: root.theme.muted
                    font.pixelSize: 13
                    maximumLineCount: 3
                    wrapMode: Text.WrapAnywhere
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: root.item.kind === "color"
                    text: root.item.title
                    textFormat: Text.PlainText
                    color: root.bodyText
                    font.pixelSize: 28
                    font.weight: Font.Bold
                    horizontalAlignment: Text.AlignHCenter
                }

                Text {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: root.item.kind !== "url" && root.item.kind !== "color"
                    text: root.item.preview
                    textFormat: Text.PlainText
                    color: root.theme.text
                    font.pixelSize: root.item.kind === "code" ? 16 : 17
                    font.family: root.item.kind === "code" ? "monospace" : "sans-serif"
                    maximumLineCount: 10
                    wrapMode: Text.WrapAnywhere
                    elide: Text.ElideRight
                }

                Item { Layout.fillHeight: root.item.kind === "url" || root.item.kind === "color" }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 56
            color: Qt.tint(root.theme.surface, Qt.alpha(root.accent, 0.06))

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 15
                anchors.rightMargin: 11
                spacing: 10

                Text {
                    Layout.fillWidth: true
                    text: root.item.source ? root.item.source.name : root.item.title
                    textFormat: Text.PlainText
                    color: root.theme.text
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    text: root.formatBytes(root.item.size)
                    color: root.theme.muted
                    font.pixelSize: 11
                }

                Rectangle {
                    width: 34
                    height: 34
                    radius: 12
                    color: root.selected ? root.theme.primary : (selectMouse.containsMouse ? root.theme.surfaceHigh : "transparent")
                    border.width: root.selected ? 0 : 1
                    border.color: root.theme.outline

                    Text {
                        anchors.centerIn: parent
                        text: root.selected ? "✓" : "+"
                        color: root.selected ? root.theme.primaryText : root.theme.muted
                        font.pixelSize: 15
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
        anchors.fill: parent
        anchors.bottomMargin: 56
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
}
