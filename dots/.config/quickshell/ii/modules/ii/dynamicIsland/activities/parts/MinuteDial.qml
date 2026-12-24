pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * A ruler of minutes turned under a pointer: drag or flick it, scroll it, or click a tick.
 * The ticks rise under the pointer and under the mark, like a string being plucked.
 */
Item {
    id: dial

    property int value: 15
    property int to: 180
    property real step: 11
    property color color: Appearance.colors.colPrimary
    property color colMuted: Appearance.colors.colOnLayer0
    readonly property bool turning: strip.dragging || strip.flicking || strip.moving
    /** Turned by hand to a new minute. */
    signal turned(int minutes)

    implicitHeight: 88
    property bool ready: false

    function show(minutes) {
        dial.ready = false;
        strip.currentIndex = Math.max(0, Math.min(dial.to - 1, minutes - 1));
        strip.positionViewAtIndex(strip.currentIndex, ListView.Center);
        dial.ready = true;
    }
    Component.onCompleted: Qt.callLater(() => dial.show(dial.value))

    HoverHandler {
        id: hover
    }
    /** The pointer's bump, in ticks from the centre; it comes and goes, never jumps. */
    readonly property real hoverAt: (hover.point.position.x - dial.width / 2) / dial.step
    property real hoverLift: hover.hovered && !dial.turning ? 1 : 0
    Behavior on hoverLift {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(dial)
    }

    ListView {
        id: strip
        anchors.fill: parent
        orientation: ListView.Horizontal
        clip: true
        model: dial.to
        cacheBuffer: 60
        snapMode: ListView.SnapToItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: (strip.width - dial.step) / 2
        preferredHighlightEnd: (strip.width + dial.step) / 2
        highlightMoveDuration: Appearance.reducedMotion ? 0 : 220
        flickDeceleration: 2600
        maximumFlickVelocity: 3200
        boundsBehavior: Flickable.DragOverBounds
        onCurrentIndexChanged: {
            if (!dial.ready || strip.currentIndex < 0)
                return;
            dial.turned(strip.currentIndex + 1);
            if (!Appearance.reducedMotion)
                pluck.restart();
        }

        delegate: Item {
            id: tick
            required property int index
            readonly property int minute: tick.index + 1
            readonly property bool major: tick.minute % 5 === 0
            readonly property real offset: (tick.x - strip.contentX + dial.step / 2 - strip.width / 2) / dial.step
            readonly property real edge: {
                const t = Math.max(0, Math.min(1, (strip.width / 2 / dial.step - Math.abs(tick.offset)) / 5));
                return t * t * (3 - 2 * t);
            }
            readonly property real rise: Math.exp(-tick.offset * tick.offset / 5)
                + 0.55 * dial.hoverLift * Math.exp(-Math.pow(tick.offset - dial.hoverAt, 2) / 3)
            readonly property bool passed: tick.offset < 0.5
            width: dial.step
            height: strip.height
            opacity: tick.edge

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 50 - height / 2
                width: 3
                height: (tick.major ? 30 : 22) + 12 * Math.min(1, tick.rise)
                radius: 1.5
                antialiasing: true
                color: tick.passed ? dial.color : dial.colMuted
                opacity: tick.passed ? 1 : 0.34
            }
            StyledText {
                visible: tick.major
                anchors.horizontalCenter: parent.horizontalCenter
                y: 6 - 3 * Math.min(1, tick.rise)
                text: tick.minute
                font.family: Appearance.font.family.title
                font.pixelSize: Appearance.font.pixelSize.normal
                font.variableAxes: ({ "wght": 680, "wdth": 105, "ROND": 100 })
                font.features: ({ "tnum": 1 })
                color: tick.passed ? dial.color : dial.colMuted
                opacity: tick.passed ? 1 : 0.5
                scale: 1 + 0.22 * Math.min(1, tick.rise)
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: strip.currentIndex = tick.index
            }
        }
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property real pending: 0
        onWheel: event => {
            pending += event.angleDelta.y !== 0 ? event.angleDelta.y : -event.angleDelta.x;
            const notches = Math.trunc(pending / 60);
            if (notches === 0)
                return;
            pending -= notches * 60;
            strip.currentIndex = Math.max(0, Math.min(dial.to - 1, strip.currentIndex + notches));
        }
    }

    MaterialShape {
        id: mark
        anchors.horizontalCenter: parent.horizontalCenter
        y: dial.height - implicitSize
        implicitSize: 13
        shape: MaterialShape.Shape.Triangle
        color: dial.color
        transform: Scale {
            id: squash
            origin.x: mark.width / 2
            origin.y: mark.height
        }
        SequentialAnimation {
            id: pluck
            NumberAnimation { target: squash; property: "yScale"; to: 1.35; duration: 50; easing.type: Easing.OutQuad }
            NumberAnimation { target: squash; property: "yScale"; to: 1; duration: Appearance.animation.elementMoveEnter.duration; easing.type: Easing.OutBack; easing.overshoot: 3 }
        }
    }
}
