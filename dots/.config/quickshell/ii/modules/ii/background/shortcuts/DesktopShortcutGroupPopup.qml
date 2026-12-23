pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.dock.widgets

/**
 * An app group opened like a phone folder: its plate grows into the card and
 * the icons on it fly to their cells, the same motion as the dock's folders
 * (DockMorphMotion, DockMorphFlight, DockMorphSurface). Closing is the way
 * back, and reverses from wherever it is. For an extended group with more than
 * four members the card comes out of its mini group and holds what that one
 * gathers.
 *
 * It is drawn in the icon layer itself, so there is no window to wait for: the
 * layer hides the group's drawing while this is `covering` it. The context menu
 * stays where it belongs: right-click.
 */
FocusScope {
    id: root
    required property var entry
    /**
     * () => { item, pictures, radius, color, shape }: the drawing on the
     * desktop this grows out of and the members' icons on it, or null. Asked
     * again while closing, so the card lands where the tile is now.
     */
    required property var originOf
    property string mask: "none"
    // Room kept from each screen edge, raised by the host over the bar and dock.
    property var insets: ({ left: 8, top: 8, right: 8, bottom: 8 })
    // The mode's shrink, undone: the card is laid out and drawn in SCREEN
    // pixels (DesktopShortcutsLayer's counterScale; 1 outside the mode).
    property real counterScale: 1
    property real iconSize: 56

    /** What to do once closed: "rename", "extend", "ungroup" or nothing. */
    property string pendingAction: ""
    signal closeRequested()

    // An extended group shows its first apps on the desktop; the popup holds
    // the ones its mini group gathers, or all of them when there is none.
    readonly property var apps: (entry.apps ?? []).slice(entry.large && (entry.apps ?? []).length > 4 ? 3 : 0)
    property bool closing: false
    property bool covering: false
    readonly property bool resting: root.covering && !root.closing && !motion.running

    function dismiss(action = ""): void {
        if (root.closing)
            return;
        root.pendingAction = action;
        root.closing = true;
        motion.animateTo(0);
    }
    /** Clicked again on its way out. */
    function reopen(): void {
        if (!root.closing)
            return;
        root.pendingAction = "";
        root.closing = false;
        root.forceActiveFocus();
        motion.animateTo(1);
    }
    function launch(app): void {
        DesktopShortcuts.launch(app);
        root.dismiss();
    }

    focus: true
    Component.onCompleted: {
        root.forceActiveFocus();
        root._readOrigin();
        root._placedHome = root.homeRect;
        root.covering = true;
        motion.animateTo(1);
    }
    Keys.onEscapePressed: event => {
        event.accepted = true;
        root.dismiss();
    }
    Connections {
        target: ContextMenus
        function onDismissAllRequested() { root.dismiss(); }
    }

    // ── Motion ───────────────────────────────────────────────────────────────
    DockMorphMotion {
        id: motion
        onTicked: {
            if (root.closing)
                root._readOrigin();
        }
        onSettled: value => {
            if (value === 0 && root.closing)
                root.closeRequested();
        }
    }
    readonly property real progressX: motion.trail
    readonly property real progressY: motion.lead
    /** 0 → 1 while the motion crosses that stretch. */
    function phase(from: real, to: real): real {
        const t = Math.max(0, Math.min(1, (Math.min(motion.lead, motion.trail) - from) / (to - from)));
        return t * t * (3 - 2 * t);
    }
    readonly property real labelReveal: root.phase(0.5, 0.95)
    function _mix(from: real, to: real, amount: real): real {
        return from + (to - from) * amount;
    }

    // ── The tile ─────────────────────────────────────────────────────────────
    // In the stage's pixels, like everything below.
    property rect homeRect: Qt.rect(root.width / 2, root.height / 2, 1, 1)
    property var sourceRects: []
    property real originRadius: 0
    property color originColor: "transparent"
    property string originShape: "rounded"
    // Where the tile was when it opened: the card stays put.
    property rect _placedHome: root.homeRect
    readonly property bool _materialOrigin: root.originShape === "cookie" || root.originShape === "clover"

    function _stageRect(item: Item): rect {
        const a = item.mapToItem(stage, 0, 0);
        const b = item.mapToItem(stage, item.width, item.height);
        return Qt.rect(a.x, a.y, b.x - a.x, b.y - a.y);
    }
    function _readOrigin(): void {
        const origin = root.originOf();
        if (!origin?.item)
            return;
        root.homeRect = root._stageRect(origin.item);
        root.originRadius = origin.radius * root.homeRect.width / Math.max(1, origin.item.width);
        root.originColor = origin.color;
        root.originShape = origin.shape;
        root.sourceRects = origin.pictures.map(picture => picture && picture.width > 0 ? root._stageRect(picture) : null);
    }

    // ── The card ─────────────────────────────────────────────────────────────
    readonly property real cardPadding: 14
    readonly property real headerHeight: 32
    readonly property real headerGap: 10
    readonly property real cellIcon: Math.round(Math.max(44, Math.min(72, root.iconSize)))
    readonly property real labelGap: 6
    readonly property real labelHeight: Math.ceil(labelMetrics.height)
    readonly property real cellPad: 6
    readonly property real cellHeight: root.cellIcon + root.labelGap + root.labelHeight + root.cellPad * 2
    readonly property real rowGap: 4
    readonly property int count: root.apps.length
    // Up to four keeps the tile's own 2 x 2, so the grid is the tile grown.
    readonly property int columns: root.count <= 1 ? 1 : root.count <= 4 ? 2 : root.count <= 9 ? 3 : root.count <= 16 ? 4 : 5
    // At least wide enough for the name and its buttons.
    readonly property real contentWidth: Math.min(root.width - root.insets.left - root.insets.right - root.cardPadding * 2,
        Math.max(root.count === 0 ? 240 : 208, root.columns * (root.cellIcon + 34)))
    readonly property real cellWidth: root.contentWidth / root.columns
    readonly property real gridHeight: Math.ceil(root.count / root.columns) * (root.cellHeight + root.rowGap) - root.rowGap
    readonly property real viewHeight: root.count === 0 ? 40 : Math.min(root.gridHeight,
        // Past four rows it scrolls, with the next one peeking.
        4.45 * (root.cellHeight + root.rowGap),
        root.height - root.insets.top - root.insets.bottom - root.cardPadding * 2 - root.headerHeight - root.headerGap)
    readonly property real cardWidth: root.contentWidth + root.cardPadding * 2
    readonly property real cardHeight: root.headerHeight + root.headerGap + root.viewHeight + root.cardPadding * 2
    // Over the group, centred on it, inside the screen.
    readonly property real cardX: Math.round(Math.max(root.insets.left, Math.min(
        root._placedHome.x + (root._placedHome.width - root.cardWidth) / 2, root.width - root.cardWidth - root.insets.right)))
    readonly property real cardY: Math.round(Math.max(root.insets.top, Math.min(
        root._placedHome.y + (root._placedHome.height - root.cardHeight) / 2, root.height - root.cardHeight - root.insets.bottom)))
    // The grid's corner, which the flights are measured from.
    readonly property real contentX: root.cardX + root.cardPadding
    readonly property real contentY: root.cardY + root.cardPadding + root.headerHeight + root.headerGap

    readonly property rect liveRect: Qt.rect(
        root._mix(root.homeRect.x, root.cardX, root.progressX),
        root._mix(root.homeRect.y, root.cardY, root.progressY),
        Math.max(1, root._mix(root.homeRect.width, root.cardWidth, root.progressX)),
        Math.max(1, root._mix(root.homeRect.height, root.cardHeight, root.progressY)))
    // Which way the card mostly travels, -1 up to 1 down: only a card pushed
    // aside by the screen's edge bends; one that opens in place just grows.
    readonly property real drift: Math.max(-1, Math.min(1,
        2 * (root.cardY + root.cardHeight / 2 - root._placedHome.y - root._placedHome.height / 2) / Math.max(1, root.cardHeight)))

    FontMetrics {
        id: labelMetrics
        font.family: Appearance.font.family.main
        font.pixelSize: Appearance.font.pixelSize.smaller
    }

    // The card spills past the shrunk canvas in Edit Mode (PointerBoundsEscape).
    PointerBoundsEscape {}

    // Click anywhere outside closes; a press on another icon closes the folder
    // rather than launching through. On its way out it stops nothing.
    MouseArea {
        anchors.fill: parent
        enabled: !root.closing
        acceptedButtons: Qt.AllButtons
        onClicked: root.dismiss()
        onWheel: wheel => wheel.accepted = true
    }

    Item {
        id: stage
        width: root.width
        height: root.height
        scale: root.counterScale
        transformOrigin: Item.TopLeft
        visible: root.covering
        PointerBoundsEscape {}

        DockMorphSurface {
            id: surface
            // Only as large as the way from the tile to the card.
            readonly property real margin: 40
            x: Math.floor(Math.min(root.homeRect.x, root.cardX)) - surface.margin
            y: Math.floor(Math.min(root.homeRect.y, root.cardY)) - surface.margin
            width: Math.ceil(Math.max(root.homeRect.x + root.homeRect.width, root.cardX + root.cardWidth)) + surface.margin - x
            height: Math.ceil(Math.max(root.homeRect.y + root.homeRect.height, root.cardY + root.cardHeight)) + surface.margin - y
            cardRect: Qt.rect(root.liveRect.x - x, root.liveRect.y - y, root.liveRect.width, root.liveRect.height)
            cornerRadius: root._mix(root.originRadius, Appearance.rounding.windowRounding, Math.max(0, Math.min(1, motion.lead)))
            fillColor: ColorUtils.mix(Appearance.m3colors.m3surfaceContainer, root.originColor, root.phase(0, 0.7))
            shadowColor: ColorUtils.applyAlpha(Appearance.m3colors.m3shadow, 0.17 * root.phase(0.25, 0.9))
            leadAxis: Qt.vector2d(0, root.drift < 0 ? -1 : 1)
            bow: Math.max(-7, Math.min(12, motion.leadVelocity * 1.3)) * Math.abs(root.drift)
            pinch: Math.max(0, Math.min(5, motion.leadVelocity * 0.5)) * Math.abs(root.drift)
            opacity: root._materialOrigin ? root.phase(0, 0.2) : 1
        }
        // A cookie or a clover is not a rounded rectangle: it dissolves into
        // the card as that grows past it.
        Loader {
            active: root._materialOrigin
            x: root.liveRect.x + (root.liveRect.width - width) / 2
            y: root.liveRect.y + (root.liveRect.height - height) / 2
            width: root.homeRect.width
            height: root.homeRect.height
            scale: Math.min(root.liveRect.width, root.liveRect.height) / Math.max(1, width)
            opacity: 1 - root.phase(0.1, 0.35)
            visible: opacity > 0
            sourceComponent: MaterialShape {
                shape: root.originShape === "clover" ? MaterialShape.Shape.Clover4Leaf : MaterialShape.Shape.Cookie9Sided
                color: root.originColor
            }
        }

        // Presses between the cells stay in the card.
        MouseArea {
            x: root.cardX
            y: root.cardY
            width: root.cardWidth
            height: root.cardHeight
            enabled: !root.closing
            acceptedButtons: Qt.AllButtons
        }

        RowLayout {
            x: root.liveRect.x + root.cardPadding
            y: root.liveRect.y + root.cardPadding
            width: Math.max(1, root.liveRect.width - root.cardPadding * 2)
            height: root.headerHeight
            spacing: 0
            opacity: root.labelReveal
            visible: opacity > 0
            enabled: !root.closing

            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                text: root.entry.name || Translation.tr("App group")
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.Medium
                color: Appearance.colors.colOnSurface
                elide: Text.ElideRight
            }
            HeaderButton {
                symbol: "edit"
                onClicked: root.dismiss("rename")
            }
            HeaderButton {
                visible: !root.entry.stack
                symbol: root.entry.large ? "close_fullscreen" : "open_in_full"
                onClicked: root.dismiss("extend")
            }
            HeaderButton {
                // A stack is kept by the stacks option, not by hand:
                // ungrouping one would only see it re-form.
                visible: !root.entry.stack
                symbol: "folder_off"
                onClicked: root.dismiss("ungroup")
            }
        }

        // A grid that scrolls is cut at its edges. On the way that window runs
        // from the tile to the card with the icons, so it never cuts one short.
        Item {
            id: window
            x: root._mix(root.homeRect.x, root.contentX, root.progressX)
            y: root._mix(root.homeRect.y, root.contentY, root.progressY)
            width: Math.max(1, root._mix(root.homeRect.width, root.contentWidth, root.progressX))
            height: Math.max(1, root._mix(root.homeRect.height, root.viewHeight, root.progressY))
            clip: view.interactive

            StyledFlickable {
                id: view
                x: root.contentX - window.x
                y: root.contentY - window.y
                width: root.contentWidth
                height: root.viewHeight
                contentHeight: root.gridHeight
                interactive: contentHeight > height + 1
                boundsBehavior: Flickable.StopAtBounds
                clip: false
                enabled: !root.closing

                Repeater {
                    model: root.apps
                    delegate: RippleButton {
                        id: cell
                        required property var modelData
                        required property int index
                        readonly property real pictureX: (width - root.cellIcon) / 2
                        // Scrolled out of the card: it has no part in the motion.
                        readonly property bool inView: y + height > view.contentY && y < view.contentY + view.height

                        x: (index % root.columns) * root.cellWidth
                        y: Math.floor(index / root.columns) * (root.cellHeight + root.rowGap)
                        width: root.cellWidth
                        height: root.cellHeight
                        // The tile's own pictures stay on top of the ones that
                        // come out from behind them.
                        z: -index
                        visible: root.resting || cell.inView
                        // Disabled while it closes, which would dim it.
                        opacity: 1
                        opacityBehaviorEnabled: false
                        padding: 0
                        buttonRadius: Appearance.rounding.normal
                        colBackground: "transparent"
                        // An icon passing under the pointer is not being hovered.
                        colBackgroundHover: root.resting ? Appearance.colors.colLayer1Hover : "transparent"
                        colRipple: Appearance.colors.colLayer1Active
                        scaleBehaviorEnabled: false
                        pointingHandCursor: true
                        activeFocusOnTab: true
                        onClicked: root.launch(cell.modelData)
                        Keys.onReturnPressed: clicked()

                        DockMorphFlight {
                            id: flight
                            popup: root
                            index: cell.index
                            restX: cell.x + cell.pictureX
                            restY: cell.y + root.cellPad - view.contentY
                            size: root.cellIcon
                        }

                        contentItem: Item {
                            DesktopGroupIcon {
                                x: cell.pictureX
                                y: root.cellPad
                                width: root.cellIcon
                                height: root.cellIcon
                                app: cell.modelData
                                mask: root.mask
                                opacity: flight.opacity
                                transform: [
                                    Scale {
                                        xScale: flight.scale
                                        yScale: flight.scale
                                    },
                                    Translate {
                                        x: flight.x
                                        y: flight.y
                                    }
                                ]
                            }
                            StyledText {
                                x: 3
                                y: root.cellPad + root.cellIcon + root.labelGap
                                width: cell.width - 6
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: cell.modelData.name || cell.modelData.id
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnSurface
                                opacity: root.labelReveal
                                // Under its icon all the way.
                                transform: Translate {
                                    x: flight.x + root.cellIcon * (flight.scale - 1) / 2
                                    y: flight.y + root.cellIcon * (flight.scale - 1)
                                }
                            }
                        }
                    }
                }
            }
        }

        StyledText {
            x: root.contentX + 6
            y: root.contentY
            width: root.contentWidth - 12
            visible: root.count === 0
            opacity: root.labelReveal
            text: Translation.tr("No applications in this group")
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colSubtext
            wrapMode: Text.Wrap
        }
    }

    component HeaderButton: RippleButton {
        id: headerButton
        property string symbol: ""
        implicitWidth: 32
        implicitHeight: 32
        buttonRadius: Appearance.rounding.full
        colBackground: "transparent"
        colBackgroundHover: Appearance.colors.colLayer1Hover
        colRipple: Appearance.colors.colLayer1Active
        scaleBehaviorEnabled: false
        pointingHandCursor: true
        activeFocusOnTab: true
        Keys.onReturnPressed: clicked()
        contentItem: MaterialSymbol {
            text: headerButton.symbol
            iconSize: 18
            color: Appearance.colors.colOnSurfaceVariant
            horizontalAlignment: Text.AlignHCenter
        }
    }
}
