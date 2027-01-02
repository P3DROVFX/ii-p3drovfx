pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * Speech on its way into another window: the voice as it is heard, for how long, and the
 * two ways to end it - type it, or throw it away.
 *
 * The bars are the audio voxtype is transcribing, from its own bridge. Nothing here takes
 * the keyboard: what is typed has to land in the window that had it.
 */
Item {
    id: root
    anchors.fill: parent

    // ── Held through the fold, when the dictation is already over ────────────
    property bool transcribing: false
    property var levels: []
    readonly property string state: DictationService.state
    readonly property var liveLevels: DictationService.waveform
    onStateChanged: root.settle()
    onLiveLevelsChanged: root.settle()
    Component.onCompleted: root.settle()
    function settle() {
        if (DictationService.busy)
            root.transcribing = DictationService.transcribing;
        if (!DictationService.recording)
            return;
        // The service empties them the moment it stops listening; the card still reads them.
        root.levels = DictationService.bridgeInstalled ? root.liveLevels : [];
    }
    onTranscribingChanged: portrait.nudge()

    readonly property int seconds: Math.floor(DictationService.elapsedMs / 1000)
    readonly property var heroItems: [portrait]

    readonly property real margin: 22
    readonly property real gap: 16
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property real preferredExpandedHeight: actions.y + actions.height + root.margin
    implicitHeight: root.preferredExpandedHeight

    // ── The microphone, opening up with the voice ────────────────────────────
    /** The bubble's microphone flies to its place first. */
    property bool cardExpanded: true
    property bool landed: false
    Timer {
        interval: Appearance.animation.elementMove.duration
        running: true
        onTriggered: root.landed = true
    }
    MaterialShape {
        id: halo
        anchors.centerIn: portrait
        implicitSize: portrait.size
        shape: portrait.shape
        color: Appearance.colors.colPrimary
        opacity: root.landed && root.cardExpanded ? 0.22 : 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(halo)
        }
        scale: root.transcribing || Appearance.reducedMotion ? 0.9 : 1 + 0.2 * DictationService.level
        Behavior on scale {
            enabled: !Appearance.reducedMotion
            NumberAnimation { duration: 90; easing.type: Easing.OutQuad }
        }
    }
    DevicePortrait {
        id: portrait
        x: root.margin
        y: root.margin
        size: 88
        source: ""
        symbol: root.transcribing ? "text_fields" : "mic"
        shape: root.transcribing ? MaterialShape.Shape.Cookie4Sided : MaterialShape.Shape.Cookie9Sided
        fill: root.transcribing ? Appearance.colors.colSecondaryContainer : Appearance.colors.colPrimary
        ink: root.transcribing ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnPrimary
    }
    Column {
        anchors.verticalCenter: portrait.verticalCenter
        x: portrait.x + portrait.size + 18
        width: root.margin + root.inner - x
        spacing: root.transcribing ? 0 : -2
        CardTitle {
            width: parent.width
            text: root.transcribing ? DictationService.qualityLabel : Translation.tr("Listening…")
        }
        StyledText {
            visible: root.transcribing
            width: parent.width
            text: Translation.tr("Transcribing…")
            textFormat: Text.PlainText
            maximumLineCount: 1
            elide: Text.ElideRight
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 20
            font.family: Appearance.font.family.title
            font.pixelSize: 28
            font.variableAxes: ({ "wght": 740, "wdth": 104, "ROND": 100 })
            color: Appearance.colors.colOnLayer0
        }
        Item {
            visible: !root.transcribing
            width: parent.width
            height: 50
            LiveTime {
                value: TimerService.formatCountdownDuration(root.seconds)
                pixelSize: 42
                target: ({ x: 0, width: parent.width, middle: 25, align: -1 })
            }
        }
        StyledText {
            width: parent.width
            text: Translation.tr("Types into the focused window")
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.normal
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 560 })
            color: Appearance.colors.colSubtext
        }
    }

    // ── What is being heard ──────────────────────────────────────────────────
    VoiceWave {
        // From one side of the card to the other, where it goes out of focus.
        x: 8
        y: root.margin + portrait.size + root.gap - room
        width: root.preferredExpandedWidth - 2 * x
        height: 44 + 2 * room
        count: 43
        levels: root.levels
        live: !root.transcribing
        reading: root.transcribing
    }

    // ── How it ends ──────────────────────────────────────────────────────────
    NeuralGroup {
        id: actions
        x: root.margin
        y: root.margin + portrait.size + root.gap + 44 + root.gap
        width: root.inner
        height: 52
        IconAction {
            materialIcon: "close"
            hint: Translation.tr("Discard")
            onClicked: DictationService.discard()
        }
        NeuralButton {
            x: 60
            width: parent.width - x
            height: 52
            lightIndex: 2
            tone: NeuralButton.Tone.Primary
            busy: root.transcribing
            materialIcon: "stop"
            iconSize: 24
            mainText: Translation.tr("Stop and type")
            textWidth: 112
            textSize: Appearance.font.pixelSize.large
            onClicked: DictationService.stop()
        }
    }
}
