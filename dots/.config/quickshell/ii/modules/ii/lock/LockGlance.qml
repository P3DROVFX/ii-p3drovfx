pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "../background/widgets/weather/WeatherMood.js" as Mood

/**
 * The date and the weather, and under them the one thing that matters next: a running timer, a
 * transfer, the next alarm or the next event. A style can put a line of its own there.
 */
Column {
    id: root

    property real s: 1
    property color ink: Appearance.colors.colOnSurface
    property bool centred: false
    // The Always On drawing: the date alone.
    property bool dateOnly: false
    property string line: ""
    property string lineSymbol: ""
    property real lineWidth: 640 * root.s

    readonly property bool hasWeather: !root.dateOnly && Config.options.lock.showWeather && Weather.data?.wCode != null
        && (Weather.forecastData?.length > 0 || !!Weather.data?.wDesc)
    readonly property var next: {
        if (root.dateOnly)
            return null;
        const timer = (TimerService.countdowns ?? []).filter(c => !c.notified)
            .sort((a, b) => TimerService.countdownSecondsLeft(a) - TimerService.countdownSecondsLeft(b))[0];
        if (timer)
            return { "symbol": timer.paused ? "pause" : "timer",
                "text": Translation.tr("%1 left").arg(TimerService.formatCountdownDuration(TimerService.countdownSecondsLeft(timer))) };
        if (TimerService.pomodoroRunning)
            return { "symbol": "timer",
                "text": Translation.tr("%1 left").arg(TimerService.formatCountdownDuration(TimerService.pomodoroSecondsLeft)) };
        const job = ProgressService.jobs.find(j => j.state !== "completed" && j.state !== "failed");
        if (job)
            return { "symbol": "file_save", "text": [job.message || job.appName, Math.round(job.percent) + "%"].filter(Boolean).join(", ") };
        const now = DateTime.clock.date;
        const alarm = Config.options.lock.showAlarm ? AlarmService.nextAlarm(now) : null;
        if (alarm && alarm.at.getTime() - now.getTime() <= 12 * 3600000)
            return { "symbol": "alarm", "text": AtAGlanceService.formatTime(alarm.at) };
        const event = AtAGlanceService.nextEvent;
        if (event)
            return { "symbol": "event", "text": `${event.title || event.content || ""} · ${AtAGlanceService.formatTime(new Date(event.startDate))}` };
        return null;
    }
    readonly property string shownLine: root.line || (root.next?.text ?? "")
    readonly property string shownSymbol: root.line ? root.lineSymbol : (root.next?.symbol ?? "")

    spacing: 6 * root.s
    Accessible.name: [DateTime.longDate, root.hasWeather ? Weather.data.temp : "", root.shownLine].filter(Boolean).join(", ")

    Behavior on ink {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
    }

    component Label: StyledText {
        color: root.ink
        textFormat: Text.PlainText
    }

    Row {
        x: root.centred ? (root.width - width) / 2 : 0
        spacing: 19 * root.s
        Label {
            text: AtAGlanceService.formatDate(DateTime.clock.date)
            font.pixelSize: 37.6 * root.s
            font.variableAxes: ({ "wght": 650, "ROND": 100 })
            font.letterSpacing: -0.38 * root.s
        }
        MaterialSymbol {
            visible: root.hasWeather
            anchors.verticalCenter: parent.verticalCenter
            text: Mood.nightSymbol(WeatherIcons.getMaterialSymbol(Weather.data?.wCode ?? 113),
                Mood.isNight(DateTime.clock.date, Weather.data?.sunrise, Weather.data?.sunset))
            iconSize: 37.6 * root.s
            fill: 1
            color: root.ink
        }
        Label {
            visible: root.hasWeather
            text: Mood.number(Weather.data?.temp) + "°"
            font.pixelSize: 37.6 * root.s
            font.variableAxes: ({ "wght": 650, "ROND": 100 })
        }
    }

    // The last line stays written while it leaves.
    property string lastLine: ""
    property string lastSymbol: ""
    onShownLineChanged: root.writeLine()
    onShownSymbolChanged: root.writeLine()
    Component.onCompleted: root.writeLine()
    function writeLine() {
        if (root.shownLine === "")
            return;
        root.lastLine = root.shownLine;
        root.lastSymbol = root.shownSymbol;
    }
    // A countdown changes too often to slide.
    readonly property bool lineSlides: !Appearance.reducedMotion && !["timer", "pause", "file_save"].includes(root.shownSymbol)

    LockReveal {
        x: root.centred ? (root.width - width) / 2 : 0
        width: underline.width
        height: underline.height
        shown: !root.dateOnly && root.shownLine !== ""
        fromX: root.centred ? 0 : -24 * root.s
        fromY: root.centred ? 16 * root.s : 0
        Row {
            id: underline
            spacing: 12 * root.s
            AnimatedMaterialSymbol {
                id: glyph
                anchors.verticalCenter: parent.verticalCenter
                animateChange: !Appearance.reducedMotion
                text: root.lastSymbol
                iconSize: 26.4 * root.s
                fill: 1
                color: root.ink
            }
            AnimatedStyledText {
                width: Math.min(implicitWidth, root.lineWidth - glyph.width - parent.spacing)
                animateChange: root.lineSlides
                text: root.lastLine
                color: root.ink
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: 24 * root.s
                font.variableAxes: ({ "wght": 550, "ROND": 100 })
            }
        }
    }
}
