pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * A screen recording, expanded: the time it has run, and the two things to do about it.
 *
 * Built from the timer card's parts, so the two read as one family: the same clock, the
 * same buttons in the same place. It has no rim: a recording is not on its way anywhere,
 * so there is no progress to draw. Paused, everything that moves stops and the way back
 * becomes the brightest thing on the card.
 */
Item {
    id: root
    anchors.fill: parent

    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedHeight: 188
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    implicitHeight: root.preferredExpandedHeight

    /** The recording's own state, wherever the script has written it last. */
    readonly property var state: Persistent.states.screenRecord ?? null
    readonly property bool paused: root.state ? root.state.paused === true : false
    readonly property int elapsedSeconds: root.state ? root.state.seconds : 0
    /** The dot and the clock the bubble's own land on. */
    readonly property var heroItems: [eye, clock]

    // Counting again means a stop that did not take; and the next one starts afresh.
    readonly property bool active: root.state?.active === true
    onActiveChanged: root.stopping = false

    /** What the script takes a moment to do is acknowledged at once. */
    property bool stopping: false

    // ── What is happening ────────────────────────────────────────────────────
    MaterialShape {
        id: eye
        x: 26
        y: 25
        implicitSize: 22
        // It changes shape with each second it films, and holds one while it does not.
        shape: root.paused ? MaterialShape.Shape.Square
            : root.elapsedSeconds % 2 === 0 || Appearance.reducedMotion ? MaterialShape.Shape.Circle : MaterialShape.Shape.Cookie4Sided
        color: root.paused ? Appearance.colors.colOnSurfaceVariant : Appearance.m3colors.m3error
        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(eye)
        }
    }
    StyledText {
        x: 56
        anchors.verticalCenter: eye.verticalCenter
        text: root.paused ? Translation.tr("Paused") : Translation.tr("Recording")
        font.pixelSize: Appearance.font.pixelSize.large
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 620 })
        color: Appearance.colors.colSubtext
    }
    LiveTime {
        id: clock
        value: TimerService.formatCountdownDuration(root.elapsedSeconds)
        color: Appearance.colors.colOnLayer0
        opacity: root.paused ? 0.62 : 1
        target: ({ x: 24, width: 206, middle: LiveDraw.enabled ? 82 : 106, align: -1 })
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(clock)
        }
    }

    // ── What to do about it ──────────────────────────────────────────────────
    NeuralGroup {
        x: root.width - 24 - 134
        y: 24
        width: 134
        height: 140

        NeuralButton {
            id: stopButton
            width: parent.width
            height: 64
            minimumWidth: 0
            horizontalPadding: 0
            lightIndex: 0
            tone: NeuralButton.Tone.Danger
            emphasized: !root.paused
            busy: root.stopping
            materialIcon: "stop"
            iconSize: 26
            mainText: Translation.tr("Stop")
            textSize: Appearance.font.pixelSize.large
            textWidth: 112
            onClicked: {
                root.stopping = true;
                giveUp.restart();
                Quickshell.execDetached([Directories.recordScriptPath]);
            }
        }
        NeuralButton {
            id: pauseButton
            y: 76
            width: parent.width
            height: 64
            minimumWidth: 0
            horizontalPadding: 0
            lightIndex: 3
            tone: root.paused ? NeuralButton.Tone.Primary : NeuralButton.Tone.Tonal
            enabled: !root.stopping
            materialIcon: root.paused ? "play_arrow" : "pause"
            iconSize: 26
            mainText: root.paused ? Translation.tr("Resume") : Translation.tr("Pause")
            textSize: Appearance.font.pixelSize.large
            textWidth: 112
            onClicked: {
                Quickshell.execDetached([Directories.recordScriptPath, "--pause"]);
            }
        }
    }
    // A stop that never took: the buttons come back.
    Timer {
        id: giveUp
        interval: 8000
        onTriggered: root.stopping = false
    }

    // Draw over what is being recorded. Lit while the drawing tools are out, so the same
    // button puts them away again.
    TrayChip {
        id: drawButton
        visible: LiveDraw.enabled
        x: 24
        y: 128
        toggled: LiveDraw.trayOpen
        symbol: "draw"
        label: Translation.tr("Draw")
        onClicked: LiveDraw.toggle()
        StyledToolTip {
            text: drawButton.toggled ? Translation.tr("Put the drawing tools away") : Translation.tr("Draw on the screen")
        }
    }
}
