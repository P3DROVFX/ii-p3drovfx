import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.ii.dock.widgets
import "PopupMotionMath.js" as Motion

/**
 * What a bar popup draws: the card, its content and, for the style that covers the
 * bar, the widget's own drawing on its way into the header. Plain Qt Quick, no
 * window: StyledPopup maps it, tests and previews can hold it anywhere.
 *
 * Rects are in screen coordinates; `origin` is where this item's corner is.
 * The card is painted by the dock's morph shader. Nothing here relayouts while it
 * moves: the card is a uniform, the content a transform.
 */
Item {
    id: root

    required property PopupMotion motion
    property string side: "top"
    property point origin: Qt.point(0, 0)

    property color surfaceColor: Appearance.m3colors.m3surfaceContainer
    property real cardRadius: Appearance.rounding.large
    property real shadowOpacity: 0.17

    // ── The widget, for the style that starts from it ────────────────────────
    property color widgetColor: Appearance.colors.colLayer1
    property real widgetRadius: Appearance.rounding.large
    property string faceUrl: ""
    property size faceSize: Qt.size(0, 0)
    /** Where the drawing lands on the card at rest, before `contentScale`. */
    property rect faceSlot: Qt.rect(0, 0, 0, 0)

    // ── What the card held before ────────────────────────────────────────────
    /** A picture of the previous popup's body, dissolving in a card taken over. */
    property string ghostUrl: ""
    property size ghostSize: Qt.size(0, 0)

    // ── Content ──────────────────────────────────────────────────────────────
    /** The popup's body goes in here, at its natural size. */
    readonly property alias contentHost: body
    property real contentWidth: 0
    property real contentHeight: 0
    property real contentScale: 1
    property real padding: 10

    /** The open card, still: the input region and the hover area. */
    readonly property alias cardArea: restArea

    property var home: ({ x: 0, y: 0, w: 1, h: 1 })
    property var rest: ({ x: 0, y: 0, w: 1, h: 1 })
    property var seed: ({ x: 0, y: 0, w: 1, h: 1 })
    readonly property var _pose: ({})
    property bool _placed: false

    // The card right now, in this item's coordinates.
    property real cardX: 0
    property real cardY: 0
    property real cardWidth: 1
    property real cardHeight: 1
    property real _zoom: 1
    property real _open: 0
    property real _corner: 1
    property real _contentX: 0
    property real _contentY: 0
    property real _ghost: 0
    property real _bow: 0
    property real _pinch: 0
    property real _surfaceOpacity: 0
    property real _contentOpacity: 0
    property real _widgetColor: 0
    property real _widgetFace: 0

    /**
     * Where the card rests and where it comes from. Called again when the content
     * changes size or the widget moved; `glide` lets the card travel there.
     */
    function place(home: var, rest: var, glide: bool): void {
        const same = (a, b) => a.x === b.x && a.y === b.y && a.w === b.w && a.h === b.h;
        if (root._placed && same(root.home, home) && same(root.rest, rest))
            return;
        const before = root._placed && glide ? root._read({}) : null;
        root.home = home;
        root.rest = rest;
        root.seed = Motion.seedRect(root.motion.style, home, rest, root.side);
        root._placed = true;
        if (before) {
            Motion.glideFrom(root.motion.springs, before, root._read({}));
            root.motion.wake();
        }
        root._apply();
    }

    /** Continue the card `other` has on screen. */
    function takeFrom(other: PopupStage): void {
        Motion.takeOver(root.motion.style,
            { state: other.motion.springs, seed: other.seed, rest: other.rest },
            { state: root.motion.springs, seed: root.seed, rest: root.rest }, root.side);
        root._apply();
    }

    function _read(out: var): var {
        return Motion.pose(root.motion.style, root.motion.springs, root.seed, root.rest, root.side, out);
    }
    function _apply(): void {
        const p = root._read(root._pose);
        root.cardX = p.x - root.origin.x;
        root.cardY = p.y - root.origin.y;
        root.cardWidth = p.w;
        root.cardHeight = p.h;
        root._zoom = p.contentScale;
        root._open = p.open;
        root._corner = p.corner;
        root._contentX = p.contentX;
        root._contentY = p.contentY;
        root._ghost = p.ghost;
        root._bow = p.bow;
        root._pinch = p.pinch;
        root._surfaceOpacity = p.surfaceOpacity;
        root._contentOpacity = p.contentOpacity;
        root._widgetColor = p.widgetColor;
        root._widgetFace = p.widgetFace;
    }
    onOriginChanged: root._apply()
    Connections {
        target: root.motion
        function onTicked() { root._apply(); }
        function onStyleChanged() {
            if (!root._placed)
                return;
            root.seed = Motion.seedRect(root.motion.style, root.home, root.rest, root.side);
            root._apply();
        }
    }

    readonly property bool _overWidget: root.motion.style.overWidget
    readonly property real _radius: root._overWidget
        ? Motion.mix(root.widgetRadius, root.cardRadius, root._open)
        : root.cardRadius * root._corner

    DockMorphSurface {
        anchors.fill: parent
        opacity: root._surfaceOpacity
        cardRect: Qt.rect(root.cardX, root.cardY, root.cardWidth, root.cardHeight)
        cornerRadius: root._radius
        fillColor: ColorUtils.mix(root.widgetColor, root.surfaceColor, root._widgetColor)
        // Rises with the card, or the bar would darken around the widget first.
        shadowColor: ColorUtils.applyAlpha(Appearance.m3colors.m3shadow,
            root.shadowOpacity * (root._overWidget ? Motion.phase(root._open, 0.25, 0.9) : 1))
        shadowBlur: Appearance.sizes.elevationMargin
        shadowDrop: 1
        leadAxis: Qt.vector2d(root.side === "left" ? 1 : root.side === "right" ? -1 : 0,
            root.side === "top" ? 1 : root.side === "bottom" ? -1 : 0)
        bow: root._bow
        pinch: root._pinch
    }

    Item {
        id: restArea
        x: root.rest.x - root.origin.x
        y: root.rest.y - root.origin.y
        width: root.rest.w
        height: root.rest.h
    }

    Item {
        x: root.cardX
        y: root.cardY
        width: root.cardWidth
        height: root.cardHeight
        // Only while it moves: at rest a clip would just break batching.
        clip: root.motion.running

        Image {
            visible: root._ghost > 0 && status === Image.Ready
            source: root.ghostUrl
            opacity: root._ghost
            cache: false
            smooth: true
            width: root.ghostSize.width
            height: root.ghostSize.height
            x: (root.cardWidth - width) / 2
            y: root.padding * root.contentScale
        }
        Item {
            id: body
            opacity: root._contentOpacity
            readonly property real zoom: root.contentScale * root._zoom
            // From the top on every side, so the header is the first thing to be seen.
            x: root._contentX + root.padding * zoom
            y: root._contentY + root.padding * zoom
            width: root.contentWidth
            height: root.contentHeight
            scale: zoom
            transformOrigin: Item.TopLeft
        }
    }

    Image {
        readonly property bool slotted: root.faceSlot.width > 0
        readonly property real travel: Math.max(0, Math.min(1, root._open))
        readonly property real slotScale: root.contentScale * root._zoom
        visible: root._widgetFace > 0 && status === Image.Ready
        opacity: root._widgetFace
        source: root._overWidget ? root.faceUrl : ""
        cache: false
        smooth: true
        mipmap: true
        width: slotted ? Motion.mix(root.faceSize.width, root.faceSlot.width * slotScale, travel) : root.faceSize.width
        height: slotted ? Motion.mix(root.faceSize.height, root.faceSlot.height * slotScale, travel) : root.faceSize.height
        x: root.cardX + (slotted ? (root._contentX + root.faceSlot.x * slotScale) * travel : (root.cardWidth - width) / 2)
        y: root.cardY + (slotted ? root.faceSlot.y * slotScale * travel : (root.cardHeight - height) / 2)
    }
}
