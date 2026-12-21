pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

Item {
id: batteryRing
required property real diameter
required property color glyphColor
property int percent: -1
property string glyph: "bluetooth"

readonly property real preferredWidth: batteryRing.diameter
// The ring is the device: it lands on the card's avatar whole.
readonly property var heroItems: [batteryRing]
readonly property color ringColor: batteryRing.percent <= 15
    ? Appearance.m3colors.m3error : Appearance.colors.colPrimary
readonly property color trackColor: Appearance.colors.colSurfaceContainerHighest

onPercentChanged: ring.requestPaint()
onRingColorChanged: ring.requestPaint()
onTrackColorChanged: ring.requestPaint()

Canvas {
    id: ring
    anchors.fill: parent
    anchors.margins: 2
    visible: batteryRing.percent >= 0
    // A first battery reading shows a ring that was never painted.
    onVisibleChanged: {
        if (ring.visible)
            ring.requestPaint();
    }
    onPaint: {
        const ctx = ring.getContext("2d");
        const line = 2.5;
        const r = Math.min(ring.width, ring.height) / 2 - line / 2;
        const cx = ring.width / 2, cy = ring.height / 2;
        ctx.reset();
        ctx.lineWidth = line;
        ctx.lineCap = "round";
        ctx.strokeStyle = batteryRing.trackColor;
        ctx.beginPath();
        ctx.arc(cx, cy, r, 0, 2 * Math.PI);
        ctx.stroke();
        const sweep = Math.max(0, Math.min(100, batteryRing.percent)) / 100;
        if (sweep <= 0)
            return;
        ctx.strokeStyle = batteryRing.ringColor;
        ctx.beginPath();
        ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + sweep * 2 * Math.PI);
        ctx.stroke();
    }
}

MaterialSymbol {
    anchors.centerIn: parent
    text: batteryRing.glyph
    fill: 1
    iconSize: Math.round(batteryRing.diameter * 0.5)
    color: batteryRing.glyphColor
}
}
