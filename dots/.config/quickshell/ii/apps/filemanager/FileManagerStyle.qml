pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.functions

/**
 * Material 3 Expressive design tokens for the standalone File Manager app.
 *
 * All surfaces, accents, radii, typography axes, and motion curves derive live from
 * `Appearance` (`colors.json` via matugen). Never hardcode static hex colors here.
 */
Singleton {
    id: root

    // Global icon presentation preference (synced from FileManagerStore.simpleIcons)
    property bool simpleIcons: false
    // Files and folders drawn with the desktop's icon pack (FileManagerIcons)
    property bool packIcons: false
    // Both draw folders as squares; the shell's own folder is 5:4.
    readonly property bool squareFolders: simpleIcons || packIcons

    // ── Surface ladder ──────────────────────────────────────────────────
    readonly property color colSurface: Config.options?.appearance?.transparency?.enable
        ? Appearance.colors.colLayer0
        : Appearance.m3colors.m3background
    readonly property color colSurfaceLowest: Appearance.m3colors.m3surfaceContainerLowest
    readonly property color colSurfaceLow: Appearance.colors.colLayer1
    readonly property color colSurfaceContainer: Appearance.m3colors.m3surfaceContainer
    readonly property color colSurfaceHigh: Appearance.m3colors.m3surfaceContainerHigh
    readonly property color colSurfaceHighest: Appearance.m3colors.m3surfaceContainerHighest
    readonly property color colSurfaceBright: Appearance.m3colors.m3surfaceBright

    readonly property color colLayer1: Appearance.colors.colLayer1
    readonly property color colLayer1Hover: Appearance.colors.colLayer1Hover
    readonly property color colLayer1Active: Appearance.colors.colLayer1Active

    readonly property color colLayer2: Appearance.colors.colLayer2
    readonly property color colLayer2Hover: Appearance.colors.colLayer2Hover
    readonly property color colLayer2Active: Appearance.colors.colLayer2Active

    readonly property color colLayer3: Appearance.colors.colLayer3
    readonly property color colLayer3Hover: Appearance.colors.colLayer3Hover
    readonly property color colLayer3Active: Appearance.colors.colLayer3Active

    readonly property color colLayer4: Appearance.colors.colLayer4
    readonly property color colLayer4Hover: Appearance.colors.colLayer4Hover
    readonly property color colLayer4Active: Appearance.colors.colLayer4Active

    readonly property color colOnSurface: Appearance.colors.colOnSurface
    readonly property color colOnSurfaceVariant: Appearance.colors.colOnSurfaceVariant
    readonly property color colSubtext: Appearance.colors.colSubtext
    readonly property color colOutline: Appearance.colors.colOutline
    readonly property color colOutlineVariant: Appearance.colors.colOutlineVariant
    readonly property color colInverseSurface: Appearance.m3colors.m3inverseSurface
    readonly property color colInverseOnSurface: Appearance.m3colors.m3inverseOnSurface
    readonly property color colInversePrimary: Appearance.m3colors.m3inversePrimary

    // ── Core M3 accent roles ────────────────────────────────────────────
    readonly property color colPrimary: Appearance.colors.colPrimary
    readonly property color colOnPrimary: Appearance.colors.colOnPrimary
    readonly property color colPrimaryHover: Appearance.colors.colPrimaryHover
    readonly property color colPrimaryActive: Appearance.colors.colPrimaryActive
    readonly property color colPrimaryContainer: Appearance.colors.colPrimaryContainer
    readonly property color colOnPrimaryContainer: Appearance.colors.colOnPrimaryContainer
    readonly property color colPrimaryContainerHover: ColorUtils.mix(colPrimaryContainer, colOnPrimaryContainer, 0.92)

    readonly property color colSecondary: Appearance.colors.colSecondary
    readonly property color colOnSecondary: Appearance.colors.colOnSecondary
    readonly property color colSecondaryContainer: Appearance.colors.colSecondaryContainer
    readonly property color colOnSecondaryContainer: Appearance.colors.colOnSecondaryContainer
    readonly property color colSecondaryContainerHover: Appearance.colors.colSecondaryContainerHover
    readonly property color colSecondaryContainerActive: Appearance.colors.colSecondaryContainerActive

    readonly property color colTertiary: Appearance.colors.colTertiary
    readonly property color colOnTertiary: Appearance.colors.colOnTertiary
    readonly property color colTertiaryContainer: Appearance.colors.colTertiaryContainer
    readonly property color colOnTertiaryContainer: Appearance.colors.colOnTertiaryContainer
    readonly property color colTertiaryContainerHover: ColorUtils.mix(colTertiaryContainer, colOnTertiaryContainer, 0.92)

    readonly property color colError: Appearance.colors.colError
    readonly property color colOnError: Appearance.colors.colOnError
    readonly property color colErrorContainer: Appearance.colors.colErrorContainer
    readonly property color colOnErrorContainer: Appearance.colors.colOnErrorContainer

    // ── Harmonized semantic hues (adapt live to light/dark + matugen) ───
    // Derived from the active primary/container lightness so contrast holds in every scheme.
    readonly property color colBlue: ColorUtils.colorWithHueOf(colPrimary, "#4a8cff")
    readonly property color colOnBlue: ColorUtils.colorWithHueOf(colOnPrimary, "#4a8cff")
    readonly property color colBlueContainer: ColorUtils.colorWithHueOf(colPrimaryContainer, "#4a8cff")
    readonly property color colOnBlueContainer: ColorUtils.colorWithHueOf(colOnPrimaryContainer, "#4a8cff")

    readonly property color colAmber: ColorUtils.colorWithHueOf(colPrimary, "#e5a034")
    readonly property color colAmberContainer: ColorUtils.colorWithHueOf(colPrimaryContainer, "#e5a034")
    readonly property color colOnAmberContainer: ColorUtils.colorWithHueOf(colOnPrimaryContainer, "#e5a034")

    readonly property color colRose: ColorUtils.colorWithHueOf(colPrimary, "#e85d87")
    readonly property color colRoseContainer: ColorUtils.colorWithHueOf(colPrimaryContainer, "#e85d87")
    readonly property color colOnRoseContainer: ColorUtils.colorWithHueOf(colOnPrimaryContainer, "#e85d87")

    readonly property color colViolet: ColorUtils.colorWithHueOf(colPrimary, "#9370ff")
    readonly property color colVioletContainer: ColorUtils.colorWithHueOf(colPrimaryContainer, "#9370ff")
    readonly property color colOnVioletContainer: ColorUtils.colorWithHueOf(colOnPrimaryContainer, "#9370ff")

    // GitHub contribution heatmap — exact GH[data-viz] greens from Home.tsx:GH[].
    // These are the prototype's dedicated data-visualisation palette (literal in
    // Home.tsx, not CSS variables), so they stay exact; the empty level follows
    // the live theme. All binding still happens here, never in individual views.
    readonly property var ghColors: [
        colSurfaceHighest, // level 0 — theme surface
        "#0e4429",         // level 1
        "#006d32",         // level 2
        "#26a641",         // level 3
        "#39d353"          // level 4
    ]

    // GitHub's intensity is relative to the real maximum of the calendar, not
    // to the prototype's fixed mock thresholds (4/7/10). The observed range is
    // split into four equal bands, so a calendar with a max of 80 maps 1→dark
    // green and 80→bright green instead of saturating every non-zero day.
    function ghLevel(count: int, maxCount: int): int {
        const n = Math.max(0, Number(count || 0));
        if (n <= 0) return 0;
        const m = Math.max(1, Number(maxCount || 0));
        const ratio = n / m;
        if (ratio <= 0.25) return 1;
        if (ratio <= 0.50) return 2;
        if (ratio <= 0.75) return 3;
        return 4;
    }

    function hueTokens(name: string): var {
        switch (name) {
        case "secondary":
            return { container: colSecondaryContainer, onContainer: colOnSecondaryContainer, accent: colSecondary };
        case "tertiary":
            return { container: colTertiaryContainer, onContainer: colOnTertiaryContainer, accent: colTertiary };
        case "blue":
            return { container: colBlueContainer, onContainer: colOnBlueContainer, accent: colBlue };
        case "amber":
            return { container: colAmberContainer, onContainer: colOnAmberContainer, accent: colAmber };
        case "rose":
            return { container: colRoseContainer, onContainer: colOnRoseContainer, accent: colRose };
        case "violet":
            return { container: colVioletContainer, onContainer: colOnVioletContainer, accent: colViolet };
        case "primary":
        default:
            return { container: colPrimaryContainer, onContainer: colOnPrimaryContainer, accent: colPrimary };
        }
    }

    // ── Radii & spacing (respects Appearance.rounding.scale) ────────────
    readonly property real radiusSmall: Appearance.rounding.small
    readonly property real radiusNormal: Appearance.rounding.normal
    readonly property real radiusLarge: Appearance.rounding.large
    readonly property real radiusVeryLarge: Appearance.rounding.verylarge
    readonly property real radiusFull: Appearance.rounding.full
    readonly property real radiusRailBig: Math.round(23 * Appearance.rounding.scale)
    readonly property real radiusRailSmall: Math.round(6 * Appearance.rounding.scale)
    readonly property real radiusPane: Math.round(28 * Appearance.rounding.scale)
    readonly property real radiusToolbar: Math.round(26 * Appearance.rounding.scale)
    readonly property real radiusWindow: Appearance.rounding.windowRounding

    readonly property real paneGap: 12
    // Effective scale factor applied to both sidebars (left rail & right DetailsPanel).
    // Synced from apps/filemanager.qml (combines small-screen readability boost + user slider).
    property real sidebarScale: 1.0
    readonly property real railWidthExpandedBase: 276
    readonly property real railWidthCollapsedBase: 76
    readonly property real detailsWidthNormalBase: 352
    readonly property real detailsWidthWideBase: 520
    readonly property real railWidthExpanded: Math.round(railWidthExpandedBase * sidebarScale)
    readonly property real railWidthCollapsed: Math.round(railWidthCollapsedBase * sidebarScale)
    readonly property real detailsWidthNormal: detailsWidthNormalBase
    readonly property real detailsWidthWide: detailsWidthWideBase
    readonly property real detailsPanelWidthNormal: Math.round(detailsWidthNormalBase * sidebarScale)
    readonly property real detailsPanelWidthWide: Math.round(detailsWidthWideBase * sidebarScale)

    function pill(h: real): real {
        return Math.min(h / 2, radiusFull);
    }

    // ── Typography (minimal variable-axis faces to prevent FreeType mmap bloat) ─
    // Each unique (family, variableAxes, weight) tuple causes Qt6/FreeType to mmap
    // the 3.9 MB variable TTF again. Keep only the 2 expressive hero/digit voices
    // distinct and share Appearance.font.variableAxes.main for all body/UI labels.
    readonly property string fontMain: Appearance.font.family.main
    readonly property string fontTitle: Appearance.font.family.title
    readonly property string fontDigits: Appearance.font.family.title
    readonly property string fontMono: Appearance.font.family.monospace

    readonly property var axesDigits: ({ "wght": 760, "wdth": 32, "ROND": 100 })
    readonly property var axesDisplay: ({ "wght": 740, "wdth": 112, "ROND": 100 })
    readonly property var axesRound: Appearance.font.variableAxes.main
    readonly property var axesRoundBold: Appearance.font.variableAxes.main
    readonly property var axesCondensed: Appearance.font.variableAxes.main
    readonly property var axesWide: axesDisplay
    readonly property var axesCaption: Appearance.font.variableAxes.main

    // ── Tag accent helper (FileTile.tsx:TAGS) ───────────────────────────
    function tagColor(tagName: string): color {
        switch (String(tagName || "")) {
        case "Work":     return colBlue;
        case "Finance":  return colAmber;
        case "College":  return colViolet;
        case "Personal": return colRose;
        case "Travel":   return colTertiary;
        case "Ideas":    return colPrimary;
        default:         return colSecondary;
        }
    }

    // ── Motion tokens ───────────────────────────────────────────────────
    readonly property bool reducedMotion: Appearance.reducedMotion
    readonly property var motionFast: Appearance.animation.elementMoveFast
    readonly property var motionDefault: Appearance.animation.elementMove
    readonly property var motionSmall: Appearance.animation.elementMoveSmall
    readonly property var motionEnter: Appearance.animation.elementMoveEnter
    readonly property var motionExit: Appearance.animation.elementMoveExit
}
