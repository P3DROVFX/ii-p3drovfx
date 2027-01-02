pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common.functions
import qs.services

/**
 * The names of the shell's Appearance that the pieces in widgets/ ask for, and nothing else.
 *
 * Those pieces are the shell's own files, by link. Its Appearance would bring Config, and with
 * it all the settings of the shell. The colours here come from HubTheme, which reads the same
 * colors.json. The motion is copied, and test_gaming_mode_contract.py compares the two.
 */
Singleton {
    id: root

    readonly property QtObject m3colors: QtObject {
        readonly property color m3primary: HubTheme.m3primary
        readonly property color m3onPrimary: HubTheme.m3onPrimary
        readonly property color m3onBackground: HubTheme.m3onSurface
        readonly property color m3outline: HubTheme.m3outline
        readonly property color m3surfaceContainerLow: HubTheme.m3surfaceContainerLow
    }
    readonly property QtObject colors: QtObject {
        readonly property color colOnLayer0: HubTheme.m3onSurface
        readonly property color colLayer1Hover: ColorUtils.mix(HubTheme.m3surfaceContainerLow, HubTheme.m3onSurfaceVariant, 0.92)
        readonly property color colLayer1Active: ColorUtils.mix(HubTheme.m3surfaceContainerLow, HubTheme.m3onSurfaceVariant, 0.85)
        readonly property color colPrimary: HubTheme.m3primary
        readonly property color colPrimaryHover: ColorUtils.mix(colPrimary, colLayer1Hover, 0.87)
        readonly property color colPrimaryActive: ColorUtils.mix(colPrimary, colLayer1Active, 0.7)
        readonly property color colSurfaceContainerHighest: HubTheme.m3surfaceContainerHighest
        readonly property color colOutline: HubTheme.m3outline
    }
    readonly property QtObject rounding: QtObject {
        readonly property real scale: 1
        readonly property int verysmall: 8
        readonly property int small: 12
        readonly property int large: 24
        readonly property int full: 9999
    }
    readonly property QtObject font: QtObject {
        readonly property QtObject family: QtObject {
            readonly property string main: HubTheme.font
            readonly property string numbers: HubTheme.font
            readonly property string iconMaterial: HubTheme.iconFont
            readonly property string monospace: HubTheme.font
        }
        readonly property QtObject variableAxes: QtObject {
            readonly property var main: ({ "wght": 450 })
        }
        readonly property QtObject pixelSize: QtObject {
            readonly property int smaller: 12
            readonly property int small: 15
        }
    }

    readonly property QtObject animationCurves: QtObject {
        readonly property list<real> expressiveFastSpatial: [0.42, 1.67, 0.21, 0.90, 1, 1]
        readonly property list<real> expressiveDefaultSpatial: [0.38, 1.21, 0.22, 1.00, 1, 1]
        readonly property list<real> expressiveEffects: [0.34, 0.80, 0.34, 1.00, 1, 1]
        readonly property list<real> emphasized: [0.05, 0, 2 / 15, 0.06, 1 / 6, 0.4, 5 / 24, 0.82, 0.25, 1, 1, 1]
        readonly property list<real> emphasizedAccel: [0.3, 0, 0.8, 0.15, 1, 1]
        readonly property list<real> emphasizedDecel: [0.05, 0.7, 0.1, 1, 1, 1]
        readonly property list<real> standardDecel: [0, 0, 0, 1, 1, 1]
        readonly property real expressiveFastSpatialDuration: 350
        readonly property real expressiveDefaultSpatialDuration: 500
        readonly property real expressiveEffectsDuration: 200
    }

    component Motion: QtObject {
        id: motion
        property int duration
        property int type: Easing.BezierSpline
        property list<real> bezierCurve
        readonly property Component numberAnimation: Component {
            NumberAnimation {
                duration: motion.duration
                easing.type: motion.type
                easing.bezierCurve: motion.bezierCurve
            }
        }
        readonly property Component colorAnimation: Component {
            ColorAnimation {
                duration: motion.duration
                easing.type: motion.type
                easing.bezierCurve: motion.bezierCurve
            }
        }
    }

    readonly property QtObject animation: QtObject {
        readonly property Motion elementMove: Motion {
            duration: root.animationCurves.expressiveDefaultSpatialDuration
            bezierCurve: root.animationCurves.expressiveDefaultSpatial
        }
        readonly property Motion elementMoveSmall: Motion {
            duration: root.animationCurves.expressiveFastSpatialDuration
            bezierCurve: root.animationCurves.expressiveFastSpatial
        }
        readonly property Motion elementMoveFast: Motion {
            duration: root.animationCurves.expressiveEffectsDuration
            bezierCurve: root.animationCurves.expressiveEffects
        }
        readonly property Motion elementMoveEnter: Motion {
            duration: 400
            bezierCurve: root.animationCurves.emphasizedDecel
        }
        readonly property Motion elementMoveExit: Motion {
            duration: 200
            bezierCurve: root.animationCurves.emphasizedAccel
        }
        readonly property Motion elementResize: Motion {
            duration: 300
            bezierCurve: root.animationCurves.emphasized
        }
    }
}
