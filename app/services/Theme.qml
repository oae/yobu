import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    property string themeSource: "auto"

    property color background: "#0b1014"
    property color surface: "#11191e"
    property color surfaceLowest: "#080c0f"
    property color surfaceLow: "#0e1519"
    property color surfaceHigh: "#1c272d"
    property color text: "#dbe4e8"
    property color muted: "#9daeb5"
    property color outline: "#3b4b51"
    property color primary: "#a5c9d4"
    property color primaryText: "#07343d"
    property color primaryContainer: "#294a52"
    property color primaryContainerText: "#c1e8f2"
    property color secondaryContainer: "#354a50"
    property color secondary: "#b4cad0"
    property color tertiary: "#d4b8e8"
    property color error: "#ffb4ab"
    property bool transparent: true
    property real animationScale: 0.75
    readonly property int fast: Math.max(70, Math.round(130 * animationScale))
    readonly property int normal: Math.max(110, Math.round(210 * animationScale))

    function resetBuiltin() {
        background = "#0b1014";
        surface = "#11191e";
        surfaceLowest = "#080c0f";
        surfaceLow = "#0e1519";
        surfaceHigh = "#1c272d";
        text = "#dbe4e8";
        muted = "#9daeb5";
        outline = "#3b4b51";
        primary = "#a5c9d4";
        primaryText = "#07343d";
        primaryContainer = "#294a52";
        primaryContainerText = "#c1e8f2";
        secondaryContainer = "#354a50";
        secondary = "#b4cad0";
        tertiary = "#d4b8e8";
        error = "#ffb4ab";
        transparent = true;
        animationScale = 0.75;
    }

    onThemeSourceChanged: {
        if (themeSource === "builtin")
            resetBuiltin();
    }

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
            surfaceLowest = colour(c.surfaceContainerLowest, surfaceLowest);
            surfaceLow = colour(c.surfaceContainerLow, surfaceLow);
            surfaceHigh = colour(c.surfaceContainerHighest, surfaceHigh);
            text = colour(c.onSurface, text);
            muted = colour(c.onSurfaceVariant, muted);
            outline = colour(c.outlineVariant, outline);
            primary = colour(c.primary, primary);
            primaryText = colour(c.onPrimary, primaryText);
            primaryContainer = colour(c.primaryContainer, primaryContainer);
            primaryContainerText = colour(c.onPrimaryContainer, primaryContainerText);
            secondaryContainer = colour(c.secondaryContainer, secondaryContainer);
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
        path: root.themeSource === "builtin" ? "" : `${Quickshell.env("XDG_STATE_HOME") || `${Quickshell.env("HOME")}/.local/state`}/caelestia/scheme.json`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.loadScheme(text())
    }

    FileView {
        path: root.themeSource === "builtin" ? "" : `${Quickshell.env("XDG_CONFIG_HOME") || `${Quickshell.env("HOME")}/.config`}/caelestia/shell.json`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.loadShell(text())
    }
}
