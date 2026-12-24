pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.modules.common
import qs.modules.ii.dynamicIsland.core

/**
 * One auxiliary bubble: its slot, its clock, its shape, its contents and its hit target.
 *
 * The decision of *whether* this bubble is out comes from the host as plain state;
 * everything about *how* it leaves and comes back lives here, so any number of slots
 * can share one implementation without a second copy of the morph.
 *
 * The bubble hangs off the island's body (`parentBubble` null), or off another bubble's
 * live circle - the case where more activities are out than there are sides. The clock
 * is the surface's: linear, reversible, every pose a pure function of it.
 */
Item {
    id: bubble

    // ── The slot (static per index) ──────────────────────────────────────────
    /** The Repeater's slot number: it fixes the side and the chain position. */
    required property int index
    /** "right" or "left": the side of the body this slot travels to. */
    required property string side
    /** The bubble this one chains out of; null when the island's body is the anchor. */
    property AuxiliaryBubble parentBubble: null
    /** The bubble chained out of this one, registered by the child itself. */
    property AuxiliaryBubble childBubble: null

    function register() {
        if (bubble.parentBubble !== null)
            bubble.parentBubble.childBubble = bubble;
    }
    onParentBubbleChanged: bubble.register()
    Component.onCompleted: bubble.register()

    // ── What the host says ───────────────────────────────────────────────────
    /** The activity assigned to this slot; "" when the slot is empty. */
    required property string activityId
    /** The activity is holding the island's centre for now: in, but keeping this slot. */
    required property bool away
    required property bool enabledState
    required property bool islandHidden
    required property bool expanded
    required property bool searchActive
    required property bool dashboardActive
    /** The activity the island is showing: the one holding a bubble back. */
    required property string pagedId
    /** The activity whose bubble is expanded, anywhere; "" when none is. */
    required property string expandedBubbleId
    /**
     * Whether a bubble may expand now. One thing expands at a time: not while the
     * island itself is expanded, searching or showing the dashboard, and not while
     * another bubble is open.
     */
    required property bool mayExpand

    /** Sizes and anchors, in the host window's coordinates. */
    required property real diameter
    required property real gap
    /** The height line a body-hung bubble rests on. */
    required property real centerY
    required property real bodyCenterX
    required property real bodyTop
    required property real bodyWidth
    required property real bodyHeight
    required property real bodyRadius
    /** The island's reserved edges, so the bar's clearances measure against them. */
    required property real reservedRight
    required property real reservedLeft
    required property color surfaceColor
    required property bool shadowEnabled
    /** The body's capsule is not the silhouette drawn there: cut the field at its edge, never under it. */
    property bool cutAtEdge: false

    /** The pointer rested on this bubble: it asks to expand into an island of its own. */
    signal expandRequested(string activityId)
    /** The pointer left the expanded bubble: it asks to fold back. */
    signal collapseRequested(string activityId)
    /** The pointer entered or left this bubble's hit target. */
    signal pointerChanged(bool over)
    /** This bubble's reach past its side's reserved edge, live. */
    signal reachChanged(real right, real left)
    /** What the activity on show weighs on its side of the island (see `balanceWidth`). */
    signal weightChanged(string activityId, real width)

    readonly property AuxiliaryBubbleSurface view: surface
    /** The mask entry for the hit target; empty while the bubble is away. */
    readonly property Region maskRegion: face.maskRegion

    // ── Wanted, shown, and the one clock ─────────────────────────────────────
    /** A chained bubble waits for its parent to be out: it hangs from its circle. */
    readonly property bool anchorReady: bubble.parentBubble === null || bubble.parentBubble.holdsPlace
    /** Out, or in only for a moment: what hangs from it stays, hung from its anchor meanwhile. */
    readonly property bool holdsPlace: bubble.shown || (bubble.away && bubble.activityId !== "")
    readonly property bool wanted: bubble.enabledState && bubble.activityId !== ""
        && bubble.pagedId !== bubble.activityId && !bubble.away
        && !bubble.islandHidden && !bubble.expanded
        && !bubble.searchActive && !bubble.dashboardActive
        && bubble.anchorReady

    /**
     * What the bubble is drawing. It outlives `activityId` for as long as the bubble is
     * going back in, and a different activity only comes out once the old one is home.
     */
    property string shownId: ""
    readonly property bool shown: bubble.wanted && bubble.shownId === bubble.activityId

    function syncShown() {
        if (bubble.progress <= 0)
            bubble.shownId = bubble.wanted ? bubble.activityId : "";
    }
    onWantedChanged: bubble.syncShown()
    onActivityIdChanged: {
        if (bubble.activityId === "")
            bubble.wentAway = false;
        bubble.syncShown();
    }

    /**
     * The morph's one clock, linear as in the reference: the surface shapes it into the
     * travel, the growth and the neck. A reversal runs for the distance left, so calling
     * the bubble back half way takes half the time.
     */
    property real progress: 0
    readonly property int morphMs: Math.round(620 * Appearance.animMultiplier)
    /**
     * Called back because the island is growing over it - expanding, or opening search
     * or the dashboard - a bubble has no clock of its own: it rides the island's.
     *
     * `swallow` is the host's growth, 0 to 1, read off the body's animated size. What
     * is left of the bubble outside the body is what is left of the island's growth:
     * half way there, half the bubble still shows, and it is home on the frame the
     * island reaches its size, whatever it is growing into and at whatever speed.
     *
     * It is how much of the bubble is *out* that follows, not its clock. The clock's
     * second half changes nothing on screen (the travel and the growth have long
     * settled), so a bubble following on the clock sat at full size while the island
     * did most of its growing - pushed a hundred pixels out by the edge - and only then
     * went, in a hurry: one gesture, two movements.
     */
    required property real swallow
    /** How far the body's side moves over that growth, in pixels. */
    required property real swallowSpan
    /**
     * Whether the island is growing over the bubbles. A function, and asked of the parent
     * too: a chained bubble learns its parent went in through `anchorReady`, before its
     * own copy of the host's flags has caught up, and reading those alone sent it home
     * on its own clock while the rest of the chain rode the island.
     */
    function swallowed() {
        return bubble.expanded || bubble.searchActive || bubble.dashboardActive || bubble.away
            || (bubble.parentBubble !== null && bubble.parentBubble.swallowed());
    }
    /**
     * Going into the island, or coming back out of it, because its own activity took the
     * centre: the island grows by what this bubble alone gives it, so this bubble alone
     * is eaten or let out over the whole of that growth, and what hangs beyond it rides
     * along. Latched until it is back out, as the flag flips before the emergence begins.
     */
    property bool wentAway: false
    onAwayChanged: {
        if (!bubble.away)
            return;
        bubble.wentAway = true;
        // The island's face moves to the activity a step before it is marked as holding
        // the centre, so the recall usually began a moment ago, on the bubble's own clock.
        // It rides the island from here instead.
        if (!bubble.shown && !bubble.following && bubble.progress > 0) {
            travel.stop();
            bubble.beginFollowing();
        }
    }
    /** Riding the island's growth home, from however far out the bubble was when it began. */
    property bool following: false
    /**
     * A chain goes home as one piece. The body's edge eats into it from the inside,
     * as deep as the tip stood out when the recall began; every bubble keeps whatever
     * of its own span that depth has not reached yet. Given the same share each, the
     * outer bubbles stayed full size, pushed out by the edge, then went all at once.
     * Distances are in pixels past the body's edge, taken when the recall began.
     */
    property real recallStart: 0
    property real recallFar: 0
    property real recallAnchor: 0
    property real recallTip: 0
    /**
     * The same the other way: the island closing lets the bubbles out, and they grow as
     * it shrinks, full size on the frame it is back to its own. On their own clock they
     * were still on their way out long after the island had settled - the opposite two
     * movements. Only the emergence rides the island; the settle that follows (the rest
     * of the clock, a few pixels of spring) is the bubble's own.
     */
    property bool emerging: false
    /**
     * Whether the glance shows with how far out the shape is, not on the clock's schedule.
     * The schedule drops it in the first tenth of a recall and brings it in after the
     * bubble is out, which on the island's clock is an empty circle either way. Latched
     * until the two agree again, so handing the clock back never blinks the glance.
     */
    property bool glanceBySize: false
    /** How far this bubble's outer edge stands past the body's, through its parents. */
    function pastBody() {
        const own = surface.reach * surface.restReach;
        return own + (bubble.parentBubble === null ? 0 : bubble.parentBubble.pastBody());
    }
    /** The same, with this bubble and its parents at rest. */
    function restPastBody() {
        const own = surface.restReach;
        return own + (bubble.parentBubble === null ? 0 : bubble.parentBubble.restPastBody());
    }
    /** The outermost bubble of this chain that is out, or coming out. */
    function chainTip(coming) {
        let tip = bubble;
        while (tip.childBubble !== null
                && (coming ? tip.childBubble.emerging : tip.childBubble.progress > 0))
            tip = tip.childBubble;
        return tip;
    }
    /** The clock for a span of this bubble in pixels past its anchor. */
    function clockFor(span) {
        return surface.clockForReach(span / Math.max(1, surface.restReach));
    }
    /**
     * Fully eaten while the chain rides the island: folded away, and whatever hangs from
     * it hangs from the body meanwhile. It folds on the frame its outer edge reaches the
     * body's, so the handover does not move anything. Waiting on the edge instead, as a
     * circle half grown, it showed past the launcher's rounded corner as a dot.
     */
    property bool stowed: false
    function follow() {
        const grown = Math.max(0, Math.min(1, bubble.swallow));
        if (bubble.following && bubble.wentAway) {
            const span = bubble.recallFar - bubble.recallAnchor;
            const done = (grown - bubble.recallStart) / Math.max(0.001, 1 - bubble.recallStart);
            const own = span * Math.max(0, 1 - bubble.holdStill(span) * done);
            bubble.rideNeck(own);
            bubble.stowed = own <= 0;
            bubble.progress = Math.min(bubble.progress, bubble.clockFor(own));
        } else if (bubble.following) {
            const eaten = bubble.recallTip * (grown - bubble.recallStart)
                / Math.max(0.001, 1 - bubble.recallStart);
            const own = Math.max(0, bubble.recallFar - eaten) - Math.max(0, bubble.recallAnchor - eaten);
            // Inwards only: the island shrinking again must not push an empty bubble out.
            bubble.stowed = own <= 0;
            bubble.progress = Math.min(bubble.progress, bubble.clockFor(own));
        } else if (bubble.emerging && bubble.wentAway) {
            const own = surface.restReach * (1 - Math.min(1, bubble.holdStill(surface.restReach) * grown));
            bubble.rideNeck(own);
            bubble.stowed = own <= 0;
            bubble.progress = Math.max(bubble.progress, bubble.clockFor(own));
            if (grown <= 0)
                bubble.settle();
        } else if (bubble.emerging) {
            // The reverse, at rest: the tip shows first, the bubbles inside it push it out.
            const eaten = bubble.chainTip(true).restPastBody() * grown;
            const far = bubble.restPastBody();
            const own = Math.max(0, far - eaten) - Math.max(0, far - surface.restReach - eaten);
            bubble.stowed = own <= 0;
            bubble.progress = Math.max(bubble.progress, bubble.clockFor(own));
            if (grown <= 0)
                bubble.settle();
        }
    }
    /**
     * Riding the island, the neck goes by how far out the bubble is: it joins as the
     * bubble closes on its anchor and lets go as it clears it. Handed back to the clock
     * once the clock has let go too (`onProgressChanged`).
     */
    function rideNeck(own) {
        const share = own / Math.max(1, surface.restReach);
        surface.releaseOverride = surface.smoothstep((share - 0.55) / 0.35);
    }
    /**
     * How much faster than the island's growth this bubble goes in, so that it holds
     * still while the body comes to it: the body's side moves `swallowSpan`, and while
     * the bubble gives up the same distance its outer edge does not move at all. Going
     * in, the island grows into a bubble standing where it was, and then on past it;
     * coming out, the island pulls away from a bubble already where it rests, the neck
     * stretching until it lets go. Given a share equal to the island's, it came out as
     * fast as the body's front-loaded curve shrank - out and pinched off in 80 ms, then
     * dragged along. Never slower than the island: an island growing less than the
     * bubble is wide still has to take all of it.
     */
    function holdStill(span) {
        return Math.max(1, bubble.swallowSpan / Math.max(1, span));
    }
    /** Starts riding the island's growth home, from wherever the bubble is now. */
    function beginFollowing() {
        bubble.following = true;
        bubble.recallStart = Math.max(0, Math.min(0.999, bubble.swallow));
        bubble.recallFar = bubble.pastBody();
        bubble.recallAnchor = bubble.parentBubble === null ? 0 : bubble.parentBubble.pastBody();
        bubble.recallTip = bubble.chainTip(false).pastBody();
        bubble.glanceBySize = true;
        bubble.follow();
    }
    /** The island is back to its size: the rest of the way out is the bubble's own. */
    function settle() {
        // Out of the island already standing where it rests: the clock skips its spring,
        // which after the island had stopped was a second movement of its own.
        if (bubble.wentAway && surface.reachAt(bubble.progress) >= 0.97)
            bubble.progress = Math.max(bubble.progress, surface.settledClock);
        bubble.emerging = false;
        bubble.wentAway = false;
        bubble.stowed = false;
        travel.from = bubble.progress;
        travel.to = 1;
        travel.duration = Math.max(1, bubble.morphMs * (1 - bubble.progress));
        travel.start();
    }
    onSwallowChanged: bubble.follow()
    NumberAnimation {
        id: travel
        target: bubble
        property: "progress"
        easing.type: Easing.Linear
    }
    onShownChanged: {
        // A recalled bubble drops its own pointer claim: its hit target disables
        // the moment `shown` flips, and a `hovered=false` lost in that transition
        // would leave `anyBubbleHovered` stuck and veto the island's retraction
        // with the bubble frozen half-out at the edge. `noteBubblePointer`
        // deduplicates, so this is safe to fire even when nothing was hovered.
        if (!bubble.shown) {
            face.release();
        }
        const target = bubble.shown ? 1 : 0;
        // Set here as well: `onAwayChanged` runs after this handler for the same change,
        // and the recall below picks its path from the latch.
        if (bubble.away)
            bubble.wentAway = true;
        travel.stop();
        // Stowed while it stands inside its anchor, so a bubble coming back into the middle
        // of a chain hands its children over on the frame its edge clears the anchor's.
        bubble.stowed = surface.reachAt(bubble.progress) <= 0;
        bubble.following = !bubble.shown && bubble.swallowed() && bubble.progress > 0;
        if (bubble.following) {
            bubble.beginFollowing();
            return;
        }
        bubble.emerging = bubble.shown && !bubble.swallowed() && bubble.swallow > 0.001;
        // Back out on its own clock (the island was not shrinking): nothing to ride.
        if (bubble.shown && !bubble.emerging)
            bubble.wentAway = false;
        if (bubble.emerging) {
            bubble.glanceBySize = true;
            bubble.follow();
            return;
        }
        // Called back on its own clock (its activity took the island's centre, or ended),
        // it starts from where it last looked settled. Reversed from 1, it spent the first
        // ~280 ms still - pushed out by the island growing towards it, showing its glance
        // next to the same activity already on the island - and only then went in.
        if (!bubble.shown)
            bubble.progress = Math.min(bubble.progress, surface.settledClock);
        travel.from = bubble.progress;
        travel.to = target;
        travel.duration = Math.max(1, bubble.morphMs * Math.abs(target - bubble.progress));
        travel.start();
    }
    onProgressChanged: {
        if (surface.releaseOverride >= 0 && !bubble.following && !bubble.emerging
                && (bubble.progress >= 0.47 || bubble.progress <= 0))
            surface.releaseOverride = -1;
        // On its own clock, too, whatever hangs from it rides it until its outer edge is
        // back at its anchor's, and hangs from that anchor from then on - the same
        // handover `follow()` makes.
        if (!bubble.following && !bubble.emerging)
            bubble.stowed = surface.reachAt(bubble.progress) <= 0;
        if (bubble.glanceBySize && !bubble.following && !bubble.emerging
                && (bubble.progress <= 0 || surface.contentProgress >= 1))
            bubble.glanceBySize = false;
        bubble.syncShown();
    }

    // ── The size: from what the face asks for, on the island's own spring ────
    readonly property bool isExpanded: face.isExpanded
    property real pillWidth: face.wantedWidth
    property real pillHeight: face.wantedHeight
    // The island's own spring: a small object settles with a small bounce.
    Behavior on pillWidth {
        NumberAnimation {
            duration: Math.round(460 * Appearance.animMultiplier)
            easing.type: Easing.OutBack
            easing.overshoot: 0.5
        }
    }
    Behavior on pillHeight {
        NumberAnimation {
            duration: Math.round(460 * Appearance.animMultiplier)
            easing.type: Easing.OutBack
            easing.overshoot: 0.35
        }
    }

    // ── The anchor: the body, or the parent bubble's live circle ─────────────
    /** The live circle this bubble hangs from; null for the body. A stowed one is skipped. */
    readonly property AuxiliaryBubble anchorBubble: bubble.parentBubble === null ? null
        : (bubble.parentBubble.stowed ? bubble.parentBubble.anchorBubble : bubble.parentBubble)
    readonly property real anchorCenterX: bubble.anchorBubble === null
        ? bubble.bodyCenterX : bubble.anchorBubble.view.bubbleX
    readonly property real anchorCenterY: bubble.anchorBubble === null
        ? bubble.centerY : bubble.anchorBubble.view.bubbleCenterY
    readonly property real anchorTop: bubble.anchorBubble === null
        ? bubble.bodyTop
        : bubble.anchorBubble.view.bubbleCenterY - bubble.anchorBubble.view.bubbleDiameter / 2
    readonly property real anchorWidth: bubble.anchorBubble === null
        ? bubble.bodyWidth : bubble.anchorBubble.view.bubbleShapeWidth
    readonly property real anchorHeight: bubble.anchorBubble === null
        ? bubble.bodyHeight : bubble.anchorBubble.view.bubbleDiameter
    readonly property real anchorRadius: bubble.anchorBubble === null
        ? bubble.bodyRadius : bubble.anchorBubble.view.bubbleDiameter / 2
    // An open card draws over the bubbles beside it: a bubble chained off it reaches into
    // it with its field, and drawn after the card its cut left a line across the card.
    z: face.isExpanded || face.cardOut ? 1 : 0

    // The shape, beneath the body drawn over it.
    AuxiliaryBubbleSurface {
        id: surface
        progress: bubble.progress
        side: bubble.side
        mainCenterX: bubble.anchorCenterX
        mainTop: bubble.anchorTop
        mainWidth: bubble.anchorWidth
        mainHeight: bubble.anchorHeight
        mainRadius: bubble.anchorRadius
        bubbleCenterY: bubble.anchorCenterY
        diameter: bubble.diameter
        bubbleWidth: bubble.pillWidth
        bubbleHeight: bubble.pillHeight
        bubbleRadius: face.pillRadius
        gap: bubble.gap
        surfaceColor: bubble.surfaceColor
        shadowEnabled: bubble.shadowEnabled
        cutAtEdge: bubble.anchorBubble === null && bubble.cutAtEdge
    }

    // ── What is drawn inside the shape, and what it opens into ───────────────
    BubbleFace {
        id: face
        shownId: bubble.shownId
        shown: bubble.shown
        reachable: bubble.progress > 0.5
        expandedBubbleId: bubble.expandedBubbleId
        mayExpand: bubble.mayExpand
        toRight: surface.toRight
        diameter: bubble.diameter
        shapeVisible: surface.visible
        shapeCenterX: surface.bubbleX
        shapeTop: surface.bubbleTop
        shapeWidth: surface.bubbleShapeWidth
        shapeHeight: surface.bubbleShapeHeight
        lineHeight: surface.bubbleDiameter
        growth: surface.growth
        // On the island's clock the glance goes with the shape (see `glanceBySize`).
        glanceOpacity: bubble.glanceBySize ? Math.min(1, surface.reach * 2) : surface.contentProgress
        pillWidth: bubble.pillWidth
        pillHeight: bubble.pillHeight
        restCenterX: surface.endX
        restTop: surface.bubbleCenterY - bubble.diameter / 2
        onExpandRequested: activityId => bubble.expandRequested(activityId)
        onCollapseRequested: activityId => bubble.collapseRequested(activityId)
        onPointerChanged: over => bubble.pointerChanged(over)
        onWeightChanged: (activityId, width) => bubble.weightChanged(activityId, width)
    }

    // Reach, live: the bar widens its gap for whatever of the travel is on screen.
    readonly property real reachRight: bubble.side === "right" && surface.visible
        ? Math.max(0, Math.ceil(surface.bubbleRight - bubble.reservedRight)) : 0
    readonly property real reachLeft: bubble.side !== "right" && surface.visible
        ? Math.max(0, Math.ceil(bubble.reservedLeft - surface.bubbleLeft)) : 0
    onReachRightChanged: bubble.reachChanged(bubble.reachRight, bubble.reachLeft)
    onReachLeftChanged: bubble.reachChanged(bubble.reachRight, bubble.reachLeft)
}
