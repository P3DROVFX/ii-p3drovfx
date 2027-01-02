pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common

/**
 * A voice as bars, the newest coming in on the right and the oldest leaving on the left,
 * both out of focus. Heard, it stays where it stopped and a light reads along it until the
 * words are out.
 *
 * With no levels to show it breathes as one instead of making a voice up.
 */
Item {
    id: wave

    /** 0 to 1 each, oldest first. */
    property var levels: []
    /** The microphone is open. */
    property bool live: false
    /** What was said is being read. */
    property bool reading: false
    property int count: 40
    property real barWidth: 5
    property color color: Appearance.colors.colPrimary
    property color colQuiet: Appearance.colors.colSecondaryContainer
    /** How far in from each side the bars are out of focus, and by how much at the edge. */
    property real blurBand: 76
    property real blurRadius: 13

    /** Kept free above and below the bars, for the blur to spill into. */
    property real room: 6
    readonly property bool hasLevels: wave.levels.length > 0
    readonly property real step: (wave.width - wave.barWidth) / Math.max(1, wave.count - 1)
    implicitHeight: 48

    layer.enabled: wave.visible && GraphicsInfo.api !== GraphicsInfo.Software
    layer.effect: EdgeBlur {
        band: wave.blurBand
        maxRadius: wave.blurRadius
        edgeOpacity: 0
    }

    /** The breath, 0 to 1. */
    property real breath: 0.4
    SequentialAnimation on breath {
        running: wave.live && !wave.hasLevels && wave.visible && !Appearance.reducedMotion
        loops: Animation.Infinite
        NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
        NumberAnimation { to: 0.25; duration: 900; easing.type: Easing.InOutSine }
    }
    /** Where the light is, in bars; it starts and ends past the last ones. */
    property real light: -6
    NumberAnimation on light {
        running: wave.reading && wave.visible && !Appearance.reducedMotion
        loops: Animation.Infinite
        from: -6
        to: wave.count + 6
        duration: 3 * Appearance.animation.elementMoveEnter.duration
    }

    Repeater {
        model: wave.count
        delegate: Rectangle {
            id: bar
            required property int index
            readonly property real level: {
                if (!wave.hasLevels)
                    return wave.live ? 0.28 * wave.breath : 0;
                return Math.max(0, Math.min(1, wave.levels[wave.levels.length - wave.count + bar.index] ?? 0));
            }
            readonly property real lit: !wave.reading ? 1
                : Appearance.reducedMotion ? 0.5 : Math.exp(-Math.pow(bar.index - wave.light, 2) / 14)
            x: bar.index * wave.step
            anchors.verticalCenter: parent.verticalCenter
            width: wave.barWidth
            height: wave.barWidth + (wave.height - 2 * wave.room - wave.barWidth) * bar.level
            radius: width / 2
            antialiasing: true
            color: Qt.tint(wave.colQuiet, Qt.alpha(wave.color, bar.lit))
            Behavior on height {
                enabled: wave.hasLevels && !Appearance.reducedMotion
                NumberAnimation { duration: 70; easing.type: Easing.OutQuad }
            }
        }
    }
}
