pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs.modules.common
import qs.modules.common.functions
import qs.services

// Playback updates do not move the thumb under a drag. Commit once on
// release, or immediately for a keyboard step.
Slider {
    id: root
    required property real seconds
    required property real duration
    required property bool seekable
    signal seek(real fraction)

    Accessible.name: Translation.tr("Seek")
    enabled: seekable
    hoverEnabled: true
    stepSize: 5 / Math.max(5, duration)
    readonly property bool timestamps: width >= 166
    readonly property real stampWidth: duration >= 3600 ? 50 : 34
    horizontalPadding: timestamps ? stampWidth + 5 : 4
    verticalPadding: 0
    implicitHeight: 24

    Binding on value {
        when: !root.pressed
        value: root.duration > 0 ? root.seconds / root.duration : 0
        restoreMode: Binding.RestoreNone
    }
    onMoved: if (!pressed) seek(value)
    onPressedChanged: if (!pressed && enabled) seek(value)
    HoverHandler { cursorShape: root.seekable ? Qt.PointingHandCursor : Qt.ArrowCursor }

    background: Item {
        anchors.fill: parent
        TileLabel {
            width: root.stampWidth
            height: parent.height
            visible: root.timestamps
            font.pixelSize: Appearance.font.pixelSize.smaller
            text: StringUtils.friendlyTimeForSeconds(root.value * root.duration)
        }
        Rectangle {
            x: root.leftPadding
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, root.availableWidth)
            height: 5
            radius: height / 2
            color: Qt.alpha(Appearance.colors.colOnSurface, 0.15)
            Rectangle {
                height: parent.height
                width: parent.width * root.visualPosition
                radius: parent.radius
                color: Appearance.colors.colPrimary
            }
        }
        TileLabel {
            width: root.stampWidth
            height: parent.height
            anchors.right: parent.right
            visible: root.timestamps
            horizontalAlignment: Text.AlignRight
            font.pixelSize: Appearance.font.pixelSize.smaller
            text: StringUtils.friendlyTimeForSeconds(root.duration)
        }
    }
    handle: Rectangle {
        visible: root.seekable
        x: root.leftPadding + root.visualPosition * root.availableWidth - width / 2
        y: (root.height - height) / 2
        width: 6
        height: root.hovered || root.visualFocus || root.pressed ? 20 : 14
        radius: width / 2
        color: Appearance.colors.colOnSurface
        Behavior on height {
            enabled: !Appearance.reducedMotion
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
    }
}
