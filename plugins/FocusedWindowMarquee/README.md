# Focused Window Marquee

A drop-in replacement for the DMS built-in `focusedWindow` bar widget, implemented
as a **plugin**. It reproduces the built-in widget's behavior and configuration,
and adds two features the built-in cannot do:

1. **Marquee scrolling** — long window titles scroll horizontally instead of
   being clipped/elided.
2. **Character limit** — truncate the title/app name to `N` characters (with an
   optional `…`).

## Background: is the built-in "focused window" a plugin?

No. The `focusedWindow` widget is a **built-in** module of the shell (the shell
binary is `dux-shell`, formerly "DankMaterialShell"/"dms"). It is *not* an
installable plugin:

- The user's config references it by `"id": "focusedWindow"` in the bar widget
  list (`settings.json`), alongside other built-ins (`battery`, `clipboard`,
  `notificationButton`, `spacer`).
- It has no folder under `plugins/` (where this project keeps third-party
  widgets like `DankDesktopWeather`, `FireClocker`, `quickCapture`).
- Its implementation is compiled into the shell binary at the embedded QML path
  `dist/Modules/DankBar/Widgets/FocusedApp.qml` (registered to the id
  `focusedWindow` via `"focusedWindow": "focusedWindowComponent"`).

Because the QML is embedded in the binary, you cannot drop a patch into
`plugins/` to change its formatting/behavior. The supported route for
customization is a **plugin widget** (this project).

## How this plugin reproduces the built-in

The built-in widget (`FocusedApp.qml`) is backed by these Quickshell/DMS
singletons, all of which are available to plugins because plugins run in the same
QML engine:

| Singleton | Source | Purpose |
|-----------|--------|---------|
| `ToplevelManager` | `import Quickshell` (C++ singleton `qs::wayland::toplevel::ToplevelManagerQml`) | `activeToplevel`, `toplevels` — the focused window |
| `CompositorService` | `import qs.Services` | `isHyprland`, `isNiri`, `filterCurrentDisplay(...)` |
| `NiriService` | `import qs.Services` | `windows`, `allWorkspaces`, `currentOutput` (Niri) |
| `Hyprland` | `import Quickshell.Hyprland` | `focusedWorkspace`, `toplevels` (Hyprland) |
| `DesktopEntries` | `import Quickshell` (C++ singleton) | `.heuristicLookup(appId)` → desktop entry |
| `Paths` | `import qs.Common` | `getAppName`, `getAppIcon`, `moddedAppId`, `resolveIconPath` |
| `SettingsData` | `import qs.Common` | app-id substitutions reactivity |

This plugin uses the **same tracking logic** as the built-in (active-window
detection, per-compositor workspace checks, `Paths.moddedAppId` +
`DesktopEntries.heuristicLookup` resolution), so it should behave identically to
the built-in widget on Hyprland, Niri, and wlroots-tiling setups.

## Key plugin-vs-builtin API differences

- The built-in extends DMS's internal `BasePill` (`qs.Modules.DankBar`).
  Plugins instead extend **`PluginComponent`** (`qs.Modules.Plugins`), which
  internally provides a `BasePill` and exposes `horizontalBarPill` /
  `verticalBarPill` content components.
- `PluginComponent` **injects** these properties (do not redeclare them):
  `axis`, `section`, `parentScreen`, `widgetThickness`, `barThickness`,
  `barConfig`, `pluginId`, `pluginService`. It also exposes the readable
  `isVertical` (alias for `axis?.isVertical`).
- Settings are read through the reactive `pluginData` property (auto-loaded and
  refreshed on `pluginService.onPluginDataChanged`). This replaces the built-in's
  direct `SettingsData.focusedWindow*` reads.

## Files

```
FocusedWindowMarquee/
  plugin.json                     # manifest (type: widget, settings_write)
  FocusedWindowMarquee.qml        # the bar widget (window tracking + text/truncation)
  MarqueeLabel.qml                # clipped label with bounce/loop scrolling (shared by both pills)
  FocusedWindowMarqueeSettings.qml# settings UI (PluginSettings)
```

## Config options (settings)

