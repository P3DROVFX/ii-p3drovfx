pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import qs
import qs.modules.common
import qs.modules.ii.dynamicIsland.core

/**
 * What a bubble shows and what it opens into: the glance, the card, the elements the two
 * hand each other, and the pointer resting on it.
 *
 * It knows nothing of how the bubble moves. The host owns the shape and hands it over
 * live; `AuxiliaryBubble` runs it on its morph's clock, `StackedBubble` on springs. The
 * host also animates the size, from `wantedWidth`/`wantedHeight` to `pillWidth`/`pillHeight`.
 */
Item {
    id: face

    // ── What the host says ───────────────────────────────────────────────────
    /** The activity on show; it outlives its place while the bubble goes home. */
    required property string shownId
    /** Out, or coming out: only then may it open, or take the pointer. */
    required property bool shown
    /** Far enough out for the pointer. */
    required property bool reachable
    /** The activity whose bubble is expanded, anywhere; "" when none is. */
    required property string expandedBubbleId
    required property bool mayExpand
    /** Which way it grows: outwards from the island, so its inner top corner never moves. */
    required property bool toRight
    required property real diameter

    /** The live shape, in the host window's coordinates. */
    required property bool shapeVisible
    required property real shapeCenterX
    required property real shapeTop
    required property real shapeWidth
    required property real shapeHeight
    /** The live height of the bubble itself, a card's growth aside: the glance centres on it. */
    required property real lineHeight
    required property real growth
    required property real glanceOpacity
    /** The size on its way to `wantedWidth` x `wantedHeight`. */
    required property real pillWidth
    required property real pillHeight
    /** Where the bubble rests, for the pointer. */
    required property real restCenterX
    required property real restTop
    /** The size it answers the pointer at; the live one unless the host's size wobbles. */
    property real restWidth: face.pillWidth
    property real restHeight: face.pillHeight

    /** How far the glance grows with its bubble. */
    property real glanceSwellMax: face.holdSwellScale

    /** The jelly: the drawn shape stretched about its centre. */
    property real stretchX: 1
    property real stretchY: 1
    /** An effect that cuts the contents instead of the shape's own outline; null for that. */
    property Component cut: null
    /** Buttons on the glance answer. */
    property bool interactive: true
    /** One of a pile; see AuxiliaryBubbleContent. */
    property bool stacked: false
    property bool compact: false
    property var news: null

    /** The pointer rested on this bubble: it asks to expand into an island of its own. */
    signal expandRequested(string activityId)
    /** The pointer left the expanded bubble: it asks to fold back. */
    signal collapseRequested(string activityId)
    /** The pointer entered or left this bubble's hit target. */
    signal pointerChanged(bool over)
    /** What the activity on show weighs on its side of the island (see `balanceWidth`). */
    signal weightChanged(string activityId, real width)

    /** The mask entry for the hit target; empty while the bubble is away. */
    readonly property Region maskRegion: region
    /** The pointer in the hit target's own coordinates. */
    readonly property point pointerPosition: Qt.point(hover.point.position.x - hit.x, hover.point.position.y - hit.y)
    readonly property alias hovered: hover.hovered

    readonly property real wantedWidth: face.isExpanded ? face.expandedWidth
        : face.collapsedWidth * face.holdSwell
    readonly property real wantedHeight: face.isExpanded ? face.expandedHeight
        : face.diameter * face.holdSwell

    function smoothstep(value) {
        const t = Math.max(0, Math.min(1, value));
        return t * t * (3 - 2 * t);
    }

    /** The bubble went home: nothing it was waiting for still holds. */
    function release() {
        face.pointerChanged(false);
        face.holdPending = false;
    }

    // ── Expanded: an island of its own ───────────────────────────────────────
    /**
     * Resting on a bubble opens it into an island-style card beside the island, not
     * the island itself. It grows away from the island - outwards, and down from its
     * own top edge - pushing everything on that side, and hosts the activity's own
     * expanded face. This card is the only host of one: expanding the island opens the
     * dashboard, and LocalSend's drop flow is not a hover view.
     */
    readonly property bool isExpanded: face.shown && face.shownId !== ""
        && face.expandedBubbleId === face.shownId
    /**
     * The card's width, like the height below: what the face asks for when it can say.
     * A grid that lays itself out at its own count would otherwise sit inside the
     * descriptor's worst-case width with the slack split as fat side margins.
     */
    property real facePreferredWidth: 0
    readonly property real expandedWidth: face.facePreferredWidth > 0
        ? face.facePreferredWidth : IslandRegistry.widthFor(face.shownId, "expanded")
    /**
     * The card's height: what the face asks for, when it can say.
     *
     * A descriptor's height has to cover the worst case - four agents, a long transfer
     * list - so a face that usually holds one row was drawn on a card half of which was
     * empty. A face declaring `preferredExpandedHeight` gets exactly that instead. It
     * has to derive that number from its own content and never from the card it is
     * given, or the two chase each other.
     */
    property real facePreferredHeight: 0
    readonly property real expandedHeight: face.facePreferredHeight > 0
        ? face.facePreferredHeight : IslandRegistry.heightFor(face.shownId, "expanded")
    readonly property bool canExpand: IslandRegistry.hasExpanded(face.shownId)

    /** Hover time before a bubble opens: the island's own, hold to reveal included. */
    readonly property int dwellMs: face.skipsHold ? IslandPolicy.hoverExpandDelayMs : IslandPolicy.revealDwellMs
    /** A card with buttons opens without the hold; see IslandRegistry.skipsHoldReveal. */
    readonly property bool skipsHold: IslandRegistry.skipsHoldReveal(face.shownId)

    /**
     * The hold, answered.
     *
     * A wait the surface does not acknowledge reads as a dead target: the pointer rests
     * on a bubble that does nothing until it suddenly becomes a card. The island swells
     * while it waits, and a bubble does the same through the pill it already animates,
     * so the affordance costs one spring and no new surface. Only when there is a card
     * to open - a glance that cannot expand must not promise one.
     */
    property bool holdPending: false
    readonly property real holdSwellScale: 1.12
    readonly property real holdSwell: (face.holdPending && !face.isExpanded) ? face.holdSwellScale : 1

    Timer {
        id: dwellTimer
        interval: face.dwellMs
        onTriggered: {
            face.holdPending = false;
            if (hover.hovered && face.mayExpand && face.canExpand && face.shown)
                face.expandRequested(face.shownId);
        }
    }
    // A short grace, so drifting off the edge of the card does not fold it at once.
    Timer {
        id: graceTimer
        interval: IslandPolicy.collapseGraceMs
        onTriggered: {
            if (!hover.hovered && face.isExpanded && !face.faceHoldsOpen && !GlobalStates.fileDragActive)
                face.collapseRequested(face.shownId);
        }
    }
    /**
     * A face that opened something of its own outside the card — the tray's context
     * menu — says so through `holdsOpen`. The pointer leaves for that window, and
     * folding the card under a live menu would take the anchor down with it; the fold
     * waits for the menu instead, restarting the grace the moment the face lets go.
     */
    property bool faceHoldsOpen: false
    onFaceHoldsOpenChanged: {
        if (!face.faceHoldsOpen && !hover.hovered && face.isExpanded && !GlobalStates.fileDragActive)
            graceTimer.restart();
    }
    Connections {
        target: GlobalStates
        function onFileDragActiveChanged() {
            if (!GlobalStates.fileDragActive && !hover.hovered && face.isExpanded && !face.faceHoldsOpen)
                graceTimer.restart();
        }
    }

    /** The collapsed width: a circle, or the pill the glance asks for. */
    readonly property real collapsedWidth: Math.max(face.diameter, content.preferredWidth)
    /**
     * The width the host weighs this bubble by when it shares the bubbles between the
     * island's sides. Said a turn later: the glance is swapped by the same change that
     * names the activity, and said at once it was the last glance's width under the new
     * activity's name.
     */
    readonly property real balanceWidth: Math.max(face.diameter, content.balanceWidth)
    function reportWeight() {
        if (face.shownId !== "")
            face.weightChanged(face.shownId, face.balanceWidth);
    }
    onBalanceWidthChanged: Qt.callLater(face.reportWeight)
    onShownIdChanged: Qt.callLater(face.reportWeight)
    /** Round while it is a circle or a pill, the island's card radius once it is taller. */
    readonly property real pillRadius: Math.min(face.pillHeight / 2, Appearance.rounding.large
        + Math.max(0, face.facePreferredRadius - Appearance.rounding.large) * face.expandBlend)
    /** A rounder card, for a face that asks for one. */
    property real facePreferredRadius: 0

    /**
     * 0 = the glance, 1 = the expanded face: how far the card is open, read off the live
     * shape rather than a clock of its own. On a separate 200 ms fade the face was in
     * long before the card had grown and gone long before it had shrunk - a card showing
     * up behind the bubble, then an empty box folding away. Measured on the shape, the
     * swap is the growth itself, and a reversal half way stays in step.
     *
     * Measured from the swollen size, so the hold's swell never starts the swap, and only
     * while the card is open or folding (`cardOut`): a glance pill narrowing to a new
     * width is a shape bigger than its target too, and read as a card it faded the glance
     * and loaded the face.
     *
     * The latch drops a turn after the shape is home, never from inside the change that
     * got it there: dropping it unloads the face, which resets the card's size, which
     * this measurement reads - a binding loop on every fold.
     */
    property bool cardOut: false
    function dropCardOut() {
        if (!face.isExpanded && face.cardOpenness <= 0)
            face.cardOut = false;
    }
    onIsExpandedChanged: {
        if (face.isExpanded)
            face.cardOut = true;
        else {
            face.heroLandedLatched = false;
            Qt.callLater(face.dropCardOut);
        }
    }
    onCardOpennessChanged: {
        if (!face.isExpanded && face.cardOpenness <= 0)
            Qt.callLater(face.dropCardOut);
    }
    readonly property real expandBlend: (face.isExpanded || face.cardOut) ? face.cardOpenness : 0
    /** The shape's openness as measured, whether or not a card is out. */
    readonly property real cardOpenness: {
        const fromH = face.diameter * face.holdSwellScale;
        const fromW = face.collapsedWidth * face.holdSwellScale;
        const spanH = face.expandedHeight - fromH;
        const spanW = face.expandedWidth - fromW;
        if (spanH <= 1 && spanW <= 1)
            return face.isExpanded ? 1 : 0;
        let open = 0;
        if (spanH > 1)
            open = Math.max(open, (face.pillHeight - fromH) / spanH);
        if (spanW > 1)
            open = Math.max(open, (face.pillWidth - fromW) / spanW);
        return Math.max(0, Math.min(1, open));
    }
    /** The glance is gone by a third of the way; the face comes in over the middle. */
    readonly property real glanceOut: face.smoothstep(face.expandBlend / 0.35)
    readonly property real faceIn: face.smoothstep((face.expandBlend - 0.3) / 0.45)
    /**
     * The face grows with the card from its fixed inner top corner, and the glance grows
     * into it from the same corner as it fades: at 1.5x a circle's centred icon lands on
     * a card header's (a 38 px icon 14 px in), so the one icon seems to become the other.
     */
    readonly property real faceScale: 0.85 + 0.15 * face.expandBlend
    /**
     * The hold's swell, carried by the glance too. The shape swells from that same inner
     * top corner, so a glance left at its own size sat off-centre in the bigger circle,
     * up and towards the island. Read off the live shape, so it rides the shape's spring.
     */
    readonly property real glanceSwell: face.diameter > 0
        ? Math.max(1, Math.min(face.glanceSwellMax, face.pillHeight / face.diameter)) : 1
    readonly property real glanceScale: face.glanceSwell
        + (1.5 * face.faceScale - face.glanceSwell) * face.glanceOut

    /**
     * The shared elements. A glance and a face that both list `heroItems` (an icon, a
     * time, a sensor's glyph) hand those over instead of crossfading them: a copy of each
     * glance element rides the card's growth from where it sits to the place and size of
     * the face's element at the same index, read off the face's own layout, while the
     * rest of the glance fades as usual. Crossfaded where they stood, the glance faded
     * out and the header icon faded in 20 px away: one icon vanishing, another appearing.
     * A null on either side, or an index only one side has, is no pair.
     *
     * Each copy carries both elements and turns from one into the other on the way
     * (`heroMorph`), so a pair that differs (a battery ring and a device's avatar, a
     * small time and a big one) lands as the face's own and never pops. Both are textures
     * of the real elements, hidden where they stand while copied, so neither leaves its
     * layout, and they exist only in flight: no layer while the bubble or the card sits
     * still.
     *
     * A face element that says `heroBackdrop` (the media card's album art, grown from the
     * ring) is a backdrop: its copy rides under the face's text instead of over it, and
     * always fills the live shape, which rounds it. Inside it the glance's element grows
     * from where it sits until its middle covers the card, then turns into the card's art.
     */
    readonly property var heroPairs: {
        const from = content.heroItems;
        const card = expandedFace.item;
        const to = card && card.heroItems ? card.heroItems : [];
        const pairs = [];
        for (let i = 0; i < Math.min(from.length, to.length); i++) {
            if (from[i] && to[i])
                pairs.push({ from: from[i], to: to[i], backdrop: to[i].heroBackdrop === true });
        }
        return pairs;
    }
    readonly property bool heroActive: face.heroPairs.length > 0
    property bool heroLandedLatched: false
    /** The card is fully open: the face shows its own elements and the copies are gone. */
    readonly property bool heroLanded: face.isExpanded && (face.heroLandedLatched || face.expandBlend >= 0.98)
    onExpandBlendChanged: {
        if (face.isExpanded && face.expandBlend >= 0.98)
            face.heroLandedLatched = true;
    }
    readonly property bool heroFlying: face.heroActive && !face.heroLanded && face.expandBlend > 0
    /**
     * The copies outlive their flight by a moment. A Loader turned off hides its item at
     * once but deletes it later, and until then the copies still hid the real elements:
     * the frame in between drew the card with no art. Past the flight they are hidden and
     * let go of the elements in one step, and are only then unloaded.
     */
    readonly property bool heroLoaded: face.heroFlying || heroLinger.running

    onHeroFlyingChanged: {
        if (!face.heroFlying)
            heroLinger.restart();
    }

    Timer {
        id: heroLinger
        interval: 150
    }
    /** How far the copies have turned from the glance's elements into the face's. */
    readonly property real heroMorph: face.smoothstep((face.expandBlend - 0.25) / 0.6)
    /** Where a copy starts: the glance's element as the swell left it, in the shape box. */
    function heroFrom(from) {
        const g = from.mapToItem(content, 0, 0, from.width, from.height);
        const k = face.glanceSwell;
        const ox = face.toRight ? 0 : content.width;
        return Qt.rect(content.x + ox + (g.x - ox) * k, (content.y + g.y) * k, g.width * k, g.height * k);
    }
    /** Where it lands: the face's element, through the face's own scale (its Scale below). */
    function heroTo(to) {
        const f = to.mapToItem(expandedFace, 0, 0, to.width, to.height);
        const ox = face.toRight ? 0 : expandedFace.width;
        return Qt.rect(expandedFace.x + ox + (f.x - ox) * face.faceScale,
            expandedFace.y + f.y * face.faceScale,
            f.width * face.faceScale, f.height * face.faceScale);
    }
    /** A pair's copy at `t` of the way, in the shape box. */
    function heroRect(pair, t) {
        const a = face.heroFrom(pair.from);
        const b = face.heroTo(pair.to);
        return Qt.rect(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t,
            a.width + (b.width - a.width) * t, a.height + (b.height - a.height) * t);
    }
    /**
     * How far a backdrop has grown: ahead of the card's own pace, since it is the card's
     * fill. Taken linearly, a small ring of art sat in an already large, empty card.
     */
    readonly property real heroBackdropGrowth: 1 - Math.pow(1 - face.expandBlend, 3)
    /**
     * A backdrop turns into the card's art sooner than an icon does: blown up from a
     * 30 px ring, the glance's sharp cover would not hold for long.
     */
    readonly property real heroBackdropMorph: face.smoothstep((face.expandBlend - 0.05) / 0.45)
    /**
     * Where a backdrop's glance element is drawn at `t`, in the shape box: from where it
     * sits to a box centred on the shape in which its art (`heroFill` of it: the media
     * ring's cover, inside the rim) is as wide as the card's own art, the same cover
     * filled into the card, which is as wide as the longer side.
     */
    function heroBackdropFrom(pair, t) {
        const a = face.heroFrom(pair.from);
        const fill = pair.from.heroFill ?? 1;
        const w = shapeBox.width;
        const h = shapeBox.height;
        const s = Math.max(w, h) / (fill * Math.min(a.width, a.height));
        const bw = a.width * s;
        const bh = a.height * s;
        const bx = (w - bw) / 2;
        const by = (h - bh) / 2;
        return Qt.rect(a.x + (bx - a.x) * t, a.y + (by - a.y) * t,
            a.width + (bw - a.width) * t, a.height + (bh - a.height) * t);
    }
    /**
     * Where the face's backdrop is drawn at `t`: the whole shape at the end, and before
     * that scaled down with the glance element around its centre, so the two arts stay
     * one on the other through the crossfade. Drawn at full size while the ring still
     * moved, the card's planet sat beside the ring's.
     */
    function heroBackdropTo(pair, t) {
        const v = face.heroBackdropFrom(pair, t);
        const end = face.heroBackdropFrom(pair, 1);
        const k = end.width > 0 ? v.width / end.width : 1;
        const w = shapeBox.width * k;
        const h = shapeBox.height * k;
        return Qt.rect(v.x + v.width / 2 - w / 2, v.y + v.height / 2 - h / 2, w, h);
    }
    /**
     * The `sourceRect` that draws `item` over `r` (in the shape box) in a copy filling
     * the whole shape; what falls outside the item is transparent.
     */
    function heroSourceFor(item, r) {
        if (item.width <= 0 || item.height <= 0 || r.width <= 0 || r.height <= 0)
            return Qt.rect(0, 0, 0, 0);
        const sx = item.width / r.width;
        const sy = item.height / r.height;
        return Qt.rect(-r.x * sx, -r.y * sy, shapeBox.width * sx, shapeBox.height * sy);
    }

    // ── What is drawn inside the shape ───────────────────────────────────────
    /**
     * The glance and the expanded face live in one box that follows the *live* shape
     * and is masked to its rounded outline - the same mask the island puts on its own
     * content. Clipped to the target size instead, a pill still growing showed its
     * contents past its edge (the play button before the pill had reached it), and an
     * expanded face drew its own corners, not the card's.
     */
    Item {
        id: shapeBox
        visible: face.shapeVisible && face.shownId !== ""
        x: face.shapeCenterX - face.shapeWidth / 2
        y: face.shapeTop
        width: face.shapeWidth
        height: face.shapeHeight

        layer.enabled: shapeBox.visible
        // It is drawn swollen and stretched, never quite at its own size.
        layer.smooth: true
        layer.effect: face.cut ?? outlineCut

        transform: Scale {
            origin.x: shapeBox.width / 2
            origin.y: shapeBox.height / 2
            xScale: face.stretchX
            yScale: face.stretchY
        }

        // The glance keeps the collapsed width and sits at the pill's inner end, so a
        // growing pill uncovers it and an expansion carries it along while it fades.
        AuxiliaryBubbleContent {
            id: content
            width: face.collapsedWidth
            x: face.toRight ? 0 : shapeBox.width - width
            // Centred on the circle's line, scaled from the inner end as it emerges.
            y: (face.lineHeight - height) / 2
            transformOrigin: face.toRight ? Item.Left : Item.Right
            activityId: face.shownId
            handOff: face.expandBlend
            diameter: face.diameter
            revealedWidth: face.shapeWidth
            interactive: face.interactive && !face.isExpanded
            stacked: face.stacked
            compact: face.compact
            news: face.news
            swell: face.glanceSwell
            toRight: face.toRight
            // Kept in the scene while its element is being copied, faded or not.
            visible: opacity > 0 || face.heroFlying
            opacity: face.glanceOpacity * (1 - face.glanceOut)
            scale: face.growth > 0 ? Math.min(1, face.lineHeight / face.diameter) : 0
            // Into the card's header, from the shape's inner top corner.
            transform: Scale {
                origin.x: face.toRight ? 0 : content.width
                origin.y: -content.y
                xScale: face.glanceScale
                yScale: face.glanceScale
            }
        }

        // A backdrop's copy in flight, under the face's text (see `heroPairs`).
        Loader {
            readonly property bool backdrop: true
            active: face.heroLoaded && face.heroPairs.some(pair => pair.backdrop)
            sourceComponent: heroLayer
        }

        // The expanded face, laid out once at its final size and revealed by the
        // growing card: sized to the animating shape it would be re-laid out on every
        // frame.
        Loader {
            id: expandedFace
            // Anchored at the inner top corner, the one that does not move.
            x: face.toRight ? 0 : shapeBox.width - width
            width: face.expandedWidth
            height: face.expandedHeight
            active: face.shownId !== "" && (face.isExpanded || face.cardOut)
            visible: face.expandBlend > 0.01
            source: face.shownId !== "" ? IslandRegistry.faceFor(face.shownId, "expanded") : ""
            // Comes in and leaves with the card's growth, grown from the corner it hangs by.
            opacity: face.faceIn
            transform: Scale {
                origin.x: face.toRight ? 0 : expandedFace.width
                origin.y: 0
                xScale: face.faceScale
                yScale: face.faceScale
            }

            onStatusChanged: {
                if (status === Loader.Error && face.shownId !== "") {
                    const fallback = IslandRegistry.legacyContentFor(face.shownId);
                    if (source != fallback)
                        source = fallback;
                }
            }

            // For a legacy face that animates its own expansion: this card grows it instead.
            Binding {
                target: expandedFace.item && expandedFace.item.hasOwnProperty("inBubbleCard") ? expandedFace.item : null
                property: "inBubbleCard"
                value: true
            }
            Binding {
                target: expandedFace.item && expandedFace.item.hasOwnProperty("isExpanded") ? expandedFace.item : null
                property: "isExpanded"
                value: true
            }
            Binding {
                target: expandedFace.item && expandedFace.item.hasOwnProperty("panelWidgetsCount") ? expandedFace.item : null
                property: "panelWidgetsCount"
                value: 1
            }
            // For a face shared by several activities (the Bluetooth devices' card): which
            // one it was opened for.
            Binding {
                target: expandedFace.item && expandedFace.item.hasOwnProperty("activityId") ? expandedFace.item : null
                property: "activityId"
                value: face.shownId
            }

            // Back to the descriptor's height the moment the face is gone, so the next
            // activity to take this bubble is never sized by the last one's card.
            Binding {
                target: face
                property: "facePreferredHeight"
                value: (expandedFace.item && expandedFace.item.preferredExpandedHeight !== undefined)
                    ? expandedFace.item.preferredExpandedHeight : 0
                restoreMode: Binding.RestoreBindingOrValue
            }
            Binding {
                target: face
                property: "facePreferredWidth"
                value: (expandedFace.item && expandedFace.item.preferredExpandedWidth !== undefined)
                    ? expandedFace.item.preferredExpandedWidth : 0
                restoreMode: Binding.RestoreBindingOrValue
            }
            Binding {
                target: face
                property: "facePreferredRadius"
                value: expandedFace.item?.preferredExpandedRadius ?? 0
                restoreMode: Binding.RestoreBindingOrValue
            }
            // The live shape, in the face's own coordinates, for one that draws along it.
            Binding {
                target: expandedFace.item && expandedFace.item.hasOwnProperty("hostFrame") ? expandedFace.item : null
                property: "hostFrame"
                value: Qt.rect(face.toRight ? 0 : face.expandedWidth - face.pillWidth, 0, face.pillWidth, face.pillHeight)
            }
            Binding {
                target: expandedFace.item && expandedFace.item.hasOwnProperty("hostRadius") ? expandedFace.item : null
                property: "hostRadius"
                value: face.pillRadius
            }
            // The card's open state, for a face that animates its own contents in a
            // cascade. `isExpanded` stays the legacy face's constant; this one tracks
            // the bubble, so the face sees the fold coming while the Loader is still
            // alive fading out.
            Binding {
                target: expandedFace.item && expandedFace.item.hasOwnProperty("cardExpanded") ? expandedFace.item : null
                property: "cardExpanded"
                value: face.isExpanded
                restoreMode: Binding.RestoreBindingOrValue
            }

            // The one-way read the height above already uses: whatever the face says.
            Binding {
                target: face
                property: "faceHoldsOpen"
                value: expandedFace.item ? expandedFace.item.holdsOpen === true : false
                restoreMode: Binding.RestoreBindingOrValue
            }
        }

        // The heroes' copies in flight, over the face.
        Loader {
            readonly property bool backdrop: false
            active: face.heroLoaded && face.heroPairs.some(pair => !pair.backdrop)
            sourceComponent: heroLayer
        }

        // The copies in flight, one layer per side of the face. Both elements of a pair
        // are rendered at the larger of their two sizes once for the flight (a backdrop
        // at the card's), so a copy grows without blurring and never reallocates. Each
        // side stays whole until the other is (`min(1, 2x)`): two halves stacked at 0.5
        // would let the card show through.
        Component {
            id: heroLayer

            Item {
                id: heroCopies
                // Which heroes this layer carries: its Loader's.
                readonly property bool backdrop: heroCopies.parent ? heroCopies.parent.backdrop === true : false
                // Hidden with the elements let go, the moment the flight ends (see `heroLoaded`).
                visible: face.heroFlying

                Repeater {
                    model: face.heroPairs.length

                    Item {
                        id: heroCopy
                        required property int index
                        readonly property var entry: face.heroPairs[heroCopy.index] ?? null
                        readonly property var pair: heroCopy.entry && heroCopy.entry.backdrop === heroCopies.backdrop
                            ? heroCopy.entry : null
                        readonly property rect rect: {
                            if (!heroCopy.pair)
                                return Qt.rect(0, 0, 0, 0);
                            return heroCopy.pair.backdrop ? Qt.rect(0, 0, shapeBox.width, shapeBox.height)
                                : face.heroRect(heroCopy.pair, face.expandBlend);
                        }
                        readonly property real morph: heroCopy.pair && heroCopy.pair.backdrop
                            ? face.heroBackdropMorph : face.heroMorph
                        readonly property real dpr: Screen.devicePixelRatio || 1
                        readonly property size textureSize: {
                            if (!heroCopy.pair)
                                return Qt.size(0, 0);
                            // A backdrop is the card's size, and its element follows the
                            // growing shape: sized by that, it would reallocate every frame.
                            if (heroCopy.pair.backdrop)
                                return Qt.size(Math.ceil(face.expandedWidth * heroCopy.dpr),
                                    Math.ceil(face.expandedHeight * heroCopy.dpr));
                            return Qt.size(
                                Math.ceil(Math.max(heroCopy.pair.from.width, heroCopy.pair.to.width) * heroCopy.dpr),
                                Math.ceil(Math.max(heroCopy.pair.from.height, heroCopy.pair.to.height) * heroCopy.dpr));
                        }
                        x: heroCopy.rect.x
                        y: heroCopy.rect.y
                        width: heroCopy.rect.width
                        height: heroCopy.rect.height

                        ShaderEffectSource {
                            anchors.fill: parent
                            sourceItem: heroCopy.pair ? heroCopy.pair.from : null
                            sourceRect: heroCopy.pair && heroCopy.pair.backdrop
                                ? face.heroSourceFor(heroCopy.pair.from,
                                    face.heroBackdropFrom(heroCopy.pair, face.heroBackdropGrowth))
                                : Qt.rect(0, 0, 0, 0)
                            hideSource: face.heroFlying
                            live: true
                            smooth: true
                            textureSize: heroCopy.textureSize
                            opacity: Math.min(1, 2 * (1 - heroCopy.morph))
                        }

                        ShaderEffectSource {
                            anchors.fill: parent
                            sourceItem: heroCopy.pair ? heroCopy.pair.to : null
                            sourceRect: heroCopy.pair && heroCopy.pair.backdrop
                                ? face.heroSourceFor(heroCopy.pair.to,
                                    face.heroBackdropTo(heroCopy.pair, face.heroBackdropGrowth))
                                : Qt.rect(0, 0, 0, 0)
                            hideSource: face.heroFlying
                            live: true
                            smooth: true
                            textureSize: heroCopy.textureSize
                            opacity: Math.min(1, 2 * heroCopy.morph)
                        }
                    }
                }
            }
        }
    }

    Component {
        id: outlineCut
        MultiEffect {
            maskEnabled: true
            maskSource: shapeMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
    }

    // The live shape's outline, rendered only as the box's mask.
    Item {
        id: shapeMask
        x: shapeBox.x
        y: shapeBox.y
        width: shapeBox.width
        height: shapeBox.height
        visible: false
        layer.enabled: shapeBox.visible && face.cut === null

        Rectangle {
            anchors.fill: parent
            antialiasing: true
            color: "black"
            radius: Math.min(face.pillRadius * face.growth, Math.min(width, height) / 2)
        }
    }

    /**
     * Where the settled bubble sits. It stays while the island is open from it, even
     * though the bubble has gone back in: the pointer is still here, and losing it
     * would close the island it just opened.
     */
    Item {
        id: hit
        readonly property bool live: face.shown && face.reachable
        x: face.restCenterX - hit.width / 2
        y: face.restTop
        width: hit.live ? face.restWidth : 0
        height: hit.live ? face.restHeight : 0
    }

    // On the bubble itself and only shaped by the hit target: Qt gives hover to the topmost
    // item and its ancestors alone, so a handler on that target, which lies over the card,
    // left every button of the card without a pointer to follow.
    containmentMask: hit
    HoverHandler {
        id: hover
        enabled: hit.live
        onHoveredChanged: {
            face.pointerChanged(hover.hovered);
            if (hover.hovered) {
                graceTimer.stop();
                if (!face.isExpanded) {
                    face.holdPending = face.mayExpand && face.canExpand && !face.skipsHold;
                    dwellTimer.restart();
                }
            } else {
                dwellTimer.stop();
                face.holdPending = false;
                if (face.isExpanded && !GlobalStates.fileDragActive && !face.faceHoldsOpen)
                    graceTimer.restart();
            }
        }
    }

    Region {
        id: region
        item: hit
    }
}
