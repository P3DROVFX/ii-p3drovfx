import QtQuick
import qs.monitor

/**
 * A live value at the right edge: "42 KB/s", "3.8 GB", "37%". Units of size get a slot as wide as the
 * widest of their kind, so the number stays put when KB turns into MB. Words go through as they are.
 */
Item {
    id: root
    property string text: ""
    property real size: 15
    property real unitSize: root.size
    property real gap: root.size * 0.24
    property real percentGap: 0
    property var axes: MonitorStyle.axesValue
    property var unitAxes: root.axes
    property color color: MonitorStyle.tx
    /// The widest unit this value can have ("MB/s", "MB"); keeps the slot while there is only a dash.
    property string widest: /[KMGT]B\/s$/.test(root.text) ? "MB/s" : /[KMGT]B$/.test(root.text) ? "MB" : ""

    readonly property var _parts: root.text.match(/^([\d.,\u2013-]+) ?(%|[KMGT]B(?:\/s)?)?$/)
    readonly property string number: root._parts ? root._parts[1] : root.text
    readonly property string unit: root._parts?.[2] ?? ""
    readonly property real slot: root.widest.length ? ruler.implicitWidth : root.unit.length ? unitText.implicitWidth : 0
    readonly property real space: root.slot <= 0 ? 0 : root.unit === "%" || root.widest === "%" ? root.percentGap : root.gap

    implicitWidth: num.implicitWidth + root.space + root.slot
    implicitHeight: num.implicitHeight
    baselineOffset: num.baselineOffset

    MText {
        id: ruler
        visible: false
        text: root.widest
        size: root.unitSize
        axes: root.unitAxes
    }
    MText {
        id: num
        // A dash has no unit to make room for.
        readonly property real tail: root.unit.length ? root.slot + root.space : 0
        x: Math.round(root.width - tail - width)
        width: Math.min(implicitWidth, root.width - tail)
        text: root.number
        size: root.size
        axes: root.axes
        color: root.color
    }
    MText {
        id: unitText
        visible: root.unit.length > 0
        anchors.baseline: num.baseline
        x: Math.round(root.width - implicitWidth)
        text: root.unit
        size: root.unitSize
        axes: root.unitAxes
        color: root.color
    }
}
