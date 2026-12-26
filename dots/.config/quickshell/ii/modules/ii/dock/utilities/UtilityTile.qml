import QtQuick
import qs.modules.common
import qs.modules.ii.clock.components

/**
 * Base of every utility tile: the surface, the size tokens and the contract
 * the dock host (DockUtilityWidget) reads. A tile sets its colours and puts
 * its content in the body; clicks it does not take fall through to the host,
 * which opens the panel or calls `activate()`.
 *
 * Two faces, one rule each:
 * - square (an icon's size): ONE thing — a glyph on a shape, or one number.
 *   A ring or a single pip may frame it; no captions, no second line.
 * - wide (three slots, an icon's height): a badge or control on the left, a
 *   value over a caption, and at most one action on the right.
 *
 * Everything is sized from `height`/`width` (a 56 px dock gives 48 px tiles,
 * the default 96 px dock 82 px), rounded. Text, glyphs and shapes use the
 * Tile* components, which stay sharp under the lens.
 */
Item {
    id: tile

    property var host: null
    readonly property bool wide: tile.host?.wide ?? false
    readonly property bool vertical: tile.host?.isVertical ?? false
    readonly property bool live: tile.host?.live ?? true
    readonly property bool hovered: tile.host?.hovered ?? false
    readonly property bool dropHovering: tile.host?.dropHovering ?? false
    readonly property real radius: tile.host?.bodyRadius ?? Appearance.rounding.normal
    // How far the lens may enlarge the tile: shapes and pictures are drawn
    // this much larger so it never stretches a bitmap.
    readonly property real renderScale: tile.host?.renderScale ?? 1

    // Host contract.
    property string tooltipText: ""
    property string panelSubtitle: ""
    property real panelWidth: 340
    property var menuActions: []
    // For a panel that is not the widget's own; empty keeps the widget's.
    property string panelTitle: ""
    property string panelSymbol: ""
    property string panelAction: ""
    // The wide face's length when its content sets it; 0 keeps the slot count.
    property real preferredLength: 0
    // Whether hovering may prepare the panel (see DockUtilityWidget).
    property bool warmsPanel: true
    // What the tile draws over its surface: the panel's opening carries it.
    readonly property Item face: body
    function activate() { return false; }
    function menuAction(actionId) {}

    // The real dock and its previews pass the same kind. A blank override
    // leaves the tile's own shape (including its state changes) in control.
    readonly property string widgetShape: Config.options?.dock?.utilities?.[tile.host?.kind]?.squareShape ?? ""
    // Whether the square face brings a plate that can be the widget's whole outline.
    property bool plated: tile.widgetShape !== ""
    // "Square widget backgrounds" off leaves that plate alone. On Liquid Glass every widget
    // is a piece of glass, so one without a plate keeps its card.
    readonly property bool showSurface: tile.wide || (Config.options?.dock?.squareWidgetBackgrounds ?? true)
        || (Appearance.dockGlassWidgets === true && !tile.plated)
    // The plate is the outline: it takes the lit rim.
    readonly property bool outlined: !tile.wide && !(tile.showSurface && tile.showCard)

    // A bare plate takes the whole slot. Tiles with a progress ring reserve
    // their own clearance while the ring is visible.
    function plateSize(fraction) {
        return tile.showSurface ? Math.round(tile.side * fraction) : tile.side;
    }

    // Surface.
    readonly property DockWidgetColors theme: DockWidgetColors {
        kind: tile.host?.kind ?? ""
        hasCard: tile.showSurface && tile.showCard
    }
    property color originalSurface: ClockStyle.colSurfaceHigh
    property color originalContent: ClockStyle.colOnSurface
    property bool showCard: true
    readonly property color surfaceColor: tile.showCard ? tile.theme.card(tile.originalSurface) : "transparent"
    readonly property color contentColor: tile.theme.themed ? tile.theme.text : tile.originalContent
    readonly property color primary: tile.theme.themed ? tile.theme.accent : ClockStyle.colPrimary
    readonly property color primaryInk: tile.theme.themed ? tile.theme.accentText : ClockStyle.colOnPrimary
    readonly property color tertiary: tile.theme.themed ? tile.theme.accent : ClockStyle.colTertiary
    readonly property color tertiaryInk: tile.theme.themed ? tile.theme.accentText : ClockStyle.colOnTertiary
    readonly property color softPlate: tile.theme.glass && !tile.theme.hasCard ? tile.theme.card("transparent") : tile.theme.tint(Qt.rgba(contentColor.r, contentColor.g, contentColor.b, 0.15))
    readonly property color captionColor: Qt.rgba(tile.contentColor.r, tile.contentColor.g, tile.contentColor.b, 0.72)

    // ── Size tokens ─────────────────────────────────────────────────────
    readonly property real side: Math.min(tile.width, tile.height)
    // Inner padding; the wide face keeps its content concentric with the corner.
    readonly property real pad: Math.max(3, Math.round(tile.height * (tile.wide ? 0.125 : 0.1)))
    // The square element on the left of the wide face.
    readonly property real badgeSize: Math.round(tile.height - tile.pad * 2)
    // The one number of a square face, and the value / caption of a wide one.
    readonly property int heroSize: Math.round(tile.side * 0.42)
    readonly property int valueSize: Math.round(tile.height * 0.4)
    readonly property int captionSize: Math.max(8, Math.round(tile.height * 0.2))
    readonly property var digitAxes: ClockStyle.axesDigitsBold
    readonly property var captionAxes: ({ "wght": 700, "wdth": 100, "ROND": 100 })

    default property alias content: body.data
    // Optional lazy face components: when provided, only the active face is
    // instantiated instead of keeping both square and wide trees alive.
    property Component squareFace: null
    property Component wideFace: null

    Rectangle {
        id: surface
        anchors.fill: parent
        visible: tile.showSurface
        radius: tile.radius
        color: tile.surfaceColor
        Behavior on color {
            animation: ClockStyle.motionFast.colorAnimation.createObject(this)
        }

        DockGlass {
            radius: surface.radius
            shown: tile.showCard
        }
    }

    // Hidden by this wrapper, never by `body` itself: the open panel takes its
    // snapshots of `body`, and an item's own opacity would be in them.
    Item {
        anchors.fill: parent
        opacity: (tile.host?.panelCovering ?? false) ? 0 : 1
        // A square card on its way to a circle loses its corners: the content draws in with them.
        readonly property real roundness: tile.wide || !tile.showSurface || !tile.showCard || tile.side <= 0 ? 0
            : Math.max(0, Math.min(1, (tile.radius / tile.side - 0.32) / 0.18))
        scale: 1 - 0.16 * roundness

        Item {
            id: body
            anchors.fill: parent

            Loader {
                anchors.fill: parent
                active: (tile.wide ? tile.wideFace : tile.squareFace) !== null
                sourceComponent: tile.wide ? tile.wideFace : tile.squareFace
            }
        }
    }
}
