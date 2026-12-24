import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.indicators

/**
 * A live card's clock: big rounded digits that roll, with a quieter tail (hundredths).
 * It is placed by `target`, the rectangle it has to fit in, and travels between them, so
 * one clock crosses from one page of a card to the next.
 */
Item {
    id: time

    property string value: "00:00"
    property string tail: ""
    property bool countsDown: false
    property real pixelSize: 58
    property color color: Appearance.colors.colOnLayer0
    /** Where it goes: { x, width, middle, align } with align -1 left, 0 centre, 1 right. */
    property var target: ({ x: 0, width: 100, middle: 30, align: 0 })
    property bool settled: false

    readonly property real fit: Math.min(1, time.target.width / Math.max(1, time.implicitWidth))

    implicitWidth: digits.implicitWidth + (time.tail !== "" ? tailText.implicitWidth + 2 : 0)
    implicitHeight: digits.implicitHeight
    width: time.implicitWidth
    height: time.implicitHeight
    transformOrigin: Item.TopLeft
    scale: time.fit
    x: time.target.x + (time.target.width - time.implicitWidth * time.fit) * (time.target.align + 1) / 2
    y: time.target.middle - time.implicitHeight * time.fit / 2

    Component.onCompleted: Qt.callLater(() => time.settled = true)
    Behavior on x {
        enabled: time.settled && !Appearance.reducedMotion
        animation: Appearance.animation.elementMove.numberAnimation.createObject(time)
    }
    Behavior on y {
        enabled: time.settled && !Appearance.reducedMotion
        animation: Appearance.animation.elementMove.numberAnimation.createObject(time)
    }
    Behavior on scale {
        enabled: time.settled && !Appearance.reducedMotion
        animation: Appearance.animation.elementMove.numberAnimation.createObject(time)
    }

    /** A start, for a second that matters or a value that was just changed by hand. */
    function pulse() {
        if (!Appearance.reducedMotion)
            beat.restart();
    }
    SequentialAnimation {
        id: beat
        NumberAnimation { target: body; property: "scale"; to: 1.07; duration: Appearance.animation.elementMoveSnap.duration / 2; easing.type: Easing.OutQuad }
        NumberAnimation { target: body; property: "scale"; to: 1; duration: Appearance.animation.elementMoveEnter.duration; easing.type: Easing.OutBack; easing.overshoot: 2 }
    }

    Behavior on color {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(time)
    }

    Item {
        id: body
        anchors.fill: parent
        RecordTimerText {
            id: digits
            value: time.value
            pixelSize: time.pixelSize
            axes: ({ "wght": 760, "wdth": 108, "ROND": 100 })
            colText: time.color
            countsDown: time.countsDown
            roll: 0.24
            animate: !Appearance.reducedMotion
        }
        StyledText {
            id: tailText
            visible: time.tail !== ""
            x: digits.implicitWidth + 2
            y: digits.implicitHeight * 0.795 - implicitHeight * 0.795
            text: time.tail
            font.family: Appearance.font.family.title
            font.pixelSize: Math.round(time.pixelSize * 0.56)
            font.variableAxes: ({ "wght": 640, "wdth": 108, "ROND": 100 })
            font.features: ({ "tnum": 1 })
            color: time.color
            opacity: 0.62
        }
    }
}
