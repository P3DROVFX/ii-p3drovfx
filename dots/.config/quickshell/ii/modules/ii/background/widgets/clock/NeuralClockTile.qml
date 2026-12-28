pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/*
 * A non-button Neural Expressive surface container (capsule, slab, badge) with
 * resting diffused arcs, micro-halftone dots, gentle pointer tracking, reduced
 * motion support, and a solid fallback when shaders are unavailable.
 */
Item {
    id: root

    enum Tone { Tonal, Primary }

    property int tone: NeuralClockTile.Tone.Tonal
    property real radius: Math.min(width, height) / 2
    property vector4d lights: Qt.vector4d(0.08, 0.16, 0.88, 0.88)
    property color colBackground: primary
        ? (Appearance.m3colors.darkmode
            ? ColorUtils.colorWithLightness(Appearance.m3colors.m3inverseSurface, 0.98)
            : Appearance.m3colors.m3inverseSurface)
        : WidgetColorScheme.pillFillColor
    property color colForeground: primary
        ? Appearance.m3colors.m3inversePrimary
        // The inverse palette fills the tile with inversePrimary.
        : WidgetColorScheme.currentScheme === "inverse_surface"
            ? Appearance.m3colors.m3inverseSurface
            : WidgetColorScheme.textColorOnPillFill
    property color colLight: WidgetColorScheme.accentColor
    property real emphasis: primary ? 0.35 : 0.15
    readonly property bool primary: tone === NeuralClockTile.Tone.Primary
    readonly property bool animationsEnabled: !Appearance.reducedMotion

    default property alias contentData: contentHolder.data

    NeuralHoverHandler {
        id: tracking
        enabled: root.animationsEnabled
        onPositionChanged: if (inside) root.lightPosition = position
        onInsideChanged: if (inside) root.lightPosition = position
    }

    property point lightPosition: Qt.point(width / 2, height / 2)
    Behavior on lightPosition {
        enabled: root.animationsEnabled && surfaceEffect.follow > 0.01
        PropertyAnimation {
            duration: Appearance.animation.elementMoveSnap.duration
            easing.type: Easing.OutCubic
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: !surfaceEffect.visible
        radius: root.radius
        color: root.colBackground
    }

    NeuralSurface {
        id: surfaceEffect
        z: -1
        isButton: 1
        radius: root.radius
        surface: root.colBackground
        accent: root.colLight
        ink: root.colForeground
        lights: root.lights
        pointer: Qt.vector2d(root.lightPosition.x, root.lightPosition.y)
        follow: tracking.inside ? 1 : 0
        heat: tracking.inside ? 0.55 : 0
        emphasis: root.emphasis
        Behavior on surface {
            enabled: root.animationsEnabled
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
    }

    Item {
        id: contentHolder
        anchors.fill: parent
    }
}
