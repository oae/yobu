import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    property color background: "#0b1014"
    property color surface: "#11191e"
    property color surfaceLow: "#0e1519"
    property color surfaceHigh: "#1c272d"
    property color text: "#dbe4e8"
    property color muted: "#9daeb5"
    property color outline: "#3b4b51"
    property color primary: "#a5c9d4"
    property color primaryText: "#07343d"
    property color secondary: "#b4cad0"
    property color tertiary: "#d4b8e8"
    property color error: "#ffb4ab"
    property bool transparent: true
    property real animationScale: 0.75
    readonly property int fast: Math.max(70, Math.round(130 * animationScale))
    readonly property int normal: Math.max(110, Math.round(210 * animationScale))

    function colour(value, fallback) {
        if (!value)
            return fallback;
        return value.startsWith("#") ? value : `#${value}`;
    }

    function loadScheme(data) {
        try {
            const scheme = JSON.parse(data);
            const c = scheme.colours ?? {};
            background = colour(c.background, background);
            surface = colour(c.surfaceContainer, surface);
            surfaceLow = colour(c.surfaceContainerLow, surfaceLow);
            surfaceHigh = colour(c.surfaceContainerHighest, surfaceHigh);
            text = colour(c.onSurface, text);
            muted = colour(c.onSurfaceVariant, muted);
            outline = colour(c.outlineVariant, outline);
            primary = colour(c.primary, primary);
            primaryText = colour(c.onPrimary, primaryText);
            secondary = colour(c.secondary, secondary);
            tertiary = colour(c.tertiary, tertiary);
            error = colour(c.error, error);
        } catch (error) {
            console.warn("Yobu: unable to parse Caelestia scheme");
        }
    }

    function loadShell(data) {
        try {
            const options = JSON.parse(data);
            transparent = options.appearance?.transparency?.enabled ?? true;
            animationScale = Number(options.appearance?.anim?.durations?.scale ?? 0.75);
        } catch (error) {
            console.warn("Yobu: unable to parse Caelestia appearance");
        }
    }

    FileView {
        path: `${Quickshell.env("XDG_STATE_HOME") || `${Quickshell.env("HOME")}/.local/state`}/caelestia/scheme.json`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.loadScheme(text())
    }

    FileView {
        path: `${Quickshell.env("XDG_CONFIG_HOME") || `${Quickshell.env("HOME")}/.config`}/caelestia/shell.json`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.loadShell(text())
    }
}

