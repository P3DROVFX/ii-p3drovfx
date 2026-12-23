pragma Singleton

import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

/**
 * Every measure, colour role, shape and motion token of the calendar dashboard.
 * Numbers come from the approved artboards (docs/design/calendar-dashboard,
 * 1 CSS px = 1 QML px); colours are Appearance roles, never hex.
 */
Singleton {
    id: root

    // ── Surfaces (design token → Appearance) ────────────────────────────
    readonly property color bg: Appearance.colors.colLayer0
    readonly property color l1: Appearance.colors.colLayer1
    // Hover/press = an 8 % / 12 % layer of the content colour over the surface.
    // Appearance's ready-made hovers mix in translucent layer colours and
    // come out darker or off-hue on these surfaces.
    readonly property color l1Hover: root.state(root.l1, root.tx, true, false)
    readonly property color l1Active: root.state(root.l1, root.tx, false, true)
    readonly property color l2: Appearance.colors.colLayer2
    readonly property color l2Hover: root.state(root.l2, root.tx, true, false)
    readonly property color l2Active: root.state(root.l2, root.tx, false, true)
    readonly property color hi: Appearance.colors.colSurfaceContainerHigh
    readonly property color hst: Appearance.colors.colSurfaceContainerHighest
    readonly property color hstHover: root.state(root.hst, root.tx, true, false)
    readonly property color hstActive: root.state(root.hst, root.tx, false, true)
    readonly property color tx: Appearance.colors.colOnLayer0
    readonly property color sub: Appearance.colors.colSubtext
    readonly property color ol: Appearance.colors.colOutlineVariant
    readonly property color p: Appearance.colors.colPrimary
    readonly property color pHover: root.state(root.p, root.onp, true, false)
    readonly property color pActive: root.state(root.p, root.onp, false, true)
    readonly property color onp: Appearance.colors.colOnPrimary
    readonly property color pc: Appearance.colors.colPrimaryContainer
    readonly property color pcHover: root.state(root.pc, root.onpc, true, false)
    readonly property color onpc: Appearance.colors.colOnPrimaryContainer
    readonly property color sc: Appearance.colors.colSecondaryContainer
    readonly property color scHover: root.state(root.sc, root.onsc, true, false)
    readonly property color scActive: root.state(root.sc, root.onsc, false, true)
    readonly property color onsc: Appearance.colors.colOnSecondaryContainer
    readonly property color t: Appearance.colors.colTertiary
    readonly property color ont: Appearance.colors.colOnTertiary
    readonly property color tc: Appearance.colors.colTertiaryContainer
    readonly property color tcHover: root.state(root.tc, root.ontc, true, false)
    readonly property color ontc: Appearance.colors.colOnTertiaryContainer
    readonly property color er: Appearance.colors.colError
    readonly property color erc: Appearance.colors.colErrorContainer

    // "X a N %" of the design: opacity, not transparency.
    function tint(color, percent) {
        return Qt.rgba(color.r, color.g, color.b, color.a * percent / 100);
    }

    // Hover/press overlay on any filled surface (state layer of its own content colour).
    function state(base, content, hovered, pressed) {
        if (pressed)
            return Qt.tint(base, root.tint(content, 12));
        if (hovered)
            return Qt.tint(base, root.tint(content, 8));
        return base;
    }

    // Kanban column colours: [surface, content].
    function columnColors(status) {
        switch (status) {
        case "doing":
            return [root.sc, root.onsc];
        case "review":
            return [root.tc, root.ontc];
        default:
            return [root.l2, root.tx];
        }
    }

    // ── Spacing ─────────────────────────────────────────────────────────
    readonly property int pagePadding: 12
    readonly property int pagePaddingTop: 4
    readonly property int gap: 12
    readonly property int gapSmall: 8
    readonly property int gapTiny: 4
    readonly property int groupGap: 4
    readonly property int cardPadding: 20
    readonly property int cardGap: 14
    readonly property int heroPadding: 24
    readonly property int sheetPadding: 18
    readonly property int sheetGap: 14

    // ── Radii ───────────────────────────────────────────────────────────
    readonly property real radiusCard: 32
    readonly property real radiusInner: 23
    readonly property real radiusRow: 12
    readonly property real radiusGroupOuter: 23
    readonly property real radiusGroupInner: 6
    readonly property real radiusChip: 14
    readonly property real radiusField: 12
    readonly property real radiusColumn: 24
    readonly property real radiusFull: 9999

    // ── Sizes ───────────────────────────────────────────────────────────
    readonly property int topBarHeight: 64
    readonly property int controlHeight: 44
    readonly property int chipHeight: 36
    readonly property int pillHeight: 32
    readonly property int taskRowHeight: 52
    readonly property int habitRowHeight: 50
    readonly property int linkRowHeight: 54
    readonly property int automationRowHeight: 60
    readonly property int heroWidth: 400
    readonly property int heroBandHeight: 180
    readonly property int sheetMin: 320
    readonly property int sheetMax: 400
    readonly property int searchWidth: 300
    readonly property int headerShape: 44
    readonly property int sheetShape: 48
    readonly property int rowShape: 40
    readonly property int kanbanMinColumn: 260
    readonly property int bentoRowHeight: 333

    // ── Breakpoints (settled content width) ─────────────────────────────
    readonly property int wideMin: 1400
    readonly property int mediumMin: 1100
    readonly property int narrowMin: 700
    // Window width.
    readonly property int searchFieldMin: 1100
    readonly property int tabLabelsMin: 760

    // ── Type (px, weight) ───────────────────────────────────────────────
    readonly property int pageTitleSize: 30
    readonly property int pageTitleLine: 34
    readonly property int sheetTitleSize: 22
    readonly property int sheetTitleLine: 26
    readonly property int cardTitleSize: 18
    readonly property int cardTitleLine: 24
    readonly property int bodySize: 15
    readonly property int metaSize: 13
    readonly property int smallSize: 12
    readonly property int captionSize: 12
    readonly property int heroTitleSize: 52
    readonly property int heroTitleLine: 56
    readonly property int heroCountdownSize: 30
    readonly property int heroCountdownLine: 34
    readonly property int weightRegular: 450
    readonly property int weightMedium: 500
    readonly property int weightSemi: 600
    readonly property int weightTitle: 650
    readonly property int weightBold: 700

    // ── Shapes by role ──────────────────────────────────────────────────
    readonly property var shapeTasks: MaterialShape.Shape.Circle
    readonly property var shapeBoard: MaterialShape.Shape.Cookie6Sided
    readonly property var shapeSpaces: MaterialShape.Shape.Cookie9Sided
    readonly property var shapeHabits: MaterialShape.Shape.Cookie12Sided
    readonly property var shapePlan: MaterialShape.Shape.Cookie6Sided
    readonly property var shapeEvents: MaterialShape.Shape.Circle
    readonly property var shapeNotes: MaterialShape.Shape.Clover4Leaf
    readonly property var shapeFiles: MaterialShape.Shape.Cookie7Sided
    readonly property var shapeInbox: MaterialShape.Shape.Burst
    readonly property var shapeHeroHalo: MaterialShape.Shape.Cookie12Sided
    readonly property var shapeHeroBadge: MaterialShape.Shape.Cookie9Sided
    readonly property var shapeActive: MaterialShape.Shape.Cookie12Sided
    readonly property var shapeIdle: MaterialShape.Shape.Circle
    readonly property var shapeWellbeing: MaterialShape.Shape.Flower
    function shapeDate(kind) {
        return ({ birthday: MaterialShape.Shape.Cookie9Sided, anniversary: MaterialShape.Shape.Heart,
            celebration: MaterialShape.Shape.Burst, holiday: MaterialShape.Shape.Sunny })[kind] ?? MaterialShape.Shape.Clover4Leaf;
    }
    // Habit badges rotate through these so neighbours never look alike.
    // Shapes stored in study.json by name ("Sunny", "Cookie7Sided"…).
    function shapeByName(name, fallback) {
        const value = MaterialShape.Shape[String(name ?? "")];
        return value !== undefined ? value : (fallback ?? MaterialShape.Shape.Circle);
    }

    readonly property var habitShapes: [MaterialShape.Shape.Cookie7Sided, MaterialShape.Shape.Clover4Leaf,
        MaterialShape.Shape.Burst, MaterialShape.Shape.Cookie9Sided, MaterialShape.Shape.Flower]
    readonly property var spaceShapes: [MaterialShape.Shape.Sunny, MaterialShape.Shape.Cookie9Sided,
        MaterialShape.Shape.Cookie7Sided, MaterialShape.Shape.Clover4Leaf]

    // Curated space icons (SpaceSheet).
    readonly property var spaceIcons: ["work", "home", "folder", "groups", "travel", "event", "functions", "science", "school", "menu_book", "translate", "biotech", "code",
        "calculate", "history_edu", "psychology", "palette", "music_note", "fitness_center", "public", "gavel",
        "account_balance", "architecture", "medical_services", "language", "edit_note", "terminal", "draw",
        "savings", "rocket_launch"]
    readonly property var habitIcons: ["translate", "menu_book", "fitness_center", "style", "water_drop", "self_improvement",
        "directions_run", "bedtime", "edit_note", "music_note", "code", "psychology", "spa", "restaurant",
        "local_fire_department", "school"]

    // ── Motion ──────────────────────────────────────────────────────────
    readonly property bool reducedMotion: Appearance.reducedMotion
    readonly property var motionFast: Appearance.animation.elementMoveFast
    readonly property var motionMove: Appearance.animation.elementMove
    readonly property var motionEnter: Appearance.animation.elementMoveEnter
    readonly property var motionExit: Appearance.animation.elementMoveExit
    readonly property var motionSnap: Appearance.animation.elementMoveSnap
    readonly property var motionBounce: Appearance.animation.clickBounce
    readonly property int sectionOffset: 18
    readonly property int pageOffset: 24
    readonly property int staggerStep: 26
}
