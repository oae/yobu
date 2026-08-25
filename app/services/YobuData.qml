import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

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
    property bool previewActive: false
    property bool queryPending: false
    property int queryGeneration: 0
    property int queryRetryCount: 0
    readonly property alias previewBroker: previews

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
        retryTimer.stop();
        queryRetryCount = 0;
        generation++;
        queryPending = true;
        loading = true;
        dispatchQuery();
    }

    function dispatchQuery() {
        if (!active || !queryPending || queryRequest.busy)
            return;
        queryPending = false;
        queryGeneration = generation;
        if (!queryRequest.send({ method: "query", params: { query, limit: 100 } })) {
            loading = false;
            warning = "Unable to connect to the Yobu daemon";
        }
    }

    function activate(item, action, value) {
        if (!item || actionRequest.busy)
            return;
        actionRequest.send({
            method: "action",
            params: {
                id: String(item.id),
                action,
                value: value !== undefined && value !== "" ? value : null
            }
        });
    }

    Component.onCompleted: reloadConfig()

    onQueryChanged: refresh()
    onActiveChanged: {
        if (active) {
            inactiveCleanup.stop();
            previewActive = true;
            queryNow();
        } else {
            debounce.stop();
            retryTimer.stop();
            generation++;
            queryPending = false;
            inactiveCleanup.restart();
        }
    }

    Timer {
        id: debounce
        interval: 38
        onTriggered: root.queryNow()
    }

    DaemonRequest {
        id: queryRequest
        onCompleted: (ok, data, message) => {
            if (root.queryGeneration === root.generation) {
                if (ok) {
                    root.loading = false;
                    root.queryRetryCount = 0;
                    root.items = data?.items ?? [];
                    root.memoryOnly = data?.memoryOnly ?? false;
                    root.warning = data?.warning ?? "";
                } else if (root.active && root.queryRetryCount < 3) {
                    root.queryRetryCount++;
                    root.queryPending = true;
                    retryTimer.interval = 60 * Math.pow(2, root.queryRetryCount - 1);
                    retryTimer.restart();
                } else {
                    root.loading = false;
                    root.warning = message;
                }
            }
            root.dispatchQuery();
        }
    }

    Timer {
        id: retryTimer
        interval: 60
        onTriggered: root.dispatchQuery()
    }

    PreviewBroker {
        id: previews
        active: root.previewActive
        urlPreviewEnabled: root.urlPreviewEnabled
        urlNetworkEnabled: root.urlPreviewNetworkEnabled
    }

    DaemonRequest {
        id: actionRequest
        onCompleted: (ok, data, message) => {
            root.actionFinished(ok);
            if (!ok)
                root.warning = message;
            if (root.active)
                root.queryNow();
        }
    }

    Timer {
        id: inactiveCleanup
        interval: 450
        onTriggered: {
            root.previewActive = false;
            root.items = [];
            root.loading = false;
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

    FileView {
        path: `${Quickshell.env("XDG_RUNTIME_DIR")}/yobu/preview-session`
        watchChanges: true
        onFileChanged: {
            reload();
            previews.reset();
        }
    }
}
