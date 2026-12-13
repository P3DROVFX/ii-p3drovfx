pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.links

/**
 * "Up next": the running or next event of today on primary container, with
 * its countdown, links, the two events after it and the focus / open
 * buttons. Without events it becomes the "Free day" variant on colLayer1.
 * `band` is the short horizontal version used below 1100 px.
 */
Rectangle {
    id: root

    required property var host
    readonly property var dash: root.host.dash
    readonly property var next: root.dash.next
    readonly property var event: root.next.event
    readonly property bool empty: root.event === null
    property bool band: false

    readonly property color fg: root.empty ? DashboardStyle.tx : DashboardStyle.onpc
    readonly property color accent: root.empty ? DashboardStyle.sc : DashboardStyle.onpc
    readonly property real minutesTo: root.empty ? 0
        : ((root.next.ongoing ? root.event.endDate : root.event.startDate).getTime() - root.dash.now.getTime()) / 60000
    readonly property var refs: root.empty ? [] : root.dash.eventRefs(root.event)
    readonly property var chipRefs: root.refs.filter(ref => ref.type !== "focus" && ref.type !== "space")
    readonly property bool hasFocus: !root.empty && root.dash.eventHasFocus(root.event)

    radius: DashboardStyle.radiusCard
    color: root.empty ? DashboardStyle.l1 : DashboardStyle.pc
    clip: true
    Accessible.role: Accessible.Grouping
    Accessible.name: root.empty ? Translation.tr("Free day") : Translation.tr("Up next") + ": " + root.dash.eventTitle(root.event)

    function openEvent(): void {
        root.host.calendarRequested("openEvent", { event: root.event });
    }

    function startFocus(): void {
        const minutes = Math.max(15, Math.round((root.event.endDate.getTime() - Math.max(root.event.startDate.getTime(), root.dash.now.getTime())) / 60000));
        root.host.startFocus(root.dash.eventTitle(root.event), minutes, { type: "event", id: StudyService.eventIdOf(root.event) });
    }

    // Decoration: a Flower out of the top right corner, behind everything.
    MaterialShape {
        x: root.width - 440 + 190
        y: -170
        width: 440
        height: 440
        implicitSize: 440
        shape: MaterialShape.Shape.Flower
        color: DashboardStyle.tint(root.empty ? DashboardStyle.p : DashboardStyle.onpc, root.empty ? 8 : 9)
        enabled: false
    }

    // Band (700–1100 px): badge, title and countdown in one row, buttons at the end.
    RowLayout {
        anchors.fill: parent
        anchors.margins: DashboardStyle.heroPadding
        visible: root.band
        spacing: 18

        ShapeIcon {
            size: 112
            shape: root.empty ? DashboardStyle.shapeHeroHalo : DashboardStyle.shapeHeroBadge
            color: root.empty ? DashboardStyle.sc : DashboardStyle.onpc
            symbol: root.empty ? "wb_sunny" : root.dash.eventIcon(root.event)
            iconSize: 48
            iconColor: root.empty ? DashboardStyle.onsc : DashboardStyle.pc
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            DText {
                Layout.fillWidth: true
                text: root.empty ? Translation.tr("Nothing scheduled today")
                    : (root.next.ongoing ? Translation.tr("Ends in") : Translation.tr("Starts in")) + " " + DashboardFormat.countdown(Math.ceil(root.minutesTo)) + " · " + root.dash.eventMeta(root.event)
                size: 14
                weight: DashboardStyle.weightMedium
                color: root.fg
                opacity: 0.8
            }

            DText {
                Layout.fillWidth: true
                text: root.empty ? Translation.tr("Free day") : root.dash.eventTitle(root.event)
                size: 40
                lineHeightPx: 44
                weight: DashboardStyle.weightBold
                tracking: -0.8
                color: root.fg
            }
        }

        ColumnLayout {
            spacing: 8

            DButton {
                Layout.fillWidth: true
                implicitHeight: 52
                variant: root.empty ? "filled" : "custom"
                bg: DashboardStyle.onpc
                fg: DashboardStyle.pc
                symbol: root.empty ? "add" : "timer"
                iconFill: 1
                fontSize: 16
                label: root.empty ? Translation.tr("Create event") : (root.host.pendingFocus === root.dash.eventTitle(root.event) ? Translation.tr("Replace current focus?") : Translation.tr("Start focus"))
                onClicked: root.empty ? root.host.calendarRequested("createEvent", { date: root.dash.now }) : root.startFocus()
            }

            DButton {
                Layout.fillWidth: true
                implicitHeight: 52
                variant: root.empty ? "tonal" : "custom"
                bg: DashboardStyle.tint(DashboardStyle.onpc, 18)
                fg: DashboardStyle.onpc
                symbol: root.empty ? "download" : "open_in_new"
                fontSize: 16
                label: root.empty ? Translation.tr("Import calendar") : Translation.tr("Open event")
                onClicked: root.empty ? root.host.calendarRequested("openSettings", {}) : root.openEvent()
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: DashboardStyle.heroPadding
        visible: !root.band
        spacing: 0

        // 1 · chips
        Row {
            spacing: 8

            Pill {
                visible: !root.empty
                symbol: "event_upcoming"
                label: Translation.tr("Up next")
                bg: DashboardStyle.tint(root.fg, 18)
                fg: root.fg
            }

            Pill {
                symbol: "today"
                // An upcoming event (nothing left today) names its own day.
                label: DashboardFormat.chipDay(root.next.upcoming ? root.event.startDate : root.dash.today)
                bg: root.empty ? DashboardStyle.tint(DashboardStyle.tx, 10) : DashboardStyle.tint(root.fg, 18)
                fg: root.fg
            }
        }

        // 2 · badge + countdown
        RowLayout {
            Layout.topMargin: root.empty ? 28 : 20
            spacing: 18

            Item {
                implicitWidth: 112
                implicitHeight: 112

                ShapeIcon {
                    anchors.fill: parent
                    size: 112
                    shape: DashboardStyle.shapeHeroHalo
                    color: root.empty ? DashboardStyle.sc : DashboardStyle.tint(DashboardStyle.onpc, 15)
                    symbol: root.empty ? "wb_sunny" : ""
                    iconSize: 52
                    iconColor: DashboardStyle.onsc
                }

                ShapeIcon {
                    visible: !root.empty
                    x: 18
                    y: 18
                    size: 76
                    shape: DashboardStyle.shapeHeroBadge
                    color: DashboardStyle.onpc
                    symbol: root.empty ? "" : root.dash.eventIcon(root.event)
                    iconSize: 38
                    iconColor: DashboardStyle.pc
                }
            }

            ColumnLayout {
                visible: !root.empty
                Layout.fillWidth: true
                spacing: 0

                DText {
                    text: root.next.ongoing ? Translation.tr("Ends in") : Translation.tr("Starts in")
                    size: 14
                    weight: DashboardStyle.weightMedium
                    color: root.fg
                    opacity: 0.8
                }

                DText {
                    Layout.fillWidth: true
                    text: DashboardFormat.countdown(Math.ceil(root.minutesTo))
                    size: 30
                    lineHeightPx: 34
                    weight: DashboardStyle.weightTitle
                    tracking: -0.3
                    color: root.fg
                    Accessible.role: Accessible.StaticText
                    Accessible.name: (root.next.ongoing ? Translation.tr("Ends in") : Translation.tr("Starts in")) + " " + text
                }

                DText {
                    Layout.topMargin: 2
                    Layout.fillWidth: true
                    visible: root.hasFocus && !root.next.ongoing
                    text: Translation.tr("Automatic pomodoro at %1").arg(DashboardFormat.time(root.empty ? null : root.event.startDate))
                    size: DashboardStyle.metaSize
                    color: root.fg
                    opacity: 0.8
                }

                M3EWavyProgressBar {
                    Layout.topMargin: 8
                    Layout.fillWidth: true
                    implicitHeight: 10
                    visible: root.next.ongoing
                    running: root.host.ticking
                    value: root.empty ? 0 : Math.max(0, Math.min(1, (root.dash.now.getTime() - root.event.startDate.getTime())
                        / Math.max(1, root.event.endDate.getTime() - root.event.startDate.getTime())))
                    indicatorColor: DashboardStyle.onpc
                    trackColor: DashboardStyle.tint(DashboardStyle.onpc, 22)
                }
            }
        }

        // 3 · meta + title
        ColumnLayout {
            Layout.topMargin: root.empty ? 18 : 14
            Layout.fillWidth: true
            spacing: 0

            DText {
                Layout.fillWidth: true
                text: root.empty ? Translation.tr("Nothing scheduled today") : root.dash.eventMeta(root.event)
                size: 14
                weight: DashboardStyle.weightMedium
                color: root.empty ? DashboardStyle.sub : root.fg
                opacity: root.empty ? 1 : 0.8
            }

            DText {
                Layout.fillWidth: true
                text: root.empty ? Translation.tr("Free day") : root.dash.eventTitle(root.event)
                size: 52
                lineHeightPx: 56
                weight: DashboardStyle.weightBold
                tracking: -1.2
                color: root.fg
                maximumLineCount: 1
                Accessible.role: Accessible.Heading
            }

            DText {
                Layout.topMargin: 8
                Layout.fillWidth: true
                visible: root.empty
                text: Translation.tr("When there is an event, it shows up here with the time until it starts, what is linked to it and a shortcut to focus.")
                size: 14
                lineHeightPx: 20
                color: DashboardStyle.sub
                wrapMode: Text.Wrap
                elide: Text.ElideNone
            }
        }

        // 4 · linked
        ColumnLayout {
            Layout.topMargin: 12
            Layout.fillWidth: true
            visible: root.chipRefs.length > 0 && !root.band
            spacing: 8

            DText {
                text: Translation.tr("LINKED")
                size: DashboardStyle.smallSize
                weight: DashboardStyle.weightBold
                tracking: 0.2
                color: root.fg
                opacity: 0.8
            }

            Flow {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: root.chipRefs.slice(0, 4)

                    LinkChip {
                        required property var modelData
                        link: modelData
                        variant: "tinted"
                        maxLabelWidth: 240
                        onRemoveRequested: StudyService.unlink({ type: "event", id: StudyService.eventIdOf(root.event) }, modelData)
                    }
                }

                Pill {
                    visible: root.chipRefs.length > 4
                    label: "+" + (root.chipRefs.length - 4)
                    bg: DashboardStyle.tint(DashboardStyle.onpc, 16)
                    fg: DashboardStyle.onpc
                    interactive: true
                    onClicked: root.openEvent()
                }
            }
        }

        // 5 · later today
        ColumnLayout {
            Layout.topMargin: 16
            Layout.fillWidth: true
            visible: !root.empty && root.next.later.length > 0 && !root.band
            spacing: 8

            DText {
                text: Translation.tr("LATER TODAY")
                size: DashboardStyle.smallSize
                weight: DashboardStyle.weightBold
                tracking: 0.2
                color: root.fg
                opacity: 0.8
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: DashboardStyle.groupGap

                Repeater {
                    model: root.empty ? [] : root.next.later

                    RippleButton {
                        id: laterRow
                        required property var modelData
                        required property int index
                        readonly property int count: root.next.later.length

                        Layout.fillWidth: true
                        implicitHeight: 52
                        topLeftRadius: laterRow.index === 0 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner
                        topRightRadius: laterRow.topLeftRadius
                        bottomLeftRadius: laterRow.index === laterRow.count - 1 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner
                        bottomRightRadius: laterRow.bottomLeftRadius
                        colBackground: DashboardStyle.tint(DashboardStyle.onpc, 12)
                        colBackgroundHover: DashboardStyle.tint(DashboardStyle.onpc, 18)
                        colRipple: DashboardStyle.tint(DashboardStyle.onpc, 24)
                        Accessible.name: DashboardFormat.time(laterRow.modelData.startDate) + " " + root.dash.eventTitle(laterRow.modelData)
                        onClicked: root.host.calendarRequested("openEvent", { event: laterRow.modelData })

                        contentItem: RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 12

                            DText {
                                Layout.preferredWidth: 48
                                text: DashboardFormat.time(laterRow.modelData.startDate)
                                size: 16
                                weight: DashboardStyle.weightBold
                                color: DashboardStyle.onpc
                                elide: Text.ElideNone
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                DText {
                                    Layout.fillWidth: true
                                    text: root.dash.eventTitle(laterRow.modelData)
                                    size: DashboardStyle.bodySize
                                    weight: DashboardStyle.weightSemi
                                    color: DashboardStyle.onpc
                                }

                                DText {
                                    Layout.fillWidth: true
                                    readonly property string meta: root.dash.laterMeta(laterRow.modelData)
                                    visible: meta.length > 0
                                    text: meta
                                    size: DashboardStyle.smallSize
                                    color: DashboardStyle.onpc
                                    opacity: 0.8
                                }
                            }

                            MaterialSymbol {
                                text: root.dash.eventIcon(laterRow.modelData)
                                iconSize: 20
                                color: DashboardStyle.onpc
                            }
                        }
                    }
                }
            }
        }

        Item {
            Layout.fillHeight: true
            Layout.minimumHeight: 12
        }

        // 6 · footer
        GridLayout {
            Layout.fillWidth: true
            columns: root.empty ? 1 : 2
            rowSpacing: 8
            columnSpacing: 8

            DButton {
                Layout.fillWidth: true
                implicitHeight: 52
                variant: root.empty ? "filled" : "custom"
                bg: DashboardStyle.onpc
                fg: DashboardStyle.pc
                symbol: root.empty ? "add" : "timer"
                iconFill: 1
                fontSize: 16
                label: root.empty ? Translation.tr("Create event") : (root.host.pendingFocus === root.dash.eventTitle(root.event) ? Translation.tr("Replace current focus?") : Translation.tr("Start focus"))
                onClicked: root.empty ? root.host.calendarRequested("createEvent", { date: root.dash.now }) : root.startFocus()
            }

            DButton {
                Layout.fillWidth: root.empty
                implicitHeight: 52
                variant: root.empty ? "tonal" : "custom"
                bg: DashboardStyle.tint(DashboardStyle.onpc, 18)
                fg: DashboardStyle.onpc
                symbol: root.empty ? "download" : "open_in_new"
                fontSize: 16
                label: root.empty ? Translation.tr("Import calendar (.ics, Google)") : Translation.tr("Open event")
                onClicked: root.empty ? root.host.calendarRequested("openSettings", {}) : root.openEvent()
            }
        }
    }
}
