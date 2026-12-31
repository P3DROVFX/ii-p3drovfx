pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.background.widgets

/*
 * Neural Clock (1x2). Tall sculptural Material 3 Expressive clock inside a
 * NeuralCard: a lit Neural date slab crowns the top, oversized interlocking
 * hours and minutes command the quiet center, and a luminous Primary Neural
 * capsule anchors the bottom over the lower halftone washes.
 */
AbstractBackgroundWidget {
    id: root

    configEntryName: "clock_neural_tall"

    visibleWhenLocked: root.lockBehavior === "keep" || root.lockBehavior === "custom"
                    || root.lockBehavior === "center"
                    || root.lockBehavior === "lockOnly"
                    || (Config.options.lock.centerWidget === "clock_neural_tall")

    opacity: {
        if (root.lockBehavior === "lockOnly")
            return root.lockLookHere ? 1 : 0;
        if (root.lockLookHere && !visibleWhenLocked)
            return 0;
        return 1;
    }

    readonly property var options: Config.options?.background?.widgets?.clock_neural_tall ?? ({})
    readonly property real contentScale: (root.options?.widgetSize ?? 100) / 100.0
    readonly property bool useSchemeBackground: root.options?.useSchemeBackground ?? false
    readonly property bool showDate: root.options?.showDate ?? true
    readonly property bool showSeconds: root.options?.showSeconds ?? false

    implicitWidth: 240 * contentScale
    implicitHeight: 492 * contentScale

    readonly property date now: DateTime.clock.date
    readonly property string hoursText: DateTime.hours
    readonly property string minutesText: DateTime.minutes
    readonly property string secondsText: DateTime.seconds
    readonly property string dayNumberText: DateTime.dayOfMonthPadded
    readonly property string monthShortText: Qt.locale().toString(root.now, "MMM").replace(".", "").toUpperCase()
    readonly property string weekdayShortText: Qt.locale().toString(root.now, "dddd")
    readonly property string partOfDay: {
        const h = root.now.getHours();
        if (h < 5)
            return Translation.tr("Night");
        if (h < 12)
            return Translation.tr("Morning");
        if (h < 18)
            return Translation.tr("Afternoon");
        if (h < 22)
            return Translation.tr("Evening");
        return Translation.tr("Night");
    }
    readonly property string partIcon: {
        const h = root.now.getHours();
        if (h < 5 || h >= 21)
            return "dark_mode";
        if (h < 12)
            return "wb_twilight";
        if (h < 18)
            return "wb_sunny";
        return "nights_stay";
    }

    Item {
        anchors.centerIn: parent
        width: 240
        height: 492
        scale: root.contentScale

        StyledRectangularShadow {
            target: card
            visible: Config.options.background.widgets.enableShadows && card.colSurface.a >= 0.99
            opacity: card.colSurface.a
        }

        NeuralCard {
            id: card
            anchors.fill: parent
            readonly property bool standard: WidgetColorScheme.currentScheme === "default" && !root.useSchemeBackground
            readonly property color primaryText: standard ? Appearance.colors.colOnSurface : WidgetColorScheme.textColorOnBg
            readonly property color accentCol: WidgetColorScheme.accentColor
            readonly property color onAccentCol: WidgetColorScheme.onAccentColor

            readonly property color neuralSurface: Appearance.m3colors.darkmode
                ? ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLow, accentCol, 0.90)
                : ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLowest, accentCol, 0.94)

            colSurface: WidgetColorScheme.tintBackground(standard ? neuralSurface : WidgetColorScheme.cardBgColor)
            colLight: Appearance.m3colors.darkmode ? ColorUtils.mix(onAccentCol, accentCol, 0.78) : accentCol
            colDots: Appearance.m3colors.darkmode ? accentCol : onAccentCol
            sideFade: 12

            // ── Top zone: lit Neural Expressive Date Slab ──
            NeuralClockTile {
                id: dateSlab
                visible: root.showDate
                x: 18
                y: 18
                width: 204
                height: 98
                radius: 26
                tone: NeuralClockTile.Tone.Tonal
                lights: Qt.vector4d(0.08, 0.16, 0.90, 0.86)
                emphasis: 0.20

                Item {
                    anchors.fill: parent
                    anchors.margins: 16

                    // Bold expressive day number
                    Text {
                        id: dayNum
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.topMargin: -6
                        text: root.dayNumberText
                        textFormat: Text.PlainText
                        color: dateSlab.colForeground
                        font.family: Appearance.font.family.title
                        font.pixelSize: 48
                        font.variableAxes: ({ "wght": 920, "wdth": 118, "ROND": 100, "opsz": 72 })
                        renderType: Text.QtRendering
                    }

                    // M3E Sunny shape accent badge on top-right
                    MaterialShape {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        implicitSize: 36
                        shape: MaterialShape.Shape.Sunny
                        color: card.accentCol

                        StyledText {
                            anchors.centerIn: parent
                            text: root.monthShortText.slice(0, 3)
                            textFormat: Text.PlainText
                            font.family: Appearance.font.family.title
                            font.pixelSize: 10
                            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 860, wdth: 96 })
                            color: card.onAccentCol
                        }
                    }

                    // Weekday line anchored at the bottom of the slab
                    StyledText {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        text: root.weekdayShortText.length > 0
                            ? root.weekdayShortText.charAt(0).toUpperCase() + root.weekdayShortText.slice(1)
                            : ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.family: Appearance.font.family.title
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 760, wdth: 112 })
                        color: dateSlab.colForeground
                        opacity: 0.90
                    }
                }
            }

            // ── Middle zone: monumental interlocking M3E stacked hours & minutes ──
            Item {
                x: 16
                y: root.showDate ? 128 : 82
                width: 208
                height: root.showDate ? 276 : 316

                Text {
                    id: hoursBig
                    width: parent.width
                    height: 146
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    y: root.showDate ? 0 : 12
                    text: root.hoursText
                    textFormat: Text.PlainText
                    color: card.primaryText
                    font.family: Appearance.font.family.title
                    font.pixelSize: 136
                    minimumPixelSize: 96
                    fontSizeMode: Text.Fit
                    font.variableAxes: ({ "wght": 920, "wdth": 118, "ROND": 100, "opsz": 144 })
                    renderType: Text.QtRendering
                }

                Text {
                    id: minutesBig
                    width: parent.width
                    height: 146
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    y: hoursBig.y + 114
                    text: root.minutesText
                    textFormat: Text.PlainText
                    color: card.accentCol
                    font.family: Appearance.font.family.title
                    font.pixelSize: 136
                    minimumPixelSize: 96
                    fontSizeMode: Text.Fit
                    font.variableAxes: ({ "wght": 860, "wdth": 112, "ROND": 100, "opsz": 144 })
                    renderType: Text.QtRendering
                }
            }

            // ── Bottom zone: luminous Primary Neural Expressive status capsule ──
            NeuralClockTile {
                id: statusCapsule
                x: 18
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 20
                width: 204
                height: 54
                radius: 27
                tone: NeuralClockTile.Tone.Primary
                lights: Qt.vector4d(0.08, 0.16, 0.88, 0.88)
                emphasis: 0.40

                Row {
                    anchors.centerIn: parent
                    spacing: 8

                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.partIcon
                        iconSize: 20
                        fill: 1
                        color: statusCapsule.colForeground
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.showSeconds
                            ? (root.partOfDay + " · :" + root.secondsText)
                            : DateTime.use12HourClock
                                ? (root.partOfDay + " · " + DateTime.meridiem.toUpperCase())
                                : root.partOfDay
                        textFormat: Text.PlainText
                        font.family: Appearance.font.family.title
                        font.pixelSize: Appearance.font.pixelSize.normal + 1
                        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 840, wdth: 118 })
                        color: statusCapsule.colForeground
                    }
                }
            }
        }
    }
}
