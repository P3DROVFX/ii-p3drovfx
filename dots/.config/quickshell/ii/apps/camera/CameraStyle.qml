pragma Singleton

import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

/**
 * Every colour, radius, size, typography and motion token of the ii Camera app.
 * Follows the exact token architecture of ClockStyle and IMPLEMENTATION_PLAN.md §4.
 */
Singleton {
    id: root

    // ── Surfaces ────────────────────────────────────────────────────────
    readonly property color colBackground: Appearance.colors.colLayer0
    readonly property color colOnBackground: Appearance.colors.colOnLayer0
    readonly property color colLayer1: Appearance.colors.colLayer1
    readonly property color colLayer2: Appearance.colors.colLayer2
    readonly property color colSurfaceHigh: Appearance.m3colors.m3surfaceContainerHigh
    readonly property color colSurfaceHighHover: Appearance.colors.colSurfaceContainerHighHover ?? Appearance.colors.colLayer2Hover
    readonly property color colSurfaceHighActive: Appearance.colors.colSurfaceContainerHighActive ?? Appearance.colors.colLayer2Active
    readonly property color colSurfaceHighest: Appearance.m3colors.m3surfaceContainerHighest
    readonly property color colSurfaceHighestHover: Appearance.colors.colSurfaceContainerHighestHover
    readonly property color colSurfaceHighestActive: Appearance.colors.colSurfaceContainerHighestActive
    readonly property color colOnSurface: Appearance.colors.colOnSurface
    readonly property color colOnSurfaceVariant: Appearance.colors.colOnSurfaceVariant
    readonly property color colSubtext: Appearance.colors.colSubtext
    readonly property color colOutline: Appearance.colors.colOutlineVariant
    readonly property color colViewfinder: Appearance.m3colors.m3scrim
    // Single documented fixed-colour exception (IMPLEMENTATION_PLAN.md §6.9): shutter flash.
    readonly property color colFlash: "#ffffff"
    readonly property color colGridLine: Qt.rgba(1, 1, 1, 0.42)

    // ── Accents ─────────────────────────────────────────────────────────
    readonly property color colPrimary: Appearance.colors.colPrimary
    readonly property color colPrimaryHover: Appearance.colors.colPrimaryHover
    readonly property color colPrimaryActive: Appearance.colors.colPrimaryActive
    readonly property color colOnPrimary: Appearance.colors.colOnPrimary
    readonly property color colPrimaryContainer: Appearance.colors.colPrimaryContainer
    readonly property color colPrimaryContainerHover: Appearance.colors.colPrimaryContainerHover
    readonly property color colPrimaryContainerActive: Appearance.colors.colPrimaryContainerActive
    readonly property color colOnPrimaryContainer: Appearance.colors.colOnPrimaryContainer
    readonly property color colSecondaryContainer: Appearance.colors.colSecondaryContainer
    readonly property color colSecondaryContainerHover: Appearance.colors.colSecondaryContainerHover
    readonly property color colSecondaryContainerActive: Appearance.colors.colSecondaryContainerActive
    readonly property color colOnSecondaryContainer: Appearance.colors.colOnSecondaryContainer
    readonly property color colTertiary: Appearance.colors.colTertiary
    readonly property color colOnTertiary: Appearance.colors.colOnTertiary
    readonly property color colTertiaryContainer: Appearance.colors.colTertiaryContainer
    readonly property color colTertiaryContainerHover: Appearance.colors.colTertiaryContainerHover
    readonly property color colTertiaryContainerActive: Appearance.colors.colTertiaryContainerActive
    readonly property color colOnTertiaryContainer: Appearance.colors.colOnTertiaryContainer
    readonly property color colError: Appearance.colors.colError
    readonly property color colOnError: Appearance.colors.colOnError
    readonly property color colErrorContainer: Appearance.colors.colErrorContainer
    readonly property color colErrorContainerHover: Appearance.colors.colErrorContainerHover
    readonly property color colErrorContainerActive: Appearance.colors.colErrorContainerActive
    readonly property color colOnErrorContainer: Appearance.colors.colOnErrorContainer

    // ── Radii ───────────────────────────────────────────────────────────
    readonly property real radiusVerySmall: 6
    readonly property real radiusSmall: Appearance.rounding.small
    readonly property real radiusNormal: Appearance.rounding.normal
    readonly property real radiusLarge: Appearance.rounding.large
    readonly property real radiusExtraLarge: Appearance.rounding.verylarge
    readonly property real radiusFull: Appearance.rounding.full
    readonly property real radiusChip: 14
    readonly property real radiusFilterTileStrip: 22
    readonly property real radiusFilterTileSheet: 20
    readonly property real radiusFilterThumbStrip: 16
    readonly property real radiusFilterThumbSheet: 14

    function pill(height) {
        return Math.min(height / 2, root.radiusFull);
    }

    // ── Shape morphs ────────────────────────────────────────────────────
    readonly property var morphs: ({
        [MaterialShape.Shape.Circle]: MaterialShape.Shape.Cookie4Sided,
        [MaterialShape.Shape.Cookie4Sided]: MaterialShape.Shape.Cookie6Sided,
        [MaterialShape.Shape.Cookie6Sided]: MaterialShape.Shape.Cookie9Sided,
        [MaterialShape.Shape.Cookie7Sided]: MaterialShape.Shape.Cookie12Sided,
        [MaterialShape.Shape.Cookie9Sided]: MaterialShape.Shape.Cookie12Sided,
        [MaterialShape.Shape.Cookie12Sided]: MaterialShape.Shape.Sunny,
        [MaterialShape.Shape.Sunny]: MaterialShape.Shape.VerySunny,
        [MaterialShape.Shape.VerySunny]: MaterialShape.Shape.Sunny,
        [MaterialShape.Shape.Clover4Leaf]: MaterialShape.Shape.Clover8Leaf,
        [MaterialShape.Shape.Clover8Leaf]: MaterialShape.Shape.Flower,
        [MaterialShape.Shape.Flower]: MaterialShape.Shape.Clover8Leaf,
        [MaterialShape.Shape.Burst]: MaterialShape.Shape.SoftBurst,
        [MaterialShape.Shape.SoftBurst]: MaterialShape.Shape.Burst
    })

    function morphOf(shape) {
        return root.morphs[shape] ?? MaterialShape.Shape.SoftBurst;
    }

    // ── Typography ──────────────────────────────────────────────────────
    readonly property string fontMain: Appearance.font.family.main
    readonly property string fontTitle: Appearance.font.family.title
    readonly property string fontNumbers: Appearance.font.family.numbers
    readonly property var axesTitle: Appearance.font.variableAxes.titleRounded
    readonly property var axesDigitsBold: ({ "wght": 760, "wdth": 40, "ROND": 100 })
    readonly property int textAppTitle: 30
    readonly property int textEmptyTitle: 24
    readonly property int textSheetTitle: 22
    readonly property int textSectionTitle: 15
    readonly property int textValue: 16
    readonly property int textBody: 15
    readonly property int textSubtitle: 14
    readonly property int textCaption: 13
    readonly property int textFormCaption: 12
    readonly property int textCountdown: 104

    // ── Layout & sizes (4 px grid) ──────────────────────────────────────
    readonly property int topBarHeight: 64
    readonly property int topBarPaddingX: 4
    readonly property int windowPadding: 12
    readonly property int windowPaddingTop: 4
    readonly property int paneGap: 12
    readonly property int overlayInset: 16
    readonly property int dockBottomInset: 20
    readonly property int control: 44
    readonly property int doneHeight: 52
    readonly property int resetHeight: 46
    readonly property int shutter: 88
    readonly property int dockSide: 56
    readonly property int dockGap: 40
    readonly property int modeGap: 3
    readonly property int dockStackGap: 14
    readonly property int sheetWidth: 400
    readonly property int sheetPadding: 18
    readonly property int sheetSectionGap: 24
    readonly property int rowHeight: 64
    readonly property int deviceRowHeight: 68
    readonly property int rowShape: 40
    readonly property int headerShape: 48
    readonly property int zoomShape: 36
    readonly property int chipRadius: 14
    readonly property int filterTileWidth: 76
    readonly property int filterTile: 60
    readonly property int filterTileSheetHeight: 52
    readonly property int countdownShape: 200
    readonly property int countdownHintHeight: 36
    readonly property int emptyShape: 136
    readonly property int badgeHeight: 28
    readonly property int zoomValHeight: 36
    readonly property int sliderTrackHeight: 28
    readonly property int sliderHandleWidth: 4
    readonly property int sliderHandleHeight: 40
    readonly property int sliderHandleGap: 4
    readonly property int switchWidth: 52
    readonly property int switchHeight: 32
    readonly property int switchThumbOn: 24
    readonly property int switchThumbOff: 16
    readonly property int burstCountIndent: 52
    readonly property int burstCountMinWidth: 64

    readonly property int iconButtonIcon: 22
    readonly property int buttonIcon: 20
    readonly property int chipIcon: 18
    readonly property int dockSideIcon: 24
    readonly property int shutterIcon: 34
    readonly property int emptyIcon: 64

    readonly property int windowMinWidth: 900
    readonly property int windowMinHeight: 560
    readonly property int overlaySheetBreakpoint: 820
    readonly property int compactBreakpoint: 700
    readonly property int shortViewfinderBreakpoint: 420

    // ── Motion ──────────────────────────────────────────────────────────
    readonly property var motionFast: Appearance.animation.elementMoveFast
    readonly property var motionSpatial: Appearance.animation.elementMoveSmall
    readonly property var motionDefault: Appearance.animation.elementMove
    readonly property var motionEnter: Appearance.animation.elementMoveEnter
    readonly property var motionExit: Appearance.animation.elementMoveExit
    readonly property bool reducedMotion: Appearance.reducedMotion
    readonly property int flashDurationMs: 160
    readonly property int toastDurationMs: 1800
}
