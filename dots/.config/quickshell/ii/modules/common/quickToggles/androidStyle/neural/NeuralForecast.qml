pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Every day's interval uses the same scale, so the bars show both the
// daily range and the change in temperature from one day to the next.
Item {
    id: root

    required property var days
    required property bool uscs
    required property int count
    readonly property real rowHeight: Math.min(48, height / Math.max(1, count))
    readonly property real low: Math.min(...days.slice(1, count + 1).map(day => minimum(day)))
    readonly property real high: Math.max(...days.slice(1, count + 1).map(day => maximum(day)))
    readonly property real range: Math.max(1, high - low)
    readonly property bool narrow: width < 135

    function minimum(day): real { return Number(uscs ? day?.minF : day?.minC) || 0; }
    function maximum(day): real { return Number(uscs ? day?.maxF : day?.maxC) || 0; }

    Repeater {
        model: root.count
        delegate: Item {
            id: row
            required property int index
            readonly property var day: root.days[index + 1]
            readonly property real low: root.minimum(day)
            readonly property real high: root.maximum(day)
            width: parent.width
            height: root.rowHeight
            y: index * height

            HoverHandler { id: hover }
            TileLabel {
                objectName: "weekday" + row.index
                width: root.narrow ? parent.width * 0.33 : Math.min(57, parent.width * 0.21)
                height: parent.height
                fontSizeMode: Text.HorizontalFit
                text: {
                    // A forecast date is local. Parsing an ISO string as UTC moves
                    // its weekday back by one west of Greenwich.
                    const parts = (row.day?.date ?? "").split("-").map(Number);
                    const date = new Date(parts[0], parts[1] - 1, parts[2]);
                    return isNaN(date.getTime()) ? "" : Qt.locale(Translation.languageCode).toString(date, "ddd").replace(".", "");
                }
            }
            MaterialSymbol {
                id: symbol
                x: root.narrow ? parent.width * 0.35 : Math.min(57, parent.width * 0.21)
                anchors.verticalCenter: parent.verticalCenter
                text: WeatherIcons.getMaterialSymbol(row.day?.code)
                color: Appearance.colors.colPrimary
                iconSize: Math.round(Math.min(24, parent.height * 0.68, parent.width * 0.23))
                fill: 1
                rotation: hover.hovered && !Appearance.reducedMotion ? 12 : 0
                Behavior on rotation {
                    enabled: !Appearance.reducedMotion
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }
            TileLabel {
                id: minimum
                visible: !root.narrow
                x: symbol.x + symbol.width + 2
                width: 31
                height: parent.height
                horizontalAlignment: Text.AlignHCenter
                fontSizeMode: Text.HorizontalFit
                text: row.low + "°"
            }
            Rectangle {
                visible: !root.narrow
                anchors.verticalCenter: parent.verticalCenter
                x: minimum.x + minimum.width + 2
                width: Math.max(0, maximum.x - x - 3)
                height: hover.hovered ? 7 : 5
                radius: height / 2
                color: Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.13)
                Rectangle {
                    x: Math.max(0, parent.width - height) * (row.low - root.low) / root.range
                    width: Math.min(parent.width, height + Math.max(0, parent.width - height) * (row.high - row.low) / root.range)
                    height: parent.height
                    radius: height / 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Appearance.colors.colPrimary }
                        GradientStop { position: 1; color: Appearance.colors.colTertiary }
                    }
                }
            }
            TileLabel {
                id: maximum
                anchors.right: parent.right
                width: root.narrow ? parent.width * 0.38 : 34
                height: parent.height
                horizontalAlignment: Text.AlignRight
                fontSizeMode: Text.HorizontalFit
                text: row.high + "°"
                weight: 740
                color: Appearance.colors.colOnSurface
            }
        }
    }
}
