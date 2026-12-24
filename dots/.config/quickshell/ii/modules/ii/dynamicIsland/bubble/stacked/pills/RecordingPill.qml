pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.indicators

/** A recording as a filled chip: the dot and the time rolling. A circle with the dot behind another. */
Item {
    id: recording
    required property var host
    readonly property int seconds: Persistent.states.screenRecord?.seconds || 0
    /** On hold: the chip gives up its red and the dot its roundness. */
    readonly property bool paused: Persistent.states.screenRecord?.paused === true
    property color ink: recording.paused ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnErrorContainer
    Behavior on ink {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(recording)
    }
    readonly property string timeText: {
        const s = recording.seconds;
        const hours = Math.floor(s / 3600);
        const clock = String(Math.floor((s % 3600) / 60)).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0");
        return hours > 0 ? String(hours) + ":" + clock : clock;
    }
    readonly property real preferredWidth: Math.max(Math.round(recording.host.diameter * 2.3),
        dot.width + 7 + time.implicitWidth + 2 * recording.host.endPadding + 4)
    readonly property var heroItems: [dot, time]
    readonly property color newsColor: recording.ink
    /** 1 as a pill, 0 as a circle: the dot travels to the middle as the time goes. */
    property real spread: recording.host.compact ? 0 : 1
    Behavior on spread {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(recording)
    }

    PillRim {
        id: chip
        x: recording.host.toRight ? 0 : recording.width - chip.width
        width: Math.max(recording.host.diameter, recording.host.handOff > 0
            ? Math.min(recording.host.width, recording.host.revealedWidth) : recording.host.revealedWidth / recording.host.swell)
        height: recording.host.diameter
        fill: recording.paused ? Appearance.colors.colSecondaryContainer : Appearance.colors.colErrorContainer
        Behavior on fill {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(chip)
        }
        opacity: 1 - Math.min(1, recording.host.handOff / 0.35)
    }

    Rectangle {
        id: dot
        readonly property real inPill: (recording.preferredWidth - dot.width - 7 - time.implicitWidth) / 2
        x: (recording.host.diameter - dot.width) / 2 * (1 - recording.spread) + dot.inPill * recording.spread
        anchors.verticalCenter: parent.verticalCenter
        width: Math.round(recording.host.diameter * 0.28)
        height: dot.width
        radius: recording.paused ? 2 : dot.width / 2
        color: recording.ink
        Behavior on radius {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(dot)
        }
    }

    RecordTimerText {
        id: time
        anchors.verticalCenter: parent.verticalCenter
        x: dot.inPill + dot.width + 7
        value: recording.timeText
        pixelSize: Appearance.font.pixelSize.small
        colText: recording.ink
        animate: !Appearance.reducedMotion && !recording.host.compact
        opacity: recording.spread
        visible: opacity > 0
    }
}
