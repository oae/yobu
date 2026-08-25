import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    property bool active: false
    property bool urlPreviewEnabled: true
    property bool urlNetworkEnabled: false
    property var results: ({})
    property int revision: 0
    property int epoch: 0
    property var queue: []
    property var references: ({})
    property var order: []
    property var slotKeys: ["", ""]
    property string remoteKey: ""
    readonly property int maximumEntries: 32

    function keyFor(item) {
        return item ? `${item.kind}:${item.id}` : "";
    }

    function result(key) {
        const currentRevision = revision;
        return key && results[key] ? results[key] : null;
    }

    function retain(item) {
        const key = keyFor(item);
        if (!active || key === "")
            return "";
        const nextReferences = Object.assign({}, references);
        nextReferences[key] = (nextReferences[key] || 0) + 1;
        references = nextReferences;
        if (!results[key] && !isQueued(key) && !slotKeys.includes(key) && remoteKey !== key) {
            queue = queue.concat([{ key, item }]);
            pump();
        }
        return key;
    }

    function release(key) {
        if (!key || !references[key])
            return;
        const nextReferences = Object.assign({}, references);
        if (nextReferences[key] <= 1)
            delete nextReferences[key];
        else
            nextReferences[key]--;
        references = nextReferences;
        if (!references[key])
            queue = queue.filter(entry => entry.key !== key);
        trim();
    }

    function isQueued(key) {
        return queue.some(entry => entry.key === key);
    }

    function isLocal(item) {
        return item.kind === "image" || item.kind === "file";
    }

    function localRequest(item) {
        return item.kind === "image"
            ? { method: "thumbnail", params: { id: String(item.id) } }
            : { method: "file_preview", params: { id: String(item.id) } };
    }

    function pump() {
        if (!active)
            return;
        for (let slot = 0; slot < 2; slot++) {
            if (slotKeys[slot] !== "")
                continue;
            const index = queue.findIndex(entry => isLocal(entry.item));
            if (index < 0)
                break;
            const entry = queue[index];
            queue = queue.slice(0, index).concat(queue.slice(index + 1));
            slotKeys[slot] = entry.key;
            const client = slot === 0 ? localRequest0 : localRequest1;
            if (!client.send(localRequest(entry.item)))
                finishLocal(slot, false, null);
        }
        if (remoteKey === "" && !remoteProcess.running) {
            const index = queue.findIndex(entry => entry.item.kind === "url");
            if (index >= 0) {
                const entry = queue[index];
                queue = queue.slice(0, index).concat(queue.slice(index + 1));
                if (!urlPreviewEnabled || !urlNetworkEnabled) {
                    store(entry.key, {});
                    pump();
                } else {
                    remoteKey = entry.key;
                    remoteProcess.command = ["yobu", "url-preview", String(entry.item.id)];
                    remoteProcess.running = true;
                }
            }
        }
    }

    function finishLocal(slot, ok, data) {
        const key = slotKeys[slot];
        slotKeys[slot] = "";
        if (key !== "")
            store(key, ok && data ? data : {});
        pump();
    }

    function finishRemote(data) {
        const key = remoteKey;
        remoteKey = "";
        if (key !== "")
            store(key, data || {});
        pump();
    }

    function store(key, data) {
        const nextResults = Object.assign({}, results);
        nextResults[key] = data;
        results = nextResults;
        order = order.filter(entry => entry !== key).concat([key]);
        revision++;
        trim();
    }

    function trim() {
        let nextOrder = order.slice();
        const nextResults = Object.assign({}, results);
        let changed = false;
        while (nextOrder.length > maximumEntries) {
            const removable = nextOrder.findIndex(key => !references[key] && !slotKeys.includes(key) && remoteKey !== key);
            if (removable < 0)
                break;
            const key = nextOrder[removable];
            nextOrder.splice(removable, 1);
            delete nextResults[key];
            changed = true;
        }
        if (changed) {
            order = nextOrder;
            results = nextResults;
            revision++;
        }
    }

    function reset() {
        localRequest0.abort();
        localRequest1.abort();
        if (remoteProcess.running)
            remoteProcess.running = false;
        queue = [];
        references = ({});
        results = ({});
        order = [];
        slotKeys = ["", ""];
        remoteKey = "";
        epoch++;
        revision++;
    }

    onActiveChanged: {
        if (!active)
            reset();
        else
            pump();
    }

    DaemonRequest {
        id: localRequest0
        onCompleted: (ok, data, message) => root.finishLocal(0, ok, data)
    }

    DaemonRequest {
        id: localRequest1
        onCompleted: (ok, data, message) => root.finishLocal(1, ok, data)
    }

    Process {
        id: remoteProcess
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.finishRemote(JSON.parse(text));
                } catch (error) {
                    root.finishRemote({});
                }
            }
        }
        onExited: exitCode => {
            if (exitCode !== 0 && root.remoteKey !== "")
                root.finishRemote({});
        }
    }
}
