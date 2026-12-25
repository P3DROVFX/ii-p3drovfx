pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.bubble
import qs.modules.ii.dynamicIsland.core
import "StackOrder.js" as Order

/**
 * One bubble of a pile: what it is, how the pointer is holding it, and where the pile's
 * simulation has put it. It has no motion of its own: `BubbleStack` steps every bubble,
 * bond and body on one clock and writes the pose here.
 */
Item {
    id: bubble

    /** The BubbleStack. Untyped: the two files name each other. */
    required property var stack
    required property string activityId

    /** Its place in the pile, 0 in front; -1 once it has left and is only going home. */
    readonly property int rank: bubble.stack.shownIds.indexOf(bubble.activityId)
    readonly property bool isCounter: bubble.activityId === Order.MORE_ID
    readonly property bool present: bubble.rank >= 0 && bubble.stack.out
    /** In front, whole, and the one whose card opens. */
    readonly property bool focused: bubble.rank === 0
    /** What it has to say right now, in front of the pile; null otherwise. */
    readonly property var news: bubble.focused && bubble.stack.news?.id === bubble.activityId ? bubble.stack.news : null
    onNewsChanged: if (bubble.news) bubble.stack.excite(bubble)
    readonly property bool reducedToCircle: !bubble.focused || bubble.isCounter

    // ── The pose, written by the simulation ──────────────────────────────────
    /** Distances from the body's edge, outwards; the edge itself moves with the island. */
    property real offset: 0
    property real drift: 0
    property real liveWidth: bubble.stack.diameter
    property real liveHeight: bubble.stack.diameter
    property real presence: 0
    property real scaleX: 1
    property real scaleY: 1
    property real melt: 0
    readonly property real centerX: bubble.stack.edge + bubble.stack.direction * bubble.offset
    /** The bubble's own line; a card grows down from the same top edge. */
    readonly property real centerY: bubble.stack.centerY + bubble.drift
        + (bubble.liveHeight - bubble.stack.diameter) / 2
    readonly property real shapeWidth: Math.max(0, bubble.liveWidth * bubble.presence)
    readonly property real shapeHeight: Math.max(0, bubble.liveHeight * bubble.presence)
    readonly property real radius: Math.min(bubble.liveHeight / 2, Appearance.rounding.large) * bubble.presence

    /** For the shaders: where, how large, how stretched. */
    readonly property vector4d shape: Qt.vector4d(bubble.centerX, bubble.centerY, bubble.shapeWidth, bubble.shapeHeight)
    readonly property vector4d form: Qt.vector4d(bubble.scaleX, bubble.scaleY, bubble.radius, bubble.melt)

    /** The spring state, private to the simulation. */
    property var sim: null

    // ── What it wants ────────────────────────────────────────────────────────
    readonly property alias card: face
    readonly property real wantedWidth: bubble.isCounter ? bubble.stack.diameter
        : bubble.primed ? bubble.stack.primedSize : face.wantedWidth
    readonly property real wantedHeight: bubble.isCounter ? bubble.stack.diameter
        : bubble.primed ? bubble.stack.primedSize : face.wantedHeight
    readonly property bool isExpanded: !bubble.isCounter && face.isExpanded
    onWantedWidthChanged: bubble.stack.wake()
    onWantedHeightChanged: bubble.stack.wake()
    onIsExpandedChanged: bubble.stack.wake()

    // ── The hand on it ───────────────────────────────────────────────────────
    readonly property bool hovered: face.hovered && !touch.dragging
    readonly property bool pressed: touch.pressed
    readonly property bool dragging: touch.dragging
    /** From its resting centre, -1 to 1 of its half size. */
    readonly property real leanX: bubble.hovered && !bubble.isExpanded
        ? Math.max(-1, Math.min(1, face.pointerPosition.position.x / Math.max(1, touch.width) * 2 - 1)) : 0
    readonly property real leanY: bubble.hovered && !bubble.isExpanded
        ? Math.max(-1, Math.min(1, face.pointerPosition.position.y / Math.max(1, touch.height) * 2 - 1)) : 0
    readonly property real dragX: touch.dragging ? touch.pulledX : 0
    readonly property real dragY: touch.dragging ? touch.pulledY : 0
    onHoveredChanged: bubble.stack.wake()
    onPressedChanged: bubble.stack.wake()
    onLeanXChanged: bubble.stack.wake()
    onLeanYChanged: bubble.stack.wake()
    onDragXChanged: bubble.stack.wake()
    onDragYChanged: bubble.stack.wake()
    onRankChanged: bubble.stack.wake()

    /**
     * Behind the front one, with the pointer resting on it for longer than the front one
     * takes to open: it grows over its neighbours, and one click brings it forward open
     * instead of only forward. Nothing else in the pile moves for it, so it cannot slide
     * out from under the pointer that grew it.
     */
    property bool primed: false
    readonly property bool mayPrime: bubble.rank > 0 && bubble.present && !bubble.isCounter && face.canExpand
        && bubble.stack.mayExpand && bubble.stack.lifted === null
    readonly property bool resting: bubble.mayPrime && bubble.hovered
    onRestingChanged: if (!bubble.resting) bubble.primed = false
    /** Still over the others while it shrinks back, or they would cut into it on the way. */
    property bool risen: false
    onPrimedChanged: {
        if (bubble.primed) {
            bubble.risen = true;
            bubble.stack.excite(bubble);
        } else {
            bubble.sink();
        }
        bubble.stack.wake();
    }
    onLiveHeightChanged: if (bubble.risen) bubble.sink()
    function sink() {
        if (!bubble.primed && (bubble.rank <= 0 || bubble.liveHeight < bubble.stack.diameter * 1.04))
            bubble.risen = false;
    }
    Timer {
        interval: IslandPolicy.primeDwellMs
        running: bubble.resting && !bubble.primed && !touch.pressed
        onTriggered: bubble.primed = true
    }

    /** Where it rests, from the pile's layout: the pointer's target never wobbles. */
    readonly property real restOffset: bubble.stack.restOffsets[bubble.rank] ?? 0
    readonly property real restCenterX: bubble.stack.edge + bubble.stack.direction * bubble.restOffset
    readonly property real restTop: bubble.stack.centerY - bubble.stack.diameter / 2

    readonly property alias maskRegion: face.maskRegion

    anchors.fill: parent
    // The front one is drawn, and touched, over the rest; one going home, under them all.
    z: bubble.stack.raised === bubble ? 60 : (bubble.rank >= 0 ? 50 - bubble.rank : 0)

    /**
     * Under the contents, so a button on the glance keeps its click.
     *
     *   click   on the front bubble opens it; on any other brings it to the front,
     *           and opens it too once it has grown under the pointer (`primed`)
     *   drag    pulls it off the pile, its neck stretching; dropped nearer the island it
     *           takes that place, and pulled down it opens
     *   wheel   turns the pile
     */
    MouseArea {
        id: touch
        property bool dragging: false
        property real fromX: 0
        property real fromY: 0
        property real pulledX: 0
        property real pulledY: 0

        x: bubble.restCenterX - width / 2
        y: bubble.restTop
        width: bubble.present ? bubble.wantedWidth : 0
        height: bubble.present ? bubble.wantedHeight : 0
        enabled: bubble.present && !bubble.isExpanded
        cursorShape: Qt.PointingHandCursor
        preventStealing: true

        function drop() {
            touch.dragging = false;
            touch.pulledX = 0;
            touch.pulledY = 0;
        }

        onPressed: mouse => {
            // In the window: the area itself moves with the pile.
            const at = touch.mapToItem(bubble, mouse.x, mouse.y);
            touch.fromX = at.x;
            touch.fromY = at.y;
        }
        onPositionChanged: mouse => {
            const at = touch.mapToItem(bubble, mouse.x, mouse.y);
            const dx = at.x - touch.fromX;
            const dy = at.y - touch.fromY;
            if (!touch.dragging && Math.hypot(dx, dy) > 6)
                touch.dragging = true;
            if (touch.dragging) {
                touch.pulledX = dx;
                touch.pulledY = dy;
            }
        }
        onReleased: {
            if (!touch.dragging) {
                bubble.stack.tapped(bubble.activityId);
                return;
            }
            const outwards = touch.pulledX * bubble.stack.direction;
            const down = touch.pulledY;
            touch.drop();
            bubble.stack.dropped(bubble, outwards, down);
        }
        onCanceled: touch.drop()
        onWheel: wheel => {
            wheel.accepted = bubble.stack.turn(wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x);
        }
    }

    Component {
        id: liquidCut
        ShaderEffect {
            /**
             * What covers this one: the two in front of it, or for one going home the
             * first two of the pile. One dragged or grown is over every other.
             */
            readonly property bool over: bubble.stack.raised === bubble
            readonly property var lifted: over ? null : bubble.stack.raised
            readonly property var ahead: over ? null
                : bubble.rank < 0 ? bubble.stack.bubbleAt(0) : bubble.stack.bubbleAt(bubble.rank - 1)
            readonly property var beyond: over ? null : lifted !== null ? lifted
                : bubble.rank < 0 ? bubble.stack.bubbleAt(1) : bubble.stack.bubbleAt(bubble.rank - 2)
            property vector4d own: bubble.shape
            property vector4d ownForm: bubble.form
            property vector4d front: ahead ? ahead.shape : Qt.vector4d(0, 0, 0, 0)
            property vector4d frontForm: ahead ? ahead.form : Qt.vector4d(1, 1, 0, 0)
            property vector4d second: beyond ? beyond.shape : Qt.vector4d(0, 0, 0, 0)
            property vector4d secondForm: beyond ? beyond.form : Qt.vector4d(1, 1, 0, 0)
            property vector4d mainShape: bubble.stack.bodyShape
            property real mainRadius: bubble.stack.bodyRadius
            fragmentShader: Qt.resolvedUrl("shaders/liquidClip.frag.qsb")
        }
    }

    BubbleFace {
        id: face
        shownId: bubble.isCounter ? "" : bubble.activityId
        shown: bubble.present
        reachable: bubble.presence > 0.6
        expandedBubbleId: bubble.stack.expandedBubbleId
        // Not with any of the pile in the hand: a card opening under a drag takes its place.
        mayExpand: bubble.stack.mayExpand && bubble.focused && bubble.stack.lifted === null && !touch.pressed
        toRight: bubble.stack.toRight
        diameter: bubble.stack.diameter
        shapeVisible: bubble.presence > 0.02
        shapeCenterX: bubble.centerX
        shapeTop: bubble.centerY - bubble.shapeHeight / 2
        shapeWidth: bubble.shapeWidth
        shapeHeight: bubble.shapeHeight
        lineHeight: bubble.stack.diameter * bubble.presence
        growth: bubble.presence
        glanceOpacity: Math.max(0, Math.min(1, (bubble.presence - 0.45) / 0.4))
        pillWidth: bubble.liveWidth
        pillHeight: bubble.liveHeight
        restCenterX: bubble.restCenterX
        restTop: bubble.restTop
        restWidth: bubble.wantedWidth
        restHeight: bubble.wantedHeight
        glanceSwellMax: bubble.stack.primedSize / Math.max(1, bubble.stack.diameter)
        stretchX: bubble.scaleX
        stretchY: bubble.scaleY
        cut: liquidCut
        stacked: true
        compact: bubble.reducedToCircle || (bubble.news !== null && bubble.news.text !== "")
        news: bubble.news
        interactive: bubble.focused
        onExpandRequested: activityId => bubble.stack.expandRequested(activityId)
        onCollapseRequested: activityId => bubble.stack.collapseRequested(activityId)
        onPointerChanged: over => bubble.stack.notePointer(bubble.activityId, over)
    }

    // The counter: how many more there are, rolling as it changes.
    Loader {
        active: bubble.isCounter
        sourceComponent: Item {
            id: counter
            x: bubble.centerX - width / 2
            y: bubble.centerY - height / 2
            width: bubble.shapeWidth
            height: bubble.shapeHeight
            visible: bubble.presence > 0.02
            opacity: Math.max(0, Math.min(1, (bubble.presence - 0.45) / 0.4))
            layer.enabled: counter.visible
            layer.smooth: true
            layer.effect: liquidCut
            transform: Scale {
                origin.x: counter.width / 2
                origin.y: counter.height / 2
                xScale: bubble.scaleX
                yScale: bubble.scaleY
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.round(bubble.stack.diameter * 0.74)
                height: width
                radius: width / 2
                scale: bubble.presence
                color: Appearance.colors.colSecondaryContainer

                AnimatedStyledText {
                    anchors.centerIn: parent
                    animateChange: true
                    text: "+" + bubble.stack.hiddenCount
                    font.pixelSize: Math.round(bubble.stack.diameter * (bubble.stack.hiddenCount > 9 ? 0.28 : 0.34))
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }
        }
    }
}
