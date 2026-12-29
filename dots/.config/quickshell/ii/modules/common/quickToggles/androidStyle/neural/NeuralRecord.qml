pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common
import qs.modules.common.widgets

// The cover keeps its square aspect. Sliding the sleeve exposes the record
// and its progress arc, without a mask, a spinning texture or a blur layer.
Item {
    id: root

    required property string imageSource
    required property bool lifted
    required property real progress
    readonly property bool hasCover: sleeve.status === Image.Ready
    readonly property real side: Math.min(height, hasCover ? width * 0.75 : width)
    property real reveal: lifted ? 1 : 0
    Behavior on reveal {
        enabled: !Appearance.reducedMotion
        NumberAnimation {
            duration: Appearance.animation.elementMoveEnter.duration
            easing.type: Easing.OutCubic
        }
    }
    NeuralInset {
        id: vinyl
        x: root.hasCover ? parent.width - width - (1 - root.reveal) * width * 0.16 : (parent.width - width) / 2
        anchors.verticalCenter: parent.verticalCenter
        width: root.side
        height: width
        fill: Appearance.colors.colSecondaryContainer
        ink: Appearance.colors.colOnSecondaryContainer
        highlighted: root.lifted

        Repeater {
            model: root.side >= 45 ? 3 : 1
            delegate: Rectangle {
                required property int index
                anchors.centerIn: parent
                width: parent.width * (0.82 - index * 0.11)
                height: width
                radius: width / 2
                color: "transparent"
                border.color: Qt.alpha(vinyl.ink, 0.22)
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: parent.width * 0.5
            height: width
            radius: width / 2
            color: Appearance.colors.colPrimary
            MaterialSymbol {
                anchors.centerIn: parent
                text: "music_note"
                color: Appearance.colors.colOnPrimary
                iconSize: Math.round(parent.width * 0.78)
                fill: 1
                rotation: -12 + root.reveal * 26
            }
        }
        GaugeArc {
            visible: root.progress >= 0
            anchors.fill: parent
            start: root.hasCover ? -80 : -90
            span: root.hasCover ? 156 : 360
            fraction: root.progress
            thickness: Math.max(2, Math.round(width * 0.04))
        }
    }
    Image {
        id: sleeve
        anchors.verticalCenter: parent.verticalCenter
        width: root.side * 0.91
        height: width
        x: width * (0.048 - root.reveal * 0.035)
        rotation: -4 - root.reveal * 3
        source: root.imageSource
        sourceSize: Qt.size(384, 384)
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        mipmap: true
        visible: root.hasCover
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.color: Qt.alpha(Appearance.colors.colOnSurface, 0.18)
        }
    }
}
