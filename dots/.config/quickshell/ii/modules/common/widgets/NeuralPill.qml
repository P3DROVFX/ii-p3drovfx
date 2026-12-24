import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

// A quiet fact on a NeuralCard: an icon and a short label. The tooltip shows
// `tip`, or the whole label when it does not fit.
Rectangle {
    id: neuralPill

    required property string label
    property string icon: ""
    property string tip: ""
    // Tints the pill with the primary color.
    property bool accented: false
    property color foreground: accented ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant

    implicitWidth: caption.x + caption.implicitWidth + 11
    implicitHeight: 28
    radius: Appearance.rounding.full
    color: accented ? ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.16) : ColorUtils.applyAlpha(Appearance.colors.colOnSurface, 0.08)

    MaterialSymbol {
        id: glyph
        x: 10
        anchors.verticalCenter: parent.verticalCenter
        visible: neuralPill.icon !== ""
        text: neuralPill.icon
        iconSize: 16
        color: neuralPill.foreground
    }
    StyledText {
        id: caption
        x: glyph.visible ? glyph.x + glyph.width + 5 : 11
        width: Math.max(0, neuralPill.width - x - 11)
        anchors.verticalCenter: parent.verticalCenter
        text: neuralPill.label
        textFormat: Text.PlainText
        font.pixelSize: Appearance.font.pixelSize.smallie
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 550 })
        color: neuralPill.foreground
        elide: Text.ElideRight
        Accessible.name: neuralPill.tip || neuralPill.label
    }
    HoverHandler { id: pillHover }
    StyledToolTip {
        text: neuralPill.tip || neuralPill.label
        extraVisibleCondition: pillHover.hovered && (neuralPill.tip !== "" || caption.truncated)
    }
}
