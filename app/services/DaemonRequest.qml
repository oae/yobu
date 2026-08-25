import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    property bool busy: false
    property bool requestWritten: false
    property string payload: ""
    readonly property string runtimeDirectory: Quickshell.env("XDG_RUNTIME_DIR")
    readonly property string path: runtimeDirectory ? `${runtimeDirectory}/yobu/control.sock` : ""

    signal completed(bool ok, var data, string message)

    function send(request) {
        if (busy || path === "")
            return false;
        payload = JSON.stringify(request);
        requestWritten = false;
        busy = true;
        timeout.restart();
        socket.connected = true;
        return true;
    }

    function finish(ok, data, message) {
        if (!busy)
            return;
        timeout.stop();
        busy = false;
        requestWritten = false;
        payload = "";
        socket.connected = false;
        completed(ok, data, message || "");
    }

    function abort() {
        if (!busy)
            return;
        timeout.stop();
        busy = false;
        requestWritten = false;
        payload = "";
        socket.connected = false;
    }

    Socket {
        id: socket
        path: root.path

        onConnectionStateChanged: {
            if (connected && root.busy && !root.requestWritten) {
                root.requestWritten = true;
                write(`${root.payload}\n`);
                flush();
            } else if (!connected && root.busy && root.requestWritten) {
                root.finish(false, null, "Yobu daemon disconnected");
            }
        }

        onError: root.finish(false, null, "Unable to connect to the Yobu daemon")

        parser: SplitParser {
            splitMarker: "\n"
            onRead: data => {
                try {
                    const response = JSON.parse(data);
                    root.finish(response.ok === true, response.data ?? null, response.error ?? "Request failed");
                } catch (error) {
                    root.finish(false, null, "Invalid response from the Yobu daemon");
                }
            }
        }
    }

    Timer {
        id: timeout
        interval: 3000
        onTriggered: root.finish(false, null, "Yobu daemon request timed out")
    }
}
