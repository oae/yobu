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
    property bool followFocusedMonitor: true
    property string monitor: ""
    property bool directPaste: true
    property string themeSource: "auto"
    property var visionConfig: ({ enabled: true, ocr_enabled: true, object_detection_enabled: true, analyze_local_image_files: true, pause_while_yobu_visible: true })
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
    property var visionDetails: null
    property string visionDetailsItemId: ""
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

    function applyUiConfig(config) {
        if (!config)
            return;
        const candidateEdge = config.edge ?? "right";
        edge = ["left", "right", "top", "bottom"].includes(candidateEdge) ? candidateEdge : "right";
        followFocusedMonitor = config.followFocusedMonitor ?? config.follow_focused_monitor ?? true;
        monitor = String(config.monitor ?? "");
        directPaste = config.directPaste ?? config.direct_paste ?? true;
        themeSource = config.themeSource ?? config.theme_source ?? "auto";
        visionConfig = config.vision ?? visionConfig;
        const url = config.urlPreview ?? config.url_preview ?? {};
        urlPreviewEnabled = url.enabled ?? true;
        urlPreviewShowRawUrl = url.showRawUrl ?? url.show_raw_url ?? true;
        urlPreviewShowSiteBadge = url.showSiteBadge ?? url.show_site_badge ?? true;
        const provider = config.providers?.url_preview ?? {};
        urlPreviewNetworkEnabled = (provider.enabled ?? true) && (url.networkEnabled ?? provider.network ?? false);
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

    function requestVisionDetails(item) {
        if (!item || visionDetailsRequest.busy)
            return;
        visionDetailsItemId = String(item.id);
        if (!item.metadata?.vision) {
            visionItemCommand("reanalyze");
            return;
        }
        visionDetailsRequest.send({ method: "vision_details", params: { id: visionDetailsItemId } });
    }

    function visionItemCommand(action) {
        if (visionDetailsItemId === "" || visionItemRequest.busy)
            return;
        visionItemRequest.send({ method: "vision_command", params: { action, id: visionDetailsItemId } });
    }

    Component.onCompleted: reloadConfig()

    onQueryChanged: refresh()
    onActiveChanged: {
        if (active) {
            inactiveCleanup.stop();
            previewActive = true;
            queryNow();
            activityTimer.restart();
        } else {
            debounce.stop();
            retryTimer.stop();
            generation++;
            queryPending = false;
            inactiveCleanup.restart();
            activityTimer.stop();
            activityRequest.send({ method: "vision_activity", params: { active: false } });
        }
    }

    Timer {
        id: activityTimer
        interval: 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: activityRequest.send({ method: "vision_activity", params: { active: true } })
    }

    DaemonRequest { id: activityRequest }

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

    DaemonRequest {
        id: visionDetailsRequest
        onCompleted: (ok, data, message) => {
            if (ok)
                root.visionDetails = data;
            else
                root.warning = message;
        }
    }

    DaemonRequest {
        id: visionItemRequest
        onCompleted: (ok, data, message) => {
            if (!ok)
                root.warning = message;
            root.visionDetails = null;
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
                    root.applyUiConfig(config);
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
