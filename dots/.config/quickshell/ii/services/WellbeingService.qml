pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.services

/**
 * One place for "how is today going": the screen session since the last break
 * (shared by the Take a Break widget) and, over IPC, a snapshot of screen time,
 * limits, water, bedtime nights and vitals for the standalone Calendar app
 * (apps/services/WellbeingService.qml). Nothing here ticks; the services it
 * reads are only created when a snapshot is asked for.
 */
Singleton {
    id: root

    property real sessionStart: Date.now()
    readonly property int breakInterval: Math.max(10, Number(Config.options?.background?.widgets?.wellbeing_break?.breakEveryMinutes ?? 50))
    // Checked on Config first: reading AppStats would create it with tracking off.
    readonly property bool away: GlobalStates.screenLocked || ((Config.options?.appStats?.enable ?? false) && AppStats.userIdle)

    // Coming back from idle or the lock screen starts a fresh session.
    onAwayChanged: if (!root.away) root.sessionStart = Date.now()

    function takeBreak(): void {
        root.sessionStart = Date.now();
    }

    function _screen(): var {
        if (!AppStats.enabled)
            return { enabled: false };
        const today = AppStats.todayDate;
        const past = AppStats.recentDates(8).filter(date => date !== today);
        AppStats.ensureDates(past.concat([today]));
        const total = date => AppStats.deviceHours(date, "fg").reduce((sum, s) => sum + s, 0);
        const totals = past.map(total).filter(seconds => seconds > 0);
        return {
            enabled: true,
            hours: AppStats.deviceHours(today, "fg").map(seconds => Math.round(seconds)),
            average: totals.length > 0 ? Math.round(totals.reduce((a, b) => a + b, 0) / totals.length) : 0,
            apps: ScreenTimeLimits.todayApps().slice(0, 5).map(app => ({
                name: AppStats.displayName(app.key), icon: AppStats.iconFor(app.key), seconds: Math.round(app.seconds)
            })),
            limits: Array.from(ScreenTimeLimits.limits).filter(rule => ScreenTimeLimits.appliesToday(rule)).slice(0, 4).map(rule => ({
                name: ScreenTimeLimits.ruleName(rule), used: Math.round(ScreenTimeLimits.usedFor(rule)),
                budget: Math.round(ScreenTimeLimits.budgetFor(rule)), state: ScreenTimeLimits.stateFor(rule)
            }))
        };
    }

    function _vitals(): var {
        if (!(Config.options?.iiTools?.vitals?.enable ?? false))
            return null;
        const day = VitalsService.summary(Qt.formatDate(new Date(), "yyyy-MM-dd"));
        return {
            steps: day?.t?.steps ?? null,
            stepGoal: VitalsService.meta?.goals?.steps ?? 0,
            sleepMinutes: day?.sleep?.min ?? null
        };
    }

    function snapshot(): var {
        WaterReminderService.ensureToday();
        BedtimeService.loadUsage(14);
        return {
            screen: root._screen(),
            pause: { minutes: root.away ? 0 : Math.max(0, Math.floor((Date.now() - root.sessionStart) / 60000)), interval: root.breakInterval },
            water: { glasses: WaterReminderService.glassesDrunk, goal: WaterReminderService.dailyGoal },
            nights: BedtimeService.history(14).map(night => ({
                night: night.night, lastActive: night.lastActive, lateMinutes: night.lateMinutes,
                estimated: night.estimated, onTime: night.onTime, applies: night.applies
            })),
            vitals: root._vitals()
        };
    }

    IpcHandler {
        target: "wellbeing"

        function snapshot(): string {
            return Config.ready && Persistent.ready ? JSON.stringify(root.snapshot()) : "";
        }
        function drink(delta: int): void {
            WaterReminderService.drink(delta);
        }
        function takeBreak(): void {
            root.takeBreak();
        }
        function openUsage(tab: string): void {
            GlobalStates.openUsageApp(tab);
        }
    }
}
