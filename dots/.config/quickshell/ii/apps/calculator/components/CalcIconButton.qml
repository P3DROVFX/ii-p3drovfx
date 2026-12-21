pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common.widgets

CalcBase {
    id: root
    required property string symbol
    required property string title
    property bool selected: false
    implicitWidth: 44
    implicitHeight: 44
    Accessible.name: title
    colBackgroundHover: CalculatorStyle.colRailRow
    contentItem: Item {
        CalcSymbol {
            anchors.centerIn: parent
            text: root.symbol
            iconSize: 22
            fill: root.selected ? 1 : 0
            color: root.selected ? CalculatorStyle.colPrimary : root.hovered ? CalculatorStyle.colOnSurface : CalculatorStyle.colSubtext
        }
    }
    StyledToolTip {
        requireOverlay: false
        text: root.title
    }
}
