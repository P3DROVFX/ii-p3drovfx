import QtQuick
import qs.monitor

/**
 * One line of big type in a box as tall as the type looks, not as tall as the font asks: the CSS
 * `line-height: 0.8` of the numbers and `0.94` of the titles. `unit` follows the text, smaller, on the same baseline.
 *
 *     MLine { text: "42"; unit: "%"; size: 98; unitSize: 42 }                        // digits
 *     MLine { text: "Firefox"; size: 30; axes: MonitorStyle.axesWide; tightness: 0.94; spacing: -0.03 }
 */
Item {
    id: root
    property string text: ""
    property string unit: ""
    property real size: 40
    property real unitSize: root.size * 0.45
    property real unitGap: root.size * 0.05
    property var axes: MonitorStyle.axesDigits
    property color color: MonitorStyle.tx
    property real tightness: 0.8
    property real spacing: -0.015
    property int horizontalAlignment: Text.AlignLeft

    implicitWidth: main.implicitWidth + (root.unit.length ? root.unitGap + unitText.implicitWidth : 0)
    implicitHeight: Math.round(root.size * root.tightness)

    MText {
        id: main
        anchors.verticalCenter: parent.verticalCenter
        x: root.horizontalAlignment === Text.AlignRight ? parent.width - root.implicitWidth : root.horizontalAlignment === Text.AlignHCenter ? (parent.width - root.implicitWidth) / 2 : 0
        width: Math.min(implicitWidth, root.width - (root.unit.length ? root.unitGap + unitText.implicitWidth : 0) + 1)
        text: root.text
        size: root.size
        axes: root.axes
        color: root.color
        font.letterSpacing: root.size * root.spacing
    }
    MText {
        id: unitText
        visible: root.unit.length > 0
        anchors.baseline: main.baseline
        x: main.x + main.width + root.unitGap
        text: root.unit
        size: root.unitSize
        axes: root.axes
        color: root.color
    }
}
