pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets

Rectangle {
    id: root
    required property bool expanded
    required property string page
    required property int count
    signal navigate(string target)
    radius: CalculatorStyle.card
    color: CalculatorStyle.colPane
    Repeater {
        model: CalculatorStyle.ids
        delegate: CalcBase {
            id: tab
            required property int index
            required property string modelData
            readonly property bool current: root.page === modelData
            readonly property color ink: current ? CalculatorStyle.colOnPrimary : CalculatorStyle.colOnSurface
            x: 12
            y: index === 3 ? root.height - 72 : 12 + index * 63
            width: root.width - 24
            height: 60
            topLeftRadius: current ? 30 : index === 0 || index === 3 || root.page === CalculatorStyle.ids[index - 1] ? CalculatorStyle.edge : CalculatorStyle.join
            topRightRadius: topLeftRadius
            bottomLeftRadius: current ? 30 : index >= 2 || root.page === CalculatorStyle.ids[index + 1] ? CalculatorStyle.edge : CalculatorStyle.join
            bottomRightRadius: bottomLeftRadius
            colBackground: current ? CalculatorStyle.colPrimary : CalculatorStyle.colRailRow
            Accessible.name: CalculatorStyle.titles[index]
            onClicked: root.navigate(modelData)
            contentItem: Item {
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: root.expanded ? 18 : 0
                    anchors.rightMargin: anchors.leftMargin
                    spacing: 14
                    CalcSymbol {
                        Layout.alignment: Qt.AlignCenter
                        iconSize: 24
                        text: CalculatorStyle.icons[tab.index]
                        fill: tab.current ? 1 : 0
                        color: tab.ink
                    }
                    CalcText {
                        visible: root.expanded
                        Layout.fillWidth: true
                        text: CalculatorStyle.titles[tab.index]
                        size: 16
                        weight: 600
                        color: tab.ink
                    }
                    Rectangle {
                        visible: root.expanded && tab.index === 1 && root.count > 0
                        implicitHeight: 24
                        implicitWidth: Math.max(28, total.implicitWidth + 16)
                        radius: 12
                        color: CalculatorStyle.colTertiaryContainer
                        CalcText {
                            id: total
                            anchors.centerIn: parent
                            text: String(root.count)
                            size: 12
                            weight: 700
                            color: CalculatorStyle.colOnTertiaryContainer
                        }
                    }
                }
            }
            StyledToolTip {
                requireOverlay: false
                text: CalculatorStyle.titles[tab.index]
                extraVisibleCondition: !root.expanded
            }
        }
    }
}
