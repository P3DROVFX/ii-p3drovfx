pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import qs.modules.common.widgets

// Keep text and controls outside the scene graph clip node. The software
// renderer can skip this decoration without losing the whole display.
ClippingRectangle {
    id: root
    required property int diameter
    required property int rightOverhang
    required property int topOverhang
    anchors.fill: parent
    radius: CalculatorStyle.card
    color: "transparent"
    MaterialShape {
        width: root.diameter
        height: width
        x: root.width - width + root.rightOverhang
        y: -root.topOverhang
        shapeString: "Cookie12Sided"
        color: CalculatorStyle.colOnPrimaryContainer
        opacity: 0.09
    }
}
