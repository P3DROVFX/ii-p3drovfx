pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * One of a few modes, chosen by sliding a lit thumb along a track: click a mode, drag
 * across them, or scroll. The thumb stretches towards where it goes, its leading edge
 * first, and says the name of what it rests on; the others are their icons.
 *
 * The choice is shown at once and sent when the hand settles, so crossing two modes to
 * reach a third does not send the device through all of them. If the device never takes
 * it, the thumb goes back to what the device says.
 */
Item {
    id: slider

    /** [{ key, icon, label }]; `image` in place of `icon` for a mark of its own, `alert` for a dot on it. */
    property var modes: []
    property string current: ""
    property int tone: NeuralButton.Tone.Primary
    signal picked(string key)

    property string shown: slider.current
    readonly property int shownIndex: Math.max(0, slider.modes.findIndex(mode => mode.key === slider.shown))
    readonly property int count: slider.modes.length
    readonly property real pad: 4
    readonly property real room: slider.width - 2 * slider.pad
    /** The narrow ones; the chosen one has the rest. */
    readonly property real narrow: Math.min(64, slider.room / (slider.count + 2.7))

    implicitHeight: 56

    onCurrentChanged: {
        if (!settle.running && !hand.pressed) {
            slider.shown = slider.current;
            slider.travel(false);
        }
    }
    onRoomChanged: slider.travel(true)
    onCountChanged: slider.travel(true)

    function slotX(index) {
        return slider.pad + index * slider.narrow + (index > slider.shownIndex ? slider.room - slider.count * slider.narrow : 0);
    }
    function slotWidth(index) {
        return index === slider.shownIndex ? slider.room - (slider.count - 1) * slider.narrow : slider.narrow;
    }
    function indexAt(x) {
        for (let i = slider.count - 1; i > 0; i--) {
            if (x >= slider.slotX(i))
                return i;
        }
        return 0;
    }
    function choose(index) {
        const mode = slider.modes[Math.max(0, Math.min(slider.count - 1, index))];
        if (!mode || mode.key === slider.shown)
            return;
        slider.shown = mode.key;
        slider.travel(false);
        settle.restart();
    }
    function travel(atOnce) {
        const from = thumb.x, x = slider.slotX(slider.shownIndex), end = x + slider.slotWidth(slider.shownIndex);
        leftEdge.stop();
        rightEdge.stop();
        if (atOnce || Appearance.reducedMotion) {
            thumb.start = x;
            thumb.end = end;
            return;
        }
        const quick = Appearance.animation.elementMoveFast.duration, slow = Appearance.animation.elementMoveEnter.duration;
        leftEdge.duration = x < from ? quick : slow;
        rightEdge.duration = x < from ? slow : quick;
        leftEdge.to = x;
        rightEdge.to = end;
        leftEdge.start();
        rightEdge.start();
    }

    Timer {
        id: settle
        interval: 220
        onTriggered: {
            if (hand.pressed) {
                settle.restart();
                return;
            }
            if (slider.shown !== slider.current) {
                slider.picked(slider.shown);
                refusal.restart();
            }
        }
    }
    Timer {
        id: refusal
        interval: 4000
        onTriggered: {
            if (slider.shown !== slider.current && !settle.running) {
                slider.shown = slider.current;
                slider.travel(false);
            }
        }
    }
    NumberAnimation { id: leftEdge; target: thumb; property: "start"; easing.type: Easing.OutCubic }
    NumberAnimation { id: rightEdge; target: thumb; property: "end"; easing.type: Easing.OutCubic }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Appearance.colors.colSurfaceContainerHighest
    }
    NeuralButton {
        id: thumb
        property real start: slider.pad
        property real end: slider.pad + slider.narrow
        x: thumb.start
        y: slider.pad
        width: Math.max(slider.narrow, thumb.end - thumb.start)
        height: slider.height - 2 * slider.pad
        minimumWidth: 0
        horizontalPadding: 0
        buttonRadius: height / 2
        tone: slider.tone
        focusPolicy: Qt.NoFocus
        Accessible.ignored: true
    }

    Repeater {
        model: slider.modes
        delegate: Item {
            id: slot
            required property var modelData
            required property int index
            readonly property bool selected: slot.index === slider.shownIndex
            readonly property bool hovered: pointer.hovered
            readonly property color ink: slot.selected ? thumb.colText : Appearance.colors.colOnSurfaceVariant
            x: slider.slotX(slot.index)
            width: slider.slotWidth(slot.index)
            height: slider.height
            Behavior on x {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(slot)
            }
            Behavior on width {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(slot)
            }

            Accessible.role: Accessible.RadioButton
            Accessible.name: slot.modelData.label
            Accessible.checked: slot.selected

            HoverHandler {
                id: pointer
                // The thumb answers the pointer itself.
                enabled: !slot.selected
            }
            StyledToolTip {
                text: slot.modelData.label
                extraVisibleCondition: !slot.selected && !hand.pressed
            }
            Row {
                anchors.centerIn: parent
                spacing: 8
                CustomIcon {
                    id: mark
                    visible: (slot.modelData.image ?? "") !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    width: 22
                    height: 22
                    source: slot.modelData.image ?? ""
                    colorize: true
                    color: slot.ink
                    scale: glyph.scale
                    Rectangle {
                        visible: slot.modelData.alert === true
                        x: parent.width - 6
                        y: -4
                        width: 10
                        height: 10
                        radius: 5
                        color: Appearance.m3colors.m3error
                    }
                }
                MaterialSymbol {
                    id: glyph
                    visible: !mark.visible
                    anchors.verticalCenter: parent.verticalCenter
                    text: slot.modelData.icon || "tune"
                    iconSize: 24
                    fill: slot.selected ? 1 : 0
                    color: slot.ink
                    scale: slot.hovered ? 1.18 : 1
                    Behavior on scale {
                        enabled: !Appearance.reducedMotion
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(glyph)
                    }
                    Behavior on color {
                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(glyph)
                    }
                }
                StyledText {
                    id: caption
                    anchors.verticalCenter: parent.verticalCenter
                    visible: slot.selected
                    width: Math.min(implicitWidth, slider.room - (slider.count - 1) * slider.narrow - 32 - 28)
                    text: slot.modelData.label
                    elide: Text.ElideRight
                    font.family: Appearance.font.family.title
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 780, wdth: 108 })
                    color: slot.ink
                    opacity: slot.selected ? 1 : 0
                    Behavior on opacity {
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(caption)
                    }
                }
            }
        }
    }

    MouseArea {
        id: hand
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        property real from: 0
        property bool dragged: false
        property int pending: 0
        onPressed: mouse => {
            hand.from = mouse.x;
            hand.dragged = false;
        }
        onPositionChanged: mouse => {
            if (Math.abs(mouse.x - hand.from) > 8)
                hand.dragged = true;
            if (hand.dragged)
                slider.choose(slider.indexAt(mouse.x));
        }
        onReleased: mouse => {
            if (!hand.dragged)
                slider.choose(slider.indexAt(mouse.x));
        }
        onWheel: wheel => {
            hand.pending += wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
            const notches = Math.trunc(hand.pending / 120);
            hand.pending -= notches * 120;
            if (notches !== 0)
                slider.choose(slider.shownIndex - notches);
        }
    }
}
