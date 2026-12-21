pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// A staggered pair of numerals. The date occupies the two opposite corners.
Item {
    id: root

    property bool running: true
    readonly property real unit: Math.min(width / 3.3, height / 3.2)

    component Numerals: Text {
        width: root.unit * 1.44
        height: root.unit * 0.86
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        font.family: Appearance.font.family.main
        font.pixelSize: Math.max(1, Math.round(root.unit))
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 1
        color: "#ebebeb"
    }

    Column {
        anchors.centerIn: parent
        spacing: root.unit * 0.04

        Row {
            spacing: root.unit * 0.07

            Numerals {
                text: DateTime.hours
                font.variableAxes: ({ "wght": 850, "wdth": 115, "ROND": 100 })
            }
            Item {
                anchors.verticalCenter: parent.verticalCenter
                width: root.unit * 0.76
                height: width
                MaterialShape {
                    anchors.fill: parent
                    shape: MaterialShape.Shape.Cookie9Sided
                    color: "#bcbcbc"
                }
                Text {
                    anchors.centerIn: parent
                    text: DateTime.dayOfMonth
                    color: "black"
                    font.family: Appearance.font.family.main
                    font.variableAxes: ({ "wght": 800, "ROND": 100 })
                    font.pixelSize: Math.round(root.unit * 0.28)
                }
            }
        }

        Row {
            spacing: root.unit * 0.07
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: root.unit * 0.76
                height: root.unit * (DateTime.use12HourClock ? 0.5 : 0.32)
                radius: height / 2
                color: "#222222"
                rotation: -10
                Column {
                    anchors.centerIn: parent
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: root.unit * 0.61
                        horizontalAlignment: Text.AlignHCenter
                        text: DateTime.dayNameShort.replace(/\.$/, "").toUpperCase()
                        color: "#dddddd"
                        font.family: Appearance.font.family.main
                        font.variableAxes: ({ "wght": 700, "ROND": 100 })
                        font.pixelSize: Math.round(root.unit * 0.15)
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: 1
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: DateTime.use12HourClock
                        text: DateTime.meridiem.toUpperCase()
                        color: "#aaaaaa"
                        font.family: Appearance.font.family.main
                        font.pixelSize: Math.round(root.unit * 0.11)
                    }
                }
            }
            Numerals {
                text: DateTime.minutes
                color: "#ababab"
                font.variableAxes: ({ "wght": 420, "wdth": 122, "ROND": 100 })
            }
        }
    }
}
