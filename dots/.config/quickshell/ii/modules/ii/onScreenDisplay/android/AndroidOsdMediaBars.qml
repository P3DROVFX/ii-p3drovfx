pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/** The pill's last glyph: three dots, or a small waveform that moves while media plays. */
Item {
    id: root

    property bool playing: false
    property color color: Appearance.colors.colPrimary
    readonly property var heights: [4, 10, 7, 16, 9]

    implicitWidth: AndroidOsdStyle.iconSize
    implicitHeight: AndroidOsdStyle.iconSize

    MaterialSymbol {
        anchors.centerIn: parent
        text: "more_horiz"
        iconSize: AndroidOsdStyle.iconSize
        color: root.color
        opacity: root.playing ? 0 : 1
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
    }

    Row {
        anchors.centerIn: parent
        height: parent.height
        spacing: 2
        opacity: root.playing ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }

        Repeater {
            model: root.heights

            Rectangle {
                id: bar
                required property real modelData
                required property int index
                property real level: 1

                anchors.verticalCenter: parent.verticalCenter
                width: 2
                height: Math.max(width, bar.modelData * bar.level)
                radius: width / 2
                color: root.color

                SequentialAnimation on level {
                    running: root.playing && root.visible && !Appearance.reducedMotion
                    loops: Animation.Infinite
                    NumberAnimation {
                        to: 0.35
                        duration: 320 + bar.index * 70
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        to: 1
                        duration: 320 + bar.index * 70
                        easing.type: Easing.InOutSine
                    }
                }
            }
        }
    }
}
