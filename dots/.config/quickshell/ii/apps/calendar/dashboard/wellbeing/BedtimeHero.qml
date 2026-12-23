pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/** Tonight's bedtime: when, on which evenings and how early to wind down. Edits the Clock's own settings. */
Rectangle {
    id: root

    required property var host
    property var facts: []              // [{ icon, text }]
    readonly property var dash: root.host.dash
    readonly property var opts: Config.options?.clockApp?.bedtime ?? ({})
    readonly property bool on: root.opts.enable ?? false
    readonly property var days: Array.from(root.opts.days ?? [true, true, true, true, true, true, true])
    readonly property color fg: root.on ? DashboardStyle.ontc : DashboardStyle.tx
    readonly property var target: {
        const parts = BedtimeService.targetTime.split(":").map(Number);
        return new Date(2000, 0, 1, parts[0] || 0, parts[1] || 0);
    }

    function pickTime(): void {
        root.host.pickTime(root.target.getHours(), root.target.getMinutes(), Translation.tr("Bedtime"),
            (hour, minute) => Config.setShellOption("clockApp.bedtime.time", (hour < 10 ? "0" : "") + hour + ":" + (minute < 10 ? "0" : "") + minute));
    }

    radius: DashboardStyle.radiusCard
    color: root.on ? DashboardStyle.tc : DashboardStyle.l1
    clip: true
    implicitHeight: column.implicitHeight + DashboardStyle.heroPadding * 2

    // The moon: a disc and the bite that makes it a crescent.
    Rectangle {
        x: root.width - width - 28
        y: 28
        width: 170
        height: 170
        radius: 85
        color: DashboardStyle.tint(root.fg, 12)

        Rectangle {
            x: -42
            y: -14
            width: 160
            height: 160
            radius: 80
            color: root.color
        }
    }

    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: DashboardStyle.heroPadding
        spacing: 6

        ShapeIcon {
            size: 72
            shape: DashboardStyle.shapeWellbeing
            color: root.on ? DashboardStyle.ontc : DashboardStyle.sc
            symbol: "bedtime"
            iconColor: root.on ? DashboardStyle.tc : DashboardStyle.onsc
        }

        Flow {
            Layout.fillWidth: true
            Layout.topMargin: 10
            Layout.rightMargin: 180
            visible: root.facts.length > 0
            spacing: 6

            Repeater {
                model: root.facts

                Pill {
                    required property var modelData
                    symbol: modelData.icon
                    label: modelData.text
                    bg: DashboardStyle.tint(root.fg, 14)
                    fg: root.fg
                }
            }
        }

        Item {
            Layout.fillHeight: true
            Layout.minimumHeight: 12
        }

        DText {
            text: !root.on ? Translation.tr("Bedtime is off")
                : BedtimeService.phase === "bedtime" ? Translation.tr("%1 past bedtime").arg(BedtimeService.formatLate(BedtimeService.minutesLate))
                : BedtimeService.phase === "windDown" ? Translation.tr("Winding down")
                : BedtimeService.appliesTo(BedtimeService.tonightKey) ? Translation.tr("Tonight's bedtime") : Translation.tr("No bedtime tonight")
            weight: DashboardStyle.weightSemi
            color: root.fg
            opacity: 0.8
        }

        MouseArea {
            Layout.fillWidth: true
            implicitHeight: clock.implicitHeight
            cursorShape: Qt.PointingHandCursor
            Accessible.role: Accessible.Button
            Accessible.name: Translation.tr("Bedtime") + ": " + clock.text
            onClicked: root.pickTime()

            StyledText {
                id: clock
                width: parent.width
                text: DashboardFormat.time(root.target)
                color: root.fg
                opacity: root.on ? 1 : 0.5
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 40
                font.family: Appearance.font.family.main
                font.pixelSize: 92
                font.variableAxes: ({ "wght": 800, "wdth": 110, "ROND": 100 })
            }
        }

        Row {
            id: week
            Layout.fillWidth: true
            Layout.topMargin: 8
            spacing: 6

            Repeater {
                // The week starts where the calendar's does.
                model: 7

                RippleButton {
                    id: dayChip
                    required property int index
                    readonly property int day: (DashboardFormat.firstDayJs + dayChip.index) % 7
                    readonly property bool active: root.days[dayChip.day] === true
                    implicitWidth: Math.min(44, (week.width - 36) / 7)
                    implicitHeight: implicitWidth
                    buttonRadius: width / 2
                    enabled: root.on
                    opacity: root.on ? 1 : 0.5
                    colBackground: dayChip.active ? root.fg : DashboardStyle.tint(root.fg, 12)
                    colBackgroundHover: DashboardStyle.state(colBackground, root.on ? DashboardStyle.tc : DashboardStyle.l1, true, false)
                    colRipple: DashboardStyle.tint(root.fg, 24)
                    Accessible.role: Accessible.CheckBox
                    Accessible.checked: dayChip.active
                    Accessible.name: DashboardFormat.locale.dayName(dayChip.day, Locale.LongFormat)
                    onClicked: {
                        const days = root.days.slice();
                        days[dayChip.day] = !days[dayChip.day];
                        Config.setShellOption("clockApp.bedtime.days", days);
                    }

                    padding: 0
                    contentItem: DText {
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: DashboardFormat.capitalize(DashboardFormat.locale.dayName(dayChip.day, Locale.NarrowFormat))
                        weight: DashboardStyle.weightBold
                        color: dayChip.active ? root.color : root.fg
                        elide: Text.ElideNone
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 14
            spacing: 8

            DButton {
                Layout.fillWidth: true
                implicitHeight: 52
                variant: "custom"
                bg: root.on ? DashboardStyle.ontc : DashboardStyle.p
                fg: root.on ? DashboardStyle.tc : DashboardStyle.onp
                symbol: root.on ? "bedtime_off" : "bedtime"
                iconFill: 1
                fontSize: 16
                label: root.on ? Translation.tr("Turn off") : Translation.tr("Turn on")
                onClicked: Config.setShellOption("clockApp.bedtime.enable", !root.on)
            }

            DButton {
                id: windDown
                visible: root.on
                implicitHeight: 52
                variant: "custom"
                bg: DashboardStyle.tint(root.fg, 14)
                fg: root.fg
                symbol: "self_improvement"
                label: BedtimeService.windDownMinutes > 0 ? Translation.tr("%1 min").arg(BedtimeService.windDownMinutes) : Translation.tr("Off")
                onClicked: root.host.menu.openAtItem(windDown, [[0, 15, 30, 45, 60, 90].map(minutes => ({
                    label: minutes > 0 ? Translation.tr("Wind down %1 min before").arg(minutes) : Translation.tr("No wind-down"),
                    checked: BedtimeService.windDownMinutes === minutes,
                    onClick: () => Config.setShellOption("clockApp.bedtime.windDownMinutes", minutes)
                }))], { align: "right", width: 280 })

                StyledToolTip {
                    extraVisibleCondition: windDown.hovered
                    text: Translation.tr("Wind-down before bedtime")
                }
            }
        }
    }
}
