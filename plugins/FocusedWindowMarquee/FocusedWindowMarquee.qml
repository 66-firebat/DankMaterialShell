import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modules.Plugins

/*
  FocusedWindowMarquee
  ====================

  A drop-in replacement for the built-in DMS `focusedWindow` widget, implemented
  as a first-class bar *plugin*. It mirrors the built-in widget's configuration
  surface and rendering behavior, and adds two features the built-in cannot do:

    1. Marquee scrolling  —  long titles scroll horizontally instead of being
                             elided (or the text is simply clipped).
    2. Character limit    —  truncate the title/app name to a fixed number of
                             characters (with an optional ellipsis).

  The built-in widget maps to `quickshell/Modules/DankBar/Widgets/FocusedApp.qml`
  (registered as `focusedWindowComponent`). This plugin reproduces its window
  tracking (Hyprland, Niri, wlroots tiling) via the same Quickshell singletons
  that the built-in uses (`ToplevelManager`, `CompositorService`, `NiriService`,
  `Hyprland`), and the same app-name/icon resolution (`Paths`, `DesktopEntries`).

  Settings (see FocusedWindowMarqueeSettings.qml):
    compactMode           — equivalent of the built-in `focusedWindowCompactMode`
    showIcon              — equivalent of the built-in `focusedWindowShowIcon`
    maxWidth              — hard cap on the pill content width (px)
    marqueeEnabled        — NEW: scroll long text when enabled
    marqueeSpeed          — NEW: scroll speed (px/s)
    marqueePause          — NEW: pause at the start/end of the loop (ms)
    marqueeGap            — NEW: gap between repeats (px)
    charLimit             — NEW: truncate text to N chars (0 = no limit)
    ellipsis              — NEW: append "…" when truncating

  Note: the built-in `focusedWindowSize` setting is a "compact/extended" scalar
  in the settings UI; that behavior is captured here by `compactMode` plus the
  explicit `charLimit`/`maxWidth` controls.

  IMPORTANT: This plugin uses Quickshell's public singletons directly. There is
  no plugin bridge for `ToplevelManager`/`DesktopEntries` — they are C++ singletons
  exported from `import Quickshell` / `import Quickshell.Wayland` and are available
  in any QML in the shell's engine (including plugins).
*/

