import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Widgets
import "../services/CodeLanguage.js" as CodeLanguage
import "../services/CodePresentation.js" as CodePresentation

Rectangle {
    id: root

    required property var theme
    required property var item
    required property var previewBroker
    property bool current: false
    property bool loadPreview: false
    property bool urlPreviewEnabled: true
    property bool urlPreviewShowRawUrl: true
    property bool urlPreviewShowSiteBadge: true
    property bool urlPreviewNetworkEnabled: false
    property string retainedPreviewKey: ""
    property int brokerEpoch: previewBroker.epoch

    readonly property var localFiles: item.kind === "file" ? parseFileEntries() : []
    readonly property bool previewEligible: loadPreview && !item.placeholder && (item.kind === "image" || (item.kind === "file" && localFiles.length > 0) || (item.kind === "url" && urlPreviewEnabled && urlPreviewNetworkEnabled))
    readonly property var previewData: previewBroker.revision >= 0 && retainedPreviewKey ? previewBroker.result(retainedPreviewKey) : null
    readonly property string previewSource: item.kind === "image" && previewData?.path ? `file://${previewData.path}` : ""
    readonly property string filePreviewKind: item.kind === "file" ? (previewData?.previewKind ?? "") : ""
    readonly property string filePreviewSource: item.kind === "file" && previewData?.path ? `file://${previewData.path}` : ""
    readonly property string remoteUrlImage: item.kind === "url" && previewData?.imagePath ? `file://${previewData.imagePath}` : ""
    readonly property string codePreview: item.kind === "code" ? String(item.preview || "") : ""
    readonly property string codeLanguageId: item.kind === "code" ? String(item.metadata?.language || CodeLanguage.detect(codePreview)) : ""
    readonly property string codeLanguage: item.kind === "code" ? CodeLanguage.display(codeLanguageId) : ""
    readonly property string highlightedCode: item.kind === "code" ? CodePresentation.highlight(item.id, codePreview, codeLanguageId, {
        primary: String(theme.primary), secondary: String(theme.secondary), tertiary: String(theme.tertiary), muted: String(theme.muted)
    }) : ""
    readonly property color accent: {
        if (item.kind === "color") return item.title;
        const shifts = ({ url: 0.50, image: 0.10, code: 0.76, file: 0.34, emoji: 0.90, html: 0.62, email: 0.44, phone: 0.28, "data-url": 0.82 });
        return shiftedColour(shifts[item.kind] ?? 0);
    }
    readonly property color accentText: contrastText(accent)
    readonly property real interactionTint: current ? 0.11 : (cardHover.hovered ? 0.055 : 0)
    readonly property color headerColour: blendColours(theme.surfaceHigh, accent, item.kind === "color" ? 0.30 : 0.16, 0.92)
    readonly property color bodyBase: item.kind === "color" ? item.title : theme.surface
    readonly property color bodyColour: blendColours(bodyBase, theme.primary, interactionTint, item.kind === "color" ? 0.82 : 0.80)
    readonly property color bodyText: contrastText(bodyColour)
    readonly property string sourceIcon: item.source ? Quickshell.iconPath(item.source.icon, "application-x-executable") : Quickshell.iconPath(item.icon, "edit-paste")
    readonly property bool actionsVisible: cardHover.hovered
    readonly property var vision: item.metadata?.vision ?? null
    readonly property var visionLabels: vision?.labels ?? []

    signal selectedItem
    signal activated(string action)
    signal visionDetailsRequested

    function shiftedColour(offset) {
        const hue = (theme.primary.hslHue + offset) % 1.0;
        return Qt.hsla(hue, Math.max(0.48, theme.primary.hslSaturation), 0.66, 1);
    }

    function blendColours(base, tint, amount, alpha) {
        return Qt.rgba(base.r * (1 - amount) + tint.r * amount, base.g * (1 - amount) + tint.g * amount, base.b * (1 - amount) + tint.b * amount, alpha);
    }

    function linearChannel(channel) {
        return channel <= 0.04045 ? channel / 12.92 : Math.pow((channel + 0.055) / 1.055, 2.4);
    }

    function contrastText(colour) {
        const luminance = 0.2126 * linearChannel(colour.r) + 0.7152 * linearChannel(colour.g) + 0.0722 * linearChannel(colour.b);
        return luminance > 0.42 ? "#171313" : "#fffaf8";
    }

    function relativeTime(epoch) {
        if (!epoch) return "";
        const seconds = Math.max(0, Math.floor(Date.now() / 1000 - epoch));
        if (seconds < 60) return "just now";
        if (seconds < 3600) return `${Math.floor(seconds / 60)}m ago`;
        if (seconds < 86400) return `${Math.floor(seconds / 3600)}h ago`;
        return `${Math.floor(seconds / 86400)}d ago`;
    }

    function kindIconSource() {
        if (item.kind === "code") return Qt.resolvedUrl(`../assets/languages/${CodeLanguage.icon(codeLanguageId)}.svg`);
        const names = ({ text: "text", html: "rich-text", image: "image", url: "link", color: "color", emoji: "emoji", file: "file", email: "mail", phone: "phone", "data-url": "data", oversize: "warning" });
        return Qt.resolvedUrl(`../assets/types/${names[item.kind] ?? "clipboard"}.svg`);
    }

    function formatBytes(bytes) {
        if (!bytes) return "";
        if (bytes >= 1024 * 1024) return `${(bytes / 1024 / 1024).toFixed(1)} MiB`;
        if (bytes >= 1024) return `${(bytes / 1024).toFixed(1)} KiB`;
        return `${bytes} B`;
    }

    function parseFileEntries() {
        return String(item.preview || "").split(/\r?\n/).map(entry => entry.trim()).filter(entry => entry !== "" && !entry.startsWith("#")).map(entry => {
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
        if (localFiles.length === 0) return String(item.title || "File reference");
        return localFiles.length === 1 ? fileName(localFiles[0]) : `${localFiles.length} items`;
    }

    function fileDetails() {
        if (localFiles.length === 0) return "No local path metadata";
        if (localFiles.length === 1) {
            const path = localFiles[0];
            const name = fileName(path);
            return path.slice(0, Math.max(1, path.length - name.length)).replace(/\/$/, "") || "/";
        }
        const names = localFiles.slice(0, 4).map(entry => fileName(entry));
        if (localFiles.length > names.length) names.push(`+${localFiles.length - names.length} more`);
        return names.join("  ·  ");
    }

    function fileEntryKind(index) {
        const kinds = previewData?.entryKinds;
        return Array.isArray(kinds) && index >= 0 && index < kinds.length ? String(kinds[index]) : "unknown";
    }

    function fileEntryIcon(index) {
        return fileEntryKind(index) === "directory" ? Quickshell.iconPath("folder", "folder") : Qt.resolvedUrl("../assets/types/file.svg");
    }

    function collectionSummary() {
        if (filePreviewKind !== "collection") return "";
        const parts = [];
        const directories = Number(previewData?.directoryCount ?? 0);
        const files = Number(previewData?.fileCount ?? 0);
        const unknown = Number(previewData?.unknownCount ?? 0);
        const unchecked = Math.max(0, Number(previewData?.total ?? 0) - Number(previewData?.inspectedCount ?? 0));
        if (directories > 0) parts.push(`${directories} ${directories === 1 ? "folder" : "folders"}`);
        if (files > 0) parts.push(`${files} ${files === 1 ? "file" : "files"}`);
        if (unknown > 0) parts.push(`${unknown} unavailable`);
        if (unchecked > 0) parts.push(`${unchecked} unchecked`);
        return parts.join(" · ");
    }

    function urlHost() {
        const raw = String(item.preview || item.title || "");
        return raw.replace(/^[a-z]+:\/\//i, "").split(/[/?#]/)[0].replace(/^www\./i, "") || String(item.title || "Link");
    }

    function siteName() {
        const host = urlHost().toLowerCase();
        const known = ({ "youtube.com": "YouTube", "youtu.be": "YouTube", "github.com": "GitHub", "x.com": "X", "twitter.com": "X", "reddit.com": "Reddit", "spotify.com": "Spotify" });
        if (known[host]) return known[host];
        const part = host.split(".")[0] || "Link";
        return part.charAt(0).toUpperCase() + part.slice(1);
    }

    function urlDescription() {
        const raw = String(item.preview || "");
        const path = raw.replace(/^[a-z]+:\/\/[^/]+/i, "").split(/[?#]/)[0].replace(/^\/+|\/+$/g, "");
        if (!path) return `Website · ${urlHost()}`;
        let leaf = path.split("/").filter(Boolean).pop() || "Web page";
        try { leaf = decodeURIComponent(leaf); } catch (error) {}
        leaf = leaf.replace(/[-_]+/g, " ");
        return `${leaf.charAt(0).toUpperCase() + leaf.slice(1)} · ${urlHost()}`;
    }

    function syncPreview() {
        if (retainedPreviewKey !== "") {
            previewBroker.release(retainedPreviewKey);
            retainedPreviewKey = "";
        }
        if (previewEligible) retainedPreviewKey = previewBroker.retain(item);
    }

    Component.onCompleted: syncPreview()
    Component.onDestruction: previewBroker.release(retainedPreviewKey)
    onItemChanged: syncPreview()
    onPreviewEligibleChanged: syncPreview()
    onBrokerEpochChanged: syncPreview()

    radius: cardMouse.pressed ? 20 : 28
    color: Qt.rgba(theme.surface.r, theme.surface.g, theme.surface.b, 0.84)
    clip: true

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        ClippingRectangle {
            Layout.fillWidth: true
            implicitHeight: 46
            color: root.blendColours(root.headerColour, root.theme.primary, root.interactionTint, 0.92)
            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
            topLeftRadius: root.radius
            topRightRadius: root.radius
            bottomLeftRadius: 0
            bottomRightRadius: 0
            Rectangle {
                anchors.left: parent.left; anchors.leftMargin: 11; anchors.verticalCenter: parent.verticalCenter
                width: 30; height: 30; radius: 15; color: Qt.alpha(root.theme.text, 0.10)
                Image { anchors.centerIn: parent; width: 17; height: 17; source: root.kindIconSource(); sourceSize.width: 17; sourceSize.height: 17; fillMode: Image.PreserveAspectFit }
            }
            Text {
                anchors.left: parent.left; anchors.leftMargin: 50; anchors.verticalCenter: parent.verticalCenter
                text: root.item.kind === "code" ? `${root.relativeTime(root.item.createdAt)} · ${root.codeLanguage}` : root.relativeTime(root.item.createdAt)
                color: root.theme.muted; font.pixelSize: 11; font.weight: Font.DemiBold
            }
            Item {
                anchors.right: parent.right; anchors.top: parent.top; width: 56; height: parent.height; clip: true
                Image {
                    anchors.centerIn: parent; anchors.horizontalCenterOffset: 6; anchors.verticalCenterOffset: -3
                    width: 76; height: 76; rotation: -11; source: root.sourceIcon
                    sourceSize.width: 76; sourceSize.height: 76; fillMode: Image.PreserveAspectFit
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: root.bodyColour
            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
            clip: true
            Loader {
                anchors.fill: parent
                sourceComponent: {
                    if (root.item.kind === "image") return imageBody;
                    if (root.item.kind === "url") return urlBody;
                    if (root.item.kind === "file") return fileBody;
                    if (root.item.kind === "color") return colorBody;
                    if (root.item.kind === "emoji") return emojiBody;
                    if (root.item.kind === "code") return codeBody;
                    return textBody;
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 44
            color: root.blendColours(root.theme.surfaceHigh, root.theme.primary, root.interactionTint, 0.76)
            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
            bottomLeftRadius: root.radius
            bottomRightRadius: root.radius
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                Text { Layout.fillWidth: true; text: root.item.source ? root.item.source.name : root.item.title; textFormat: Text.PlainText; color: root.theme.text; font.pixelSize: 12; font.weight: Font.DemiBold; elide: Text.ElideRight }
                Text {
                    text: root.formatBytes(root.item.size); color: root.theme.muted; font.pixelSize: 11
                    opacity: root.actionsVisible ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                }
            }
            Loader {
                anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                active: root.actionsVisible; sourceComponent: actionButtons
            }
        }
    }

    Component {
        id: imageBody
        Item {
            Image {
                anchors.fill: parent; source: root.previewSource
                sourceSize.width: Math.max(1, Math.ceil(width * Screen.devicePixelRatio)); sourceSize.height: Math.max(1, Math.ceil(height * Screen.devicePixelRatio))
                fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false
            }
            Rectangle {
                visible: root.previewSource !== ""; anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 12
                width: imageMeta.implicitWidth + 20; height: 30; radius: 11; color: Qt.rgba(0.04, 0.04, 0.05, 0.78)
                Text {
                    id: imageMeta; anchors.centerIn: parent
                    text: root.previewData?.width > 0 ? `${root.previewData.width}×${root.previewData.height} · ${root.formatBytes(root.previewData.size)}` : root.item.preview
                    color: "#fffaf8"; font.pixelSize: 12; font.weight: Font.DemiBold
                }
            }
            Flow {
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.leftMargin: 12; anchors.rightMargin: 12; anchors.bottomMargin: 50
                spacing: 5
                visible: root.vision !== null
                Repeater {
                    model: root.visionLabels.slice(0, 3)
                    Rectangle {
                        required property var modelData
                        implicitWidth: labelText.implicitWidth + 16; implicitHeight: 24; radius: 9
                        color: Qt.rgba(0.03, 0.035, 0.045, 0.82); border.width: 1; border.color: Qt.alpha(root.accent, 0.70)
                        Text { id: labelText; anchors.centerIn: parent; text: `${modelData.label}${modelData.count > 1 ? ` ×${modelData.count}` : ""}`; color: "#fffaf8"; font.pixelSize: 10; font.weight: Font.DemiBold }
                    }
                }
                Rectangle {
                    visible: root.vision?.hasText ?? false
                    implicitWidth: ocrBadge.implicitWidth + 16; implicitHeight: 24; radius: 9
                    color: Qt.rgba(0.03, 0.035, 0.045, 0.82); border.width: 1; border.color: Qt.alpha(root.theme.primary, 0.75)
                    Text { id: ocrBadge; anchors.centerIn: parent; text: "OCR"; color: "#fffaf8"; font.pixelSize: 10; font.weight: Font.Bold }
                }
            }
        }
    }

    Component {
        id: urlBody
        Item {
            Image {
                anchors.fill: parent; visible: root.remoteUrlImage !== ""; source: root.remoteUrlImage
                sourceSize.width: Math.max(1, Math.ceil(width * Screen.devicePixelRatio)); sourceSize.height: Math.max(1, Math.ceil(height * Screen.devicePixelRatio))
                fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false
            }
            Rectangle {
                anchors.fill: parent; visible: root.remoteUrlImage !== ""
                gradient: Gradient {
                    GradientStop { position: 0.28; color: "transparent" }
                    GradientStop { position: 0.72; color: Qt.rgba(0.02, 0.025, 0.03, 0.45) }
                    GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.025, 0.03, 0.94) }
                }
            }
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 15; spacing: 8
                Item { Layout.fillHeight: true }
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: 48; Layout.preferredHeight: 48
                    visible: root.urlPreviewEnabled && root.urlPreviewShowSiteBadge && root.remoteUrlImage === ""; radius: 16; color: root.accent
                    Text { anchors.centerIn: parent; text: root.siteName().charAt(0); color: root.accentText; font.pixelSize: 22; font.weight: Font.Bold }
                }
                Text { Layout.fillWidth: true; visible: root.remoteUrlImage === ""; text: root.siteName(); color: root.theme.text; font.pixelSize: 21; font.weight: Font.Bold; horizontalAlignment: Text.AlignHCenter; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight }
                Text { Layout.fillWidth: true; visible: root.remoteUrlImage === ""; text: root.urlDescription(); color: root.theme.muted; font.pixelSize: 13; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignHCenter; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight }
                Text { Layout.fillWidth: true; visible: root.remoteUrlImage === "" && (!root.urlPreviewEnabled || root.urlPreviewShowRawUrl); text: root.item.preview; color: root.theme.muted; font.pixelSize: 11; maximumLineCount: 3; wrapMode: Text.WrapAnywhere; elide: Text.ElideRight }
                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: remoteMetadata.implicitHeight + 22; visible: root.remoteUrlImage !== ""
                    radius: 13; color: Qt.rgba(0.015, 0.018, 0.024, 0.88); border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.16)
                    ColumnLayout {
                        id: remoteMetadata
                        anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 11; anchors.rightMargin: 11; spacing: 3
                        Text { Layout.fillWidth: true; text: root.previewData?.title || root.siteName(); color: "#ffffff"; font.pixelSize: 16; font.weight: Font.Bold; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight }
                        Text { Layout.fillWidth: true; visible: text !== ""; text: root.previewData?.description || ""; color: "#e7e7ea"; font.pixelSize: 12; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight }
                        Text { Layout.fillWidth: true; visible: root.urlPreviewShowRawUrl; text: root.item.preview; color: "#c4c6cc"; font.pixelSize: 10; maximumLineCount: 2; wrapMode: Text.WrapAnywhere; elide: Text.ElideRight }
                    }
                }
            }
        }
    }

    Component {
        id: fileBody
        Item {
            Image {
                anchors.fill: parent; visible: root.filePreviewKind === "image" && root.filePreviewSource !== ""; source: root.filePreviewSource
                sourceSize.width: Math.max(1, Math.ceil(width * Screen.devicePixelRatio)); sourceSize.height: Math.max(1, Math.ceil(height * Screen.devicePixelRatio))
                fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false
            }
            Rectangle {
                anchors.fill: parent; visible: root.filePreviewKind === "image" && root.filePreviewSource !== ""
                gradient: Gradient {
                    GradientStop { position: 0.50; color: "transparent" }
                    GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.025, 0.03, 0.88) }
                }
            }
            Flow {
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.leftMargin: 12; anchors.rightMargin: 12; anchors.bottomMargin: 76
                spacing: 5
                visible: root.filePreviewKind === "image" && root.vision !== null
                Repeater {
                    model: root.visionLabels.slice(0, 3)
                    Rectangle {
                        required property var modelData
                        implicitWidth: fileLabelText.implicitWidth + 16; implicitHeight: 24; radius: 9
                        color: Qt.rgba(0.03, 0.035, 0.045, 0.82)
                        Text { id: fileLabelText; anchors.centerIn: parent; text: modelData.label; color: "#fffaf8"; font.pixelSize: 10; font.weight: Font.DemiBold }
                    }
                }
                Rectangle {
                    visible: root.vision?.hasText ?? false
                    implicitWidth: 43; implicitHeight: 24; radius: 9; color: Qt.rgba(0.03, 0.035, 0.045, 0.82)
                    Text { anchors.centerIn: parent; text: "OCR"; color: "#fffaf8"; font.pixelSize: 10; font.weight: Font.Bold }
                }
            }
            Rectangle {
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 11
                height: 58; visible: root.filePreviewKind === "image" && root.filePreviewSource !== ""; radius: 14; color: Qt.rgba(0.02, 0.025, 0.03, 0.82)
                Column {
                    anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; anchors.margins: 11; spacing: 2
                    Text { width: parent.width; text: root.fileTitle(); color: "#fffaf8"; font.pixelSize: 15; font.weight: Font.Bold; elide: Text.ElideMiddle }
                    Text { width: parent.width; text: `${root.previewData?.width ?? 0}×${root.previewData?.height ?? 0} · ${root.formatBytes(root.previewData?.size ?? 0)}`; color: "#d8d5d5"; font.pixelSize: 10; elide: Text.ElideRight }
                }
            }
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 18; spacing: 7; visible: root.filePreviewKind === "directory"
                Item { Layout.fillHeight: true }
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: 82; Layout.preferredHeight: 68
                    radius: 22; color: Qt.alpha(root.accent, 0.22); border.width: 1; border.color: Qt.alpha(root.accent, 0.55)
                    Image {
                        anchors.centerIn: parent; width: 44; height: 44
                        source: Quickshell.iconPath("folder", "folder"); sourceSize.width: 44; sourceSize.height: 44; fillMode: Image.PreserveAspectFit
                    }
                }
                Text {
                    Layout.fillWidth: true; text: root.fileTitle(); color: root.theme.text; font.pixelSize: 16; font.weight: Font.Bold
                    horizontalAlignment: Text.AlignHCenter; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideMiddle
                }
                Text {
                    Layout.fillWidth: true; text: root.fileDetails(); color: root.theme.muted; font.pixelSize: 10
                    horizontalAlignment: Text.AlignHCenter; maximumLineCount: 1; elide: Text.ElideMiddle
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter; text: "Folder"; color: root.accent; font.pixelSize: 10; font.weight: Font.DemiBold
                }
                Item { Layout.fillHeight: true }
            }
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 15; spacing: 8; visible: root.filePreviewKind !== "image" && root.filePreviewKind !== "directory"
                Item { Layout.fillHeight: root.localFiles.length === 1 && root.filePreviewKind !== "text" }
                RowLayout {
                    Layout.fillWidth: true; visible: root.localFiles.length === 1; spacing: 9
                    Rectangle {
                        Layout.preferredWidth: 38; Layout.preferredHeight: 38; radius: 12; color: Qt.rgba(0.02, 0.025, 0.03, 0.68)
                        Image { anchors.centerIn: parent; width: 21; height: 21; source: Qt.resolvedUrl("../assets/types/file.svg"); sourceSize.width: 21; sourceSize.height: 21 }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 1
                        Text { Layout.fillWidth: true; text: root.fileTitle(); color: root.theme.text; font.pixelSize: 14; font.weight: Font.Bold; maximumLineCount: 1; elide: Text.ElideMiddle }
                        Text { Layout.fillWidth: true; text: root.fileDetails(); color: root.theme.muted; font.pixelSize: 10; maximumLineCount: 1; elide: Text.ElideMiddle }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true; visible: root.filePreviewKind === "text"
                    radius: 13; color: Qt.rgba(root.theme.surface.r, root.theme.surface.g, root.theme.surface.b, 0.62); border.width: 1; border.color: Qt.alpha(root.theme.outline, 0.55)
                    Text { anchors.fill: parent; anchors.margins: 11; text: root.previewData?.excerpt || ""; color: root.theme.text; font.pixelSize: 11; font.family: "monospace"; maximumLineCount: 9; wrapMode: Text.WrapAnywhere; elide: Text.ElideRight }
                }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true; visible: root.localFiles.length > 1; spacing: 6
                    Text { Layout.fillWidth: true; text: `${root.localFiles.length} items`; color: root.theme.text; font.pixelSize: 17; font.weight: Font.Bold }
                    Text { Layout.fillWidth: true; visible: text !== ""; text: root.collectionSummary(); color: Qt.alpha(root.theme.text, 0.72); font.pixelSize: 10; font.weight: Font.DemiBold; elide: Text.ElideRight }
                    Repeater {
                        model: root.localFiles.slice(0, 4)
                        Rectangle {
                            required property string modelData
                            required property int index
                            Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 11
                            color: root.blendColours(root.theme.surfaceHigh, root.accent, root.current ? 0.10 : 0.05, 0.94)
                            border.width: 1; border.color: Qt.alpha(root.theme.outline, root.current ? 0.58 : 0.42)
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 9; anchors.rightMargin: 9; spacing: 8
                                Image { Layout.preferredWidth: 17; Layout.preferredHeight: 17; source: root.fileEntryIcon(index); sourceSize.width: 17; sourceSize.height: 17; fillMode: Image.PreserveAspectFit }
                                Text { Layout.fillWidth: true; text: root.fileName(modelData); color: root.theme.text; font.pixelSize: 11; font.weight: Font.DemiBold; elide: Text.ElideMiddle }
                            }
                        }
                    }
                    Text { Layout.fillWidth: true; visible: root.localFiles.length > 4; text: `+${root.localFiles.length - 4} more`; color: Qt.alpha(root.theme.text, 0.68); font.pixelSize: 11; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignHCenter }
                    Item { Layout.fillHeight: true }
                }
                Item { Layout.fillHeight: root.localFiles.length === 1 && root.filePreviewKind !== "text" }
            }
        }
    }

    Component {
        id: colorBody
        ColumnLayout {
            anchors.fill: parent; anchors.margins: 15
            Item { Layout.fillHeight: true }
            Text { Layout.fillWidth: true; text: root.item.title; color: root.bodyText; font.pixelSize: 23; font.weight: Font.Bold; horizontalAlignment: Text.AlignHCenter }
            Item { Layout.fillHeight: true }
        }
    }
    Component {
        id: emojiBody
        Text { anchors.fill: parent; anchors.margins: 15; text: root.item.preview; color: root.bodyText; font.pixelSize: 58; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; maximumLineCount: 1; elide: Text.ElideRight }
    }
    Component {
        id: codeBody
        Text { anchors.fill: parent; anchors.margins: 15; text: root.highlightedCode; textFormat: Text.StyledText; color: root.theme.text; font.pixelSize: 12; font.family: "monospace"; lineHeight: 1.14; lineHeightMode: Text.ProportionalHeight; maximumLineCount: 16; wrapMode: Text.WrapAnywhere; elide: Text.ElideRight }
    }
    Component {
        id: textBody
        Text { anchors.fill: parent; anchors.margins: 15; text: root.item.preview; textFormat: Text.PlainText; color: root.theme.text; font.pixelSize: 14; maximumLineCount: 10; wrapMode: Text.WrapAnywhere; elide: Text.ElideRight }
    }

    Component {
        id: actionButtons
        RowLayout {
            spacing: 8
            Rectangle {
                width: 30; height: 30; radius: 15; color: copyMouse.containsMouse ? Qt.alpha(root.theme.text, 0.10) : "transparent"
                Image { anchors.centerIn: parent; width: 15; height: 15; source: Quickshell.iconPath("edit-copy", "edit-copy"); sourceSize.width: 15; sourceSize.height: 15 }
                MouseArea { id: copyMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.activated("copy") }
            }
            Rectangle {
                width: 30; height: 30; radius: 15
                visible: root.item.kind === "image" || (root.item.kind === "file" && root.localFiles.length === 1)
                color: visionMouse.containsMouse ? Qt.alpha(root.theme.text, 0.10) : "transparent"
                Text { anchors.centerIn: parent; text: "◎"; color: root.theme.text; font.pixelSize: 16; font.weight: Font.Bold }
                MouseArea { id: visionMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.visionDetailsRequested() }
            }
            Rectangle {
                width: 30; height: 30; radius: 15; visible: root.item.kind === "url"; color: openMouse.containsMouse ? Qt.alpha(root.theme.text, 0.10) : "transparent"
                Image { anchors.centerIn: parent; width: 15; height: 15; source: Quickshell.iconPath("internet-web-browser", "internet-web-browser"); sourceSize.width: 15; sourceSize.height: 15 }
                MouseArea { id: openMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.activated("open") }
            }
            Rectangle {
                width: 30; height: 30; radius: 15; color: favoriteMouse.containsMouse ? Qt.alpha(root.theme.text, 0.10) : "transparent"
                Image { anchors.centerIn: parent; width: 15; height: 15; source: Quickshell.iconPath(root.item.favorite ? "starred" : "non-starred", "starred"); sourceSize.width: 15; sourceSize.height: 15 }
                MouseArea { id: favoriteMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.activated(root.item.favorite ? "unfavorite" : "favorite") }
            }
            Rectangle {
                width: 30; height: 30; radius: 15; color: deleteMouse.containsMouse ? Qt.alpha(root.theme.error, 0.20) : "transparent"
                Image { anchors.centerIn: parent; width: 15; height: 15; source: Quickshell.iconPath("user-trash", "user-trash"); sourceSize.width: 15; sourceSize.height: 15 }
                MouseArea { id: deleteMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.activated("delete") }
            }
        }
    }

    HoverHandler { id: cardHover; acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad }
    MouseArea {
        id: cardMouse
        anchors.fill: parent
        anchors.bottomMargin: 42
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: event => {
            if ((event.modifiers & Qt.ControlModifier) && root.item.kind === "url") root.activated("open");
            else { root.selectedItem(); root.activated("paste"); }
        }
    }
}
