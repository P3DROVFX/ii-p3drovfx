pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

Item {
    id: root

    property var session: null
    property var window: null
    property bool forceHover: false

    signal closeRequested()

    readonly property bool isPlaying: root.session ? root.session.isPlaying : false
    readonly property bool compact: root.width < 300
    readonly property int btnSize: root.compact ? 30 : 36
    readonly property int btnMargin: root.compact ? 10 : 12
    readonly property real progress: (root.session && root.session.duration > 0)
        ? Math.max(0, Math.min(1, root.session.position / root.session.duration))
        : 0
    readonly property bool showChrome: root.forceHover || hoverHandler.hovered

    HoverHandler {
        id: hoverHandler
    }

    // Picture interaction: move cursor (open/closed hand), double-click to return to window, Ctrl+wheel resize
    MouseArea {
        id: pictureArea
        anchors.fill: parent
        z: 1
        acceptedButtons: Qt.LeftButton
        cursorShape: dragHandler.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        onDoubleClicked: {
            if (root.session)
                root.session.togglePip();
        }
    }

    // Drag anywhere on the picture to move the PiP window
    DragHandler {
        id: dragHandler
        target: null
        onActiveChanged: {
            if (active && root.window && typeof root.window.startSystemMove === "function")
                root.window.startSystemMove();
        }
    }

    // Ctrl + scroll wheel resizes PiP in 10% steps (coalesced in StageSession)
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        acceptedModifiers: Qt.ControlModifier
        onWheel: event => {
            if (root.session && typeof root.session.scalePip === "function")
                root.session.scalePip(event.angleDelta.y > 0 ? 1.1 : 0.9);
            event.accepted = true;
        }
    }

    // Edge resize zones (8 px thick, kept clear of 28 px corners)
    Repeater {
        model: [
            { edge: Qt.TopEdge, kind: "top", cursor: Qt.SizeVerCursor },
            { edge: Qt.BottomEdge, kind: "bottom", cursor: Qt.SizeVerCursor },
            { edge: Qt.LeftEdge, kind: "left", cursor: Qt.SizeHorCursor },
            { edge: Qt.RightEdge, kind: "right", cursor: Qt.SizeHorCursor }
        ]

        MouseArea {
            required property var modelData
            x: modelData.kind === "right" ? (root.width - 8) : (modelData.kind === "left" ? 0 : 28)
            y: modelData.kind === "bottom" ? (root.height - 8) : (modelData.kind === "top" ? 0 : 28)
            width: (modelData.kind === "left" || modelData.kind === "right") ? 8 : Math.max(0, root.width - 56)
            height: (modelData.kind === "top" || modelData.kind === "bottom") ? 8 : Math.max(0, root.height - 56)
            cursorShape: modelData.cursor
            z: 5
            onPressed: {
                if (root.window && typeof root.window.startSystemResize === "function")
                    root.window.startSystemResize(modelData.edge);
            }
        }
    }

    // Corner resize handles (28 px)
    Repeater {
        model: [
            { edge: Qt.TopEdge | Qt.LeftEdge, ax: 0, ay: 0, cursor: Qt.SizeFDiagCursor },
            { edge: Qt.TopEdge | Qt.RightEdge, ax: 1, ay: 0, cursor: Qt.SizeBDiagCursor },
            { edge: Qt.BottomEdge | Qt.LeftEdge, ax: 0, ay: 1, cursor: Qt.SizeBDiagCursor },
            { edge: Qt.BottomEdge | Qt.RightEdge, ax: 1, ay: 1, cursor: Qt.SizeFDiagCursor }
        ]

        MouseArea {
            required property var modelData
            width: 28
            height: 28
            x: modelData.ax === 0 ? 0 : root.width - width
            y: modelData.ay === 0 ? 0 : root.height - height
            cursorShape: modelData.cursor
            z: 5
            onPressed: {
                if (root.window && typeof root.window.startSystemResize === "function")
                    root.window.startSystemResize(modelData.edge);
            }
        }
    }

    // Bottom-right resize grip on hover (two rounded diagonal strokes, no border)
    Item {
        visible: opacity > 0.01
        opacity: root.showChrome ? 1.0 : 0.0
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 6
        anchors.bottomMargin: 8
        width: 16
        height: 16
        z: 6

        Behavior on opacity {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationFast
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveFast
            }
        }

        Rectangle {
            width: 13
            height: 4
            radius: 2
            rotation: -45
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: -1
            anchors.verticalCenterOffset: -1
            color: VideoStyle.colPill
            opacity: 0.72
        }
        Rectangle {
            width: 11
            height: 2
            radius: 1
            rotation: -45
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: -1
            anchors.verticalCenterOffset: -1
            color: VideoStyle.colText
        }
        Rectangle {
            width: 7
            height: 4
            radius: 2
            rotation: -45
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: 3
            anchors.verticalCenterOffset: 3
            color: VideoStyle.colPill
            opacity: 0.72
        }
        Rectangle {
            width: 5
            height: 2
            radius: 1
            rotation: -45
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: 3
            anchors.verticalCenterOffset: 3
            color: VideoStyle.colText
        }
    }

    // Top-left return from PiP button (wins over resize corner inside its circle)
    VideoIconButton {
        visible: opacity > 0.01
        opacity: root.showChrome ? 1.0 : 0.0
        scale: VideoStyle.reducedMotion ? 1.0 : (root.showChrome ? 1.0 : 0.9)
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.margins: root.btnMargin
        z: 10
        size: root.btnSize
        iconSize: root.compact ? 17 : 20
        kind: "tonal"
        iconName: "open_in_full"
        tooltipText: Translation.tr("Return to window")
        onClicked: if (root.session) root.session.togglePip()

        Behavior on opacity {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationFast
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveFast
            }
        }
        Behavior on scale {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationSmall
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveSmall
            }
        }
    }

    // Top-right close button (wins over resize corner inside its circle)
    VideoIconButton {
        visible: opacity > 0.01
        opacity: root.showChrome ? 1.0 : 0.0
        scale: VideoStyle.reducedMotion ? 1.0 : (root.showChrome ? 1.0 : 0.9)
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: root.btnMargin
        z: 10
        size: root.btnSize
        iconSize: root.compact ? 17 : 20
        kind: "tonal"
        iconName: "close"
        tooltipText: Translation.tr("Close")
        onClicked: root.closeRequested()

        Behavior on opacity {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationFast
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveFast
            }
        }
        Behavior on scale {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationSmall
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveSmall
            }
        }
    }

    // Centred play/pause button
    VideoPlayButton {
        visible: opacity > 0.01
        opacity: root.showChrome ? 1.0 : 0.0
        scale: VideoStyle.reducedMotion ? 1.0 : (root.showChrome ? 1.0 : 0.9)
        anchors.centerIn: parent
        z: 10
        playing: root.isPlaying
        buttonWidth: root.compact ? 44 : 56
        buttonHeight: root.compact ? 38 : 48
        iconSize: root.compact ? 22 : 26
        onClicked: if (root.session) root.session.togglePlay()

        Behavior on opacity {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationFast
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveFast
            }
        }
        Behavior on scale {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationSmall
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveSmall
            }
        }
    }

    // 4 px progress line along bottom edge
    Rectangle {
        visible: opacity > 0.01
        opacity: root.showChrome ? 1.0 : 0.0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 4
        z: 4
        color: VideoStyle.colTrack

        Behavior on opacity {
            enabled: !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationFast
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveFast
            }
        }

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.round(parent.width * root.progress)
            color: VideoStyle.colPrimary
        }
    }
}
