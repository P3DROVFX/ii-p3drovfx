import QtQuick
import qs.weather.components

/**
 * Min/max temperature range bar: 6 px secondaryContainer track with primary fill from
 * (lo - min) / (max - min) to (hi - min) / (max - min), minimum width 8%.
 */
Rectangle {
    id: root

    property real min: 0
    property real max: 40
    property real lo: 20
    property real hi: 30

    readonly property real span: Math.max(0.1, root.max - root.min)
    readonly property real startFrac: Math.max(0, Math.min(1, (root.lo - root.min) / root.span))
    readonly property real endFrac: Math.max(root.startFrac, Math.min(1, (root.hi - root.min) / root.span))
    readonly property real widthFrac: Math.max(0.08, root.endFrac - root.startFrac)
    readonly property real clampedStart: Math.min(root.startFrac, 1.0 - root.widthFrac)

    implicitHeight: 6
    implicitWidth: 64
    radius: 3
    color: WeatherStyle.colSecondaryContainer

    Rectangle {
        x: Math.round(parent.width * root.clampedStart)
        y: 0
        width: Math.max(6, Math.round(parent.width * root.widthFrac))
        height: parent.height
        radius: height / 2
        color: WeatherStyle.colPrimary
    }
}
