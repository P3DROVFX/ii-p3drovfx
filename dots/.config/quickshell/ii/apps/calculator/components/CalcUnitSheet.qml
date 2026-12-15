pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services

Rectangle {
    id: root
    required property var category
    required property int current
    required property int other
    required property bool from
    required property bool wide
    signal picked(int i)
    signal cancel
    color: CalculatorStyle.colSheet
    radius: CalculatorStyle.card
    bottomLeftRadius: CalculatorStyle.edge
    bottomRightRadius: CalculatorStyle.edge
    implicitHeight: Math.min(620, category.u.length * 59 + 87)
    MouseArea {
        anchors.fill: parent
    }
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 10
        width: 36
        height: 4
        radius: 2
        color: CalculatorStyle.colOutline
    }
    RowLayout {
        y: 24
        height: 48
        x: 24
        width: parent.width - 36
        Column {
            Layout.fillWidth: true
            CalcText {
                text: root.from ? Translation.tr("Convert from") : Translation.tr("Convert to")
                size: 20
                weight: 650
            }
            CalcText {
                text: Translation.tr(root.category.name) + " · " + Translation.tr("%1 units").arg(root.category.u.length)
                size: 13
                color: CalculatorStyle.colSubtext
            }
        }
        CalcIconButton {
            symbol: "close"
            title: Translation.tr("Close")
            onClicked: root.cancel()
        }
    }
    StyledListView {
        y: 78
        x: 12
        width: parent.width - 24
        height: parent.height - 90
        model: root.category.u
        clip: true
        spacing: 3
        animateAppearance: false
        animatePopulate: false
        delegate: CalcBase {
            id: unit
            required property var modelData
            required property int index
            readonly property bool chosen: index === root.current
            readonly property color ink: chosen ? CalculatorStyle.colOnSecondaryContainer : CalculatorStyle.colOnSurface
            Accessible.name: CalculatorStyle.unitName(modelData[0])
            width: ListView.view.width
            height: 56
            colBackground: chosen ? CalculatorStyle.colSecondaryContainer : CalculatorStyle.colPane
            topLeftRadius: index === 0 ? CalculatorStyle.edge : CalculatorStyle.join
            topRightRadius: topLeftRadius
            bottomLeftRadius: index === root.category.u.length - 1 ? CalculatorStyle.edge : CalculatorStyle.join
            bottomRightRadius: bottomLeftRadius
            onClicked: root.picked(index)
            contentItem: Item {
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 16
                    spacing: 12
                    Rectangle {
                        implicitWidth: 52
                        implicitHeight: 36
                        radius: 18
                        color: unit.chosen ? Qt.alpha(unit.ink, 0.14) : CalculatorStyle.colRailRow
                        CalcText {
                            anchors.centerIn: parent
                            text: unit.modelData[1]
                            color: unit.ink
                            weight: 700
                            size: 14
                        }
                    }
                    CalcText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: CalculatorStyle.unitName(unit.modelData[0])
                        color: unit.ink
                        size: 16
                        weight: 600
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                    }
                    CalcSymbol {
                        visible: unit.chosen
                        text: "check"
                        color: unit.ink
                        iconSize: 22
                    }
                    CalcText {
                        visible: unit.index === root.other
                        text: root.from ? Translation.tr("Target · swaps") : Translation.tr("Source · swaps")
                        size: 12
                        color: CalculatorStyle.colSubtext
                        weight: 600
                    }
                }
            }
        }
    }
}
