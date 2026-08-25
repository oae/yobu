import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import "../services/CodeLanguage.js" as CodeLanguage

Rectangle {
    id: root

    required property var theme
    required property var item
    property bool current: false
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
    readonly property color headerColour: blendColours(theme.surfaceHigh, accent, item.kind === "color" ? 0.30 : 0.16, 0.92)
    readonly property color bodyBase: item.kind === "color" ? item.title : theme.surface
    readonly property color bodyColour: Qt.rgba(bodyBase.r, bodyBase.g, bodyBase.b, item.kind === "color" ? 0.82 : 0.80)
    readonly property color bodyText: contrastText(bodyColour)
    readonly property string sourceIcon: item.source ? Quickshell.iconPath(item.source.icon, "application-x-executable") : Quickshell.iconPath(item.icon, "edit-paste")
    readonly property bool actionsVisible: current || cardHover.hovered
    readonly property string codePreview: item.kind === "code" ? String(item.preview || "") : ""
    readonly property string codeLanguageId: item.kind === "code" ? String(item.metadata?.language || CodeLanguage.detect(codePreview)) : ""
    readonly property string codeLanguage: item.kind === "code" ? CodeLanguage.display(codeLanguageId) : ""
    readonly property string highlightedCode: item.kind === "code" ? highlightCode(codePreview, codeLanguageId) : ""

    signal selectedItem
    signal activated(string action)

    function shiftedColour(offset) {
        const hue = (theme.primary.hslHue + offset) % 1.0;
        return Qt.hsla(hue, Math.max(0.48, theme.primary.hslSaturation), 0.66, 1);
    }

    function blendColours(base, tint, amount, alpha) {
        return Qt.rgba(
            base.r * (1 - amount) + tint.r * amount,
            base.g * (1 - amount) + tint.g * amount,
            base.b * (1 - amount) + tint.b * amount,
            alpha
        );
    }

    function escapeStyled(value) {
        return String(value)
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/\n/g, "<br>");
    }

    function highlightedSpan(value, colour) {
        return `<font color="${String(colour)}">${escapeStyled(value)}</font>`;
    }

    function identifierStart(character) {
        if (!character)
            return false;
        const code = character.charCodeAt(0);
        return character === "_" || character === "$" || (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
    }

    function identifierPart(character) {
        if (identifierStart(character))
            return true;
        const code = character ? character.charCodeAt(0) : 0;
        return code >= 48 && code <= 57;
    }

    function languageKeywords(language) {
        const common = "as async await break case catch class const continue defer do else enum export extends for from function if import in interface let package return static struct switch throw try type var while yield";
        const specific = ({
            rust: "crate dyn fn impl match mod move mut pub ref self Self trait unsafe use where",
            go: "chan defer fallthrough func go goto map range select",
            python: "and assert def del elif except finally global is lambda nonlocal not or pass raise with",
            shell: "case done elif esac export fi function in local readonly then",
            powershell: "begin class data do dynamicparam elseif end filter foreach function in param process return switch trap until using while workflow",
            javascript: "delete instanceof new super this typeof void with",
            typescript: "abstract any boolean declare keyof namespace never number private protected public readonly string unknown",
            sql: "alter create delete distinct drop from group having insert into join limit order select table union update values where",
            c: "auto char double extern float inline int long register restrict short signed sizeof typedef union unsigned void volatile",
            cpp: "alignas constexpr namespace noexcept nullptr operator private protected public template typename virtual",
            csharp: "base bool byte decimal delegate event explicit foreach get internal lock object out override params partial set string",
            java: "abstract boolean byte final instanceof native private protected public strictfp synchronized throws transient void volatile",
            kotlin: "actual companion data expect fun infix internal object open operator sealed suspend val when",
            swift: "associatedtype convenience deinit extension fileprivate func guard inout protocol subscript var",
            dart: "abstract covariant deferred extension external factory get library mixin operator part required set typedef",
            lua: "and do elseif end false function local nil not or repeat then true until",
            php: "echo elseif endforeach extends implements include namespace require use",
            solidity: "address contract event external indexed mapping memory modifier payable storage uint",
            zig: "align allowzero anyframe anytype comptime error defer enum fn noalias nosuspend opaque packed pub resume suspend test unreachable",
            json: "false null true",
            jsonl: "false null true"
        })[language] || "";
        const result = {};
        `${common} ${specific}`.split(/\s+/).forEach(word => { if (word) result[word] = 1; });
        return result;
    }

    function highlightCode(value, language) {
        const code = String(value || "").slice(0, 1200);
        const keywords = languageKeywords(language);
        const constants = ({ "false": 1, "nil": 1, "None": 1, "null": 1, "true": 1, "undefined": 1 });
        const hashComments = ["python", "ruby", "shell", "powershell", "yaml", "toml"].includes(language);
        const dashComments = ["lua", "sql"].includes(language);
        const markup = ["html", "xml", "svg", "vue"].includes(language);
        const cComments = !hashComments && !dashComments && !markup;
        let output = "";
        let index = 0;
        while (index < code.length) {
            const character = code[index];
            const next = code[index + 1] || "";
            if (markup && code.slice(index, index + 4) === "<!--") {
                const end = code.indexOf("-->", index + 4);
                const stop = end < 0 ? code.length : end + 3;
                output += highlightedSpan(code.slice(index, stop), root.theme.muted);
                index = stop;
            } else if (markup && character === "<") {
                const end = code.indexOf(">", index + 1);
                const stop = end < 0 ? code.length : end + 1;
                output += highlightedSpan(code.slice(index, stop), root.theme.primary);
                index = stop;
            } else if (cComments && character === "/" && next === "/") {
                const end = code.indexOf("\n", index);
                const stop = end < 0 ? code.length : end;
                output += highlightedSpan(code.slice(index, stop), root.theme.muted);
                index = stop;
            } else if ((cComments || language === "css" || language === "scss") && character === "/" && next === "*") {
                const end = code.indexOf("*/", index + 2);
                const stop = end < 0 ? code.length : end + 2;
                output += highlightedSpan(code.slice(index, stop), root.theme.muted);
                index = stop;
            } else if (hashComments && character === "#" && next !== "[") {
                const end = code.indexOf("\n", index);
                const stop = end < 0 ? code.length : end;
                output += highlightedSpan(code.slice(index, stop), root.theme.muted);
                index = stop;
            } else if (dashComments && character === "-" && next === "-") {
                const end = code.indexOf("\n", index);
                const stop = end < 0 ? code.length : end;
                output += highlightedSpan(code.slice(index, stop), root.theme.muted);
                index = stop;
            } else if (character === "\"" || character === "'" || character === "`") {
                const quote = character;
                let stop = index + 1;
                while (stop < code.length) {
                    if (code[stop] === "\\") {
                        stop += 2;
                        continue;
                    }
                    if (code[stop++] === quote)
                        break;
                }
                const after = code.slice(stop).match(/^\s*:/);
                const colour = ["json", "jsonl"].includes(language) && after ? root.theme.primary : root.theme.secondary;
                output += highlightedSpan(code.slice(index, stop), colour);
                index = stop;
            } else if (character >= "0" && character <= "9") {
                let stop = index + 1;
                while (stop < code.length && /[0-9A-Fa-f_xX.]/.test(code[stop]))
                    stop++;
                output += highlightedSpan(code.slice(index, stop), root.theme.tertiary);
                index = stop;
            } else if (identifierStart(character)) {
                let stop = index + 1;
                while (stop < code.length && identifierPart(code[stop]))
                    stop++;
                const token = code.slice(index, stop);
                const cssProperty = ["css", "scss"].includes(language) && /^\s*:/.test(code.slice(stop));
                if (keywords[token] || (language === "sql" && keywords[token.toLowerCase()]) || cssProperty)
                    output += highlightedSpan(token, root.theme.primary);
                else if (constants[token])
                    output += highlightedSpan(token, root.theme.tertiary);
                else
                    output += escapeStyled(token);
                index = stop;
            } else {
                output += escapeStyled(character);
                index++;
            }
        }
        return output;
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
        if (item.kind === "code")
            return Qt.resolvedUrl(`../assets/languages/${CodeLanguage.icon(codeLanguageId)}.svg`);
        const names = ({
            text: "text",
            html: "rich-text",
            image: "image",
            url: "link",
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

    radius: cardMouse.pressed ? 20 : 28
    color: Qt.rgba(theme.surface.r, theme.surface.g, theme.surface.b, 0.84)
    border.width: 0
    clip: true

    Behavior on color { ColorAnimation { duration: root.theme.fast } }
    Behavior on radius { NumberAnimation { duration: root.theme.fast; easing.type: Easing.OutCubic } }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 0
        spacing: 0

        ClippingRectangle {
            Layout.fillWidth: true
            implicitHeight: 46
            color: root.headerColour
            topLeftRadius: root.radius
            topRightRadius: root.radius
            bottomLeftRadius: 0
            bottomRightRadius: 0

            Behavior on color { ColorAnimation { duration: root.theme.fast } }

            Item {
                anchors.fill: parent

                Rectangle {
                    anchors.left: parent.left
                    anchors.leftMargin: 11
                    anchors.verticalCenter: parent.verticalCenter
                    width: 30
                    height: 30
                    radius: 15
                    color: Qt.alpha(root.theme.text, 0.10)
                    border.width: 0

                    Image {
                        anchors.centerIn: parent
                        width: 17
                        height: 17
                        source: root.kindIconSource()
                        sourceSize.width: 17
                        sourceSize.height: 17
                        fillMode: Image.PreserveAspectFit
                    }
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 50
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.item.kind === "code" ? `${root.relativeTime(root.item.createdAt)} · ${root.codeLanguage}` : root.relativeTime(root.item.createdAt)
                    color: root.theme.muted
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

            Behavior on color { ColorAnimation { duration: root.theme.fast } }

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
                    text: root.item.kind === "code" ? root.highlightedCode : root.item.preview
                    textFormat: root.item.kind === "code" ? Text.StyledText : Text.PlainText
                    color: root.theme.text
                    font.pixelSize: root.item.kind === "code" ? 12 : 14
                    font.family: root.item.kind === "code" ? "monospace" : "sans-serif"
                    lineHeight: root.item.kind === "code" ? 1.14 : 1.0
                    lineHeightMode: Text.ProportionalHeight
                    maximumLineCount: root.item.kind === "code" ? 16 : 10
                    wrapMode: Text.WrapAnywhere
                    elide: Text.ElideRight
                }

                Item { Layout.fillHeight: root.item.kind === "color" || root.item.kind === "emoji" || (root.item.kind === "file" && root.fileEntries().length === 1 && root.filePreviewKind !== "text" && root.filePreviewKind !== "image") || (root.item.kind === "url" && root.remoteUrlImage === "") }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 44
            color: Qt.rgba(root.theme.surfaceHigh.r, root.theme.surfaceHigh.g, root.theme.surfaceHigh.b, 0.76)
            topLeftRadius: 0
            topRightRadius: 0
            bottomLeftRadius: root.radius
            bottomRightRadius: root.radius

            Behavior on color { ColorAnimation { duration: root.theme.fast } }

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
                    radius: 15
                    visible: root.actionsVisible
                    color: copyMouse.containsMouse ? Qt.alpha(root.theme.text, 0.10) : "transparent"
                    Image { anchors.centerIn: parent; width: 15; height: 15; source: Quickshell.iconPath("edit-copy", "edit-copy"); sourceSize.width: 15; sourceSize.height: 15 }
                    MouseArea { id: copyMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.activated("copy") }
                }

                Rectangle {
                    width: 30
                    height: 30
                    radius: 15
                    visible: root.item.kind === "url" && root.actionsVisible
                    color: openMouse.containsMouse ? Qt.alpha(root.theme.text, 0.10) : "transparent"
                    Image { anchors.centerIn: parent; width: 15; height: 15; source: Quickshell.iconPath("internet-web-browser", "internet-web-browser"); sourceSize.width: 15; sourceSize.height: 15 }
                    MouseArea { id: openMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.activated("open") }
                }

                Rectangle {
                    width: 30
                    height: 30
                    radius: 15
                    visible: root.actionsVisible
                    color: favoriteMouse.containsMouse ? Qt.alpha(root.theme.text, 0.10) : "transparent"
                    Image { anchors.centerIn: parent; width: 15; height: 15; source: Quickshell.iconPath(root.item.favorite ? "starred" : "non-starred", "starred"); sourceSize.width: 15; sourceSize.height: 15 }
                    MouseArea { id: favoriteMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.activated(root.item.favorite ? "unfavorite" : "favorite") }
                }

                Rectangle {
                    width: 30
                    height: 30
                    radius: 15
                    visible: root.actionsVisible
                    color: deleteMouse.containsMouse ? Qt.alpha(root.theme.error, 0.20) : "transparent"
                    Image { anchors.centerIn: parent; width: 15; height: 15; source: Quickshell.iconPath("user-trash", "user-trash"); sourceSize.width: 15; sourceSize.height: 15 }
                    MouseArea { id: deleteMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.activated("delete") }
                }

            }
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: root.current ? Qt.alpha(root.theme.primary, 0.14) : Qt.alpha(root.theme.text, cardHover.hovered ? 0.08 : 0)
        border.width: 0
        visible: root.current || cardHover.hovered
        z: 20

        Behavior on color { ColorAnimation { duration: root.theme.fast } }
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
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: event => {
            if ((event.modifiers & Qt.ControlModifier) && root.item.kind === "url")
                root.activated("open");
            else {
                root.selectedItem();
                root.activated("paste");
            }
        }
    }
}
