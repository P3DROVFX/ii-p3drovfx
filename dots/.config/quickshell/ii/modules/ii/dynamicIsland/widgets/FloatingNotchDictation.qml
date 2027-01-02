import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * Speech on its way into another window, in one line: the voice as voxtype hears it and
 * for how long. The card that ends it is activities/dictation/DictationExpanded.qml.
 */
Item {
    id: root
    anchors.fill: parent

    /** Held while it fades, when the dictation is already over. */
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
        if (DictationService.recording)
            root.levels = DictationService.bridgeInstalled ? root.liveLevels : [];
    }

    readonly property real inset: 6
    readonly property real markerSize: root.height - 2 * root.inset

    MaterialShapeWrappedMaterialSymbol {
        id: marker
        x: root.inset + 2
        anchors.verticalCenter: parent.verticalCenter
        implicitSize: root.markerSize
        iconSize: Math.round(root.markerSize * 0.62)
        padding: 2
        shape: root.transcribing ? MaterialShape.Shape.Cookie4Sided : MaterialShape.Shape.Cookie9Sided
        fill: 1
        text: root.transcribing ? "text_fields" : "mic"
        color: root.transcribing ? Appearance.colors.colSecondaryContainer : Appearance.colors.colPrimary
        colSymbol: root.transcribing ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnPrimary
        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(marker)
        }
    }
    StyledText {
        id: caption
        anchors.verticalCenter: parent.verticalCenter
        x: marker.x + root.markerSize + 9
        width: Math.min(implicitWidth, root.width - x - 60)
        elide: Text.ElideRight
        maximumLineCount: 1
        text: root.transcribing ? Translation.tr("Transcribing…") : Translation.tr("Listening…")
        font.pixelSize: Appearance.font.pixelSize.small
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 660 })
        color: Appearance.colors.colOnLayer0
    }
    VoiceWave {
        anchors.verticalCenter: parent.verticalCenter
        x: caption.x + caption.width + 12
        width: (clock.visible ? clock.x - 12 : root.width - 18) - x
        height: 20 + 2 * room
        room: 4
        blurBand: 22
        blurRadius: 5
        barWidth: 3
        count: Math.max(6, Math.floor((width + 3) / 6))
        levels: root.levels
        live: !root.transcribing
        reading: root.transcribing
    }
    StyledText {
        id: clock
        visible: !root.transcribing
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: 16
        text: TimerService.formatCountdownDuration(Math.floor(DictationService.elapsedMs / 1000))
        font.pixelSize: Appearance.font.pixelSize.small
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 700 })
        font.features: ({ "tnum": 1 })
        color: Appearance.colors.colPrimary
    }
}
