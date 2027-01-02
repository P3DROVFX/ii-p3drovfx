import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * One place a drag can land. Quiet until the drag is over it; then it is the one lit thing
 * on the island, its light under the pointer and its shape opened up to take the files.
 *
 * Built on NeuralSurface rather than NeuralCard because no hover handler hears a drag: the
 * pointer comes from the drop area.
 */
Item {
    id: target

    property bool lit: false
    /** The only one there is: laid out across instead of stacked. */
    property bool alone: false
    property point pointer: Qt.point(target.width / 2, target.height / 2)
    property string name: ""
    property string detail: ""
    /** What letting go here does. */
    property string promise: ""
    property string symbol: ""
    property string picture: ""

    readonly property bool dark: Appearance.m3colors.darkmode
    readonly property real radius: Math.min(target.height / 2, Appearance.rounding.normal)
    /** 0 at rest, 1 under the drag. */
    property real light: target.lit ? 1 : 0
    Behavior on light {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(target)
    }
    onLitChanged: {
        if (!target.lit)
            return;
        portrait.nudge();
        surface.ripple(target.pointer.x, target.pointer.y);
    }

    Accessible.name: target.name

    Rectangle {
        anchors.fill: parent
        radius: target.radius
        color: target.lit && !surface.visible ? Appearance.colors.colPrimaryContainer : Appearance.colors.colSurfaceContainerHigh
        opacity: surface.visible ? 1 - target.light : 1
    }
    NeuralSurface {
        id: surface
        opacity: target.light
        radius: target.radius
        // The island's own edge is this close.
        margin: 8
        // NeuralCard's own palette.
        surface: target.dark ? ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLowest, Appearance.m3colors.m3shadow, 0.42)
            : Appearance.m3colors.m3surfaceContainerLowest
        accent: target.dark ? ColorUtils.mix(Appearance.m3colors.m3inversePrimary, Appearance.colors.colPrimary, 0.78)
            : Appearance.colors.colPrimary
        ink: target.dark ? Appearance.colors.colPrimary : Appearance.colors.colOnPrimary
        pointer: Qt.vector2d(target.pointer.x, target.pointer.y)
        heat: target.lit ? 1 : 0
        waveDuration: 2 * Appearance.animation.elementMoveEnter.duration
    }

    DevicePortrait {
        id: portrait
        x: target.alone ? 14 : (target.width - size) / 2
        y: target.alone ? (target.height - size) / 2 : Math.max(8, (target.height - size - 8 - words.height) / 2)
        size: target.alone ? 76 : 72
        source: target.picture
        symbol: target.symbol
        shape: target.lit ? MaterialShape.Shape.Sunny : MaterialShape.Shape.Cookie9Sided
        fill: target.lit ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
        ink: target.lit ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
    }
    Column {
        id: words
        x: target.alone ? portrait.x + portrait.size + 18 : 10
        y: target.alone ? (target.height - height) / 2 : portrait.y + portrait.size + 8
        width: target.width - x - 10
        spacing: target.alone ? 0 : -1

        CardTitle {
            width: parent.width
            horizontalAlignment: target.alone ? Text.AlignLeft : Text.AlignHCenter
            text: target.alone && target.detail !== "" ? target.name + " · " + target.detail : target.name
            color: target.alone ? Appearance.colors.colSubtext : Appearance.colors.colOnLayer0
        }
        StyledText {
            width: parent.width
            horizontalAlignment: target.alone ? Text.AlignLeft : Text.AlignHCenter
            text: target.alone || target.lit ? target.promise : target.detail
            textFormat: Text.PlainText
            elide: Text.ElideRight
            maximumLineCount: 1
            fontSizeMode: target.alone ? Text.HorizontalFit : Text.FixedSize
            minimumPixelSize: 18
            font.family: target.alone ? Appearance.font.family.title : Appearance.font.family.main
            font.pixelSize: target.alone ? 28 : Appearance.font.pixelSize.small
            font.variableAxes: target.alone ? ({ "wght": 740, "wdth": 104, "ROND": 100 })
                : Object.assign({}, Appearance.font.variableAxes.main, { wght: 560 })
            color: target.alone ? Appearance.colors.colOnLayer0
                : target.lit ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
        }
    }
}