PluginComponent {
    id: root

    // NOTE: `axis`, `section`, `parentScreen`, `widgetThickness`, `barThickness`,
    // `barConfig`, `pluginId`, and `pluginService` are all injected by the
    // plugin host (declared on PluginComponent itself). Do NOT redeclare them
    // here or the injected values will be clobbered.

    // PluginComponent exposes `isVertical` (alias for axis?.isVertical).
    readonly property bool isVerticalOrientation: root.isVertical

    // ── Settings (reactive via pluginData) ───────────────────────────────────
    property bool compactMode: pluginData.compactMode !== undefined
                               ? pluginData.compactMode
                               : false

    property bool showIcon: pluginData.showIcon !== undefined
                            ? pluginData.showIcon
                            : false

    property int maxWidth: pluginData.maxWidth !== undefined
                           ? pluginData.maxWidth
                           : 280

    property bool marqueeEnabled: pluginData.marqueeEnabled !== undefined
                                  ? pluginData.marqueeEnabled
                                  : false

    property int marqueeSpeed: pluginData.marqueeSpeed !== undefined
                               ? pluginData.marqueeSpeed
                               : 40

    property int marqueePause: pluginData.marqueePause !== undefined
                               ? pluginData.marqueePause
                               : 1000

    property int marqueeGap: pluginData.marqueeGap !== undefined
                             ? pluginData.marqueeGap
                             : 40

    property int charLimit: pluginData.charLimit !== undefined
                            ? pluginData.charLimit
                            : 0

    property bool ellipsis: pluginData.ellipsis !== undefined
                            ? pluginData.ellipsis
                            : true

    // Font size in px. 0 = auto (use Theme.barTextSize like the built-in).
    property int fontSize: pluginData.fontSize !== undefined
                          ? pluginData.fontSize
                          : 0

    // Font family. Empty = use Theme.fontFamily.
    property string fontFamily: pluginData.fontFamily !== undefined
                                ? pluginData.fontFamily
                                : ""

    // Effective pixel size for the title string.
    readonly property int effectiveFontSize: {
        if (fontSize > 0)
            return fontSize;
        return Theme.barTextSize(barThickness, barConfig?.fontScale, barConfig?.maximizeWidgetText);
    }

    // Effective font family (falls back to Theme.fontFamily).
    readonly property string effectiveFontFamily: {
        if (fontFamily && fontFamily.length > 0)
            return fontFamily;
        return Theme.fontFamily;
    }

    // Max width of the title region before marquee/clipping applies. Driven
    // purely by the user's `maxWidth` setting so a longer title can be shown by
    // raising it (the built-in hardcodes 250/280px, which is what caused the
    // cutoff).
    readonly property int effectiveMaxWidth: Math.max(60, maxWidth)

    // ── Active window state (mirrors FocusedApp.qml) ─────────────────────────
    // Use `var` (not `Toplevel`) for max compatibility across builds.
    property var activeWindow: null
    property var activeDesktopEntry: null

    readonly property string appName: {
        if (!activeWindow || !activeWindow.appId)
            return "";
        return Paths.getAppName(activeWindow.appId, activeDesktopEntry);
    }

    readonly property string title: activeWindow ? (activeWindow.title || "") : ""

    // The plain text shown in the pill (before marquee/truncation transforms).
    // Reproduces the built-in's title-cleaning logic (strip trailing app name).
    readonly property string rawText: {
        const a = appName;
        const t = title;
        if (compactMode) {
            if (!t || t === a)
                return t || a;
            if (t.endsWith(a))
                return t.substring(0, t.length - a.length).replace(/ (-|—) $/, "") || a;
            return t;
        }
        // Non-compact (default): show app name, and append title when present
        // (mirrors the built-in's "App • Title" layout, minus the bullet).
        if (a && t && t !== a) {
            if (t.endsWith(a))
                return t.substring(0, t.length - a.length).replace(/ (-|—) $/, "");
            return a + " • " + t;
        }
        return a || t;
    }

    // ── Character-limit truncation ───────────────────────────────────────────
    readonly property string displayText: {
        let s = rawText;
        if (!s)
            return "";
        if (charLimit > 0 && s.length > charLimit) {
            s = s.substring(0, charLimit);
            if (ellipsis)
                s += "…";
        }
        return s;
    }

    // ── Window tracking ──────────────────────────────────────────────────────
    function updateActiveWindow() {
        const active = ToplevelManager.activeToplevel;

        if (!active) {
            if (activeWindow) {
                if (CompositorService.isNiri) {
                    if (NiriService.currentOutput === (parentScreen?.name ?? ""))
                        activeWindow = null;
                } else {
                    const alive = ToplevelManager.toplevels?.values;
                    if (alive && !Array.from(alive).some(t => t === activeWindow))
                        activeWindow = null;
                }
            }
            return;
        }

        if (!parentScreen || CompositorService.filterCurrentDisplay([active], parentScreen?.name)?.length > 0) {
            activeWindow = active;
        } else if (activeWindow) {
            const alive = ToplevelManager.toplevels?.values;
            if (alive && !Array.from(alive).some(t => t === activeWindow))
                activeWindow = null;
        }
    }

    function updateDesktopEntry() {
        if (activeWindow && activeWindow.appId) {
            const moddedId = Paths.moddedAppId(activeWindow.appId);
            activeDesktopEntry = DesktopEntries.heuristicLookup(moddedId);
        } else {
            activeDesktopEntry = null;
        }
    }

    Component.onCompleted: {
        updateActiveWindow();
        updateDesktopEntry();
    }

    Connections {
        target: ToplevelManager
        function onActiveToplevelChanged() {
            if (!CompositorService.isNiri)
                root.updateActiveWindow();
        }
    }

    Connections {
        target: CompositorService
        function onToplevelsChanged() { root.updateActiveWindow(); }
    }

    Connections {
        target: CompositorService.isNiri ? NiriService : null
        function onWindowsChanged() { root.updateActiveWindow(); }
        function onCurrentOutputChanged() { root.updateActiveWindow(); }
    }

    Connections {
        target: DesktopEntries
        function onApplicationsChanged() { root.updateDesktopEntry(); }
    }

    Connections {
        target: root
        function onActiveWindowChanged() { root.updateDesktopEntry(); }
    }

    Connections {
        target: SettingsData
        function onAppIdSubstitutionsChanged() { root.updateDesktopEntry(); }
    }

    // Visibility mirrors the built-in: hide unless there is a focused window on
    // this output (and, for Niri/Hyprland, on the focused workspace).
    readonly property bool hasWindowsOnCurrentWorkspace: {
        if (CompositorService.isNiri) {
            if (!activeWindow || !(activeWindow.title || activeWindow.appId))
                return false;
            if (NiriService.currentOutput !== (parentScreen?.name ?? ""))
                return true;
            const focusedWin = NiriService.windows.find(w => w.is_focused);
            if (!focusedWin)
                return false;
            const screenWsIds = new Set(NiriService.allWorkspaces.filter(ws => ws.output === parentScreen.name).map(ws => ws.id));
            return screenWsIds.has(focusedWin.workspace_id);
        }

        if (CompositorService.isHyprland) {
            if (!Hyprland.focusedWorkspace || !activeWindow || !(activeWindow.title || activeWindow.appId))
                return false;
            try {
                if (!Hyprland.toplevels)
                    return false;
                const hyprlandToplevels = Array.from(Hyprland.toplevels.values);
                const activeHyprToplevel = hyprlandToplevels.find(t => t?.wayland === activeWindow);
                if (!activeHyprToplevel || !activeHyprToplevel.workspace)
                    return false;
                return activeHyprToplevel.workspace.id === Hyprland.focusedWorkspace.id;
            } catch (e) {
                return false;
            }
        }

        return activeWindow && (activeWindow.title || activeWindow.appId);
    }

    // ── Icon resolution (for the optional leading app icon) ─────────────────
    readonly property url appIconSource: {
        if (!activeWindow || !activeWindow.appId)
            return "";
        return Paths.getAppIcon(activeWindow.appId, activeDesktopEntry);
    }

    readonly property string appInitial: appName ? appName.charAt(0).toUpperCase() : "?"

    // ── Bar pills ────────────────────────────────────────────────────────────
    horizontalBarPill: Component {
        Item {
            // BasePill reads `implicitWidth`/`implicitHeight` to size the pill
            // and centers its content. We must mirror the built-in FocusedApp
            // layout: implicitWidth = content width, Row centered in parent.
            implicitWidth: {
                if (!root.hasWindowsOnCurrentWorkspace)
                    return 0;
                return root.contentWidth();
            }
            implicitHeight: root.widgetThickness

            Row {
                id: hRow
                anchors.centerIn: parent
                spacing: Theme.spacingS

                // Optional icon (focusedWindowShowIcon): use DMS AppIconRenderer
                // which handles material glyphs, filesystem icons, and falls back
                // to a letter tile.
                AppIconRenderer {
                    visible: root.showIcon && root.hasWindowsOnCurrentWorkspace
                    width: 18
                    height: 18
                    iconValue: root.appIconSource ? root.appIconSource : ""
                    iconSize: 18
                    fallbackText: root.appInitial
                    iconColor: Theme.widgetTextColor
                }

                Item {
                    id: hClip
                    width: root.clipWidth()
                    height: root.widgetThickness
                    clip: true
                    onWidthChanged: hMarquee.recalc()

                    Text {
                        id: hLabel
                        text: root.displayText
                        color: Theme.widgetTextColor
                        font.pixelSize: root.effectiveFontSize
                        font.family: root.effectiveFontFamily
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.hasWindowsOnCurrentWorkspace
                        x: 0

                        // Marquee: only when enabled and text overflows clip.
                        SequentialAnimation on x {
                            id: hMarquee
                            running: false
                            loops: Animation.Infinite
                            property real distance: 0

                            function recalc() {
                                if (!root.marqueeEnabled) return;
                                const overflow = root.labelWidth() - hClip.width;
                                if (overflow <= 0) {
                                    stop();
                                    hLabel.x = 0;
                                    return;
                                }
                                distance = overflow + root.marqueeGap;
                                if (!running)
                                    running = true;
                            }

                            PauseAnimation { duration: root.marqueePause }
                            NumberAnimation {
                                target: hLabel
                                property: "x"
                                from: 0
                                to: -hMarquee.distance
                                duration: hMarquee.distance > 0 ? (hMarquee.distance / root.marqueeSpeed) * 1000 : 0
                                easing.type: Easing.Linear
                            }
                            PauseAnimation { duration: root.marqueePause }
                            NumberAnimation {
                                target: hLabel
                                property: "x"
                                from: -hMarquee.distance
                                to: 0
                                duration: hMarquee.distance > 0 ? (hMarquee.distance / root.marqueeSpeed) * 1000 : 0
                                easing.type: Easing.Linear
                            }
                        }

                        onImplicitWidthChanged: hMarquee.recalc()
                        onTextChanged: hMarquee.recalc()
                        Component.onCompleted: hMarquee.recalc()
                    }
                }
            }
        }
    }

    verticalBarPill: Component {
        Item {
            implicitWidth: root.widgetThickness
            implicitHeight: {
                if (!root.hasWindowsOnCurrentWorkspace)
                    return 0;
                return root.contentWidth();
            }

            Row {
                id: vRow
                anchors.centerIn: parent
                spacing: Theme.spacingS

                AppIconRenderer {
                    visible: root.showIcon && root.hasWindowsOnCurrentWorkspace
                    width: 18
                    height: 18
                    iconValue: root.appIconSource ? root.appIconSource : ""
                    iconSize: 18
                    fallbackText: root.appInitial
                    iconColor: Theme.widgetTextColor
                }

                Item {
                    id: vClip
                    width: root.clipWidth()
                    height: root.widgetThickness
                    clip: true
                    onWidthChanged: vMarquee.recalc()

                    Text {
                        id: vLabel
                        text: root.displayText
                        color: Theme.widgetTextColor
                        font.pixelSize: root.effectiveFontSize
                        font.family: root.effectiveFontFamily
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.hasWindowsOnCurrentWorkspace
                        x: 0

                        SequentialAnimation on x {
                            id: vMarquee
                            running: false
                            loops: Animation.Infinite
                            property real distance: 0

                            function recalc() {
                                if (!root.marqueeEnabled) return;
                                const overflow = root.labelWidth() - vClip.width;
                                if (overflow <= 0) {
                                    stop();
                                    vLabel.x = 0;
                                    return;
                                }
                                distance = overflow + root.marqueeGap;
                                if (!running)
                                    running = true;
                            }

                            PauseAnimation { duration: root.marqueePause }
                            NumberAnimation {
                                target: vLabel
                                property: "x"
                                from: 0
                                to: -vMarquee.distance
                                duration: vMarquee.distance > 0 ? (vMarquee.distance / root.marqueeSpeed) * 1000 : 0
                                easing.type: Easing.Linear
                            }
                            PauseAnimation { duration: root.marqueePause }
                            NumberAnimation {
                                target: vLabel
                                property: "x"
                                from: -vMarquee.distance
                                to: 0
                                duration: vMarquee.distance > 0 ? (vMarquee.distance / root.marqueeSpeed) * 1000 : 0
                                easing.type: Easing.Linear
                            }
                        }

                        onImplicitWidthChanged: vMarquee.recalc()
                        onTextChanged: vMarquee.recalc()
                        Component.onCompleted: vMarquee.recalc()
                    }
                }
            }
        }
    }

    // ── Helpers ──────────────────────────────────────────────────────────────
    TextMetrics {
        id: themeTextMetrics
        text: root.displayText
        font.pixelSize: root.effectiveFontSize
        font.family: root.effectiveFontFamily
    }

    // Natural (unclipped) text width in px.
    function labelWidth(): real {
        return themeTextMetrics.advanceWidth;
    }

    // The clip region width: as wide as the text, but capped at effectiveMaxWidth.
    // This lets short titles keep their natural (compact) width while long
    // titles fill up to the cap and enable marquee scrolling.
    function clipWidth(): real {
        return Math.min(labelWidth(), effectiveMaxWidth);
    }

    // Total content width = optional icon + spacing + clipped text.
    function contentWidth(): real {
        const icon = showIcon ? 18 + Theme.spacingS : 0;
        return Math.max(0, icon + clipWidth());
    }
}
