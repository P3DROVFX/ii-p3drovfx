import QtQuick
import qs.clock.components

/**
 * Base bento tile card: flat surface (no borders or shadows), radius 32,
 * optional clickable interaction with expressive hover/press scale.
 */
Rectangle {
    id: root

    property string surface: "l1" // "l1" | "pc" | "sc" | "tc"
    property bool clickable: false
    property real tilePadding: WeatherStyle.tilePadding
    default property alias content: inner.data

    signal clicked()

    readonly property color colBg: root.surface === "pc" ? WeatherStyle.colPrimaryContainer
        : root.surface === "sc" ? WeatherStyle.colSecondaryContainer
        : root.surface === "tc" ? WeatherStyle.colTertiaryContainer
        : WeatherStyle.colLayer1

    readonly property color colBgHover: root.surface === "pc" ? WeatherStyle.colPrimaryContainerHover
        : root.surface === "sc" ? WeatherStyle.colSecondaryContainerHover
        : root.surface === "tc" ? WeatherStyle.colTertiaryContainerHover
        : WeatherStyle.colLayer2

    readonly property color colFg: root.surface === "pc" ? WeatherStyle.colOnPrimaryContainer
        : root.surface === "sc" ? WeatherStyle.colOnSecondaryContainer
        : root.surface === "tc" ? WeatherStyle.colOnTertiaryContainer
        : WeatherStyle.colOnSurface

    radius: WeatherStyle.radiusCard
    color: root.clickable && tileArea.containsMouse ? root.colBgHover : root.colBg
    clip: true

    scale: root.clickable ? (tileArea.pressed ? 0.985 : (tileArea.containsMouse ? 1.01 : 1.0)) : 1.0

    Behavior on color {
        enabled: !ClockStyle.reducedMotion
        animation: ClockStyle.motionFast.colorAnimation.createObject(this)
    }
    Behavior on scale {
        enabled: !ClockStyle.reducedMotion
        animation: ClockStyle.motionFast.numberAnimation.createObject(this)
    }

    Item {
        id: inner
        anchors.fill: parent
        anchors.margins: root.tilePadding
    }

    MouseArea {
        id: tileArea
        anchors.fill: parent
        enabled: root.clickable
        visible: root.clickable
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
