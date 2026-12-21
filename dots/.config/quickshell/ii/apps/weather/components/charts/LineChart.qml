pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.modules.common.widgets
import qs.weather.components

/**
 * 40-step line/area (or bar) chart for ForecastPage using QtQuick.Shapes (PathPolyline).
 * - Alternating day bands (colLayer2 / transparent, radius 16) with day label at bottom
 * - Selected day band highlighted with 12% colPrimary tint
 * - 3 px colPrimary stroke + 16% alpha area fill
 * - Peak dot & label for each day
 * - Clicking a day band selects that day
 */
Item {
    id: root

    /// [{ value: number, dayIndex: int, label?: string }]
    property var points: []
    /// [{ dayIndex: int, label: string, startIdx: int, endIdx: int, peakIdx: int, peakText: string }]
    property var dayBands: []
    property int selectedDay: 0
    property bool barMode: false
    property real minValue: 0
    property real maxValue: 40

    signal dayClicked(int dayIndex)

    implicitHeight: 272
    implicitWidth: 800

    readonly property real padTop: 28
    readonly property real padBottom: 30
    readonly property real padX: 8
    readonly property real plotW: Math.max(1, width - padX * 2)
    readonly property real plotH: Math.max(1, height - padTop - padBottom)
    readonly property real valSpan: Math.max(0.5, root.maxValue - root.minValue)

    function xForIndex(i) {
        const n = root.points ? root.points.length : 0;
        if (n <= 1) return root.padX + root.plotW / 2;
        return root.padX + (i / (n - 1)) * root.plotW;
    }

    function yForValue(v) {
        const norm = (Number(v) - root.minValue) / root.valSpan;
        return root.padTop + (1.0 - Math.max(0, Math.min(1, norm))) * root.plotH;
    }

    // Recompute polyline coordinates only when points or size change
    readonly property var lineCoords: {
        const pts = root.points || [];
        const out = [];
        for (let i = 0; i < pts.length; i++) {
            out.push(Qt.point(root.xForIndex(i), root.yForValue(pts[i].value)));
        }
        return out;
    }

    readonly property var areaCoords: {
        const line = root.lineCoords;
        if (line.length < 2) return [];
        const baseY = root.padTop + root.plotH;
        const out = line.slice();
        out.push(Qt.point(line[line.length - 1].x, baseY));
        out.push(Qt.point(line[0].x, baseY));
        out.push(line[0]);
        return out;
    }

    // Day bands background + bottom day labels
    Repeater {
        model: root.dayBands

        delegate: Rectangle {
            id: band
            required property var modelData
            required property int index

            readonly property int n: Math.max(1, root.points ? root.points.length : 1)
            readonly property real stepW: root.plotW / n
            readonly property bool isSelected: modelData.dayIndex === root.selectedDay

            x: Math.round(root.padX + modelData.startIdx * stepW)
            y: 0
            width: Math.max(24, Math.round((modelData.endIdx - modelData.startIdx + 1) * stepW) - 4)
            height: root.height
            radius: 16
            color: isSelected
                ? WeatherStyle.tint(WeatherStyle.colPrimary, 0.12)
                : (index % 2 === 0 ? WeatherStyle.colLayer2 : "transparent")

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.dayClicked(band.modelData.dayIndex)
            }

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 8
                text: band.modelData.label ?? ""
                font.family: WeatherStyle.fontMain
                font.pixelSize: 12
                font.weight: band.isSelected ? Font.Bold : Font.Medium
                color: band.isSelected ? WeatherStyle.colPrimary : WeatherStyle.colSubtext
            }
        }
    }

    // Line + area mode (Temperature, Wind, Humidity)
    Shape {
        anchors.fill: parent
        visible: !root.barMode && root.lineCoords.length >= 2
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: 0
            fillColor: WeatherStyle.tint(WeatherStyle.colPrimary, 0.16)
            PathPolyline {
                path: root.areaCoords
            }
        }

        ShapePath {
            strokeWidth: 3
            strokeColor: WeatherStyle.colPrimary
            fillColor: "transparent"
            joinStyle: ShapePath.RoundJoin
            capStyle: ShapePath.RoundCap
            PathPolyline {
                path: root.lineCoords
            }
        }
    }

    // Bar mode (Rain chance)
    Item {
        anchors.fill: parent
        visible: root.barMode

        Repeater {
            model: root.barMode ? root.points : []

            delegate: Rectangle {
                id: rainBar
                required property var modelData
                required property int index

                readonly property int n: Math.max(1, root.points ? root.points.length : 1)
                readonly property real slotW: root.plotW / n
                readonly property real barW: Math.min(18, Math.max(4, slotW - 4))
                readonly property real norm: Math.max(0, Math.min(1, Number(modelData.value || 0) / Math.max(1, root.maxValue)))
                readonly property real barH: norm > 0 ? Math.max(6, Math.round(norm * root.plotH)) : 0
                readonly property bool inSelDay: modelData.dayIndex === root.selectedDay

                x: Math.round(root.padX + index * slotW + (slotW - barW) / 2)
                y: Math.round(root.padTop + root.plotH - barH)
                width: Math.round(barW)
                height: Math.round(barH)
                radius: Math.min(6, width / 2)
                color: inSelDay ? WeatherStyle.colPrimary : WeatherStyle.tint(WeatherStyle.colPrimary, 0.5)
            }
        }
    }

    // Peak dots and labels per day
    Repeater {
        model: root.dayBands

        delegate: Item {
            id: peakItem
            required property var modelData

            readonly property bool valid: modelData.peakIdx >= 0 && root.points && modelData.peakIdx < root.points.length
            readonly property real px: valid ? root.xForIndex(modelData.peakIdx) : 0
            readonly property real py: valid ? root.yForValue(root.points[modelData.peakIdx].value) : 0

            visible: valid

            Rectangle {
                visible: !root.barMode
                width: 8
                height: 8
                radius: 4
                x: Math.round(peakItem.px - 4)
                y: Math.round(peakItem.py - 4)
                color: WeatherStyle.colPrimary
            }

            StyledText {
                x: Math.max(4, Math.min(root.width - implicitWidth - 4, Math.round(peakItem.px - implicitWidth / 2)))
                y: Math.max(2, Math.round(peakItem.py - implicitHeight - 6))
                text: peakItem.modelData.peakText ?? ""
                font.family: WeatherStyle.fontNumbers
                font.variableAxes: WeatherStyle.axesDigitsBold
                font.pixelSize: 12
                font.weight: Font.Bold
                color: peakItem.modelData.dayIndex === root.selectedDay ? WeatherStyle.colPrimary : WeatherStyle.colOnSurface
            }
        }
    }
}
