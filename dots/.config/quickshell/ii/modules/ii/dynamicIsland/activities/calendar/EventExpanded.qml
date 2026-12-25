pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * The next event: how long until it starts, what it is, and the way into it. The timer
 * card's own arrangement, since it is the same question: join on one side of the time,
 * out of the way on the other, and what is left of the wait round the rim.
 */
Item {
    id: card
    anchors.fill: parent

    /** Example data from the Settings preview (IslandPreviewStage); null on the island. */
    property var sample: null

    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedHeight: 216
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    implicitHeight: card.preferredExpandedHeight
    property rect hostFrame: Qt.rect(0, 0, card.width, card.height)
    property real hostRadius: Appearance.rounding.large
    property bool cardExpanded: true
    /** The marker lands as the way in. */
    readonly property var heroItems: [mainButton]

    readonly property var live: card.sample ? card.sample.event : CalendarNotifier.soon
    /** Kept through the fold, when the event has already gone. */
    property var event: null
    onLiveChanged: if (card.live) card.event = card.live
    readonly property string meetingUrl: card.sample ? card.sample.meetingUrl : CalendarNotifier.soonMeetingUrl
    readonly property var next: Array.from((card.sample ? card.sample.next : CalendarNotifier.soonNext) ?? [])

    property double now: Date.now()
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: card.cardExpanded && card.event !== null
        onTriggered: card.now = Date.now()
    }
    readonly property int secondsLeft: card.event ? Math.ceil((card.event.startDate.getTime() - card.now) / 1000) : 0
    readonly property bool started: card.event !== null && card.secondsLeft <= 0
    readonly property bool ending: !card.started && card.secondsLeft <= 60
    readonly property string place: {
        const text = String(card.event?.location ?? "").trim();
        return /^https?:\/\//.test(text) ? "" : text;
    }

    function clockText(seconds) {
        const s = Math.abs(seconds);
        return String(Math.floor(s / 60)).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0");
    }
    function shorten(text, most) {
        const line = String(text ?? "").replace(/\s+/g, " ").trim();
        return line.length > most ? line.slice(0, most - 1).trim() + "…" : line;
    }
    function openCalendar(event) {
        GlobalStates.openTimetableAt(Qt.formatDate(event.startDate, "yyyy-MM-dd"));
    }
    function primary() {
        if (card.meetingUrl === "") {
            card.openCalendar(card.event);
            return;
        }
        Qt.openUrlExternally(card.meetingUrl);
        CalendarNotifier.hideSoon();
    }

    LiveRim {
        x: card.hostFrame.x
        y: card.hostFrame.y
        width: card.hostFrame.width
        height: card.hostFrame.height
        radius: card.hostRadius
        progress: card.started ? 0 : Math.min(1, card.secondsLeft / (60 * CalendarNotifier.soonLeadMinutes))
        glow: card.started ? 0 : 1
    }

    NeuralButton {
        id: mainButton
        x: 26
        y: 30
        width: 76
        height: 76
        minimumWidth: 0
        horizontalPadding: 0
        iconSize: 34
        buttonRadius: card.meetingUrl !== "" ? Appearance.rounding.large : height / 2
        tone: card.meetingUrl !== "" ? NeuralButton.Tone.Primary : NeuralButton.Tone.Tonal
        materialIcon: card.meetingUrl !== "" ? "videocam" : "calendar_month"
        enabled: card.event !== null
        Accessible.name: card.meetingUrl !== "" ? Translation.tr("Join") : Translation.tr("Open calendar")
        onClicked: card.primary()
        StyledToolTip {
            text: mainButton.Accessible.name
        }
    }
    NeuralButton {
        id: dismissButton
        x: card.width - 26 - width
        y: 30
        width: 76
        height: 76
        minimumWidth: 0
        horizontalPadding: 0
        lightIndex: 3
        iconSize: 34
        buttonRadius: height / 2
        materialIcon: "close"
        Accessible.name: Translation.tr("Dismiss")
        onClicked: CalendarNotifier.hideSoon()
        StyledToolTip {
            text: dismissButton.Accessible.name
        }
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 25
        spacing: 5
        MaterialSymbol {
            anchors.verticalCenter: parent.verticalCenter
            text: "schedule"
            fill: 1
            iconSize: 17
            color: Appearance.colors.colSubtext
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: !card.event ? "" : card.event.endDate && card.event.endDate > card.event.startDate
                ? Qt.formatTime(card.event.startDate, "HH:mm") + " – " + Qt.formatTime(card.event.endDate, "HH:mm")
                : Qt.formatTime(card.event.startDate, "HH:mm")
            font.pixelSize: Appearance.font.pixelSize.normal
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 620 })
            font.features: ({ "tnum": 1 })
            color: Appearance.colors.colSubtext
        }
    }
    LiveTime {
        value: card.clockText(card.secondsLeft)
        countsDown: !card.started
        color: card.started || card.ending ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
        target: ({ x: 112, width: card.width - 224, middle: 71, align: 0 })
    }
    StyledText {
        id: title
        x: 26
        y: 116
        width: card.width - 52
        horizontalAlignment: Text.AlignHCenter
        text: String(card.event?.content ?? "")
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.family: Appearance.font.family.title
        font.pixelSize: Appearance.font.pixelSize.huge
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 700, wdth: 104 })
        color: Appearance.colors.colOnLayer0
        readonly property bool hovered: titleHover.hovered
        StyledToolTip {
            text: title.text
            extraVisibleCondition: title.truncated
        }
        HoverHandler {
            id: titleHover
        }
    }

    Item {
        x: 24
        y: 156
        width: card.width - 48
        height: 36
        clip: true
        Row {
            id: chips
            spacing: 6
            // What there is to do comes before what there is to know.
            TrayChip {
                symbol: "snooze"
                label: Translation.tr("%1 min").arg(CalendarNotifier.shortSnoozeMinutes)
                Accessible.name: Translation.tr("Remind me again in %1 min").arg(CalendarNotifier.shortSnoozeMinutes)
                onClicked: CalendarNotifier.hideSoon(CalendarNotifier.shortSnoozeMinutes)
                StyledToolTip {
                    text: parent.Accessible.name
                }
            }
            TrayChip {
                visible: card.place !== ""
                symbol: "location_on"
                label: card.shorten(card.place, 26)
                onClicked: Qt.openUrlExternally("https://www.google.com/maps/search/" + encodeURIComponent(card.place))
                StyledToolTip {
                    text: card.place
                }
            }
            Repeater {
                // The row has room for where it is or for what follows it.
                model: card.place !== "" ? [] : card.next.slice(0, 1)
                delegate: TrayChip {
                    id: nextChip
                    required property var modelData
                    counting: true
                    label: Qt.formatTime(nextChip.modelData.startDate, "HH:mm") + "  " + card.shorten(nextChip.modelData.content, 22)
                    onClicked: card.openCalendar(nextChip.modelData)
                    StyledToolTip {
                        text: String(nextChip.modelData.content ?? "")
                    }
                }
            }
        }
    }
}
