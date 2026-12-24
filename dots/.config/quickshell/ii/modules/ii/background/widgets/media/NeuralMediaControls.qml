pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

Item {
    id: root

    required property MediaPlayerSource source
    property bool playFirst: false
    property bool compact: false
    readonly property int gap: 8
    readonly property int skipSize: compact ? 48 : (playFirst ? 54 : 56)
    implicitWidth: (compact ? 92 : (playFirst ? 116 : 140)) + 2 * (skipSize + gap)
    implicitHeight: compact ? 54 : (playFirst ? 62 : 50)

    // Animate both skip widths together. Play takes the remainder, even
    // when a second press interrupts the return to the resting widths.
    readonly property int growShift: compact ? 16 : 26
    readonly property int shrinkShift: compact ? -6 : -8
    readonly property int playShrinkShift: compact ? -6 : -10
    property point shift: previous.down ? Qt.point(growShift, shrinkShift)
        : next.down ? Qt.point(shrinkShift, growShift)
        : play.down ? Qt.point(playShrinkShift, playShrinkShift) : Qt.point(0, 0)
    Behavior on shift {
        enabled: !Appearance.reducedMotion
        PropertyAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }

    component SkipButton: NeuralButton {
        anchors.verticalCenter: parent.verticalCenter
        height: root.playFirst ? root.skipSize : root.height
        buttonRadius: root.playFirst ? Math.min(width, height) / 2 : Math.min(width / 2, Appearance.rounding.large)
        horizontalPadding: 0
        interactionScale: 1
        iconSize: root.compact ? 24 : (root.playFirst ? 28 : 26)
        colBackground: root.source.colTonal
        colText: root.source.colOnTonal
        colLight: root.source.colAccent
        colBackgroundHover: ColorUtils.mix(colBackground, colText, 0.90)
        colBackgroundActive: ColorUtils.mix(colBackground, colText, 0.80)
    }

    SkipButton {
        id: previous
        x: root.playFirst ? play.width + root.gap : 0
        width: root.skipSize + root.shift.x
        lightIndex: root.playFirst ? 1 : 0
        materialIcon: "skip_previous"
        Accessible.name: Translation.tr("Previous")
        enabled: root.source.player?.canGoPrevious ?? false
        onClicked: root.source.previous()
    }

    NeuralButton {
        id: play
        x: root.playFirst ? 0 : previous.width + root.gap
        width: root.width - previous.width - next.width - 2 * root.gap
        height: root.height
        minimumWidth: 0
        interactionScale: 1
        lightIndex: root.playFirst ? 0 : 1
        tone: NeuralButton.Tone.Primary
        materialIcon: root.source.isPlaying ? "pause" : "play_arrow"
        colLight: root.source.colAccent
        iconSize: root.compact ? 30 : (root.playFirst ? 38 : 32)
        Accessible.name: root.source.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
        enabled: root.source.player?.canTogglePlaying ?? false
        onClicked: root.source.togglePlaying()
    }

    SkipButton {
        id: next
        anchors.right: parent.right
        width: root.skipSize + root.shift.y
        materialIcon: "skip_next"
        Accessible.name: Translation.tr("Next")
        enabled: root.source.player?.canGoNext ?? false
        onClicked: root.source.next()
    }
}
