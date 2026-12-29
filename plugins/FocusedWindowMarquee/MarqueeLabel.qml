import QtQuick

/*
  MarqueeLabel
  ============

  A clipped, single-line label that scrolls when its text is wider than the
  label's own width. Used by both the horizontal and vertical bar pills of
  FocusedWindowMarquee.

  Two scroll modes:
    "bounce" — pause, scroll left until the end of the text (+ `gap` px) is in
               view, pause, scroll back to the start, repeat.
    "loop"   — the text is followed by `separator` and a second copy of
               itself; it scrolls left by exactly one "text + separator" width
               and then snaps back to x = 0, which looks identical, so the
               scroll appears continuous. `pause` is applied once per cycle.

  The animations are never edited while running. Any change to the inputs
  (text, mode, speed, pause, gap, separator, width, enabled, visibility)
  schedules restart(), which stops everything, resets the text to x = 0 and
  starts the right animation again with the current values.
*/

Item {
    id: label

    // ── Inputs ───────────────────────────────────────────────────────────────
    property string text: ""
    property color color: "white"
    property int pixelSize: 14
    property string fontFamily: ""

    property bool marqueeEnabled: false
    property string mode: "bounce"      // "bounce" | "loop"
    property int speed: 40              // px/s
    property int pause: 1000            // ms
    property int gap: 40                // px, bounce mode only
    property string separator: "        " // loop mode only

    clip: true

    // ── Derived state ────────────────────────────────────────────────────────
    readonly property bool loopMode: mode === "loop"

    // Width of a single copy of the text.
    readonly property real textWidth: singleMetrics.advanceWidth

    readonly property real overflow: textWidth - width

    readonly property bool scrolling: marqueeEnabled && visible && speed > 0 && overflow > 0.5

    // Bounce: scroll far enough to show the end of the text plus `gap`.
    readonly property real bounceDistance: Math.max(0, overflow + gap)

    // Loop: scroll by exactly one "text + separator" so the second copy lands
    // where the first one started.
    readonly property real loopDistance: loopMetrics.advanceWidth

    function durationFor(distance) {
        return speed > 0 ? Math.round(distance / speed * 1000) : 0;
    }

    function restart() {
        bounceAnim.stop();
        loopAnim.stop();
        content.x = 0;
        if (!scrolling)
            return;
        if (loopMode) {
            if (loopDistance > 0)
                loopAnim.start();
        } else {
            if (bounceDistance > 0)
                bounceAnim.start();
        }
    }

    function scheduleRestart() {
        Qt.callLater(label.restart);
    }

    onTextChanged: scheduleRestart()
    onModeChanged: scheduleRestart()
    onSpeedChanged: scheduleRestart()
    onPauseChanged: scheduleRestart()
    onGapChanged: scheduleRestart()
    onSeparatorChanged: scheduleRestart()
    onWidthChanged: scheduleRestart()
    onScrollingChanged: scheduleRestart()
    onTextWidthChanged: scheduleRestart()
    onLoopDistanceChanged: scheduleRestart()
    Component.onCompleted: scheduleRestart()

    // ── Measurement ──────────────────────────────────────────────────────────
    TextMetrics {
        id: singleMetrics
        text: label.text
        font.pixelSize: label.pixelSize
        font.family: label.fontFamily
    }

    TextMetrics {
        id: loopMetrics
        text: label.text + label.separator
        font.pixelSize: label.pixelSize
        font.family: label.fontFamily
    }

    // ── Rendering ────────────────────────────────────────────────────────────
    Text {
        id: content
        x: 0
        anchors.verticalCenter: parent.verticalCenter
        text: (label.scrolling && label.loopMode)
              ? label.text + label.separator + label.text
              : label.text
        color: label.color
        font.pixelSize: label.pixelSize
        font.family: label.fontFamily
    }

    // ── Animations ───────────────────────────────────────────────────────────
    SequentialAnimation {
        id: bounceAnim
        loops: Animation.Infinite

        PauseAnimation { duration: label.pause }
        NumberAnimation {
            target: content
            property: "x"
            from: 0
            to: -label.bounceDistance
            duration: label.durationFor(label.bounceDistance)
            easing.type: Easing.Linear
        }
        PauseAnimation { duration: label.pause }
        NumberAnimation {
            target: content
            property: "x"
            from: -label.bounceDistance
            to: 0
            duration: label.durationFor(label.bounceDistance)
            easing.type: Easing.Linear
        }
    }

    SequentialAnimation {
        id: loopAnim
        loops: Animation.Infinite

        PauseAnimation { duration: label.pause }
        NumberAnimation {
            target: content
            property: "x"
            from: 0
            to: -label.loopDistance
            duration: label.durationFor(label.loopDistance)
            easing.type: Easing.Linear
        }
        // The next iteration starts again `from: 0`, which shows exactly what
        // x = -loopDistance showed, so the wrap-around is invisible.
    }
}
