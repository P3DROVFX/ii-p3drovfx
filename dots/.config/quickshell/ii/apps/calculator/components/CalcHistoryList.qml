pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import "../logic/CalculatorLogic.js" as CL

StyledListView {
    id: root
    required property var rows
    required property bool pane
    required property string format
    signal reuse(int entryId)
    signal pin(int entryId)
    readonly property var headings: [Translation.tr("Pinned"), Translation.tr("Today"), Translation.tr("Yesterday"), Translation.tr("Earlier")]
    model: rows
    clip: true
    spacing: 3
    animateAppearance: false
    animatePopulate: false
    section.property: "group"
    delegate: Item {
        id: row
        required property var modelData
        required property int index
        readonly property var entry: modelData.entry
        width: root.width
        height: button.height + (modelData.first ? (index === 0 ? 22 : 35) : 0)
        CalcText {
            visible: row.modelData.first
            x: 8
            y: row.index === 0 ? 0 : 13
            text: root.headings[row.modelData.group].toUpperCase()
            size: 12
            weight: 700
            color: CalculatorStyle.colSubtext
        }
        CalcBase {
            id: button
            anchors.bottom: parent.bottom
            width: parent.width
            height: 70
            colBackground: root.pane ? CalculatorStyle.colRailRow : CalculatorStyle.colPane
            topLeftRadius: row.modelData.first ? CalculatorStyle.edge : CalculatorStyle.join
            topRightRadius: topLeftRadius
            bottomLeftRadius: row.modelData.last ? CalculatorStyle.edge : CalculatorStyle.join
            bottomRightRadius: bottomLeftRadius
            Accessible.name: row.entry.expr + " = " + row.modelData.result
            onClicked: root.reuse(row.entry.id)
            contentItem: Item {
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 6
                    spacing: 10
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        CalcText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: CL.showExpr(row.entry.expr, root.format)
                            color: CalculatorStyle.colSubtext
                            size: 13
                        }
                        CalcText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: row.modelData.result
                            size: 20
                            weight: 700
                        }
                    }
                    CalcText {
                        text: Qt.formatTime(new Date(row.entry.ts), "HH:mm")
                        size: 12
                        weight: 600
                        color: CalculatorStyle.colSubtext
                    }
                    CalcIconButton {
                        symbol: "keep"
                        title: selected ? Translation.tr("Unpin") : Translation.tr("Pin")
                        selected: row.entry.pinned
                        onClicked: root.pin(row.entry.id)
                    }
                }
            }
        }
    }
}
