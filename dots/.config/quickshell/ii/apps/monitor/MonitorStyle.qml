pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import "MonitorShapes.js" as Shapes

/**
 * Every colour, radius, size and motion of the System Monitor.
 *
 * Colours come from the shell's palette; the short names are the design's own (p = primary,
 * onp = text over it, pc = primary container, l1/l2 = the two card levels, hst = tracks), so a
 * page reads like the prototype it was drawn in.
 */
Singleton {
    id: root

    readonly property var m3: Appearance.m3colors
    readonly property color bg: Appearance.colors.colLayer0
    readonly property color l1: Appearance.colors.colSurfaceContainerLow
    readonly property color l2: Appearance.colors.colSurfaceContainer
    readonly property color hi: Appearance.colors.colSurfaceContainerHigh
    readonly property color hst: Appearance.colors.colSurfaceContainerHighest
    readonly property color tx: Appearance.colors.colOnSurface
    readonly property color sub: Appearance.colors.colOnSurfaceVariant
    readonly property color p: Appearance.colors.colPrimary
    readonly property color onp: Appearance.colors.colOnPrimary
    readonly property color pc: Appearance.colors.colPrimaryContainer
    readonly property color onpc: Appearance.colors.colOnPrimaryContainer
    readonly property color sc: Appearance.colors.colSecondaryContainer
    readonly property color onsc: Appearance.colors.colOnSecondaryContainer
    readonly property color t: Appearance.colors.colTertiary
    readonly property color ont: Appearance.colors.colOnTertiary
    readonly property color tc: Appearance.colors.colTertiaryContainer
    readonly property color ontc: Appearance.colors.colOnTertiaryContainer
    readonly property color er: Appearance.colors.colError
    readonly property color erc: Appearance.colors.colErrorContainer
    readonly property color onerc: Appearance.colors.colOnErrorContainer

    /// `share` (0..1) of `a` over `b`.
    function mix(a: color, b: color, share: real): color {
        return Qt.rgba(a.r * share + b.r * (1 - share), a.g * share + b.g * (1 - share), a.b * share + b.b * (1 - share), a.a * share + b.a * (1 - share));
    }
    function alpha(c: color, a: real): color {
        return Qt.rgba(c.r, c.g, c.b, c.a * a);
    }
    /// Memory lent to the cache: nearer to free than to used, because it is given back on demand.
    readonly property color cache: root.mix(root.p, root.l1, 0.26)
    /// What a card turns into under the pointer.
    function hover(c: color): color {
        return root.mix(c, root.tx, 0.95);
    }

    // Type. Every distinct axes object opens a font face of ~4 MB: use these, never a new one.
    readonly property string family: Appearance.font.family.main
    readonly property var tabular: ({ "tnum": 1 })
    readonly property var proportional: ({})
    readonly property var axesText: ({ "wght": 550, "wdth": 100, "ROND": 100 })
    readonly property var axesStrong: ({ "wght": 650, "wdth": 100, "ROND": 100 })
    readonly property var axesValue: ({ "wght": 760, "wdth": 100, "ROND": 100 })
    /// The sorted column of the process list, read from across the room.
    readonly property var axesHeavy: ({ "wght": 1000, "wdth": 100, "ROND": 100 })
    /// Tall condensed digits, the app's big numbers.
    readonly property var axesDigits: ({ "wght": 760, "wdth": 40, "ROND": 100, "opsz": 144 })
    /// The value of the sorted column.
    readonly property var axesCell: ({ "wght": 780, "wdth": 60, "ROND": 100 })
    /// Wide round words, the names and titles.
    readonly property var axesWide: ({ "wght": 800, "wdth": 116, "ROND": 100 })

    // Sizes
    readonly property int windowWidth: 1540
    readonly property int windowHeight: 770
    readonly property int topBar: 64
    readonly property int pad: 12
    readonly property int gap: 12
    readonly property int tight: 3
    readonly property int railOpen: 228
    readonly property int railClosed: 76
    readonly property int railItem: 48
    readonly property int sheet: 380
    readonly property int aside: 300
    readonly property int hero: 264
    readonly property int radiusHero: 44
    readonly property int radiusCard: 32
    readonly property int radiusChart: 23

    // Motion
    readonly property int fast: Math.round(180 * Appearance.animMultiplier)
    readonly property int spatial: Math.round(400 * Appearance.animMultiplier)
    readonly property int slow: Math.round(550 * Appearance.animMultiplier)
    readonly property bool still: Appearance.reducedMotion
    /// Material 3 Expressive spatial curve, with its small overshoot.
    readonly property var bounce: Appearance.animationCurves.expressiveDefaultSpatial
    readonly property var decel: Appearance.animationCurves.emphasizedDecel

    readonly property var shapes: Shapes.SHAPES
    readonly property var shapeCycle: Shapes.CYCLE
}
