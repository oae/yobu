import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    property string provider: "clipboard"
    property string query: ""
    property list<var> items: []
    property bool loading: false
    property bool memoryOnly: false
    property string warning: ""
    property string edge: "right"
    property bool directPaste: true
    property bool urlPreviewEnabled: true
    property bool urlPreviewShowRawUrl: true
    property bool urlPreviewShowSiteBadge: true
    property bool urlPreviewNetworkEnabled: false
    property string focusedMonitor: ""
    property int generation: 0
    property bool active: false

    signal actionFinished(bool ok)

    function refresh() {
        debounce.restart();
    }

    function reloadConfig() {
        if (configProcess.running)
            configProcess.running = false;
        configProcess.running = true;
    }

    function queryNow() {
        if (queryProcess.running)
            queryProcess.running = false;
        generation++;
        queryProcess.command = ["yobu", "query", "--provider", provider, "--query", query, "--limit", "100"];
        loading = true;
        queryProcess.running = true;
    }

    function activate(item, action, value) {
        if (!item || actionProcess.running)
            return;
        actionProcess.command = ["yobu", "action", item.provider, item.id, action];
        if (value !== undefined && value !== "")
            actionProcess.command = actionProcess.command.concat(["--value", value]);
        actionProcess.running = true;
    }

    function apply(payload) {
        try {
            const data = JSON.parse(payload);
            items = data.items ?? [];
            memoryOnly = data.memoryOnly ?? false;
            warning = data.warning ?? "";
        } catch (error) {
            console.warn("Yobu: invalid query response");
        }
    }

    Component.onCompleted: {
        reloadConfig();
        queryNow();
    }

    onProviderChanged: queryNow()
    onQueryChanged: refresh()

    Timer {
        id: debounce
        interval: 38
        onTriggered: root.queryNow()
    }

    Process {
        id: queryProcess
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                root.apply(text);
            }
        }
        onExited: root.loading = false
    }

    Process {
        id: actionProcess
        stdout: StdioCollector {}
        onExited: exitCode => {
            root.actionFinished(exitCode === 0);
            root.queryNow();
        }
    }

    Process {
        id: configProcess
        command: ["yobu", "ui-config"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const config = JSON.parse(text);
                    root.edge = ["left", "right", "top", "bottom"].includes(config.edge) ? config.edge : "right";
                    root.directPaste = config.directPaste ?? true;
                    root.urlPreviewEnabled = config.urlPreview?.enabled ?? true;
                    root.urlPreviewShowRawUrl = config.urlPreview?.showRawUrl ?? true;
                    root.urlPreviewShowSiteBadge = config.urlPreview?.showSiteBadge ?? true;
                    root.urlPreviewNetworkEnabled = config.urlPreview?.networkEnabled ?? false;
                } catch (error) {
                    console.warn("Yobu: invalid UI config");
                }
            }
        }
    }

    FileView {
        path: `${Quickshell.env("XDG_CONFIG_HOME") || `${Quickshell.env("HOME")}/.config`}/yobu/config.toml`
        watchChanges: true
        onFileChanged: {
            reload();
            root.reloadConfig();
        }
    }

    FileView {
        path: `${Quickshell.env("XDG_RUNTIME_DIR")}/yobu/previous-monitor`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.focusedMonitor = text().trim()
    }

    FileView {
        path: `${Quickshell.env("XDG_RUNTIME_DIR")}/yobu/generation`
        watchChanges: true
        onFileChanged: {
            reload();
            if (root.active)
                root.refresh();
        }
    }
}
