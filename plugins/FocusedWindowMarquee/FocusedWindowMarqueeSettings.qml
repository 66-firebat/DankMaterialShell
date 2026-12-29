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

    SelectionSetting {
        id: modeSetting
        settingKey: "marqueeMode"
        label: "Scroll Style"
        description: "Marquee scrolls to the end and back; Loop scrolls continuously, repeating the title"
        options: [
            { label: "Marquee (back and forth)", value: "bounce" },
            { label: "Loop (continuous)", value: "loop" }
        ]
        defaultValue: "bounce"
    }

    SliderSetting {
        settingKey: "marqueeSpeed"
        label: "Scroll Speed"
        description: "Scroll speed in pixels per second"
        defaultValue: 40
        minimum: 5
        maximum: 200
        unit: "px/s"
    }

    SliderSetting {
        settingKey: "marqueePause"
        label: "Pause"
        description: modeSetting.value === "loop"
                     ? "Pause before each loop cycle starts"
                     : "Pause at the start and end of each scroll"
        defaultValue: 1000
        minimum: 0
        maximum: 5000
        unit: "ms"
    }

    // Marquee (bounce) only
    SliderSetting {
        visible: modeSetting.value !== "loop"
        settingKey: "marqueeGap"
        label: "End Overscroll"
        description: "Extra distance to scroll past the end of the title before turning back"
        defaultValue: 40
        minimum: 0
        maximum: 200
        unit: "px"
    }

    // Loop only
    StringSetting {
        visible: modeSetting.value === "loop"
        settingKey: "loopDelimiter"
        label: "Loop Delimiter"
        description: "Character (or string) placed between repeated titles. Default is a single space. A trailing space is always added after the last delimiter if missing"
        placeholder: "(space)"
        defaultValue: " "
    }

    SliderSetting {
        visible: modeSetting.value === "loop"
        settingKey: "loopDelimiterCount"
        label: "Delimiter Count"
        description: "How many delimiters to place between repeated titles"
        defaultValue: 8
        minimum: 0
        maximum: 50
        unit: "×"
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
    ToggleSetting {
        id: maxBarWidthSetting
        settingKey: "maxBarWidth"
        label: "Max Bar Width"
        description: "Fill all free space in the bar up to the next section, without pushing other widgets into overflow (horizontal bars only)"
        defaultValue: false
    }

    // Normal sizing only
    SliderSetting {
        visible: !maxBarWidthSetting.value
        settingKey: "maxWidth"
        label: "Maximum Width"
        description: "Maximum pill content width before marquee/clipping applies"
        defaultValue: 280
        minimum: 60
        maximum: 1200
        unit: "px"
    }

    // Max bar width only
    SliderSetting {
        visible: maxBarWidthSetting.value
        settingKey: "minBarWidth"
        label: "Minimum Width"
        description: "Smallest the pill may shrink to when the bar is crowded; below this it moves into the overflow menu"
        defaultValue: 120
        minimum: 20
        maximum: 800
        unit: "px"
    }

    SelectionSetting {
        visible: maxBarWidthSetting.value
        settingKey: "textAlign"
        label: "Text Alignment"
        description: "Where the title sits inside the full-width pill"
        options: [
            { label: "Left", value: "left" },
            { label: "Center", value: "center" },
            { label: "Right", value: "right" }
        ]
        defaultValue: "left"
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
