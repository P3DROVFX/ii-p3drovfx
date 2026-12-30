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
 * Neural Clock (2x1). Asymmetric two-column Bento layout inside a NeuralCard:
 * a full-height luminous Primary Neural Expressive monolith on the left frames
 * monumental stacked interlocking hours and minutes; on the right, giant M3E
 * calendar typography and a Sunny month badge sit above a lit Tonal Neural
 * status/seconds capsule.
 */
AbstractBackgroundWidget {
    id: root

    configEntryName: "clock_neural"

    visibleWhenLocked: root.lockBehavior === "keep" || root.lockBehavior === "custom"
                    || root.lockBehavior === "center"
                    || root.lockBehavior === "lockOnly"
                    || (Config.options.lock.centerWidget === "clock_neural")

    opacity: {
        if (root.lockBehavior === "lockOnly")
            return root.lockLookHere ? 1 : 0;
        if (root.lockLookHere && !visibleWhenLocked)
            return 0;
        return 1;
    }

    readonly property var options: Config.options?.background?.widgets?.clock_neural ?? ({})
    readonly property real contentScale: (root.options?.widgetSize ?? 100) / 100.0
    readonly property bool useSchemeBackground: root.options?.useSchemeBackground ?? false
    readonly property bool showDate: root.options?.showDate ?? true
    readonly property bool showSeconds: root.options?.showSeconds ?? false

    implicitWidth: 492 * contentScale
    implicitHeight: 240 * contentScale

    readonly property date now: DateTime.clock.date
    readonly property string hoursText: DateTime.hours
    readonly property string minutesText: DateTime.minutes
    readonly property string secondsText: DateTime.seconds
    readonly property string dayNumberText: DateTime.dayOfMonthPadded
    readonly property string monthShortText: Qt.locale().toString(root.now, "MMM").replace(".", "").toUpperCase()
    readonly property string weekdayText: {
        const s = DateTime.dayNameLong || "";
        return s.length > 0 ? s.charAt(0).toUpperCase() + s.slice(1) : "";
    }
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
        width: 492
        height: 240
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

            // ── Left half: full-height luminous Primary Neural Time Monolith ──
            NeuralClockTile {
                id: timeMonolith
                x: 18
                y: 18
                width: 248
                height: 204
                radius: 34
                tone: NeuralClockTile.Tone.Primary
                lights: Qt.vector4d(0.08, 0.14, 0.90, 0.90)
                emphasis: 0.42

                Item {
                    anchors.fill: parent
                    anchors.leftMargin: 20
                    anchors.rightMargin: 20
                    anchors.topMargin: 12
                    anchors.bottomMargin: 12

                    Text {
                        id: hoursFig
                        width: parent.width
                        height: 98
                        y: -2
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: root.hoursText
                        textFormat: Text.PlainText
                        color: timeMonolith.colForeground
                        font.family: Appearance.font.family.title
                        font.pixelSize: 102
                        minimumPixelSize: 78
                        fontSizeMode: Text.Fit
                        font.variableAxes: ({ "wght": 940, "wdth": 128, "ROND": 100, "opsz": 144 })
                        renderType: Text.QtRendering
                    }

                    Text {
                        id: minutesFig
                        width: parent.width
                        height: 98
                        y: 84
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: root.minutesText
                        textFormat: Text.PlainText
                        color: timeMonolith.colForeground
                        opacity: 0.86
                        font.family: Appearance.font.family.title
                        font.pixelSize: 102
                        minimumPixelSize: 78
                        fontSizeMode: Text.Fit
                        font.variableAxes: ({ "wght": 820, "wdth": 128, "ROND": 100, "opsz": 144 })
                        renderType: Text.QtRendering
                    }
                }
            }

            // ── Right half: giant M3E editorial calendar + lit Tonal status capsule ──
            Item {
                id: rightColumn
                x: 282
                y: 18
                width: 192
                height: 204

                // Editorial Date Block (shown when showDate is true)
                Item {
                    visible: root.showDate
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 126

                    Text {
                        id: dayBig
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.topMargin: -6
                        text: root.dayNumberText
                        textFormat: Text.PlainText
                        color: card.primaryText
                        font.family: Appearance.font.family.title
                        font.pixelSize: 76
                        font.variableAxes: ({ "wght": 920, "wdth": 116, "ROND": 100, "opsz": 96 })
                        renderType: Text.QtRendering
                    }

                    MaterialShape {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.topMargin: 4
                        implicitSize: 48
                        shape: MaterialShape.Shape.Sunny
                        color: card.accentCol

                        StyledText {
                            anchors.centerIn: parent
                            text: root.monthShortText.slice(0, 3)
                            textFormat: Text.PlainText
                            font.family: Appearance.font.family.title
                            font.pixelSize: 12
                            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 880, wdth: 96 })
                            color: card.onAccentCol
                        }
                    }

                    StyledText {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        text: root.weekdayText
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.family: Appearance.font.family.title
                        font.pixelSize: Appearance.font.pixelSize.huge
                        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 820, wdth: 106 })
                        color: card.accentCol
                    }
                }

                // Expressive Period Hero (when showDate is false)
                Column {
                    visible: !root.showDate
                    anchors.left: parent.left
                    anchors.right: parent.right
                    y: 14
                    spacing: 10

                    MaterialShape {
                        implicitSize: 48
                        shape: MaterialShape.Shape.Sunny
                        color: card.accentCol

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: root.partIcon
                            iconSize: 22
                            fill: 1
                            color: card.onAccentCol
                        }
                    }

                    StyledText {
                        width: parent.width
                        text: root.partOfDay
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.family: Appearance.font.family.title
                        font.pixelSize: Appearance.font.pixelSize.huge + 6
                        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 860, wdth: 108 })
                        color: card.primaryText
                    }
                }

                // Bottom lit Tonal Neural capsule (part of day + seconds/AM-PM)
                NeuralClockTile {
                    id: statusPill
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 56
                    radius: 22
                    tone: NeuralClockTile.Tone.Tonal
                    lights: Qt.vector4d(0.08, 0.18, 0.92, 0.84)
                    emphasis: 0.22

                    Row {
                        anchors.centerIn: parent
                        spacing: 8

                        MaterialSymbol {
                            visible: root.showDate
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.partIcon
                            iconSize: 20
                            fill: 1
                            color: statusPill.colForeground
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: {
                                if (!root.showDate)
                                    return root.showSeconds ? (":" + root.secondsText)
                                        : DateTime.use12HourClock ? DateTime.meridiem.toUpperCase()
                                        : root.weekdayText;
                                if (root.showSeconds)
                                    return root.partOfDay + " · :" + root.secondsText;
                                if (DateTime.use12HourClock)
                                    return root.partOfDay + " · " + DateTime.meridiem.toUpperCase();
                                return root.partOfDay;
                            }
                            textFormat: Text.PlainText
                            font.family: (!root.showDate && root.showSeconds)
                                ? Appearance.font.family.monospace
                                : Appearance.font.family.title
                            font.pixelSize: (!root.showDate && root.showSeconds)
                                ? Appearance.font.pixelSize.large
                                : Appearance.font.pixelSize.normal + 1
                            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 800, wdth: 112 })
                            color: statusPill.colForeground
                        }
                    }
                }
            }
        }
    }
}
