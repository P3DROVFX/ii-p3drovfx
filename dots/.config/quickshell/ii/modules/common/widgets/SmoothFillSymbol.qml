import qs.modules.common
import QtQuick

/**
 * A symbol that goes from outlined to filled smoothly. The font can't: FILL
 * holds at 0 or 1 and weight and grade are steps (MaterialSymbol), so the
 * outlined glyph (weight 500) and the filled one (weight 700, grade 200, which
 * thickens a symbol with no filled form) sit on top of each other and
 * cross-fade. One value drives both: the filled glyph fades in over the whole
 * of it, the outlined one stays whole until halfway and then goes, so the
 * symbol never thins mid-way, and is gone where the filled glyph has cut-outs.
 * The slow effects timing matches the folder's papers rising beside it; the
 * fast one was spent before the eye saw a fade.
 * With `outlined` off it is just the filled symbol at the regular weight.
 */
Item {
    id: root
    property string text: ""
    property real iconSize: Appearance.font.pixelSize.small
    property color color: Appearance.colors.colOnSurface
    property bool outlined: true
    property bool solid: false

    property real progress: !root.outlined || root.solid ? 1 : 0
    Behavior on progress {
        animation: Appearance.animation.elementMoveSlow.numberAnimation.createObject(this)
    }

    implicitWidth: solidGlyph.implicitWidth
    implicitHeight: solidGlyph.implicitHeight

    MaterialSymbol {
        anchors.centerIn: parent
        visible: root.outlined && opacity > 0
        opacity: Math.min(1, 2 * (1 - root.progress))
        text: root.text
        iconSize: root.iconSize
        fill: 0
        weight: 500
        color: root.color
    }
    MaterialSymbol {
        id: solidGlyph
        anchors.centerIn: parent
        opacity: root.progress
        text: root.text
        iconSize: root.iconSize
        fill: 1
        weight: root.outlined ? 700 : 400
        grade: root.outlined ? 200 : 0
        color: root.color
    }
}
