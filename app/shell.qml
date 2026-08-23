import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

import "components"
import "services"

ShellRoot {
    id: root

    property bool overlayVisible: false
    property string targetMonitor: ""
    property string provider: "clipboard"

    function show(providerName) {
        provider = providerName || "clipboard";
        targetMonitor = dataService.focusedMonitor || Hyprland.focusedMonitor?.name || Quickshell.screens[0]?.name || "";
        overlayVisible = true;
    }

    function hide() {
        overlayVisible = false;
    }

    function toggle(providerName) {
        if (overlayVisible)
            hide();
        else
            show(providerName);
    }

    Theme { id: themeService }
    YobuData {
        id: dataService
        active: root.overlayVisible
    }

    IpcHandler {
        target: "yobu"
        function showClipboard(): void { root.show("clipboard"); }
        function showAll(): void { root.show("all"); }
        function showApplications(): void { root.show("applications"); }
        function toggleClipboard(): void { root.toggle("clipboard"); }
        function toggleAll(): void { root.toggle("all"); }
        function toggleApplications(): void { root.toggle("applications"); }
        function hide(): void { root.hide(); }
        function refresh(): void { dataService.queryNow(); }
        function state(): string { return root.overlayVisible ? "open" : "closed"; }
        function debugState(): string { return `${root.targetMonitor}|${dataService.provider}|${Quickshell.screens.map(screen => screen.name).join(",")}`; }
    }

    Variants {
        model: Quickshell.screens
        YobuWindow {
            required property var modelData
            screen: modelData
            theme: themeService
            yobuData: dataService
            overlayVisible: root.overlayVisible
            targetMonitor: root.targetMonitor
            requestedProvider: root.provider
            onOverlayActiveChanged: {
                if (overlayActive)
                    open(root.provider);
            }
            onCloseRequested: root.hide()
        }
    }
}
