pragma ComponentBehavior: Bound
import QtQuick

Loader {
    anchors.fill: parent
    active: CalculatorStyle.guides
    z: 100
    sourceComponent: Item {
        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: 1
            color: CalculatorStyle.colTertiary
        }
        Rectangle {
            anchors.centerIn: parent
            height: parent.height
            width: 1
            color: CalculatorStyle.colTertiary
        }
    }
}
