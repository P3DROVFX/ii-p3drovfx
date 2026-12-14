pragma Singleton

import QtQuick
import Quickshell
import qs.clock.components
import qs.modules.common

/**
 * Design tokens, measurements, and responsive grid tables for ii Weather.
 * Every colour comes from ClockStyle / Appearance (never hex literals).
 */
Singleton {
    id: root

    // ── Colour aliases ──────────────────────────────────────────────────
    readonly property color colBackground: ClockStyle.colBackground
    readonly property color colOnBackground: ClockStyle.colOnBackground
    readonly property color colLayer1: ClockStyle.colPane
    readonly property color colLayer2: ClockStyle.colRailRow
    readonly property color colLayer2Hover: ClockStyle.colRailRowHover
    readonly property color colSheet: ClockStyle.colSheet
    readonly property color colField: ClockStyle.colField
    readonly property color colFieldHover: ClockStyle.colFieldHover
    readonly property color colOnSurface: ClockStyle.colOnSurface
    readonly property color colOnSurfaceVariant: ClockStyle.colOnSurfaceVariant
    readonly property color colSubtext: ClockStyle.colSubtext
    readonly property color colOutline: ClockStyle.colOutline

    readonly property color colPrimary: ClockStyle.colPrimary
    readonly property color colPrimaryHover: ClockStyle.colPrimaryHover
    readonly property color colPrimaryActive: ClockStyle.colPrimaryActive
    readonly property color colOnPrimary: ClockStyle.colOnPrimary
    readonly property color colPrimaryContainer: ClockStyle.colPrimaryContainer
    readonly property color colPrimaryContainerHover: ClockStyle.colPrimaryContainerHover
    readonly property color colOnPrimaryContainer: ClockStyle.colOnPrimaryContainer
    readonly property color colSecondaryContainer: ClockStyle.colSecondaryContainer
    readonly property color colSecondaryContainerHover: ClockStyle.colSecondaryContainerHover
    readonly property color colSecondaryContainerActive: ClockStyle.colSecondaryContainerActive
    readonly property color colOnSecondaryContainer: ClockStyle.colOnSecondaryContainer
    readonly property color colTertiary: ClockStyle.colTertiary
    readonly property color colOnTertiary: ClockStyle.colOnTertiary
    readonly property color colTertiaryContainer: ClockStyle.colTertiaryContainer
    readonly property color colTertiaryContainerHover: ClockStyle.colTertiaryContainerHover
    readonly property color colOnTertiaryContainer: ClockStyle.colOnTertiaryContainer
    readonly property color colError: ClockStyle.colError
    readonly property color colOnError: ClockStyle.colOnError
    readonly property color colErrorContainer: ClockStyle.colErrorContainer
    readonly property color colOnErrorContainer: ClockStyle.colOnErrorContainer

    function tint(col, alpha) {
        return Qt.rgba(col.r, col.g, col.b, alpha);
    }

    // ── Radii ───────────────────────────────────────────────────────────
    readonly property real radiusJoin: Appearance.rounding.verysmall      // 6
    readonly property real radiusSmall: ClockStyle.radiusSmall            // 12
    readonly property real radiusNormal: ClockStyle.radiusNormal          // 17
    readonly property real radiusLarge: ClockStyle.radiusLarge            // 23
    readonly property real radiusCard: ClockStyle.radiusCard              // 32
    readonly property real radiusFull: ClockStyle.radiusFull              // 999

    function pill(h) {
        return ClockStyle.pill(h);
    }

    // ── Typography ──────────────────────────────────────────────────────
    readonly property string fontMain: ClockStyle.fontMain
    readonly property string fontTitle: ClockStyle.fontTitle
    readonly property string fontNumbers: ClockStyle.fontNumbers
    readonly property var axesDigits: ClockStyle.axesDigits
    readonly property var axesDigitsBold: ClockStyle.axesDigitsBold

    readonly property int textHeroTemp: 104
    readonly property int textHeroTitle: 52
    readonly property int textSectionTitle: 24
    readonly property int textCardTitle: 18
    readonly property int textTileValue: 28
    readonly property int textTileValueLg: 30
    readonly property int textBody: 15
    readonly property int textCaption: 13
    readonly property int textTileCaption: 12

    // ── Layout measurements ─────────────────────────────────────────────
    readonly property int tileGap: 12
    readonly property int tilePadding: 18
    readonly property int tilePaddingCompact: 14
    readonly property int railFooterButtonHeight: 60
    readonly property int wideMin: 1100
    readonly property int compactMax: 700
    readonly property int topBarIconOnlyMax: 900
    readonly property int mediumRowHeight: 160
    readonly property int compactRowHeight: 152

    // ── View definitions ────────────────────────────────────────────────
    readonly property var views: [
        { id: "overview", icon: "grid_view",      label: "Overview" },
        { id: "forecast", icon: "calendar_today", label: "Forecast" },
        { id: "air",      icon: "air",            label: "Air quality" },
        { id: "map",      icon: "map",            label: "Map" }
    ]

    // ── Responsive Overview Grid table ──────────────────────────────────
    // Format: [col, row, colSpan, rowSpan] (0-indexed for QML GridLayout)
    readonly property var overviewGrid: ({
        now:        { wide: [0, 0, 2, 2], medium: [0, 1, 2, 2], compact: [0, 0, 2, 2] },
        hourly:     { wide: [2, 0, 4, 1], medium: [0, 0, 4, 1], compact: [0, 2, 2, 1] },
        wind:       { wide: [2, 1, 2, 2], medium: [0, 3, 2, 2], compact: [0, 3, 2, 2] },
        sun:        { wide: [4, 1, 2, 1], medium: [2, 1, 2, 1], compact: [0, 5, 2, 1] },
        days:       { wide: [0, 2, 2, 2], medium: [0, 5, 4, 1], compact: [0, 9, 2, 2] },
        humidity:   { wide: [4, 2, 1, 1], medium: [2, 2, 1, 1], compact: [0, 6, 1, 1] },
        pressure:   { wide: [5, 2, 1, 1], medium: [3, 2, 1, 1], compact: [1, 6, 1, 1] },
        rain:       { wide: [2, 3, 2, 1], medium: [2, 3, 2, 1], compact: [0, 7, 2, 1] },
        visibility: { wide: [4, 3, 1, 1], medium: [2, 4, 1, 1], compact: [0, 8, 1, 1] },
        air:        { wide: [5, 3, 1, 1], medium: [3, 4, 1, 1], compact: [1, 8, 1, 1] }
    })

    function gridCell(tileId, mode) {
        const entry = root.overviewGrid[tileId];
        if (!entry) return [0, 0, 1, 1];
        return entry[mode] ?? entry.wide;
    }

    function gridMode(pageLayoutWidth) {
        if (pageLayoutWidth >= root.wideMin) return "wide";
        if (pageLayoutWidth >= root.compactMax) return "medium";
        return "compact";
    }
}
