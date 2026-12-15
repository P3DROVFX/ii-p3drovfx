pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.functions

/**
 * Material 3 Expressive design tokens for ii Text Editor.
 *
 * All colors derive live from Appearance (colors.json via matugen).
 * Never hardcode hex colors anywhere in apps/texteditor/.
 */
Singleton {
    id: root

    // Debug centering crosshair enabled via TE_DEBUG_CENTER=1
    readonly property bool debugCenter: String(Quickshell.env("TE_DEBUG_CENTER") ?? "") === "1"

    // ── Surface ladder (§3.1) ───────────────────────────────────────────
    readonly property color colWindow: Config.options?.appearance?.transparency?.enable
        ? Appearance.colors.colLayer0
        : Appearance.m3colors.m3background
    readonly property color colPane: Appearance.colors.colLayer1
    readonly property color colPaneHover: Appearance.colors.colLayer1Hover
    readonly property color colPaneActive: Appearance.colors.colLayer1Active

    readonly property color colControl: Appearance.colors.colLayer2
    readonly property color colControlHover: Appearance.colors.colLayer2Hover
    readonly property color colControlActive: Appearance.colors.colLayer2Active

    readonly property color colSheet: Appearance.colors.colSurfaceContainerHigh
    readonly property color colField: Appearance.colors.colSurfaceContainerHighest
    readonly property color colFieldHover: ColorUtils.mix(colField, colOnSurface, 0.94)
    readonly property color colFieldActive: ColorUtils.mix(colField, colOnSurface, 0.88)

    // Solid opaque surfaces for floating in-window overlays (menus, Go to, status pill, sheets)
    // so underlying editor text never bleeds through when shell transparency is enabled.
    readonly property color colPopupSurface: Appearance.m3colors.m3surfaceContainerHigh
    readonly property color colPopupControl: Appearance.m3colors.m3surfaceContainer
    readonly property color colPopupControlHover: Appearance.m3colors.m3surfaceContainerHighest
    readonly property color colPopupField: Appearance.m3colors.m3surfaceContainerHighest

    // ── On-surface text & outline roles ─────────────────────────────────
    readonly property color colOnSurface: Appearance.colors.colOnLayer0
    readonly property color colOnPane: Appearance.colors.colOnLayer1
    readonly property color colOnControl: Appearance.colors.colOnLayer2
    readonly property color colSubtext: Appearance.colors.colSubtext
    readonly property color colDashed: Appearance.colors.colOutlineVariant

    // ── Accent roles ────────────────────────────────────────────────────
    readonly property color colPrimary: Appearance.colors.colPrimary
    readonly property color colOnPrimary: Appearance.colors.colOnPrimary
    readonly property color colPrimaryHover: Appearance.colors.colPrimaryHover
    readonly property color colPrimaryActive: Appearance.colors.colPrimaryActive

    readonly property color colPrimaryContainer: Appearance.colors.colPrimaryContainer
    readonly property color colOnPrimaryContainer: Appearance.colors.colOnPrimaryContainer
    readonly property color colPrimaryContainerHover: ColorUtils.mix(colPrimaryContainer, colOnPrimaryContainer, 0.92)
    readonly property color colPrimaryContainerActive: ColorUtils.mix(colPrimaryContainer, colOnPrimaryContainer, 0.84)

    readonly property color colTonal: Appearance.colors.colSecondaryContainer
    readonly property color colOnTonal: Appearance.colors.colOnSecondaryContainer
    readonly property color colTonalHover: Appearance.colors.colSecondaryContainerHover
    readonly property color colTonalActive: Appearance.colors.colSecondaryContainerActive

    readonly property color colTertiary: Appearance.colors.colTertiary
    readonly property color colOnTertiary: Appearance.colors.colOnTertiary
    readonly property color colTertiaryHover: ColorUtils.mix(colTertiary, colOnTertiary, 0.90)
    readonly property color colTertiaryActive: ColorUtils.mix(colTertiary, colOnTertiary, 0.82)

    readonly property color colTertiaryContainer: Appearance.colors.colTertiaryContainer
    readonly property color colOnTertiaryContainer: Appearance.colors.colOnTertiaryContainer
    readonly property color colTertiaryContainerHover: ColorUtils.mix(colTertiaryContainer, colOnTertiaryContainer, 0.92)

    readonly property color colError: Appearance.colors.colError
    readonly property color colOnError: Appearance.colors.colOnError
    readonly property color colErrorContainer: Appearance.colors.colErrorContainer
    readonly property color colOnErrorContainer: Appearance.colors.colOnErrorContainer

    // ── Radii & geometry (respecting Appearance.rounding.scale) ─────────
    readonly property real roundingScale: Appearance.rounding.scale
    readonly property real radiusVerySmall: Appearance.rounding.verysmall     // 6
    readonly property real radiusSmall: Appearance.rounding.small             // 12
    readonly property real radiusNormal: Appearance.rounding.normal           // 17
    readonly property real radiusLarge: Appearance.rounding.large             // 23
    readonly property real radiusVeryLarge: Appearance.rounding.verylarge     // 32
    readonly property real radiusFull: Appearance.rounding.full
    readonly property real radiusToolbar: Math.round(28 * roundingScale)
    readonly property real radiusTab: Math.round(18 * roundingScale)
    readonly property real radiusTabInactive: Math.round(14 * roundingScale)
    readonly property real radiusPane: radiusVeryLarge                        // 32
    readonly property real radiusSheet: radiusVeryLarge                       // 32
    readonly property real radiusBanner: Math.round(28 * roundingScale)
    readonly property real radiusGroupOuter: Math.round(22 * roundingScale)
    readonly property real radiusGroupInner: radiusVerySmall                  // 6

    function pill(h: real): real {
        if (roundingScale <= 0)
            return 0;
        return Math.min(h / 2, radiusLarge);
    }

    // ── Standard sizes ──────────────────────────────────────────────────
    readonly property int windowPadding: 12
    readonly property int paneGap: 12
    readonly property int tabBarHeight: 44
    readonly property int toolbarHeight: 64
    readonly property int controlHeight: 44
    readonly property int sheetButtonHeight: 48
    readonly property int formatButtonWidth: 40
    readonly property int closeTabButtonSize: 28

    // ── Typography ──────────────────────────────────────────────────────
    readonly property string fontMain: Appearance.font.family.main
    readonly property string fontMono: Appearance.font.family.monospace
    readonly property string fontReading: Appearance.font.family.reading
    readonly property string fontTitle: Appearance.font.family.title

    readonly property var axesMain: Appearance.font.variableAxes.main
    readonly property var axesDemiBold: ({ "wght": 650 })
    readonly property var axesHero: ({ "wght": 700 })

    function editorFontFamily(key: string): string {
        if (key === "monospace")
            return fontMono;
        if (key === "reading")
            return fontReading;
        return fontMain;
    }

    // Type scale (§3.1)
    readonly property int sizeHero: 52
    readonly property int sizeAppTitle: 30
    readonly property int sizeSection: 24
    readonly property int sizeSheetTitle: 22
    readonly property int sizeCardTitle: 18
    readonly property int sizeBody: 15
    readonly property int sizeButton: 14
    readonly property int sizeCaption: 13
    readonly property int sizeCaptionBold: 12

    // ── Motion tokens ───────────────────────────────────────────────────
    readonly property bool reducedMotion: Appearance.reducedMotion
    readonly property var motionFast: Appearance.animation.elementMoveFast
    readonly property var motionDefault: Appearance.animation.elementMove
    readonly property var motionSmall: Appearance.animation.elementMoveSmall
    readonly property var motionEnter: Appearance.animation.elementMoveEnter
    readonly property var motionExit: Appearance.animation.elementMoveExit
}
