pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets

ColumnLayout {
    id: root
    required property string title
    required property string message
    spacing: 12
    MaterialShape {
        Layout.alignment: Qt.AlignHCenter
        implicitSize: 72
        shapeString: "Cookie9Sided"
        color: CalculatorStyle.colSecondaryContainer
        CalcSymbol {
            anchors.centerIn: parent
            text: "history"
            iconSize: 34
            color: CalculatorStyle.colOnSecondaryContainer
        }
    }
    CalcText {
        text: root.title
        size: 18
        weight: 650
        Layout.alignment: Qt.AlignHCenter
    }
    CalcText {
        text: root.message
        size: 13
        color: CalculatorStyle.colSubtext
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        maximumLineCount: 4
    }
}
