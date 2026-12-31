pragma Singleton
import QtQuick
import Quickshell
import qs.modules.common

/**
 * Tokens of the Android-style OSD, modelled on the volume dialog of a Pixel on Android 16 QPR1.
 *
 * Sizes are SystemUI's own (volume_dialog_* in AOSP's dimens.xml), 1 dp = 1 px. Colours, radii and
 * durations still come from Appearance, so palettes, sharp mode and the animation speed apply.
 */
Singleton {
    id: root

    // ── Sizes ─────────────────────────────────────────────────────────────────────
    readonly property real pillWidth: 60
    readonly property real buttonSize: 40
    readonly property real iconSize: 20
    /** Between the pill's edge and its buttons, and between everything stacked inside it. */
    readonly property real gap: 10
    readonly property real trackWidth: 40
    readonly property real thumbLength: 52
    readonly property real minSliderHeight: 96
    readonly property real defaultHeight: 374
    readonly property real panelWidth: 360
    readonly property real panelPadding: 16
    /** From the side of the free screen area; the same distance is kept from its top and bottom. */
    readonly property real edgeMargin: 8
    /** Room for the shadow, so the surface never cuts it. */
    readonly property real shadowRoom: 20
    readonly property real maxOverscroll: 56

    // ── Shape ─────────────────────────────────────────────────────────────────────
    function pill(size: real): real {
        return Appearance.rounding.scale === 0 ? 0 : size / 2;
    }
    readonly property real drawerRadius: Appearance.rounding.small
    readonly property real optionRadius: Math.round(10 * Appearance.rounding.scale)
    readonly property real panelRadius: Appearance.rounding.verylarge

    // ── Colour ────────────────────────────────────────────────────────────────────
    readonly property color surface: Appearance.colors.colLayer0
    readonly property color track: Config.options.appearance.colorfulScrollbar
        ? Appearance.colors.colPrimaryContainer : Appearance.colors.colSurfaceContainerHighest
    readonly property color trackContent: Config.options.appearance.colorfulScrollbar
        ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurface
    readonly property color hover: Appearance.colors.colSurfaceContainerHighestHover
    readonly property color press: Appearance.colors.colSurfaceContainerHighestActive

    // ── Motion ────────────────────────────────────────────────────────────────────
    /** SystemUI's spring for entering and leaving (stiffness 700, damping ratio 0.9) as a curve. */
    readonly property int slideDuration: Math.round(300 * Appearance.animMultiplier)
    readonly property list<real> slideCurve: [0.34, 0.53, 0.05, 1, 1, 1]
    /** Pill into panel: a long way to grow, so it eases in where the drawer starts at full speed. */
    readonly property int morphDuration: Appearance.animation.elementMove.duration
    readonly property list<real> morphCurve: Appearance.animationCurves.emphasized
    /** The spring that returns an overscrolled pill (stiffness 800, damping ratio 0.6). */
    readonly property int reboundDuration: Math.round(400 * Appearance.animMultiplier)
    readonly property list<real> reboundCurve: [0.34, 1.14, 0, 1.13, 1, 1]
}
