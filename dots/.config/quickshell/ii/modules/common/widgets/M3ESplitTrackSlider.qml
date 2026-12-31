pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * Material 3 Expressive split-track slider with tall vertical handle and floating value pill.
 * Matches Expressive File Manager's TileSlider (FolderView.tsx).
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
RowLayout {
    id: root

    property real from: 88
    property real to: 240
    property real value: 146
    property real stepSize: 8
    property string leadingIcon: "photo_size_select_small"
    property string trailingIcon: "photo_size_select_large"
    property real trackWidth: 150
    property string valueSuffix: ""
    property bool snapToStep: false

    signal moved(real newValue)
    signal committed(real finalValue)

    readonly property real fraction: Math.max(0, Math.min(1, (to > from) ? ((value - from) / (to - from)) : 0))
    readonly property bool dragging: dragArea.pressed

    spacing: 8

    MaterialSymbol {
        visible: root.leadingIcon.length > 0
        text: root.leadingIcon
        iconSize: 18
        color: Appearance.colors.colSubtext
    }

    Item {
        id: trackHost
        implicitWidth: root.trackWidth
        implicitHeight: 36

        readonly property real handleX: Math.round(root.fraction * width)

        // Left active track
        Rectangle {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            height: 16
            width: Math.max(0, trackHost.handleX - 6)
            topLeftRadius: 8
            bottomLeftRadius: 8
            topRightRadius: 4
            bottomRightRadius: 4
            color: Appearance.colors.colPrimary
        }

        // Right inactive track
        Rectangle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: 16
            width: Math.max(0, parent.width - (trackHost.handleX + 6))
            topLeftRadius: 4
            bottomLeftRadius: 4
            topRightRadius: 8
            bottomRightRadius: 8
            color: Appearance.colors.colSecondaryContainer
        }

        // Vertical expressive handle (4px idle -> 2px while dragging)
        Rectangle {
            x: trackHost.handleX - width / 2
            anchors.verticalCenter: parent.verticalCenter
            width: root.dragging ? 2 : 4
            height: 36
            radius: 2
            color: Appearance.colors.colPrimary

            Behavior on width {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }

        // Floating value pill while dragging
        Rectangle {
            visible: root.dragging
            x: Math.max(-8, Math.min(parent.width - width + 8, trackHost.handleX - width / 2))
            y: -36
            implicitWidth: valLbl.implicitWidth + 18
            implicitHeight: 28
            radius: 14
            color: Appearance.m3colors.m3surfaceBright
            z: 20

            StyledText {
                id: valLbl
                anchors.centerIn: parent
                text: String(Math.round(root.value)) + root.valueSuffix
                font.pixelSize: 13
                font.weight: Font.Bold
                color: Appearance.colors.colOnSurface
            }
        }

        MouseArea {
            id: dragArea
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            preventStealing: true

            function updateFromX(mx: real): void {
                const t = Math.max(0, Math.min(1, mx / Math.max(1, width)));
                const raw = root.from + t * (root.to - root.from);
                const stepped = (root.snapToStep && root.stepSize > 0)
                    ? (root.from + Math.round((raw - root.from) / root.stepSize) * root.stepSize)
                    : raw;
                const v = Math.max(root.from, Math.min(root.to, Math.round(stepped)));
                if (v !== root.value) {
                    root.value = v;
                    root.moved(v);
                }
            }

            onPressed: mouse => updateFromX(mouse.x)
            onPositionChanged: mouse => {
                if (pressed)
                    updateFromX(mouse.x);
            }
            onReleased: root.committed(root.value)
            onCanceled: root.committed(root.value)
            onWheel: wheel => {
                const delta = wheel.angleDelta.y > 0 ? root.stepSize : -root.stepSize;
                const v = Math.max(root.from, Math.min(root.to, Math.round(root.value + delta)));
                if (v !== root.value) {
                    root.value = v;
                    root.moved(v);
                    root.committed(v);
                }
            }
        }
    }

    MaterialSymbol {
        visible: root.trailingIcon.length > 0
        text: root.trailingIcon
        iconSize: 20
        color: Appearance.colors.colSubtext
    }
}
