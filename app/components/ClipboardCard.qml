import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

Rectangle {
    id: root

    required property var theme
    required property var item
    property bool current: false
    property bool selected: false
    property bool loadPreview: false
    property bool urlPreviewEnabled: true
    property bool urlPreviewShowRawUrl: true
    property bool urlPreviewShowSiteBadge: true
    property bool urlPreviewNetworkEnabled: false
    property string previewSource: ""
    property int previewWidth: 0
    property int previewHeight: 0
    property int previewBytes: 0
    property string previewMime: ""
    property string filePreviewKind: ""
    property string filePreviewSource: ""
    property string filePreviewExcerpt: ""
    property int filePreviewWidth: 0
    property int filePreviewHeight: 0
    property int filePreviewBytes: 0
    property string remoteUrlTitle: ""
    property string remoteUrlDescription: ""
    property string remoteUrlImage: ""

    readonly property color accent: {
        if (item.kind === "color")
            return item.title;
        const shifts = ({ url: 0.50, image: 0.10, code: 0.76, file: 0.34, emoji: 0.90, html: 0.62, email: 0.44, phone: 0.28, "data-url": 0.82 });
        return shiftedColour(shifts[item.kind] ?? 0);
    }
    readonly property color accentText: contrastText(accent)
    readonly property color bodyBase: item.kind === "color" ? item.title : Qt.tint(theme.surfaceLow, Qt.alpha(accent, 0.10))
    readonly property color bodyColour: Qt.rgba(bodyBase.r, bodyBase.g, bodyBase.b, item.kind === "color" ? 0.88 : 0.74)
    readonly property color bodyText: contrastText(bodyColour)
    readonly property string sourceIcon: item.source ? Quickshell.iconPath(item.source.icon, "application-x-executable") : Quickshell.iconPath(item.icon, "edit-paste")
    readonly property bool actionsVisible: current || cardHover.hovered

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

    function kindIconSource() {
        const names = ({
            text: "text",
            html: "rich-text",
            image: "image",
            url: "link",
            code: "code",
            color: "color",
            emoji: "emoji",
            file: "file",
            email: "mail",
            phone: "phone",
            "data-url": "data",
            oversize: "warning"
        });
        return Qt.resolvedUrl(`../assets/types/${names[item.kind] ?? "clipboard"}.svg`);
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

    function fileEntries() {
        return String(item.preview || "")
            .split(/\r?\n/)
            .map(entry => entry.trim())
            .filter(entry => entry !== "" && !entry.startsWith("#"))
            .map(entry => {
                let path = entry.replace(/^file:\/\/(?:localhost)?/i, "");
                try { path = decodeURIComponent(path); } catch (error) {}
                return path;
            });
    }

    function fileName(path) {
        const clean = String(path || "").replace(/\/+$/, "");
        return clean.split("/").filter(Boolean).pop() || clean || "File";
    }

    function fileTitle() {
        const entries = fileEntries();
        if (entries.length === 0)
            return "File reference";
        return entries.length === 1 ? fileName(entries[0]) : `${entries.length} items`;
    }

    function fileDetails() {
        const entries = fileEntries();
        if (entries.length === 0)
            return "No local path metadata";
        if (entries.length === 1) {
            const path = entries[0];
            const name = fileName(path);
            return path.slice(0, Math.max(1, path.length - name.length)).replace(/\/$/, "") || "/";
        }
        const names = entries.slice(0, 4).map(entry => fileName(entry));
        if (entries.length > names.length)
            names.push(`+${entries.length - names.length} more`);
        return names.join("  ·  ");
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
        if (["youtube.com", "youtu.be"].includes(urlHost().toLowerCase()) && (path === "watch" || urlHost().toLowerCase() === "youtu.be"))
            return `Video link · ${urlHost()}`;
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

    function requestFilePreview() {
        if (filePreviewProcess.running)
            filePreviewProcess.running = false;
        filePreviewKind = "";
        filePreviewSource = "";
        filePreviewExcerpt = "";
        filePreviewWidth = 0;
        filePreviewHeight = 0;
        filePreviewBytes = 0;
        if (!loadPreview || item.kind !== "file" || item.placeholder || fileEntries().length !== 1)
            return;
        filePreviewProcess.command = ["yobu", "file-preview", item.id];
        filePreviewProcess.running = true;
    }

    function requestUrlPreview() {
        if (urlPreviewProcess.running)
            urlPreviewProcess.running = false;
        remoteUrlTitle = "";
        remoteUrlDescription = "";
        remoteUrlImage = "";
        if (!loadPreview || item.kind !== "url" || !urlPreviewEnabled || !urlPreviewNetworkEnabled)
            return;
        urlPreviewProcess.command = ["yobu", "url-preview", item.id];
        urlPreviewProcess.running = true;
    }

    Component.onCompleted: {
        requestThumbnail();
        requestFilePreview();
        requestUrlPreview();
    }
    onItemChanged: {
        requestThumbnail();
        requestFilePreview();
        requestUrlPreview();
    }
    onLoadPreviewChanged: {
        requestThumbnail();
        requestFilePreview();
        requestUrlPreview();
    }
    onUrlPreviewEnabledChanged: requestUrlPreview()
    onUrlPreviewNetworkEnabledChanged: requestUrlPreview()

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

    Process {
        id: urlPreviewProcess
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const response = JSON.parse(text);
                    root.remoteUrlTitle = response.title ?? "";
                    root.remoteUrlDescription = response.description ?? "";
                    root.remoteUrlImage = response.imagePath ? `file://${response.imagePath}` : "";
                } catch (error) {
                    root.remoteUrlTitle = "";
                    root.remoteUrlDescription = "";
                    root.remoteUrlImage = "";
                }
            }
        }
    }

    Process {
        id: filePreviewProcess
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const response = JSON.parse(text);
                    root.filePreviewKind = response.previewKind ?? "none";
                    root.filePreviewSource = response.path ? `file://${response.path}` : "";
                    root.filePreviewExcerpt = response.excerpt ?? "";
                    root.filePreviewWidth = response.width ?? 0;
                    root.filePreviewHeight = response.height ?? 0;
                    root.filePreviewBytes = response.size ?? 0;
                } catch (error) {
                    root.filePreviewKind = "none";
                }
            }
        }
    }

    radius: 24
    color: Qt.rgba(theme.surfaceLow.r, theme.surfaceLow.g, theme.surfaceLow.b, 0.76)
    border.width: 1
    border.color: Qt.alpha(theme.outline, 0.75)
    clip: true

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: root.border.width
        spacing: 0

        ClippingRectangle {
            Layout.fillWidth: true
            implicitHeight: 52
            color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.88)
            topLeftRadius: Math.max(0, root.radius - root.border.width)
            topRightRadius: Math.max(0, root.radius - root.border.width)
            bottomLeftRadius: 0
            bottomRightRadius: 0

            Item {
                anchors.fill: parent

                Rectangle {
                    anchors.left: parent.left
                    anchors.leftMargin: 11
                    anchors.verticalCenter: parent.verticalCenter
                    width: 32
                    height: 32
                    radius: 11
                    color: Qt.rgba(0.02, 0.025, 0.03, 0.70)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.18)

                    Image {
                        anchors.centerIn: parent
                        width: 19
                        height: 19
                        source: root.kindIconSource()
                        sourceSize.width: 19
                        sourceSize.height: 19
                        fillMode: Image.PreserveAspectFit
                    }
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 52
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.relativeTime(root.item.createdAt)
                    color: Qt.alpha(root.accentText, 0.78)
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }

                Item {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    width: 56
                    height: parent.height
                    clip: true

                    Image {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: 6
                        anchors.verticalCenterOffset: -3
                        width: 76
                        height: 76
                        rotation: -11
                        source: root.sourceIcon
                        sourceSize.width: 76
                        sourceSize.height: 76
                        fillMode: Image.PreserveAspectFit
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

            Image {
                anchors.fill: parent
                visible: root.item.kind === "file" && root.filePreviewKind === "image" && root.filePreviewSource !== ""
                source: root.filePreviewSource
                sourceSize.width: 640
                sourceSize.height: 480
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
            }

            Image {
                anchors.fill: parent
                visible: root.item.kind === "url" && root.remoteUrlImage !== ""
                source: root.remoteUrlImage
                sourceSize.width: 640
                sourceSize.height: 360
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
            }

            Rectangle {
                anchors.fill: parent
                visible: root.item.kind === "url" && root.remoteUrlImage !== ""
                gradient: Gradient {
                    GradientStop { position: 0.28; color: "transparent" }
                    GradientStop { position: 0.72; color: Qt.rgba(0.02, 0.025, 0.03, 0.45) }
                    GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.025, 0.03, 0.94) }
                }
            }

            Rectangle {
                anchors.fill: parent
                visible: root.item.kind === "file" && root.filePreviewKind === "image" && root.filePreviewSource !== ""
                gradient: Gradient {
                    GradientStop { position: 0.50; color: "transparent" }
                    GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.025, 0.03, 0.88) }
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 11
                height: 58
                visible: root.item.kind === "file" && root.filePreviewKind === "image" && root.filePreviewSource !== ""
                radius: 14
                color: Qt.rgba(0.02, 0.025, 0.03, 0.82)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.16)

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: 11
                    spacing: 2
                    Text { width: parent.width; text: root.fileTitle(); color: "#fffaf8"; font.pixelSize: 15; font.weight: Font.Bold; elide: Text.ElideMiddle }
                    Text { width: parent.width; text: `${root.filePreviewWidth}×${root.filePreviewHeight} · ${root.formatBytes(root.filePreviewBytes)}`; color: "#d8d5d5"; font.pixelSize: 10; elide: Text.ElideRight }
                }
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
                anchors.margins: 15
                spacing: 8
                visible: root.item.kind !== "image"

                Item { Layout.fillHeight: root.item.kind === "url" || root.item.kind === "color" || root.item.kind === "emoji" || (root.item.kind === "file" && root.fileEntries().length === 1 && root.filePreviewKind !== "text" && root.filePreviewKind !== "image") }

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 48
                    visible: root.item.kind === "url" && root.urlPreviewEnabled && root.urlPreviewShowSiteBadge && root.remoteUrlImage === ""
                    radius: 16
                    color: root.accent

                    Text {
                        anchors.centerIn: parent
                        text: root.siteName().charAt(0)
                        color: root.accentText
                        font.pixelSize: 22
                        font.weight: Font.Bold
                    }
                }

                Text {
                    Layout.fillWidth: true
                    visible: root.item.kind === "url" && root.urlPreviewEnabled && root.remoteUrlImage === ""
                    text: root.siteName()
                    textFormat: Text.PlainText
                    color: root.theme.text
                    font.pixelSize: 21
                    font.weight: Font.Bold
                    horizontalAlignment: Text.AlignHCenter
                    maximumLineCount: 2
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: root.item.kind === "url" && root.urlPreviewEnabled && root.remoteUrlImage === ""
                    text: root.urlDescription()
                    textFormat: Text.PlainText
                    color: root.theme.muted
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    horizontalAlignment: Text.AlignHCenter
                    maximumLineCount: 2
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: root.item.kind === "url" && root.remoteUrlImage === "" && (!root.urlPreviewEnabled || root.urlPreviewShowRawUrl)
                    text: root.item.preview
                    textFormat: Text.PlainText
                    color: root.theme.muted
                    font.pixelSize: 11
                    maximumLineCount: 3
                    wrapMode: Text.WrapAnywhere
                    elide: Text.ElideRight
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: remoteMetadata.implicitHeight + 22
                    visible: root.item.kind === "url" && root.urlPreviewEnabled && root.remoteUrlImage !== ""
                    radius: 13
                    color: Qt.rgba(0.015, 0.018, 0.024, 0.88)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.16)

                    ColumnLayout {
                        id: remoteMetadata
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 11
                        anchors.rightMargin: 11
                        spacing: 3

                        Text {
                            Layout.fillWidth: true
                            text: root.remoteUrlTitle || root.siteName()
                            textFormat: Text.PlainText
                            color: "#ffffff"
                            font.pixelSize: 16
                            font.weight: Font.Bold
                            maximumLineCount: 2
                            wrapMode: Text.Wrap
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: root.remoteUrlDescription
                            textFormat: Text.PlainText
                            color: "#e7e7ea"
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            maximumLineCount: 2
                            wrapMode: Text.Wrap
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            visible: root.urlPreviewShowRawUrl
                            text: root.item.preview
                            textFormat: Text.PlainText
                            color: "#c4c6cc"
                            font.pixelSize: 10
                            maximumLineCount: 2
                            wrapMode: Text.WrapAnywhere
                            elide: Text.ElideRight
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    visible: root.item.kind === "color"
                    text: root.item.title
                    textFormat: Text.PlainText
                    color: root.bodyText
                    font.pixelSize: 23
                    font.weight: Font.Bold
                    horizontalAlignment: Text.AlignHCenter
                }

                Text {
                    Layout.fillWidth: true
                    visible: root.item.kind === "emoji"
                    text: root.item.preview
                    textFormat: Text.PlainText
                    color: root.bodyText
                    font.pixelSize: 58
                    horizontalAlignment: Text.AlignHCenter
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: root.item.kind === "file" && root.fileEntries().length === 1 && root.filePreviewKind !== "image"
                    spacing: 12

                    Rectangle {
                        Layout.preferredWidth: 52
                        Layout.preferredHeight: 52
                        radius: 17
                        color: Qt.rgba(0.02, 0.025, 0.03, 0.68)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.16)

                        Image {
                            anchors.centerIn: parent
                            width: 28
                            height: 28
                            source: Qt.resolvedUrl("../assets/types/file.svg")
                            sourceSize.width: 28
                            sourceSize.height: 28
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        Text {
                            Layout.fillWidth: true
                            text: root.fileTitle()
                            textFormat: Text.PlainText
                            color: root.theme.text
                            font.pixelSize: 18
                            font.weight: Font.Bold
                            maximumLineCount: 2
                            wrapMode: Text.Wrap
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            text: root.fileDetails()
                            textFormat: Text.PlainText
                            color: root.theme.muted
                            font.pixelSize: 12
                            maximumLineCount: 4
                            wrapMode: Text.WrapAnywhere
                            elide: Text.ElideRight
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: root.item.kind === "file" && root.filePreviewKind === "text"
                    radius: 13
                    color: Qt.rgba(root.theme.surface.r, root.theme.surface.g, root.theme.surface.b, 0.62)
                    border.width: 1
                    border.color: Qt.alpha(root.theme.outline, 0.55)

                    Text {
                        anchors.fill: parent
                        anchors.margins: 11
                        text: root.filePreviewExcerpt
                        textFormat: Text.PlainText
                        color: root.theme.text
                        font.pixelSize: 11
                        font.family: "monospace"
                        maximumLineCount: 9
                        wrapMode: Text.WrapAnywhere
                        elide: Text.ElideRight
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: root.item.kind === "file" && root.fileEntries().length > 1
                    spacing: 6

                    Text {
                        Layout.fillWidth: true
                        text: `${root.fileEntries().length} items`
                        color: root.theme.text
                        font.pixelSize: 17
                        font.weight: Font.Bold
                    }

                    Repeater {
                        model: root.fileEntries().slice(0, 5)

                        Rectangle {
                            required property string modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            radius: 11
                            color: Qt.rgba(root.theme.surface.r, root.theme.surface.g, root.theme.surface.b, 0.55)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 9
                                anchors.rightMargin: 9
                                spacing: 8

                                Image {
                                    Layout.preferredWidth: 17
                                    Layout.preferredHeight: 17
                                    source: Qt.resolvedUrl("../assets/types/file.svg")
                                    sourceSize.width: 17
                                    sourceSize.height: 17
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: root.fileName(modelData)
                                    textFormat: Text.PlainText
                                    color: root.theme.text
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideMiddle
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: root.fileEntries().length > 5
                        text: `+${root.fileEntries().length - 5} more`
                        color: root.theme.muted
                        font.pixelSize: 11
                        horizontalAlignment: Text.AlignHCenter
                    }

                    Item { Layout.fillHeight: true }
                }

                Text {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: root.item.kind !== "url" && root.item.kind !== "color" && root.item.kind !== "emoji" && root.item.kind !== "file"
                    text: root.item.preview
                    textFormat: Text.PlainText
                    color: root.theme.text
                    font.pixelSize: root.item.kind === "code" ? 13 : 14
                    font.family: root.item.kind === "code" ? "monospace" : "sans-serif"
                    maximumLineCount: 10
                    wrapMode: Text.WrapAnywhere
                    elide: Text.ElideRight
                }

                Item { Layout.fillHeight: root.item.kind === "color" || root.item.kind === "emoji" || (root.item.kind === "file" && root.fileEntries().length === 1 && root.filePreviewKind !== "text" && root.filePreviewKind !== "image") || (root.item.kind === "url" && root.remoteUrlImage === "") }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 42
            color: Qt.rgba(root.theme.surface.r, root.theme.surface.g, root.theme.surface.b, 0.72)
            topLeftRadius: 0
            topRightRadius: 0
            bottomLeftRadius: Math.max(0, root.radius - root.border.width)
            bottomRightRadius: Math.max(0, root.radius - root.border.width)

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 8
                spacing: 8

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
                    text: root.formatBytes(root.item.size)
                    color: root.theme.muted
                    font.pixelSize: 11
                }

                Rectangle {
                    width: 30
                    height: 30
                    radius: 10
                    visible: root.actionsVisible
                    color: copyMouse.containsMouse ? root.theme.surfaceHigh : "transparent"
                    Image { anchors.centerIn: parent; width: 15; height: 15; source: Quickshell.iconPath("edit-copy", "edit-copy"); sourceSize.width: 15; sourceSize.height: 15 }
                    MouseArea { id: copyMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.activated("copy") }
                }

                Rectangle {
                    width: 30
                    height: 30
                    radius: 10
                    visible: root.item.kind === "url" && root.actionsVisible
                    color: openMouse.containsMouse ? root.theme.surfaceHigh : "transparent"
                    Image { anchors.centerIn: parent; width: 15; height: 15; source: Quickshell.iconPath("internet-web-browser", "internet-web-browser"); sourceSize.width: 15; sourceSize.height: 15 }
                    MouseArea { id: openMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.activated("open") }
                }

                Rectangle {
                    width: 30
                    height: 30
                    radius: 10
                    visible: root.actionsVisible
                    color: favoriteMouse.containsMouse ? root.theme.surfaceHigh : "transparent"
                    Image { anchors.centerIn: parent; width: 15; height: 15; source: Quickshell.iconPath(root.item.favorite ? "starred" : "non-starred", "starred"); sourceSize.width: 15; sourceSize.height: 15 }
                    MouseArea { id: favoriteMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.activated(root.item.favorite ? "unfavorite" : "favorite") }
                }

                Rectangle {
                    width: 30
                    height: 30
                    radius: 10
                    visible: root.actionsVisible
                    color: deleteMouse.containsMouse ? Qt.alpha(root.theme.error, 0.20) : "transparent"
                    Image { anchors.centerIn: parent; width: 15; height: 15; source: Quickshell.iconPath("user-trash", "user-trash"); sourceSize.width: 15; sourceSize.height: 15 }
                    MouseArea { id: deleteMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.activated("delete") }
                }

                Rectangle {
                    width: 30
                    height: 30
                    radius: 10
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

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        border.width: root.current ? 3 : 0
        border.color: root.theme.primary
        visible: root.current
        z: 20
    }

    HoverHandler {
        id: cardHover
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    }

    MouseArea {
        id: cardMouse
        anchors.fill: parent
        anchors.bottomMargin: 42
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: event => {
            if (event.button === Qt.RightButton)
                root.inspected();
            else if ((event.modifiers & Qt.ControlModifier) && root.item.kind === "url")
                root.activated("open");
            else {
                root.selectedItem();
                root.activated(root.item.provider === "applications" ? "launch" : "paste");
            }
        }
    }
}
