import QtQuick
import qs.Common
import qs.Widgets
import qs.Modules.Plugins

PluginSettings {
    id: root
    pluginId: "focusedWindowMarquee"

    StyledText {
        width: parent.width
        text: "Focused Window Marquee"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Bold
        color: Theme.surfaceText
    }

    // ── Parity with the built-in focusedWindow settings ──────────────────────
    ToggleSetting {
        settingKey: "compactMode"
        label: "Compact Mode"
        description: "Show the window title only (no app name), like focusedWindowCompactMode"
        defaultValue: false
    }

    ToggleSetting {
        settingKey: "showIcon"
        label: "Show App Icon"
        description: "Show the focused app's icon before the title, like focusedWindowShowIcon"
        defaultValue: false
    }

    // ── NEW: marquee / truncation ────────────────────────────────────────────
    ToggleSetting {
        settingKey: "marqueeEnabled"
        label: "Enable Marquee Scrolling"
        description: "Scroll long titles horizontally instead of clipping them"
        defaultValue: false
    }

    SliderSetting {
        settingKey: "marqueeSpeed"
        label: "Marquee Speed"
        description: "Scroll speed in pixels per second"
        defaultValue: 40
        minimum: 5
        maximum: 200
        unit: "px/s"
    }

    SliderSetting {
        settingKey: "marqueePause"
        label: "Marquee Pause"
        description: "Pause duration at the start and end of each loop"
        defaultValue: 1000
        minimum: 0
        maximum: 5000
        unit: "ms"
    }

    SliderSetting {
        settingKey: "marqueeGap"
        label: "Marquee Gap"
        description: "Spacing between the end of the text and the start of the next repeat"
        defaultValue: 40
        minimum: 0
        maximum: 200
        unit: "px"
    }

    SliderSetting {
        settingKey: "charLimit"
        label: "Character Limit"
        description: "Truncate the title to this many characters (0 = no limit)"
        defaultValue: 0
        minimum: 0
        maximum: 512
        unit: "chars"
    }

    ToggleSetting {
        settingKey: "ellipsis"
        label: "Ellipsis"
        description: "Append “…” when the title is truncated by the character limit"
        defaultValue: true
    }

    // ── Sizing ───────────────────────────────────────────────────────────────
    SliderSetting {
        settingKey: "maxWidth"
        label: "Maximum Width"
        description: "Maximum pill content width before marquee/clipping applies"
        defaultValue: 280
        minimum: 60
        maximum: 1200
        unit: "px"
    }

    // ── Font ────────────────────────────────────────────────────────────────
    SliderSetting {
        settingKey: "fontSize"
        label: "Font Size"
        description: "Title text size (0 = auto, follow the bar's built-in sizing)"
        defaultValue: 0
        minimum: 0
        maximum: 64
        unit: "px"
    }

    StringSetting {
        settingKey: "fontFamily"
        label: "Font Family"
        description: "Font for the title text (leave empty to use the shell default)"
        placeholder: "Inter Variable"
        defaultValue: ""
    }
}
