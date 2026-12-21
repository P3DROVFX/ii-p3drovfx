pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common.widgets
import qs.weather.components
import "../logic/WeatherLogic.js" as WL

/**
 * Air quality page matching proto_air.png:
 * - Left full-height tertiary hero card (380-400 px): place + reading time chips on left,
 *   Burst 148 + Cookie9Sided 104 badge, AIR QUALITY INDEX · N OF 5, 52 px level name,
 *   dominant pollutants note, and 5 connected labelled pills (Good, Fair, Mod., Poor, V. poor).
 * - Right column: 4x2 grid of 8 pollutant cards on top + "Next 4 days" hourly AQI chart below.
 */
WeatherPage {
    id: root

    readonly property var bundle: WeatherAppService.selected
    readonly property int tz: Number(root.bundle?.tz ?? 0)
    readonly property var air: root.bundle?.air ?? null
    readonly property var airHours: root.bundle?.airHours ?? []
    readonly property int aqi: Number(root.air?.aqi ?? 0)
    readonly property var comps: root.air?.comps ?? ({})
    readonly property var dominant: WL.dominantPollutants(root.comps)

    readonly property var place: {
        const list = WeatherAppService.places || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === WeatherAppService.selectedId) return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property string dominantSentence: {
        if (root.aqi <= 0) return Translation.tr("No air quality reading yet.");
        if (root.dominant.length === 0) return Translation.tr("All measured pollutants are within baseline levels.");
        return Translation.tr("Index set by %1.").arg(root.dominant.join(", "));
    }

    readonly property var hourDayLabels: {
        const hrs = root.airHours || [];
        const seen = {};
        const out = [];
        for (let i = 0; i < hrs.length; i++) {
            const dk = WL.localDateKey(hrs[i].dt, root.tz);
            if (!seen[dk]) {
                seen[dk] = true;
                out.push({
                    index: i,
                    label: out.length === 0
                        ? Translation.tr("Today")
                        : Translation.tr(WL.weekdayShort(hrs[i].dt, root.tz))
                });
            }
        }
        return out;
    }

    readonly property bool wideSplit: root.layoutWidth >= 960

    StyledFlickable {
        id: flick
        anchors.fill: parent
        clip: true
        interactive: !root.wideSplit && contentHeight > height
        contentWidth: width
        contentHeight: root.wideSplit ? height : outerLayout.implicitHeight

        GridLayout {
            id: outerLayout
            width: flick.width
            height: root.wideSplit ? flick.height : implicitHeight
            columns: root.wideSplit ? 2 : 1
            columnSpacing: WeatherStyle.tileGap
            rowSpacing: WeatherStyle.tileGap

            // ── Left full-height tertiary hero card (exact prototype) ───
            WeatherTile {
                id: airHero
                Layout.fillWidth: !root.wideSplit
                Layout.preferredWidth: root.wideSplit ? 400 : -1
                Layout.fillHeight: root.wideSplit
                implicitHeight: 440
                surface: "tc"
                tilePadding: 24

                // Large decorative Flower shape in bottom-right corner (440x440, right -170, bottom -160, opacity 0.09)
                MaterialShape {
                    width: 440
                    height: 440
                    x: parent.width - 440 + 170
                    y: parent.height - 440 + 160
                    shape: MaterialShape.Shape.Flower
                    color: WeatherStyle.colOnTertiaryContainer
                    opacity: 0.09
                }

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 8

                    // Place & reading time chips side-by-side on the left (height 36, icon 18, text 14)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            implicitHeight: 36
                            implicitWidth: pChipRow.implicitWidth + 28
                            radius: WeatherStyle.pill(36)
                            color: WeatherStyle.tint(WeatherStyle.colOnTertiaryContainer, 0.14)

                            RowLayout {
                                id: pChipRow
                                anchors.centerIn: parent
                                spacing: 6
                                MaterialSymbol {
                                    text: root.place?.kind === "location" ? "my_location" : "location_on"
                                    iconSize: 18
                                    fill: 1
                                    color: WeatherStyle.colOnTertiaryContainer
                                }
                                StyledText {
                                    text: root.place?.name || Translation.tr("My location")
                                    font.family: WeatherStyle.fontMain
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    color: WeatherStyle.colOnTertiaryContainer
                                }
                            }
                        }

                        Rectangle {
                            implicitHeight: 36
                            implicitWidth: tChipRow.implicitWidth + 28
                            radius: WeatherStyle.pill(36)
                            color: WeatherStyle.tint(WeatherStyle.colOnTertiaryContainer, 0.14)

                            RowLayout {
                                id: tChipRow
                                anchors.centerIn: parent
                                spacing: 6
                                MaterialSymbol {
                                    text: "schedule"
                                    iconSize: 18
                                    color: WeatherStyle.colOnTertiaryContainer
                                }
                                StyledText {
                                    text: root.air
                                        ? Translation.tr("%1 reading").arg(WL.fmtHour(root.air.dt, root.tz))
                                        : "—"
                                    font.family: WeatherStyle.fontMain
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    color: WeatherStyle.colOnTertiaryContainer
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }

                    Item { Layout.fillHeight: true }

                    // Burst 148 (colOnTertiaryContainer @ 14%) + Cookie9Sided 104 (colTertiary) + 48 px bold digit
                    Item {
                        Layout.bottomMargin: 8
                        implicitWidth: 148
                        implicitHeight: 148

                        MaterialShape {
                            anchors.centerIn: parent
                            width: 148
                            height: 148
                            shape: MaterialShape.Shape.Burst
                            color: WeatherStyle.tint(WeatherStyle.colOnTertiaryContainer, 0.14)
                        }

                        MaterialShape {
                            anchors.centerIn: parent
                            width: 104
                            height: 104
                            shape: MaterialShape.Shape.Cookie9Sided
                            color: WeatherStyle.colTertiary

                            StyledText {
                                anchors.centerIn: parent
                                text: root.aqi > 0 ? String(root.aqi) : "—"
                                font.family: WeatherStyle.fontNumbers
                                font.variableAxes: WeatherStyle.axesDigitsBold
                                font.pixelSize: 48
                                font.weight: Font.Bold
                                color: WeatherStyle.colOnTertiary
                            }
                        }
                    }

                    WeatherCaption {
                        text: root.aqi > 0
                            ? Translation.tr("Air quality index · %1 of 5").arg(root.aqi)
                            : Translation.tr("Air quality index")
                        colText: WeatherStyle.colOnTertiaryContainer
                    }

                    StyledText {
                        text: root.aqi > 0 ? Translation.tr(WL.aqiLabel(root.aqi)) : "—"
                        font.family: WeatherStyle.fontTitle
                        font.variableAxes: ({ "wght": 700, "ROND": 100 })
                        font.pixelSize: 52
                        font.weight: Font.Bold
                        color: WeatherStyle.colOnTertiaryContainer
                        lineHeight: 0.96
                    }

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: root.dominantSentence
                        font.family: WeatherStyle.fontMain
                        font.pixelSize: 15
                        color: WeatherStyle.tint(WeatherStyle.colOnTertiaryContainer, 0.82)
                    }

                    // 5 connected labelled scale pills (height 40, flex 1.3 active, 13 px)
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 12
                        spacing: 4

                        Repeater {
                            model: [
                                { idx: 1, label: Translation.tr("Good") },
                                { idx: 2, label: Translation.tr("Fair") },
                                { idx: 3, label: Translation.tr("Mod.") },
                                { idx: 4, label: Translation.tr("Poor") },
                                { idx: 5, label: Translation.tr("V. poor") }
                            ]

                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool isCur: modelData.idx === root.aqi

                                Layout.fillWidth: true
                                Layout.preferredWidth: isCur ? 13 : 10
                                implicitHeight: 40
                                topLeftRadius: (isCur || modelData.idx === 1) ? WeatherStyle.pill(40) : WeatherStyle.radiusJoin
                                bottomLeftRadius: topLeftRadius
                                topRightRadius: (isCur || modelData.idx === 5) ? WeatherStyle.pill(40) : WeatherStyle.radiusJoin
                                bottomRightRadius: topRightRadius
                                color: isCur
                                    ? WeatherStyle.colTertiary
                                    : WeatherStyle.tint(WeatherStyle.colOnTertiaryContainer, 0.14)

                                StyledText {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    font.family: WeatherStyle.fontMain
                                    font.pixelSize: 13
                                    font.weight: isCur ? Font.Bold : Font.DemiBold
                                    color: isCur ? WeatherStyle.colOnTertiary : WeatherStyle.colOnTertiaryContainer
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }
            }

            // ── Right column: 8 pollutant cards + 4-day hourly chart ────
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: root.wideSplit
                spacing: WeatherStyle.tileGap

                // 4x2 Pollutant grid
                GridLayout {
                    Layout.fillWidth: true
                    columns: root.wideSplit ? 4 : (root.layoutWidth >= 560 ? 4 : 2)
                    columnSpacing: WeatherStyle.tileGap
                    rowSpacing: WeatherStyle.tileGap
                    uniformCellWidths: true

                    Repeater {
                        model: WL.POLLUTANT_META

                        delegate: WeatherTile {
                            id: polCard
                            required property var modelData

                            readonly property var rawVal: root.comps ? root.comps[modelData.code] : null
                            readonly property bool hasVal: rawVal !== null && rawVal !== undefined && !isNaN(Number(rawVal))
                            readonly property int pIdx: modelData.indexed && hasVal ? WL.pollutantIndex(modelData.code, rawVal) : 0
                            readonly property bool isElevated: pIdx >= 2 && pIdx >= root.aqi
                            readonly property string chipLabel: !modelData.indexed
                                ? Translation.tr("Not indexed")
                                : (pIdx > 0 ? Translation.tr(WL.aqiLabel(pIdx)) : "—")

                            Layout.fillWidth: true
                            implicitHeight: 146
                            surface: "l1"
                            tilePadding: 14

                            ColumnLayout {
                                anchors.fill: parent
                                spacing: 2

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    StyledText {
                                        text: polCard.modelData.symbol
                                        font.family: WeatherStyle.fontMain
                                        font.pixelSize: 17
                                        font.weight: Font.Bold
                                        color: WeatherStyle.colOnSurface
                                    }

                                    Item { Layout.fillWidth: true }

                                    Rectangle {
                                        implicitHeight: 24
                                        implicitWidth: chipTxt.implicitWidth + 14
                                        radius: WeatherStyle.pill(24)
                                        color: !polCard.modelData.indexed
                                            ? WeatherStyle.colLayer2
                                            : (polCard.isElevated ? WeatherStyle.colTertiaryContainer : WeatherStyle.colSecondaryContainer)

                                        StyledText {
                                            id: chipTxt
                                            anchors.centerIn: parent
                                            text: polCard.chipLabel
                                            font.family: WeatherStyle.fontMain
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            color: !polCard.modelData.indexed
                                                ? WeatherStyle.colSubtext
                                                : (polCard.isElevated ? WeatherStyle.colOnTertiaryContainer : WeatherStyle.colOnSecondaryContainer)
                                        }
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: Translation.tr(polCard.modelData.name)
                                    font.family: WeatherStyle.fontMain
                                    font.pixelSize: 12
                                    color: WeatherStyle.colSubtext
                                    elide: Text.ElideRight
                                }

                                Item { Layout.fillHeight: true }

                                RowLayout {
                                    spacing: 4

                                    StyledText {
                                        text: polCard.hasVal
                                            ? (Number(polCard.rawVal) >= 100
                                                ? String(Math.round(Number(polCard.rawVal)))
                                                : Number(polCard.rawVal).toFixed(1))
                                            : "—"
                                        font.family: WeatherStyle.fontNumbers
                                        font.variableAxes: WeatherStyle.axesDigitsBold
                                        font.pixelSize: 24
                                        font.weight: Font.Bold
                                        color: WeatherStyle.colOnSurface
                                    }

                                    StyledText {
                                        visible: polCard.hasVal
                                        Layout.alignment: Qt.AlignBaseline
                                        text: "μg/m³"
                                        font.family: WeatherStyle.fontMain
                                        font.pixelSize: 12
                                        color: WeatherStyle.colSubtext
                                    }
                                }

                                // 5 segments
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 4
                                    spacing: 3

                                    Repeater {
                                        model: 5

                                        delegate: Rectangle {
                                            required property int index
                                            readonly property bool filled: polCard.pIdx > 0 && (index + 1) <= polCard.pIdx

                                            Layout.fillWidth: true
                                            implicitHeight: 6
                                            radius: 3
                                            color: !filled
                                                ? WeatherStyle.colSecondaryContainer
                                                : (polCard.pIdx >= 3 ? WeatherStyle.colTertiary : WeatherStyle.colPrimary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Bottom: Next 4 days hourly AQI forecast
                WeatherTile {
                    Layout.fillWidth: true
                    Layout.fillHeight: root.wideSplit
                    implicitHeight: 230
                    surface: "l1"
                    tilePadding: 18

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            StyledText {
                                text: Translation.tr("Next 4 days")
                                font.family: WeatherStyle.fontTitle
                                font.variableAxes: ({ "wght": 700, "ROND": 100 })
                                font.pixelSize: WeatherStyle.textCardTitle
                                font.weight: Font.Bold
                                color: WeatherStyle.colOnSurface
                            }

                            StyledText {
                                text: Translation.tr("Hourly index forecast · taller is worse")
                                font.family: WeatherStyle.fontMain
                                font.pixelSize: WeatherStyle.textCaption
                                color: WeatherStyle.colSubtext
                            }

                            Item { Layout.fillWidth: true }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 10

                            // Left Y-axis labels
                            ColumnLayout {
                                Layout.preferredWidth: 48
                                Layout.fillHeight: true
                                Layout.bottomMargin: 22
                                spacing: 0

                                Repeater {
                                    model: [
                                        Translation.tr("V. poor"),
                                        Translation.tr("Poor"),
                                        Translation.tr("Mod."),
                                        Translation.tr("Fair"),
                                        Translation.tr("Good")
                                    ]

                                    delegate: StyledText {
                                        required property string modelData
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        verticalAlignment: Text.AlignVCenter
                                        horizontalAlignment: Text.AlignRight
                                        text: modelData
                                        font.family: WeatherStyle.fontMain
                                        font.pixelSize: 11
                                        color: WeatherStyle.colSubtext
                                    }
                                }
                            }

                            // Rounded l2 plot backdrop + bars + day labels
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 6

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 18
                                    color: WeatherStyle.colLayer2

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        anchors.topMargin: 10
                                        anchors.bottomMargin: 6
                                        spacing: 2

                                        Repeater {
                                            model: root.airHours

                                            delegate: Item {
                                                id: hBar
                                                required property var modelData
                                                readonly property int level: Math.max(1, Math.min(5, Number(modelData.aqi || 1)))

                                                Layout.fillWidth: true
                                                Layout.fillHeight: true

                                                Rectangle {
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    height: Math.max(6, Math.round(parent.height * (hBar.level * 0.2)))
                                                    radius: Math.min(3, width / 2)
                                                    color: hBar.level >= 3
                                                        ? WeatherStyle.colTertiary
                                                        : (hBar.level === 2 ? WeatherStyle.colPrimary : WeatherStyle.tint(WeatherStyle.colPrimary, 0.45))
                                                }
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    implicitHeight: 16

                                    Repeater {
                                        model: root.hourDayLabels

                                        delegate: StyledText {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            text: modelData.label
                                            font.family: WeatherStyle.fontMain
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            color: WeatherStyle.colSubtext
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
