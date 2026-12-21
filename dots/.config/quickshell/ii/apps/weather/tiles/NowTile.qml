pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common.widgets
import qs.weather.components
import "../logic/WeatherLogic.js" as WL

/**
 * Overview hero tile ("Now"): primaryContainer surface, place chip + local time,
 * 104 px temperature + description, Cookie12Sided weather icon, and 3 connected
 * FEELS / HIGH / LOW pills at bottom.
 */
WeatherTile {
    id: root

    property var bundle: null
    property var settings: ({})
    property var place: null

    readonly property var cur: root.bundle?.current ?? null
    readonly property int tz: Number(root.bundle?.tz ?? 0)
    readonly property string tempUnit: root.settings?.units?.temp ?? "C"
    readonly property var todayDay: (root.bundle?.days && root.bundle.days.length > 0) ? root.bundle.days[0] : null
    readonly property string placeName: {
        const base = root.place?.name && root.place.name.length > 0
            ? root.place.name
            : Translation.tr("My location");
        const cc = String(root.place?.country ?? "").trim();
        return cc.length > 0 ? (base + ", " + cc) : base;
    }

    surface: "pc"
    tilePadding: 20

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // Top row: place chip + local time
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                implicitHeight: 32
                implicitWidth: Math.min(220, placeRow.implicitWidth + 20)
                radius: WeatherStyle.pill(32)
                color: WeatherStyle.tint(WeatherStyle.colOnPrimaryContainer, 0.15)

                RowLayout {
                    id: placeRow
                    anchors.centerIn: parent
                    spacing: 6

                    MaterialSymbol {
                        text: root.place?.kind === "location" ? "my_location" : "location_on"
                        iconSize: 16
                        fill: 1
                        color: WeatherStyle.colOnPrimaryContainer
                    }

                    StyledText {
                        text: root.placeName
                        font.family: WeatherStyle.fontMain
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: WeatherStyle.colOnPrimaryContainer
                        elide: Text.ElideRight
                        Layout.maximumWidth: 170
                    }
                }
            }

            Item { Layout.fillWidth: true }

            StyledText {
                text: root.cur ? Translation.tr("%1 local").arg(WL.fmtHour(root.cur.dt, root.tz)) : "—"
                font.family: WeatherStyle.fontNumbers
                font.variableAxes: WeatherStyle.axesDigitsBold
                font.pixelSize: 13
                font.weight: Font.Bold
                color: WeatherStyle.colOnPrimaryContainer
                opacity: 0.9
            }
        }

        // Middle: Hero temperature + description on left, Cookie12Sided icon on right
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 2

                StyledText {
                    text: root.cur ? WL.fmtTemp(root.cur.temp, root.tempUnit, false) : "—"
                    font.family: WeatherStyle.fontNumbers
                    font.variableAxes: WeatherStyle.axesDigitsBold
                    font.pixelSize: Math.round(Math.min(WeatherStyle.textHeroTemp, Math.max(72, root.width * 0.27)))
                    font.weight: Font.Bold
                    color: WeatherStyle.colOnPrimaryContainer
                    lineHeight: 0.92
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.cur?.desc ?? "—"
                    font.family: WeatherStyle.fontMain
                    font.pixelSize: Math.round(Math.min(22, Math.max(16, root.width * 0.048)))
                    font.weight: Font.Medium
                    color: WeatherStyle.colOnPrimaryContainer
                    opacity: 0.92
                    elide: Text.ElideRight
                }
            }

            WeatherShapeIcon {
                Layout.alignment: Qt.AlignVCenter
                shape: MaterialShape.Shape.Cookie12Sided
                boxSize: Math.round(Math.min(120, Math.max(76, root.width * 0.26)))
                iconSize: Math.round(boxSize * 0.5)
                symbol: root.cur?.icon ?? "clear_day"
                iconFill: 1
                colShape: WeatherStyle.colOnPrimaryContainer
                colIcon: WeatherStyle.colPrimaryContainer
            }
        }

        // Bottom: 3 connected pills (FEELS, HIGH, LOW)
        RowLayout {
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                model: [
                    {
                        caption: Translation.tr("Feels"),
                        value: root.cur ? WL.fmtTemp(root.cur.feels, root.tempUnit, false) : "—",
                        isFirst: true,
                        isLast: false
                    },
                    {
                        caption: Translation.tr("High"),
                        value: root.todayDay ? WL.fmtTemp(root.todayDay.hi, root.tempUnit, false) : "—",
                        isFirst: false,
                        isLast: false
                    },
                    {
                        caption: Translation.tr("Low"),
                        value: root.todayDay ? WL.fmtTemp(root.todayDay.lo, root.tempUnit, false) : "—",
                        isFirst: false,
                        isLast: true
                    }
                ]

                delegate: Rectangle {
                    required property var modelData

                    Layout.fillWidth: true
                    implicitHeight: 58
                    topLeftRadius: modelData.isFirst ? WeatherStyle.radiusLarge : WeatherStyle.radiusJoin
                    bottomLeftRadius: topLeftRadius
                    topRightRadius: modelData.isLast ? WeatherStyle.radiusLarge : WeatherStyle.radiusJoin
                    bottomRightRadius: topRightRadius
                    color: WeatherStyle.tint(WeatherStyle.colOnPrimaryContainer, 0.15)

                    ColumnLayout {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 14
                        anchors.rightMargin: 10
                        spacing: 1

                        WeatherCaption {
                            text: modelData.caption
                            colText: WeatherStyle.tint(WeatherStyle.colOnPrimaryContainer, 0.8)
                        }

                        StyledText {
                            text: modelData.value
                            font.family: WeatherStyle.fontNumbers
                            font.variableAxes: WeatherStyle.axesDigitsBold
                            font.pixelSize: 18
                            font.weight: Font.Bold
                            color: WeatherStyle.colOnPrimaryContainer
                        }
                    }
                }
            }
        }
    }
}
