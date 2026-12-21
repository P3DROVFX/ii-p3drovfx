import QtQuick
import qs.calendar.dashboard

/**
 * Where each overview piece goes, from the settled width (IMPLEMENTATION_PROMPT §14):
 *  wide    ≥ 1400 and no sheet: hero 400 + 3 × 2 bento filling the height
 *  medium  1100–1400 or a sheet: hero 400 + 2 columns of 333 rows, scrolling
 *  narrow  700–1100: hero band 180 on top + 2 columns
 *  compact < 700: one column
 * Rects are { x, y, w, h } in the page's coordinates; `scrollHero` says the
 * hero scrolls with the cards.
 */
QtObject {
    id: root

    property real windowWidth: 0
    property real width: 0
    property real height: 0
    property bool sheetOpen: false

    readonly property real gap: DashboardStyle.gap
    readonly property real rowH: DashboardStyle.bentoRowHeight
    readonly property string mode: root.windowWidth >= DashboardStyle.wideMin && !root.sheetOpen ? "wide"
        : root.windowWidth >= DashboardStyle.mediumMin && root.width >= DashboardStyle.heroWidth + 480 ? "medium"
        : root.width >= DashboardStyle.narrowMin ? "narrow" : "compact"
    readonly property bool scrollHero: root.mode === "narrow" || root.mode === "compact"
    readonly property bool heroBand: root.mode === "narrow"

    readonly property var hero: root.mode === "wide" || root.mode === "medium"
        ? { x: 0, y: 0, w: DashboardStyle.heroWidth, h: root.height }
        : root.mode === "narrow" ? { x: 0, y: 0, w: root.width, h: DashboardStyle.heroBandHeight }
        : { x: 0, y: 0, w: root.width, h: Math.max(560, root.height) }

    // The cards' area.
    readonly property real ax: root.mode === "wide" || root.mode === "medium" ? DashboardStyle.heroWidth + root.gap : 0
    readonly property real ay: root.scrollHero ? root.hero.h + root.gap : 0
    readonly property real aw: Math.max(0, root.width - root.ax)

    function cell(col, row, span, cols, rowHeight) {
        const colW = (root.aw - root.gap * (cols - 1)) / cols;
        return { x: root.ax + col * (colW + root.gap), y: root.ay + row * (rowHeight + root.gap),
                 w: colW * span + root.gap * (span - 1), h: rowHeight };
    }

    readonly property var cards: {
        if (root.mode === "wide") {
            const rowHeight = Math.max(0, (root.height - root.gap) / 2);
            return {
                tasks: root.cell(0, 0, 1, 3, rowHeight),
                board: root.cell(1, 0, 2, 3, rowHeight),
                spaces: root.cell(0, 1, 2, 3, rowHeight),
                habits: root.cell(2, 1, 1, 3, rowHeight)
            };
        }
        if (root.mode === "compact") {
            return {
                tasks: root.cell(0, 0, 1, 1, root.rowH),
                habits: root.cell(0, 1, 1, 1, root.rowH),
                spaces: root.cell(0, 2, 1, 1, root.rowH),
                board: root.cell(0, 3, 1, 1, root.rowH + 80)
            };
        }
        return {
            tasks: root.cell(0, 0, 1, 2, root.rowH),
            habits: root.cell(1, 0, 1, 2, root.rowH),
            spaces: root.cell(0, 1, 2, 2, root.rowH),
            board: root.cell(0, 2, 2, 2, root.rowH)
        };
    }

    readonly property real contentHeight: {
        if (root.mode === "wide")
            return root.height;
        const b = root.cards.board;
        return b.y + b.h;
    }
}
