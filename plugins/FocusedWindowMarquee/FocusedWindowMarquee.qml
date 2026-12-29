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
    marqueeMode           — NEW: "bounce" (back and forth) or "loop" (wrap-around)
    marqueePause          — NEW: pause at each end (bounce) / once per cycle (loop), ms
    marqueeGap            — NEW: extra scroll past the end of the text (bounce, px)
    maxBarWidth           — NEW: fill all free bar space (flexible-widget protocol)
    minBarWidth           — NEW: smallest pill width in max mode before overflowing (px)
    textAlign             — NEW: left / center / right placement inside a wide pill
    loopDelimiter         — NEW: string placed between repeated copies (loop)
    loopDelimiterCount    — NEW: how many delimiters between copies (loop)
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

    // "bounce" = scroll to the end and back; "loop" = continuous wrap-around.
    property string marqueeMode: pluginData.marqueeMode === "loop" ? "loop" : "bounce"

    // Loop mode: string placed between repeated copies, and how many times.
    property string loopDelimiter: pluginData.loopDelimiter !== undefined
                                   ? String(pluginData.loopDelimiter)
                                   : " "

    property int loopDelimiterCount: pluginData.loopDelimiterCount !== undefined
                                     ? pluginData.loopDelimiterCount
                                     : 8

    // Full separator between repeats. Always ends with a space so the next
    // copy of the title never butts against the delimiter (only added when
    // the repeated string doesn't already end in one).
    readonly property string loopSeparator: {
        const s = loopDelimiter.repeat(Math.max(0, loopDelimiterCount));
        return s.endsWith(" ") ? s : s + " ";
    }

    // ── Max bar width ────────────────────────────────────────────────────────
    // When on, the pill fills all free space in the bar up to the next
    // section, using DMS's flexible-widget protocol (the same one the built-in
    // focusedWindow and Media widgets use):
    //   widget → bar:  naturalPrimarySize  (size it wants)
    //                  minimumPrimarySize  (size it can live with)
    //   bar → widget:  allottedPrimarySize (largest size that fits)
    // The resolver (Modules/DBar/OverflowLayout.js shrinkToFit) shrinks
    // flexible widgets before pushing anything into overflow, so asking for
    // the whole screen width yields "everything that's free".
    property bool maxBarWidth: pluginData.maxBarWidth === true

    property int minBarWidth: pluginData.minBarWidth !== undefined
                              ? pluginData.minBarWidth
                              : 120

    property string textAlign: ["left", "center", "right"].includes(pluginData.textAlign)
                               ? pluginData.textAlign
                               : "left"

    // Horizontal bars only; vertical bars keep the normal sizing.
    readonly property bool fillMode: maxBarWidth && !isVerticalOrientation

    // Set by the bar host (SurfaceWidgetHost binds it when the property
    // exists). 0 before the first layout pass, or inside the overflow popup.
    property real allottedPrimarySize: 0

    // Must never depend on allottedPrimarySize, or the two would feed back
    // into each other. Outside fill mode the widget is non-flexible: it asks
    // for exactly its current size, same as not declaring these at all.
    readonly property real naturalPrimarySize: fillMode
                                               ? Math.max(minBarWidth, parentScreen?.width ?? 4000)
                                               : (isVerticalOrientation ? height : width)
    readonly property real minimumPrimarySize: fillMode ? minBarWidth : naturalPrimarySize

    // Same padding BarPill adds on each side of the content.
    readonly property real pillPadding: Theme.snap((barConfig?.widgetPadding ?? SettingsData.barWidgetPaddingDefault) * (widgetThickness / 30),
                                                   parentScreen ? CompositorService.getScreenScale(parentScreen) : 1)

    // Content width in fill mode. Until the bar allots a size, use the
    // minimum: the pill must be non-zero to take part in layout at all.
    readonly property real fillContentWidth: Math.max(0, (allottedPrimarySize > 0 ? allottedPrimarySize : minBarWidth) - pillPadding * 2)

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
    // Text rendering, clipping and scrolling live in MarqueeLabel.qml so both
    // pills share one implementation.
    horizontalBarPill: Component {
        Item {
            id: hPill
            // BasePill reads implicitWidth/implicitHeight to size the pill.
            // Fill mode: always the allotted width, even with no focused
            // window (an empty full-width pill keeps the bar layout stable).
            implicitWidth: root.fillMode
                           ? root.fillContentWidth
                           : (root.hasWindowsOnCurrentWorkspace ? root.contentWidth() : 0)
            implicitHeight: root.widgetThickness

            Row {
                id: hRow
                anchors.verticalCenter: parent.verticalCenter
                // Outside fill mode the row is exactly as wide as the pill, so
                // this is always 0 there.
                x: root.alignedX(hPill.implicitWidth, hRow.width)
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

                MarqueeLabel {
                    width: root.clipWidth()
                    height: root.widgetThickness
                    visible: root.hasWindowsOnCurrentWorkspace
                    text: root.displayText
                    color: Theme.widgetTextColor
                    pixelSize: root.effectiveFontSize
                    fontFamily: root.effectiveFontFamily
                    marqueeEnabled: root.marqueeEnabled
                    mode: root.marqueeMode
                    speed: root.marqueeSpeed
                    pause: root.marqueePause
                    gap: root.marqueeGap
                    separator: root.loopSeparator
                }
            }
        }
    }

    // Vertical bars: text stays upright (see README caveats).
    verticalBarPill: Component {
        Item {
            implicitWidth: root.widgetThickness
            implicitHeight: root.hasWindowsOnCurrentWorkspace ? root.contentWidth() : 0

            Row {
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

                MarqueeLabel {
                    width: root.clipWidth()
                    height: root.widgetThickness
                    visible: root.hasWindowsOnCurrentWorkspace
                    text: root.displayText
                    color: Theme.widgetTextColor
                    pixelSize: root.effectiveFontSize
                    fontFamily: root.effectiveFontFamily
                    marqueeEnabled: root.marqueeEnabled
                    mode: root.marqueeMode
                    speed: root.marqueeSpeed
                    pause: root.marqueePause
                    gap: root.marqueeGap
                    separator: root.loopSeparator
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

    // Space taken by the optional icon plus the row spacing after it.
    function iconSpace(): real {
        return showIcon ? 18 + Theme.spacingS : 0;
    }

    // Width available for the text before clipping/marquee kicks in.
    function textBudget(): real {
        return fillMode ? Math.max(0, fillContentWidth - iconSpace()) : effectiveMaxWidth;
    }

    // The clip region width: as wide as the text, capped at the budget.
    // Short titles keep their natural width; long titles fill the budget and
    // scroll (if marquee is enabled).
    function clipWidth(): real {
        return Math.min(labelWidth(), textBudget());
    }

    // Total content width = optional icon + spacing + clipped text.
    function contentWidth(): real {
        return Math.max(0, iconSpace() + clipWidth());
    }

    // X offset of the content row inside a pill of width `outer`.
    function alignedX(outer, inner): real {
        const free = Math.max(0, outer - inner);
        if (textAlign === "center")
            return Math.round(free / 2);
        if (textAlign === "right")
            return free;
        return 0;
    }
}
