import QtQuick
import QtQuick.Layouts
import qs.services
import qs.monitor
import qs.monitor.components

/// Top row of a solo chart: the big number on the left, word/peak/mean (and memory legend) on the right.
Item {
    id: root
    property string number: ""
    property string unit: ""
    property string word: ""
    property string sub: ""
    property string over: ""
    property var legend: [] // [{label, value, swatch}]
    property real bigSize: 172
    property real unitSize: 68

    implicitHeight: Math.max(numberRow.implicitHeight, rightCol.implicitHeight)

    Row {
        id: numberRow
        x: -5
        y: -4
        spacing: 8

        MLine {
            id: bigNum
            text: root.number
            unit: ""
            size: root.bigSize
            tightness: 0.8
            spacing: -0.015
        }
        MText {
            visible: root.unit.length > 0
            text: root.unit
            size: root.unitSize
            axes: MonitorStyle.axesDigits
            color: MonitorStyle.tx
            font.letterSpacing: root.unitSize * -0.015
            anchors.bottom: bigNum.bottom
            anchors.bottomMargin: Math.round(root.bigSize * 0.42)
        }
    }

    ColumnLayout {
        id: rightCol
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.left: numberRow.right
        anchors.leftMargin: 28
        spacing: 10

        MLine {
            Layout.fillWidth: false
            Layout.alignment: Qt.AlignRight
            text: root.word
            size: 38
            axes: MonitorStyle.axesWide
            tightness: 0.94
            spacing: -0.03
        }
        MText {
            Layout.fillWidth: false
            Layout.alignment: Qt.AlignRight
            visible: root.sub.length > 0
            text: root.sub
            size: 16
            axes: MonitorStyle.axesStrong
            color: MonitorStyle.sub
        }
        MText {
            Layout.fillWidth: false
            Layout.alignment: Qt.AlignRight
            visible: root.over.length > 0
            text: root.over
            size: 16
            axes: MonitorStyle.axesStrong
            color: MonitorStyle.er
        }
        Row {
            Layout.fillWidth: false
            Layout.alignment: Qt.AlignRight
            Layout.topMargin: 8
            visible: root.legend.length > 0
            spacing: 18

            Repeater {
                model: root.legend.length
                Row {
                    required property int index
                    readonly property var modelData: root.legend[index] ?? ({ label: "", value: "", swatch: "transparent" })
                    spacing: 7
                    Rectangle {
                        width: 14
                        height: 14
                        radius: 5
                        color: parent.modelData.swatch
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    MText {
                        text: parent.modelData.label
                        size: 15
                        axes: MonitorStyle.axesStrong
                        color: MonitorStyle.tx
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    MText {
                        text: parent.modelData.value
                        size: 15
                        axes: MonitorStyle.axesText
                        color: MonitorStyle.sub
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
        }
    }
}
