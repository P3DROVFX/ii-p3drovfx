pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

// Material 3 Expressive face for the dashboard tools hosted as quick toggles
// (calendar, tasks, reminders, notes, stopwatch, countdown, pomodoro), used when
// `quickToggles.expressive` is on. Deliberately minimal — one badge, one reading,
// an optional list — so the same face lays itself out on 1x2, 2x2, 2x4 and 4x2:
//
//   tall/square  badge + name, the reading, the list under it while rows fit
//   wide (4x2)   badge + name and the reading on the left, the list on the right
//
// Shape is state: the badge is a circle while the tool is idle and morphs into the
// tool's own shape when it has something going on; the play button goes circle ->
// rounded square while it runs. The host feeds the data; the face only draws it.
Item {
    id: root
    required property var tile
    // calendar | tasks | reminders | notes | stopwatch | countdown | pomodoro
    required property string kind
    // Opens the complete tool (the host knows where it lives).
    property var openTool: null

    readonly property bool isCalendar: kind === "calendar"
    readonly property bool isTasks: kind === "tasks"
    readonly property bool isReminders: kind === "reminders"
    readonly property bool isNotes: kind === "notes"
    readonly property bool isStopwatch: kind === "stopwatch"
    readonly property bool isCountdown: kind === "countdown"
    readonly property bool isPomodoro: kind === "pomodoro"

    // ------------------------------------------------------------------- data

    function formatDuration(totalSeconds) {
        return TimerService.formatCountdownDuration(totalSeconds);
    }

    readonly property var todayEvents: root.isCalendar ? Array.from(CalendarService.eventsForDay(DateTime.clock.date) ?? []) : []
    readonly property var openTasks: root.isTasks ? Array.from(Todo.list ?? []).filter(task => task && task.done !== true) : []
    readonly property var openReminders: {
        if (!root.isReminders)
            return [];
        const list = Array.from(RemindersService.liveReminders ?? []).filter(reminder => !reminder.completed);
        const due = reminder => RemindersService.dueAt(reminder)?.getTime() ?? Number.MAX_SAFE_INTEGER;
        return list.sort((a, b) => due(a) - due(b));
    }
    readonly property var recentNotes: root.isNotes
        ? Array.from(NotesService.notes ?? []).sort((a, b) => Number(b.modified ?? 0) - Number(a.modified ?? 0)) : []
    readonly property var currentCountdown: root.isCountdown
        ? Array.from(TimerService.countdowns ?? []).find(countdown => countdown && countdown.notified !== true) ?? null : null

    readonly property string name: {
        switch (root.kind) {
        case "calendar": {
            const day = DateTime.clock.date.toLocaleDateString(Qt.locale(), "dddd");
            return day.charAt(0).toUpperCase() + day.slice(1);
        }
        case "tasks": return Translation.tr("Tasks");
        case "reminders": return Translation.tr("Reminders");
        case "notes": return Translation.tr("Notes");
        case "stopwatch": return Translation.tr("Stopwatch");
        case "countdown": return Translation.tr("Countdown");
        default: return Translation.tr("Pomodoro");
        }
    }
    readonly property string icon: {
        switch (root.kind) {
        case "calendar": return "calendar_month";
        case "tasks": return "task_alt";
        case "reminders": return "notifications_active";
        case "notes": return "note_stack";
        case "stopwatch": return "timer";
        case "countdown": return "hourglass_top";
        default: return "search_activity";
        }
    }
    readonly property string shapeName: {
        switch (root.kind) {
        case "calendar": return "Cookie9Sided";
        case "tasks": return "Clover4Leaf";
        case "reminders": return "Sunny";
        case "notes": return "Cookie6Sided";
        case "stopwatch": return "Cookie7Sided";
        case "countdown": return "SoftBurst";
        default: return "Cookie12Sided";
        }
    }
    readonly property bool active: {
        switch (root.kind) {
        case "calendar": return root.todayEvents.length > 0;
        case "tasks": return root.openTasks.length > 0;
        case "reminders": return root.openReminders.length > 0;
        case "notes": return root.recentNotes.length > 0;
        case "stopwatch": return TimerService.stopwatchRunning;
        case "countdown": return root.currentCountdown !== null && root.currentCountdown.paused !== true;
        default: return TimerService.pomodoroRunning;
        }
    }
    readonly property string reading: {
        switch (root.kind) {
        case "calendar": return DateTime.clock.date.getDate().toString();
        case "tasks": return String(root.openTasks.length);
        case "reminders": return String(root.openReminders.length);
        case "notes": return String(root.recentNotes.length);
        case "stopwatch": return root.formatDuration(Math.floor(TimerService.stopwatchTime / 100));
        case "countdown": {
            TimerService.countdownTick; // re-evaluate every second while one runs
            return root.formatDuration(root.currentCountdown
                ? TimerService.countdownSecondsLeft(root.currentCountdown) : TimerService.draftCountdownSeconds());
        }
        default: return root.formatDuration(TimerService.pomodoroSecondsLeft);
        }
    }
    readonly property string caption: {
        switch (root.kind) {
        case "calendar": {
            const month = DateTime.clock.date.toLocaleDateString(Qt.locale(), "MMMM");
            return month.charAt(0).toUpperCase() + month.slice(1);
        }
        case "tasks": return root.openTasks.length > 0 ? Translation.tr("remaining") : Translation.tr("All done");
        case "reminders": return root.openReminders.length > 0
            ? (RemindersService.whenText(root.openReminders[0]) || String(root.openReminders[0].title ?? "")) : Translation.tr("Nothing pending");
        case "notes": return root.recentNotes.length === 1 ? Translation.tr("note") : Translation.tr("notes");
        case "stopwatch": return TimerService.stopwatchRunning ? Translation.tr("Running")
            : TimerService.stopwatchTime > 0 ? Translation.tr("Paused") : Translation.tr("Ready");
        case "countdown": return root.currentCountdown
            ? String(root.currentCountdown.label ?? Translation.tr("Timer")) : Translation.tr("No timer");
        default: return TimerService.pomodoroLongBreak ? Translation.tr("Long break")
            : TimerService.pomodoroBreak ? Translation.tr("Break") : Translation.tr("Focus");
        }
    }
    readonly property real progress: {
        if (root.isPomodoro)
            return TimerService.pomodoroProgress;
        if (root.isCountdown && root.currentCountdown) {
            TimerService.countdownTick;
            return TimerService.countdownProgress(root.currentCountdown);
        }
        return -1;
    }
    readonly property var rows: {
        switch (root.kind) {
        case "calendar": return root.todayEvents.map(event => ({
            title: String(event?.content ?? event?.summary ?? "").trim() || Translation.tr("Event"),
            detail: event?.allDay === true ? Translation.tr("All Day")
                : Qt.locale().toString(new Date(event.startDate), Config.options?.time?.format ?? "hh:mm")
        }));
        case "tasks": return root.openTasks.map(task => ({ title: String(task.content || task.name || ""), detail: "" }));
        case "reminders": return root.openReminders.map(reminder => ({
            title: String(reminder.title ?? ""),
            detail: RemindersService.whenText(reminder)
        }));
        case "notes": return root.recentNotes.map(note => ({
            title: String(note.title ?? "").length > 0 ? note.title : Translation.tr("Untitled"),
            detail: ""
        }));
        default: return [];
        }
    }
    readonly property string emptyText: {
        switch (root.kind) {
        case "calendar": return Translation.tr("No events today");
        case "tasks": return Translation.tr("Nothing to do");
        case "reminders": return Translation.tr("No reminders");
        case "notes": return Translation.tr("No notes yet");
        default: return "";
        }
    }
    readonly property bool showPlay: root.isStopwatch || root.isCountdown || root.isPomodoro
    readonly property bool playing: root.active && root.showPlay

    function playClicked() {
        if (root.isStopwatch) {
            TimerService.toggleStopwatch();
        } else if (root.isPomodoro) {
            TimerService.togglePomodoro();
        } else if (root.currentCountdown) {
            TimerService.toggleCountdown(root.currentCountdown.id);
        } else if (TimerService.draftCountdownSeconds() > 0) {
            TimerService.startDraftCountdown();
        } else if (root.openTool) {
            root.openTool();
        }
    }

    readonly property bool sharp: Config.options.appearance.sharpMode
    readonly property real pad: s(root.height < s(150) ? 12 : 14)
    readonly property bool wide: width > height * 2.4
    readonly property color ink: Appearance.colors.colOnLayer2
    readonly property color accent: Appearance.colors.colPrimary

    readonly property var axesCaption: ({ "wght": 700, "wdth": 100, "ROND": 100 })
    readonly property var axesDigits: ({ "wght": 760, "wdth": 40, "ROND": 100 })
    readonly property var axesDigitsIdle: ({ "wght": 560, "wdth": 30, "ROND": 100 })

    function s(value) {
        return Math.round(root.tile.scaled(value));
    }

    // ----------------------------------------------------------------- header

    Item {
        id: header
        x: root.pad
        y: root.pad
        width: (root.wide && root.listShown ? root.width * 0.46 : root.width) - root.pad * 2
        height: root.s(root.short ? 30 : 34)

        MaterialShape {
            id: badge
            width: header.height
            height: width
            anchors.verticalCenter: parent.verticalCenter
            shapeString: root.active ? root.shapeName : "Circle"
            color: root.active ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
            MaterialSymbol {
                anchors.centerIn: parent
                text: root.icon
                iconSize: root.s(18)
                fill: root.active ? 1 : 0
                color: root.active ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
            }
        }

        StyledText {
            anchors.left: badge.right
            anchors.leftMargin: root.s(8)
            anchors.right: playButton.visible ? playButton.left : parent.right
            anchors.rightMargin: playButton.visible ? root.s(6) : 0
            anchors.verticalCenter: parent.verticalCenter
            // Narrow tiles keep the badge alone rather than a name cut to one letter.
            visible: header.width >= root.s(110)
            text: root.name
            elide: Text.ElideRight
            font.family: Appearance.font.family.main
            font.pixelSize: root.s(Appearance.font.pixelSize.small)
            font.variableAxes: root.axesCaption
            color: root.ink
        }

        RippleButton {
            id: playButton
            visible: root.showPlay
            enabled: !root.tile.editMode
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: header.height + root.s(4)
            height: width
            buttonRadius: root.sharp ? 0 : (root.playing ? root.s(Appearance.rounding.small) : width / 2)
            colBackground: root.playing ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
            colBackgroundHover: root.playing ? Appearance.colors.colPrimaryHover : Appearance.colors.colSecondaryContainerHover
            colRipple: root.playing ? Appearance.colors.colPrimaryActive : Appearance.colors.colSecondaryContainerActive
            onClicked: root.playClicked()

            MaterialSymbol {
                anchors.centerIn: parent
                text: root.playing ? "pause" : "play_arrow"
                fill: 1
                iconSize: root.s(20)
                color: root.playing ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
            }
        }
    }

    // ---------------------------------------------------------------- reading

    // Short tiles (two cells high) give the reading every pixel under the header and
    // set the caption beside it; tall ones stack the caption and keep room for the list.
    readonly property bool short: root.height < s(150)
    readonly property bool inlineCaption: root.short && header.width >= s(150)
    readonly property bool listShown: (root.rows.length > 0 || root.emptyText !== "") && (root.wide || !root.short)
    readonly property real readingTop: header.y + header.height + s(root.short ? 2 : 6)
    readonly property real footerHeight: root.inlineCaption ? 0
        : (root.caption !== "" ? s(18) : 0) + (root.progress >= 0 ? s(12) : 0)
    readonly property real readingBoxHeight: {
        const free = Math.max(0, root.height - root.readingTop - root.pad - root.footerHeight);
        if (root.wide || root.short || !root.listShown)
            return free;
        return Math.min(free * (root.height > root.width * 1.4 ? 0.42 : 0.62), header.width * 0.62);
    }

    Item {
        id: readingBlock
        x: root.pad
        y: root.readingTop
        width: header.width
        height: root.readingBoxHeight + root.footerHeight

        StyledText {
            id: readingText
            width: root.inlineCaption ? Math.round(parent.width * 0.56) : parent.width
            height: root.readingBoxHeight
            text: root.reading
            elide: Text.ElideRight
            verticalAlignment: Text.AlignBottom
            fontSizeMode: Text.Fit
            minimumPixelSize: root.s(14)
            font.family: Appearance.font.family.main
            font.pixelSize: Math.max(root.s(14), Math.round(height * 1.05))
            font.variableAxes: root.active ? root.axesDigits : root.axesDigitsIdle
            color: root.active ? root.accent : root.ink
            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }

        Column {
            id: captionColumn
            x: root.inlineCaption ? Math.min(readingText.contentWidth, readingText.width) + root.s(10) : 0
            y: root.inlineCaption ? parent.height - height - root.s(4) : readingText.height
            width: parent.width - x
            spacing: root.s(6)

            StyledText {
                width: parent.width
                visible: root.caption !== ""
                text: root.caption
                wrapMode: root.inlineCaption ? Text.Wrap : Text.NoWrap
                maximumLineCount: root.inlineCaption ? 2 : 1
                elide: Text.ElideRight
                font.pixelSize: root.s(Appearance.font.pixelSize.smaller)
                color: Appearance.colors.colSubtext
            }
            StyledProgressBar {
                width: parent.width
                height: root.s(4)
                visible: root.progress >= 0
                value: Math.max(0, root.progress)
                highlightColor: root.active ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer2
                trackColor: Appearance.colors.colSecondaryContainer
            }
        }
    }

    // ------------------------------------------------------------------- list

    // Grouped rows: outer corners round, the joins stay tight — one shape for the group.
    Item {
        id: listArea
        visible: root.listShown
        x: root.wide ? root.width * 0.46 + root.s(4) : root.pad
        y: root.wide ? root.pad : readingBlock.y + readingBlock.height + root.s(10)
        width: root.wide ? root.width - x - root.pad : root.width - root.pad * 2
        height: root.height - y - root.pad
        clip: true

        readonly property real rowHeight: root.s(40)
        readonly property real gap: root.s(3)
        readonly property int fits: Math.max(0, Math.floor((height + gap) / (rowHeight + gap)))
        readonly property var shown: root.rows.slice(0, fits)

        StyledText {
            visible: root.rows.length === 0 && listArea.fits > 0
            anchors.fill: parent
            text: root.emptyText
            wrapMode: Text.Wrap
            horizontalAlignment: root.wide ? Text.AlignHCenter : Text.AlignLeft
            verticalAlignment: root.wide ? Text.AlignVCenter : Text.AlignTop
            elide: Text.ElideRight
            font.pixelSize: root.s(Appearance.font.pixelSize.small)
            color: Appearance.colors.colSubtext
        }

        Column {
            width: parent.width
            spacing: listArea.gap
            Repeater {
                model: listArea.shown
                delegate: Rectangle {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool first: index === 0
                    readonly property bool last: index === listArea.shown.length - 1
                    readonly property real outer: root.sharp ? 0 : root.s(Appearance.rounding.normal)
                    readonly property real inner: root.sharp ? 0 : root.s(Appearance.rounding.unsharpenmore)
                    width: parent.width
                    height: listArea.rowHeight
                    color: Appearance.colors.colLayer3
                    topLeftRadius: first ? outer : inner
                    topRightRadius: first ? outer : inner
                    bottomLeftRadius: last ? outer : inner
                    bottomRightRadius: last ? outer : inner

                    StyledText {
                        id: rowDetail
                        anchors.right: parent.right
                        anchors.rightMargin: root.s(12)
                        anchors.verticalCenter: parent.verticalCenter
                        visible: text !== ""
                        text: String(row.modelData?.detail ?? "")
                        font.pixelSize: root.s(Appearance.font.pixelSize.smaller)
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        anchors.left: parent.left
                        anchors.leftMargin: root.s(12)
                        anchors.right: rowDetail.visible ? rowDetail.left : parent.right
                        anchors.rightMargin: root.s(rowDetail.visible ? 8 : 12)
                        anchors.verticalCenter: parent.verticalCenter
                        text: String(row.modelData?.title ?? "")
                        elide: Text.ElideRight
                        font.pixelSize: root.s(Appearance.font.pixelSize.small)
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer3
                    }
                }
            }
        }
    }
}
