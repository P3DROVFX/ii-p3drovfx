pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.timer
import qs.modules.ii.dynamicIsland.core
import qs.modules.ii.dynamicIsland.activities.parts
import qs.modules.ii.background.overview

/**
 * Everything that counts, on one card: a timer, the stopwatch, a focus session, the next
 * alarm - and a dial to start one.
 *
 * It is one set of parts, not four layouts. The clock, the two buttons and the rim are the
 * same items on every page and travel between their places, so starting a timer turns the
 * dial's Start button into the pause button, and the time beside it into the countdown.
 *
 *   counting    pause and cancel either side of the time, what is left round the rim
 *   stopwatch   the time over its laps, two wide buttons beside them
 *   setup       the dial (minutes round the rim), or straight to a stopwatch
 */
Item {
    id: card
    anchors.fill: parent

    // ── What the host is asked for, and what it says back ────────────────────
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedHeight: card.page !== "setup" ? 188 : (card.dialing ? 236 : 154)
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    implicitHeight: card.preferredExpandedHeight
    /** The live shape in this card's coordinates; the card itself where nobody says. */
    property rect hostFrame: Qt.rect(0, 0, card.width, card.height)
    property real hostRadius: Appearance.rounding.large
    /** Turning the dial past the card's edge is not leaving it. */
    readonly property bool holdsOpen: dial.turning
    property bool cardExpanded: true
    onCardExpandedChanged: IslandPolicy.timerCardOpen = card.cardExpanded
    Component.onCompleted: {
        IslandPolicy.timerCardOpen = card.cardExpanded;
        // What the sidebar's dials were left at: one draft, wherever it is set.
        card.draftMinutes = Math.max(1, Math.min(dial.to, Math.round(TimerService.draftCountdownSeconds() / 60) || 15));
        Qt.callLater(() => card.settled = true);
    }
    Component.onDestruction: {
        IslandPolicy.timerCardOpen = false;
        IslandPolicy.timerCardAdding = false;
    }
    Binding {
        target: IslandPolicy
        property: "timerCardAdding"
        value: card.adding && card.cardExpanded
        restoreMode: Binding.RestoreNone
    }
    property bool settled: false
    readonly property bool moves: card.settled && !Appearance.reducedMotion

    /** The marker lands as the pause button, and the pill's time as this one, where both count the same thing. */
    readonly property var heroItems: card.page === "setup" || card.page !== state.leadKind ? []
        // Its button stands on the far side of the time, which the marker would fly across.
        : card.page === "stopwatch" ? [null, clock] : [mainButton, clock]

    // ── What is on show ──────────────────────────────────────────────────────
    TimerBarState {
        id: state
    }
    /** Picked by hand, while it lasts; otherwise whatever leads. */
    property string chosen: ""
    property string chosenCountdown: ""
    property bool adding: false
    property string draftKind: "countdown"

    function has(kind) {
        return kind === "countdown" ? state.hasCountdown
            : kind === "stopwatch" ? state.hasStopwatch
            : kind === "pomodoro" ? state.hasPomodoro
            : kind === "alarm" ? state.hasUpcomingAlarm : false;
    }
    readonly property bool anything: state.leadKind !== "idle"
    readonly property string page: card.adding || !card.anything ? "setup"
        : card.has(card.chosen) ? card.chosen : state.leadKind
    readonly property bool dialing: card.draftKind !== "stopwatch"
    readonly property var countdown: state.activeCountdowns.find(entry => entry.id === card.chosenCountdown)
        ?? state.primaryCountdown
    readonly property bool counting: card.page === "countdown" || card.page === "pomodoro" || card.page === "alarm"

    readonly property bool running: card.page === "countdown" ? !(card.countdown?.paused ?? false)
        : card.page === "pomodoro" ? state.pomodoroRunning
        : card.page === "stopwatch" ? state.stopwatchRunning : true
    readonly property int secondsLeft: {
        state.countdownTick;
        return card.page === "countdown" ? (card.countdown ? TimerService.countdownSecondsLeft(card.countdown) : 0)
            : card.page === "pomodoro" ? TimerService.pomodoroSecondsLeft : -1;
    }
    readonly property int endsIn: card.secondsLeft >= 0 && card.running ? card.secondsLeft : 999
    /** The last seconds: the rim and the digits say so. */
    readonly property bool ending: card.endsIn <= 10
    onSecondsLeftChanged: if (card.ending && card.settled) clock.pulse()

    property int draftMinutes: 15
    property int draftFocus: Math.max(1, Math.round(TimerService.focusTime / 60))
    readonly property int dialed: card.draftKind === "pomodoro" ? card.draftFocus : card.draftMinutes
    Connections {
        target: card
        function onDraftKindChanged() {
            dial.show(card.dialed);
        }
        function onAddingChanged() {
            dial.show(card.dialed);
        }
    }
    readonly property string clockText: {
        if (card.page === "alarm")
            return state.upcomingAlarmText;
        if (card.page === "countdown")
            return state.formatCountdown(card.secondsLeft, Number(card.countdown?.durationSeconds ?? 0));
        if (card.page === "pomodoro")
            return state.pomodoroText;
        if (card.page === "stopwatch")
            return card.stopwatchClock(TimerService.stopwatchTime);
        if (!card.dialing)
            return "00:00";
        return TimerService.formatCountdownDuration(card.dialed * 60);
    }
    function stopwatchClock(centis) {
        return TimerService.formatCountdownDuration(Math.floor(centis / 100));
    }
    function hundredths(centis) {
        return "." + String(Math.floor(centis) % 100).padStart(2, "0");
    }
    function clockTimeIn(seconds) {
        return Qt.formatTime(new Date(Date.now() + seconds * 1000), "HH:mm");
    }

    // ── What the hand does ───────────────────────────────────────────────────
    function open(kind, id) {
        card.chosen = kind;
        card.chosenCountdown = id ?? "";
        card.adding = false;
    }
    function pickDraft(kind) {
        if (kind !== "countdown" && card.has(kind))
            card.open(kind);
        else
            card.draftKind = kind;
    }
    function start() {
        if (card.draftKind === "stopwatch") {
            TimerService.toggleStopwatch();
            card.open("stopwatch");
        } else if (card.draftKind === "pomodoro") {
            const minutes = card.draftFocus;
            TimerService.setPomodoroTime(0, minutes);
            TimerService.togglePomodoro();
            card.open("pomodoro");
        } else {
            const minutes = card.draftMinutes;
            const draft = Persistent.states.timer.countdownDraft;
            draft.hours = Math.floor(minutes / 60);
            draft.minutes = minutes % 60;
            draft.seconds = 0;
            const made = TimerService.addCountdownSeconds(minutes * 60);
            card.open("countdown", made.id);
        }
        rim.flash();
    }
    function primary() {
        if (card.page === "setup")
            card.start();
        else if (card.page === "alarm")
            GlobalStates.openClockApp("alarms");
        else if (card.page === "countdown")
            TimerService.toggleCountdown(card.countdown.id);
        else if (card.page === "pomodoro")
            TimerService.togglePomodoro();
        else
            TimerService.toggleStopwatch();
        if (card.page !== "setup")
            rim.flash();
    }
    function secondary() {
        if (card.page === "alarm") {
            const next = AlarmService.nextAlarm(new Date());
            if (next)
                AlarmService.skipNext(next.index);
        } else if (card.page === "countdown") {
            TimerService.removeCountdown(card.countdown.id);
        } else if (card.page === "pomodoro") {
            TimerService.resetPomodoro();
        } else if (card.page === "stopwatch") {
            if (state.stopwatchRunning)
                TimerService.stopwatchRecordLap();
            else
                TimerService.stopwatchReset();
            clock.pulse();
        }
    }
    /** Add or take time, by the chips or the wheel; never below what is left of a minute. */
    function nudge(seconds) {
        const timer = card.countdown;
        if (card.page !== "countdown" || !timer)
            return;
        if (seconds > 0)
            TimerService.extendCountdown(timer.id, seconds);
        else if (card.secondsLeft > -seconds)
            TimerService.updateCountdown(timer.id, timer.paused ? { remaining: Number(timer.remaining) + seconds * 1000 }
                : { endsAt: Number(timer.endsAt) + seconds * 1000 });
        else
            return;
        clock.pulse();
    }

    // ── The rim ──────────────────────────────────────────────────────────────
    LiveRim {
        id: rim
        x: card.hostFrame.x
        y: card.hostFrame.y
        width: card.hostFrame.width
        height: card.hostFrame.height
        radius: card.hostRadius
        live: card.page === "stopwatch"
        // What is left, as on the bubble's own rim. The stopwatch goes round once a minute,
        // and the dial fills it as a clock face would: an hour is the whole way.
        progress: card.page === "countdown" ? card.secondsLeft / Math.max(1, Number(card.countdown?.durationSeconds ?? 1))
            : card.page === "pomodoro" ? card.secondsLeft / Math.max(1, TimerService.pomodoroLapDuration)
            : card.page === "stopwatch" ? (TimerService.stopwatchTime % 6000) / 6000
            : card.page === "alarm" ? 1 - state.upcomingAlarmMinutes / Math.max(1, AlarmService.upcomingMinutes)
            : card.dialing ? Math.min(1, card.dialed / 60) : 0
        rimColor: card.ending ? Appearance.m3colors.m3error : Appearance.colors.colPrimary
        glow: card.running ? 1 : 0
        opacity: card.running ? 1 : 0.6
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(rim)
        }
    }

    // ── The clock ────────────────────────────────────────────────────────────
    LiveTime {
        id: clock
        value: card.clockText
        tail: card.page === "stopwatch" ? card.hundredths(TimerService.stopwatchTime) : ""
        countsDown: card.page === "countdown" || card.page === "pomodoro"
        color: card.ending ? Appearance.m3colors.m3error
            : card.page === "setup" ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
        opacity: card.running ? 1 : 0.62
        target: card.page === "setup" ? { x: 204, width: card.width - 204 - 26, middle: card.actionY + 26, align: 1 }
            : card.page === "stopwatch" ? { x: 24, width: 214, middle: 78, align: -1 }
            : { x: 110, width: card.width - 220, middle: 75, align: 0 }
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(clock)
        }

        // The time answers too: a click holds it, and the wheel gives or takes a minute.
        MouseArea {
            anchors.fill: parent
            enabled: card.page !== "setup" && card.page !== "alarm"
            cursorShape: Qt.PointingHandCursor
            property int pending: 0
            onClicked: card.primary()
            onWheel: wheel => {
                pending += wheel.angleDelta.y;
                const notches = Math.trunc(pending / 120);
                pending -= notches * 120;
                if (notches !== 0)
                    card.nudge(notches * 60);
            }
        }
    }

    // ── Above and below it ───────────────────────────────────────────────────
    readonly property string captionIcon: !card.running ? "pause"
        : card.page === "alarm" ? (state.upcomingAlarm?.phone ? "phone_android" : "alarm") : "notifications"
    readonly property string captionText: card.page === "alarm" ? Translation.tr("in %1 min").arg(state.upcomingAlarmMinutes)
        : !card.running ? Translation.tr("Paused") : card.secondsLeft >= 0 ? card.clockTimeIn(card.secondsLeft) : ""
    readonly property string labelText: {
        if (card.page === "alarm")
            return state.upcomingAlarm?.label ?? "";
        if (card.page === "countdown")
            return String(card.countdown?.label ?? "") || Translation.tr("Timer");
        if (card.page !== "pomodoro")
            return "";
        const cycles = TimerService.focusSessionActive ? TimerService.focusSession.cycles : TimerService.cyclesBeforeLongBreak;
        return (TimerService.pomodoroLongBreak ? Translation.tr("Long break")
            : TimerService.pomodoroBreak ? Translation.tr("Break") : Translation.tr("Focus"))
            + " (" + (TimerService.pomodoroCycle + 1) + "/" + cycles + ")";
    }

    Item {
        id: words
        x: 104
        width: card.width - 208
        height: card.height
        opacity: card.counting ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(words)
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 27
            spacing: 5
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: card.captionIcon
                fill: 1
                iconSize: 17
                color: Appearance.colors.colSubtext
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: card.captionText
                font.pixelSize: Appearance.font.pixelSize.normal
                font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 620 })
                font.features: ({ "tnum": 1 })
                color: Appearance.colors.colSubtext
            }
        }
        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, parent.width)
            y: 101
            text: card.labelText
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.normal
            color: Appearance.colors.colSubtext
        }
    }
    StyledText {
        id: stopwatchTitle
        x: 26
        y: 24
        text: state.stopwatchRunning || card.page !== "stopwatch" ? Translation.tr("Stopwatch") : Translation.tr("Paused")
        font.pixelSize: Appearance.font.pixelSize.large
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 620 })
        color: Appearance.colors.colSubtext
        opacity: card.page === "stopwatch" ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(stopwatchTitle)
        }
    }

    // ── Setup: what to start, and for how long ───────────────────────────────
    readonly property real actionY: card.dialing ? 160 : 78
    Item {
        id: setup
        width: card.width
        height: card.height
        opacity: card.page === "setup" ? 1 : 0
        visible: opacity > 0
        enabled: card.page === "setup"
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(setup)
        }

        Row {
            x: 24
            y: 22
            spacing: 6
            Repeater {
                model: [
                    { kind: "countdown", icon: "hourglass_top", label: Translation.tr("Timer") },
                    { kind: "stopwatch", icon: "timer", label: Translation.tr("Stopwatch") },
                    { kind: "pomodoro", icon: "search_activity", label: Translation.tr("Focus") }
                ]
                TrayChip {
                    id: tab
                    required property var modelData
                    toggled: card.draftKind === tab.modelData.kind
                    symbol: tab.modelData.icon
                    label: tab.toggled ? tab.modelData.label : ""
                    implicitHeight: 38
                    implicitWidth: Math.max(52, contentRowWidth + 30)
                    Accessible.name: tab.modelData.label
                    onClicked: card.pickDraft(tab.modelData.kind)
                    StyledToolTip {
                        text: tab.modelData.label
                        extraVisibleCondition: !tab.toggled
                    }
                }
            }
        }
        TrayChip {
            anchors.right: parent.right
            anchors.rightMargin: 24
            y: 22
            implicitHeight: 38
            symbol: "close"
            visible: card.anything
            Accessible.name: Translation.tr("Back")
            onClicked: card.adding = false
        }
        MinuteDial {
            id: dial
            x: 22
            y: 68
            width: parent.width - 44
            value: card.dialed
            opacity: card.dialing ? 1 : 0
            visible: opacity > 0
            enabled: card.dialing
            color: Appearance.colors.colPrimary
            onTurned: minutes => {
                if (card.draftKind === "pomodoro")
                    card.draftFocus = minutes;
                else
                    card.draftMinutes = minutes;
            }
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(dial)
            }
        }
    }

    // ── The two buttons ──────────────────────────────────────────────────────
    component TravelButton: NeuralButton {
        id: button
        property rect place
        x: button.place.x
        y: button.place.y
        width: button.place.width
        height: button.place.height
        minimumWidth: 0
        horizontalPadding: 0
        textSize: Appearance.font.pixelSize.large
        textWidth: card.page === "setup" ? 145 : 112
        iconSize: button.mainText === "" ? 34 : 24
        Behavior on x {
            enabled: card.moves
            animation: Appearance.animation.elementMove.numberAnimation.createObject(button)
        }
        Behavior on y {
            enabled: card.moves
            animation: Appearance.animation.elementMove.numberAnimation.createObject(button)
        }
        Behavior on width {
            enabled: card.moves
            animation: Appearance.animation.elementMove.numberAnimation.createObject(button)
        }
        Behavior on height {
            enabled: card.moves
            animation: Appearance.animation.elementMove.numberAnimation.createObject(button)
        }
    }

    TravelButton {
        id: mainButton
        lightIndex: 0
        tone: card.page === "setup" || !card.running ? NeuralButton.Tone.Primary : NeuralButton.Tone.Tonal
        place: card.page === "setup" ? Qt.rect(24, card.actionY, 168, 52)
            : card.page === "stopwatch" ? Qt.rect(card.width - 24 - 126, 24, 126, 64)
            : Qt.rect(26, 34, 76, 76)
        // Round while it runs, squarer on hold: the state is in the shape as well.
        buttonRadius: card.counting ? (card.running ? height / 2 : Appearance.rounding.large) : Math.min(height / 2, Appearance.rounding.large)
        materialIcon: card.page === "setup" ? "play_arrow" : card.page === "alarm" ? "open_in_new"
            : card.running ? "pause" : "play_arrow"
        mainText: card.page === "setup" ? Translation.tr("Start")
            : card.page === "stopwatch" ? (card.running ? Translation.tr("Pause") : Translation.tr("Resume")) : ""
        Accessible.name: card.page === "alarm" ? Translation.tr("Open clock")
            : card.page === "setup" ? Translation.tr("Start") : card.running ? Translation.tr("Pause") : Translation.tr("Resume")
        onClicked: card.primary()
        StyledToolTip {
            text: mainButton.Accessible.name
            extraVisibleCondition: mainButton.mainText === ""
        }
    }
    TravelButton {
        id: sideButton
        lightIndex: 3
        readonly property bool lapping: card.page === "stopwatch" && state.stopwatchRunning
        tone: sideButton.lapping || card.page === "alarm" ? NeuralButton.Tone.Tonal : NeuralButton.Tone.Danger
        place: card.page === "setup" ? Qt.rect(card.width / 2 + 60, 60, 60, 60)
            : card.page === "stopwatch" ? Qt.rect(card.width - 24 - 126, 100, 126, 64)
            : Qt.rect(card.width - 26 - 76, 34, 76, 76)
        buttonRadius: card.counting ? height / 2 : Math.min(height / 2, Appearance.rounding.large)
        enabled: card.page !== "setup" && !(card.page === "alarm" && (state.upcomingAlarm?.phone ?? false))
        visible: presence > 0.01
        property real presence: card.page === "setup" ? 0 : 1
        Behavior on presence {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(sideButton)
        }
        opacity: sideButton.presence * (sideButton.enabled || card.page === "setup" ? 1 : 0.4)
        opacityBehaviorEnabled: false
        visualScale: 0.6 + 0.4 * sideButton.presence
        materialIcon: card.page === "alarm" ? "event_busy" : card.page !== "stopwatch" ? "close"
            : sideButton.lapping ? "flag" : "restart_alt"
        mainText: card.page !== "stopwatch" ? "" : sideButton.lapping ? Translation.tr("Lap") : Translation.tr("Reset")
        Accessible.name: card.page === "alarm" ? Translation.tr("Skip") : card.page === "countdown" ? Translation.tr("Cancel timer")
            : sideButton.lapping ? Translation.tr("Lap") : Translation.tr("Reset")
        onClicked: card.secondary()
        StyledToolTip {
            text: sideButton.Accessible.name
            extraVisibleCondition: sideButton.mainText === ""
        }
    }

    // ── The foot: quick changes, laps, and whatever else is counting ─────────
    readonly property var trayKeys: {
        const keys = [];
        const laps = Array.from(TimerService.stopwatchLaps ?? []);
        if (card.page === "countdown")
            keys.push("add:60", "add:300");
        else if (card.page === "pomodoro")
            keys.push("skip:");
        else if (card.page === "stopwatch")
            for (let i = laps.length; i > 0; i--)
                keys.push("lap:" + i);
        if (card.page === "setup")
            return keys;
        for (const entry of state.activeCountdowns)
            if (card.page !== "countdown" || entry.id !== card.countdown?.id)
                keys.push("countdown:" + entry.id);
        for (const kind of ["stopwatch", "pomodoro", "alarm"])
            if (kind !== card.page && card.has(kind))
                keys.push(kind + ":");
        return keys;
    }

    Item {
        id: tray
        readonly property real room: card.page === "stopwatch" ? 214 : card.width - 48
        x: 24
        y: 128
        width: tray.room
        height: 36
        opacity: card.page === "setup" ? 0 : 1
        visible: opacity > 0
        enabled: card.page !== "setup"
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(tray)
        }

        ListView {
            id: chips
            width: tray.width - 36 - 8
            height: 36
            orientation: ListView.Horizontal
            spacing: 6
            clip: true
            boundsBehavior: Flickable.DragOverBounds
            // More than fits runs out into the edge instead of being cut by it.
            layer.enabled: chips.contentWidth > chips.width
            layer.effect: EdgeFadeMask {
                verticalAxis: false
                startClear: chips.atXBeginning ? -0.01 : 0
                startSolid: chips.atXBeginning ? 0 : 28 / chips.width
                endSolid: chips.atXEnd ? 1 : 1 - 28 / chips.width
                endClear: chips.atXEnd ? 1.01 : 1
            }
            model: ScriptModel {
                values: card.trayKeys
            }
            add: Transition {
                NumberAnimation { property: "scale"; from: 0.5; to: 1; duration: Appearance.animation.elementMoveEnter.duration; easing.type: Easing.OutBack }
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Appearance.animation.elementMoveFast.duration }
            }
            remove: Transition {
                NumberAnimation { property: "opacity"; to: 0; duration: Appearance.animation.elementMoveSnap.duration }
            }
            displaced: Transition {
                NumberAnimation { property: "x"; duration: Appearance.animation.elementMoveFast.duration; easing.type: Easing.OutCubic }
                NumberAnimation { properties: "scale,opacity"; to: 1; duration: Appearance.animation.elementMoveFast.duration }
            }
            onCountChanged: chips.positionViewAtBeginning()

            delegate: TrayChip {
                id: chip
                required property string modelData
                readonly property string kind: chip.modelData.slice(0, chip.modelData.indexOf(":"))
                readonly property string ref: chip.modelData.slice(chip.modelData.indexOf(":") + 1)
                readonly property var entry: chip.kind === "countdown"
                    ? (state.activeCountdowns.find(other => other.id === chip.ref) ?? null) : null
                height: 36
                counting: true
                symbol: chip.kind === "add" ? "" : chip.kind === "skip" ? "skip_next" : chip.kind === "lap" ? "flag"
                    : chip.kind === "countdown" ? "hourglass_top" : chip.kind === "stopwatch" ? "timer"
                    : chip.kind === "pomodoro" ? "search_activity" : "alarm"
                label: {
                    state.countdownTick;
                    if (chip.kind === "add")
                        return "+" + Translation.tr("%1 min").arg(Number(chip.ref) / 60);
                    if (chip.kind === "skip")
                        return TimerService.pomodoroBreak ? Translation.tr("Skip break") : Translation.tr("Skip to break");
                    if (chip.kind === "lap") {
                        const laps = Array.from(TimerService.stopwatchLaps ?? []);
                        const at = Number(chip.ref);
                        const split = Number(laps[at - 1] ?? 0) - Number(laps[at - 2] ?? 0);
                        return card.stopwatchClock(split) + card.hundredths(split);
                    }
                    if (chip.kind === "countdown")
                        return chip.entry ? state.formatCountdown(TimerService.countdownSecondsLeft(chip.entry), Number(chip.entry.durationSeconds)) : "";
                    if (chip.kind === "stopwatch")
                        return card.stopwatchClock(TimerService.stopwatchTime);
                    return chip.kind === "pomodoro" ? state.pomodoroText : state.upcomingAlarmText;
                }
                onClicked: {
                    if (chip.kind === "add")
                        card.nudge(Number(chip.ref));
                    else if (chip.kind === "skip")
                        TimerService.skipPomodoroPhase();
                    else if (chip.kind !== "lap")
                        card.open(chip.kind, chip.ref);
                }
                StyledToolTip {
                    text: chip.kind === "lap" ? Translation.tr("Lap %1").arg(chip.ref)
                        : chip.kind === "countdown" ? String(chip.entry?.label ?? "") : ""
                    extraVisibleCondition: chip.kind === "lap" || chip.kind === "countdown"
                }
            }
        }
        TrayChip {
            anchors.right: parent.right
            width: 36
            height: 36
            symbol: "add"
            Accessible.name: Translation.tr("New timer")
            onClicked: {
                card.draftKind = "countdown";
                card.adding = true;
            }
            StyledToolTip {
                text: Translation.tr("New timer")
            }
        }
    }
}