| Key | Type | Default | Parity with built-in |
|-----|------|---------|----------------------|
| `compactMode` | bool | `false` | `focusedWindowCompactMode` |
| `showIcon` | bool | `false` | `focusedWindowShowIcon` |
| `maxWidth` | int | `280` | — (new; built-in hardcodes 250/280) |
| `marqueeEnabled` | bool | `false` | **new** |
| `marqueeMode` | string | `"bounce"` | **new** — `"bounce"` (back and forth) or `"loop"` (continuous wrap-around) |
| `marqueeSpeed` | int | `40` | **new** (px/s) |
| `marqueePause` | int | `1000` | **new** (ms) — at each end (bounce) / once per cycle (loop) |
| `marqueeGap` | int | `40` | **new** (px) — bounce only: overscroll past the end of the text |
| `loopDelimiter` | string | `" "` | **new** — loop only: string placed between repeated titles (the full separator always ends with a space) |
| `loopDelimiterCount` | int | `8` | **new** — loop only: how many delimiters between repeats |
| `maxBarWidth` | bool | `false` | **new** — fill all free bar space (horizontal bars) |
| `minBarWidth` | int | `120` | **new** (px) — max-width mode: smallest pill width before overflowing |
| `textAlign` | string | `"left"` | **new** — max-width mode: `left` / `center` / `right` |
| `charLimit` | int | `0` | **new** (0 = unlimited) |
| `ellipsis` | bool | `true` | **new** |
| `fontSize` | int | `0` | **new** (0 = auto / bar default) |
| `fontFamily` | string | `""` | **new** (empty = shell default) |

> The built-in's `focusedWindowSize` scalar (a compact/extended control) is
> expressed here as `compactMode` plus the explicit `maxWidth`/`charLimit`
> controls, which gives finer control than the built-in's single integer.

## Installing / enabling

1. Copy the `FocusedWindowMarquee/` folder into `~/.config/DankMaterialShell/plugins/`
   (note: your `~/.config/DankMaterialShell` is a symlink to `~/.config/dms`).
2. Restart the shell (or open *Settings → Plugins → Scan for Plugins*).
3. Enable the plugin and add `focusedWindowMarquee` to a DankBar section
   (replacing the built-in `focusedWindow` if desired).
4. Configure the marquee/truncation behavior in the plugin's settings page.

## Scroll modes

- **Marquee (bounce):** pause → scroll left until the end of the title (+ `marqueeGap`)
  is visible → pause → scroll back → repeat.
- **Loop:** the title is rendered as `title + delimiter×count + title`. It scrolls
  left by exactly one `title + separator` width and snaps back to the start,
  which looks identical, so the motion appears continuous. `marqueePause` is
  applied once per cycle.

Animations are never modified while running: any setting/title/width change
restarts them from x = 0 with the current values, and disabling scrolling
stops them immediately.

## Max bar width

With **Max Bar Width** on, the pill takes all free space in the bar up to the
next section (minus the normal widget gap). It uses DMS's internal
flexible-widget protocol, the same one the built-in `focusedWindow` and Media
widgets use:

| Property | Direction | Value |
|---|---|---|
| `naturalPrimarySize` | widget → bar | the screen width ("as much as possible") |
| `minimumPrimarySize` | widget → bar | `minBarWidth` |
| `allottedPrimarySize` | bar → widget | the largest width that fits |

The bar's resolver (`Modules/DBar/OverflowLayout.js`, `shrinkToFit`) shrinks
flexible widgets before moving anything into overflow, so the pill gives way
to other widgets rather than pushing them off the bar. If even `minBarWidth`
doesn't fit, the pill moves into the overflow menu like any other widget.

- The pill stays full width (empty) when no window is focused, so the bar
  layout doesn't jump.
- The title is placed by `textAlign`; it only scrolls when it's longer than
  the allotted space. `maxWidth` is ignored in this mode.
- Until the bar's first layout pass (or inside the overflow popup) no size is
  allotted, so the pill uses `minBarWidth`.
- This protocol is shell-internal, not plugin API. If a DMS update drops it,
  `allottedPrimarySize` stays 0 and the pill simply sits at `minBarWidth`.

## Caveats / notes

- **Vertical bars:** the built-in rotates its text 90° when the bar is on the
  left/right edge. This plugin keeps text upright in vertical bars (simpler),
  and a vertical bar's constrained width means the marquee/`charLimit` behavior
  applies to the vertical clip region too. The `verticalBarPill` is provided so
  the widget does not disappear on vertical edges.
- **Non-compact display text** is `"App • Title"` (the built-in renders app name
  and title as two separate `StyledText` items separated by a `•`); this plugin
  flattens that into a single string so marquee/truncation can operate on it.
- Because the underlying window-tracking singletons are shell-internal QML, a
  major `dux-shell` refactor could rename them; this plugin compiles against the
  current (v2.1.2, Quickshell 0.3.x) API surface.
