pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services

Rectangle {
    id: root
    required property int count
    required property int pinned
    signal cancel
    signal clear
    radius: CalculatorStyle.card
    color: CalculatorStyle.colSheet
    implicitHeight: body.implicitHeight + 48
    MouseArea {
        anchors.fill: parent
    }
    ColumnLayout {
        id: body
        anchors.centerIn: parent
        width: parent.width - 48
        spacing: 16
        MaterialShape {
            Layout.alignment: Qt.AlignHCenter
            implicitSize: 56
            shapeString: "Cookie9Sided"
            color: CalculatorStyle.colErrorContainer
            CalcSymbol {
                anchors.centerIn: parent
                iconSize: 26
                text: "delete"
                fill: 1
                color: CalculatorStyle.colError
            }
        }
        CalcText {
            Layout.alignment: Qt.AlignHCenter
            text: Translation.tr("Clear history?")
            size: 22
            weight: 650
        }
        CalcText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            Layout.topMargin: -8
            size: 14
            color: CalculatorStyle.colSubtext
            text: root.pinned ? (root.count === 1 ? Translation.tr("Removes 1 entry. Pinned ones stay.") : Translation.tr("Removes %1 entries. Pinned ones stay.").arg(root.count)) : Translation.tr("This can’t be undone.")
        }
        RowLayout {
            Layout.topMargin: 4
            Layout.fillWidth: true
            uniformCellSizes: true
            spacing: 8
            CalcButton {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                variant: "outlined"
                label: Translation.tr("Cancel")
                onClicked: root.cancel()
            }
            CalcButton {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                label: Translation.tr("Clear")
                symbol: "delete"
                ink: CalculatorStyle.colError
                colBackground: CalculatorStyle.colErrorContainer
                onClicked: root.clear()
            }
        }
    }
}
