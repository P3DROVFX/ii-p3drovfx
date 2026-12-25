import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.dynamicIsland.core

/**
 * What a stacked bubble has to say, one thing at a time.
 *
 * Something ending or changing in an activity that lives in a bubble was a glyph nobody
 * was looking at. Here its bubble comes to the front, says it in a few words and goes
 * back to its place. What must have the island's centre (an agent asking, a sensor
 * starting, an update) still takes it, as it always has.
 *
 * An activity that ends with the news (a timer running out) keeps its seat for as long
 * as it is saying so: see `ids`.
 */
Item {
    id: news

    required property bool active
    /** Nothing is in the way: no pointer on a pile, no card open, the bubbles out. */
    required property bool ready
    /** Being read: it stays. */
    required property bool held

    /** { id, text, icon, failed }, or null. An empty text only brings its bubble forward. */
    property var current: null
    property var waiting: []
    /** Every activity with something to say, now or next. */
    readonly property var ids: news.waiting.concat(news.current ? [news.current] : []).map(entry => entry.id)

    readonly property int showMs: 3800
    /** News that waited longer than this is not news. */
    readonly property int staleMs: 8000

    visible: false

    /** What this is about is over: a card still open on it has nothing left to show. */
    signal ended(string id)

    function say(id, text, options) {
        if (!news.active || IslandPolicy.quietWindowActive || !IslandPolicy.widgetEnabled(id)
                || IslandPolicy.bubbleActivities.indexOf(id) === -1)
            return;
        const entry = Object.assign({ id: id, text: text, icon: "", failed: false, at: Date.now() }, options ?? {});
        // The same activity again corrects itself instead of queueing up behind itself.
        if (news.current && news.current.id === id) {
            news.current = entry;
            showTimer.restart();
            return;
        }
        news.waiting = news.waiting.filter(other => other.id !== id).concat([entry]);
        news.advance();
    }

    function advance() {
        const now = Date.now();
        const fresh = news.waiting.filter(entry => now - entry.at < news.staleMs);
        if (news.active && news.ready && !news.current && fresh.length > 0) {
            // Shown before it leaves the queue: its seat must never lapse in between.
            news.current = fresh[0];
            news.waiting = fresh.slice(1);
            showTimer.restart();
        } else if (fresh.length !== news.waiting.length) {
            news.waiting = fresh;
        }
    }

    /** The user took over the pile, or it was said. */
    function dismiss() {
        showTimer.stop();
        if (news.current)
            news.current = null;
        nextTimer.restart();
    }

    onReadyChanged: if (news.ready) nextTimer.restart()
    onActiveChanged: {
        if (!news.active) {
            showTimer.stop();
            news.waiting = [];
            news.current = null;
        }
    }

    Timer {
        id: showTimer
        interval: news.showMs
        onTriggered: news.held ? showTimer.restart() : news.dismiss()
    }
    // A beat between two, for the first to be on its way back.
    Timer {
        id: nextTimer
        interval: 450
        onTriggered: news.advance()
    }
    Timer {
        running: news.waiting.length > 0
        repeat: true
        interval: 2000
        onTriggered: news.advance()
    }

    // ── What is news ─────────────────────────────────────────────────────────
    Connections {
        target: news.active ? TimerService : null
        function onCountdownFinished(countdown) {
            news.say("timer", Translation.tr("%1 is done").arg(String(countdown?.label ?? "") || Translation.tr("Timer")), { icon: "alarm" });
            // Unless a new one is being dialled on that card.
            if (!IslandPolicy.timerCardAdding)
                news.ended("timer");
        }
        function onPomodoroBreakChanged() {
            news.pomodoroTurned();
        }
        function onPomodoroLongBreakChanged() {
            news.pomodoroTurned();
        }
    }
    function pomodoroTurned() {
        if (!TimerService.pomodoroRunning)
            return;
        news.say("timer", TimerService.pomodoroLongBreak ? Translation.tr("Long break time")
            : TimerService.pomodoroBreak ? Translation.tr("Break time") : Translation.tr("Focus time"),
            { icon: TimerService.pomodoroBreak || TimerService.pomodoroLongBreak ? "coffee" : "search_activity" });
    }

    /**
     * The timer also sends a notification, which would say the same thing in the centre
     * at the same moment. Whoever gets to say it says it alone: the bubble if it is
     * speaking (the notification goes straight to the list), else the notification.
     */
    Connections {
        target: news.active ? Notifications : null
        function onNotify(notification) {
            // A live update's new status, the same way.
            if (notification?.live && notification.liveData?.publicId) {
                if (!notification.popup)
                    return;
                news.say("phoneLive", notification.summary);
                if (news.current?.id === "phoneLive")
                    notification.popup = false;
                else
                    news.waiting = news.waiting.filter(entry => entry.id !== "phoneLive");
                return;
            }
            if (notification?.appName !== "Shell" || (notification.category !== "alarm" && notification.summary !== "Pomodoro"))
                return;
            if (news.current?.id === "timer")
                notification.popup = false; // Not in the list yet: the service adds it a moment later.
            else
                news.waiting = news.waiting.filter(entry => entry.id !== "timer");
        }
    }

    Connections {
        target: news.active ? MprisController : null
        function onTrackChanged() {
            // The pill says the title itself; it only needs to be in front.
            if (MprisController.activePlayer?.isPlaying)
                news.say("media", "");
        }
    }

    property var _jobStates: ({})
    Connections {
        target: news.active ? ProgressService : null
        function onJobsChanged() {
            const states = {};
            for (const job of ProgressService.jobs ?? []) {
                if (!job)
                    continue;
                const key = String(job.source ?? "") + "|" + String(job.id ?? "");
                const state = String(job.state ?? "running");
                states[key] = state;
                if (news._jobStates[key] !== "running" || state === "running")
                    continue;
                const name = String(job.message || job.appName || "");
                if (state === "completed")
                    news.say("progress", name !== "" ? name : Translation.tr("Done"));
                else if (state === "failed")
                    news.say("progress", name !== "" ? name : Translation.tr("Failed"), { failed: true });
            }
            news._jobStates = states;
        }
    }

    property int _recorded: 0
    Connections {
        target: news.active ? Persistent.states.screenRecord : null
        function onSecondsChanged() {
            if (Persistent.states.screenRecord.seconds > 0)
                news._recorded = Persistent.states.screenRecord.seconds;
        }
        function onActiveChanged() {
            if (Persistent.states.screenRecord.active) {
                news._recorded = 0;
                return;
            }
            const s = news._recorded;
            const clock = (s >= 3600 ? Math.floor(s / 3600) + ":" : "")
                + String(Math.floor((s % 3600) / 60)).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0");
            if (s > 0)
                news.say("recording", Translation.tr("Recorded %1").arg(clock));
            news.ended("recording");
        }
    }

    Connections {
        target: news.active ? SportsService : null
        function onGoalScored(goal) {
            news.say("sports", Translation.tr("Goal! %1").arg(goal.scorer !== "" ? goal.scorer : goal.teamName), { logo: goal.teamLogo });
        }
    }
    property double _talkingSince: 0
    Connections {
        target: news.active ? PhoneCallService : null
        function onCallStateChanged() {
            const talking = PhoneCallService.callState === "talking";
            if (!talking && news._talkingSince > 0) {
                const s = Math.max(0, Math.round((Date.now() - news._talkingSince) / 1000));
                news.say("phoneCall", Translation.tr("Call ended · %1").arg(Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")), { icon: "call_end" });
                news.ended("phoneCall");
            }
            news._talkingSince = talking ? Date.now() : 0;
        }
    }
    Connections {
        target: news.active ? CalendarNotifier : null
        function onSoonStarted(event) {
            news.say("event", Translation.tr("Starting now"));
        }
    }

    property int _shelved: FileShelf.count
    Connections {
        target: news.active ? FileShelf : null
        function onCountChanged() {
            const count = FileShelf.count;
            if (count > news._shelved)
                news.say("shelf", count === 1 ? Translation.tr("1 file") : Translation.tr("%1 files").arg(count));
            news._shelved = count;
        }
    }

    property int _earbuds: -1
    Connections {
        target: news.active ? EarbudsControlService : null
        function onGlancePercentChanged() {
            const percent = EarbudsControlService.glancePercent;
            if (percent >= 0 && percent <= 20 && news._earbuds > 20)
                news.say("earbuds", Translation.tr("%1% battery left").arg(percent), { failed: true });
            news._earbuds = percent;
        }
    }

    property string _preset: ""
    Connections {
        target: news.active ? EasyEffects : null
        function onOutputPresetChanged() {
            const preset = EasyEffects.outputPreset;
            // The first one read is the state it woke into.
            if (preset !== "" && news._preset !== "" && preset !== news._preset)
                news.say("easyEffects", preset);
            if (preset !== "")
                news._preset = preset;
        }
    }
    Component.onCompleted: {
        news._preset = news.active ? EasyEffects.outputPreset : "";
        news._earbuds = news.active ? EarbudsControlService.glancePercent : -1;
    }
}
