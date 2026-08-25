import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

import "components"
import "services"

ShellRoot {
    id: root

    property bool overlayVisible: false
    property bool settingsVisible: false
    property string targetMonitor: ""

    function availableMonitor(name) {
        return Quickshell.screens.some(screen => screen.name === name);
    }

    function resolvedTargetMonitor() {
        const fallback = Quickshell.screens[0]?.name || "";
        if (!dataService.followFocusedMonitor)
            return availableMonitor(dataService.monitor) ? dataService.monitor : fallback;
        const focused = dataService.focusedMonitor || Hyprland.focusedMonitor?.name || "";
        return availableMonitor(focused) ? focused : fallback;
    }

    function updateTargetMonitor() {
        if (overlayVisible)
            targetMonitor = resolvedTargetMonitor();
    }

    function openShelf() {
        targetMonitor = resolvedTargetMonitor();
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

    function openSettings() {
        openShelf();
        settingsVisible = true;
    }

    Theme { id: themeService; themeSource: dataService.themeSource }
    YobuData {
        id: dataService
        active: root.overlayVisible
    }

    Connections {
        target: dataService
        function onFollowFocusedMonitorChanged() { root.updateTargetMonitor(); }
        function onMonitorChanged() { root.updateTargetMonitor(); }
        function onFocusedMonitorChanged() { root.updateTargetMonitor(); }
    }

    IpcHandler {
        target: "yobu"
        function openShelf(): void { root.openShelf(); }
        function toggleShelf(): void { root.toggleShelf(); }
        function hide(): void { root.hide(); }
        function openSettings(): void { root.openSettings(); }
        function refresh(): void { dataService.queryNow(); }
        function state(): string { return root.overlayVisible ? "open" : "closed"; }
        function debugState(): string {
            const window = windows.instances.find(instance => instance.overlayActive) || windows.instances[0];
            return `${root.targetMonitor}|clipboard|${Quickshell.screens.map(screen => screen.name).join(",")}|${window?.surfacePresented ?? false}|${window?.revealProgress ?? 0}|${window?.panelLoaded ?? false}|${window?.panelGeometry ?? "none"}|${dataService.items.length}`;
        }
    }

    Loader {
        active: root.settingsVisible
        sourceComponent: SettingsWindow {
            theme: themeService
            onPreviewChanged: config => dataService.applyUiConfig(config)
            onCloseRequested: {
                root.settingsVisible = false;
                dataService.reloadConfig();
            }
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
            keepOpen: root.settingsVisible
            targetMonitor: root.targetMonitor
            onOverlayActiveChanged: {
                if (overlayActive)
                    open();
            }
            onCloseRequested: {
                if (!root.settingsVisible)
                    root.hide();
            }
            onSettingsRequested: root.openSettings()
        }
    }
}
