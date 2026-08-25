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

    function openShelf() {
        targetMonitor = dataService.focusedMonitor || Hyprland.focusedMonitor?.name || Quickshell.screens[0]?.name || "";
        overlayVisible = true;
    }

    function hide() {
        overlayVisible = false;
    }

    function toggleShelf() {
        if (overlayVisible)
            hide();
        else
            openShelf();
    }

    Theme { id: themeService }
    YobuData {
        id: dataService
        active: root.overlayVisible
    }

    IpcHandler {
        target: "yobu"
        function openShelf(): void { root.openShelf(); }
        function toggleShelf(): void { root.toggleShelf(); }
        function hide(): void { root.hide(); }
        function refresh(): void { dataService.queryNow(); }
        function state(): string { return root.overlayVisible ? "open" : "closed"; }
        function debugState(): string {
            const window = windows.instances.find(instance => instance.overlayActive) || windows.instances[0];
            return `${root.targetMonitor}|clipboard|${Quickshell.screens.map(screen => screen.name).join(",")}|${window?.surfacePresented ?? false}|${window?.revealProgress ?? 0}|${window?.panelLoaded ?? false}|${window?.panelGeometry ?? "none"}|${dataService.items.length}`;
        }
    }

    Variants {
        id: windows
        model: Quickshell.screens
        YobuWindow {
            required property var modelData
            screen: modelData
            theme: themeService
            yobuData: dataService
            overlayVisible: root.overlayVisible
            targetMonitor: root.targetMonitor
            onOverlayActiveChanged: {
                if (overlayActive)
                    open();
            }
            onCloseRequested: root.hide()
        }
    }
}
