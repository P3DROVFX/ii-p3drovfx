import qs.modules.common
import QtQuick

/**
 * A symbol that goes from outlined to filled smoothly, and grows as it does.
 * The font can't move between the two (FILL holds at 0 or 1, MaterialSymbol),
 * so the outlined glyph and the filled one sit on top of each other and
 * cross-fade; the growth is what a symbol with no filled form (code, tune,
 * usb) shows. One value drives it all: the filled glyph fades in over the whole
 * of it, the outlined one stays whole until halfway and then goes, so the
 * symbol never thins mid-way, and is gone where the filled glyph has cut-outs.
 * The slow effects timing matches the folder's papers rising beside it; the
 * fast one was spent before the eye saw a fade.
 * With `outlined` off it is just the filled symbol.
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

    // The user's choice over the guide's 1.02 hover scale, which a symbol
    // this small doesn't show.
    scale: root.outlined ? 1 + 0.15 * root.progress : 1

    implicitWidth: solidGlyph.implicitWidth
    implicitHeight: solidGlyph.implicitHeight

    MaterialSymbol {
        anchors.centerIn: parent
        visible: root.outlined && opacity > 0
        opacity: Math.min(1, 2 * (1 - root.progress))
        text: root.text
        iconSize: root.iconSize
        fill: 0
        color: root.color
    }
    MaterialSymbol {
        id: solidGlyph
        anchors.centerIn: parent
        opacity: root.progress
        text: root.text
        iconSize: root.iconSize
        fill: 1
        color: root.color
    }
}
