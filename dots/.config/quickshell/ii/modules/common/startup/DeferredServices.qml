import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.services.calendarImports
import qs.services.maintenance

Scope {
    // MangoHud has to be in Steam's environment before a game starts, so the
    // wiring happens at shell start instead of when the HUD is first opened.
    Process {
        id: perfAutoWire
        command: ["python3", Quickshell.shellPath("scripts/perfOverlay/perf_monitor.py"), "autowire",
            "--dir", String(Directories.cache).replace(/^file:\/\//, "") + "/perf-overlay/mangohud"]
        onExited: exitCode => {
            if (exitCode === 0)
                Config.options.overlay.perfMonitor.gamesAutoWired = true;
        }
    }

    // Also follows the setting while the shell runs, not only at startup.
    readonly property bool watchOpenWifi: (Config.options?.bar?.portWatcher?.enabled ?? true)
        && (Config.options?.bar?.portWatcher?.warnOnOpenWifi ?? false)
    onWatchOpenWifiChanged: startOpenWifiWatch()

    // Warns on open Wi-Fi even when the bar widget is not shown.
    function startOpenWifiWatch() {
        if (watchOpenWifi)
            PortWatcher.load();
    }

    Component.onCompleted: {
        if (PanelSchedule.traceStartup)
            console.info("II_BOOT deferred services started");
        if (!Config.options.overlay.perfMonitor.gamesAutoWired)
            perfAutoWire.running = true;
        // Older versions quoted Exec in the Gallery and Video entries, which xdg-open
        // cannot run on Hyprland: files opened in a browser. The grep keeps Python out of a normal boot.
        if (Quickshell.env("II_SANDBOX") !== "1")
            Quickshell.execDetached(["sh", "-c", 'd="${XDG_DATA_HOME:-$HOME/.local/share}/applications"; grep -qs \'^Exec="\' "$d/ii-gallery.desktop" "$d/ii-video.desktop" && exec python3 "$1" repair >/dev/null', "sh", Quickshell.shellPath("scripts/video/default_player.py")]);
        Hyprsunset.load();
        DisplayColorFilter.load();
        Cliphist.refresh();
        startOpenWifiWatch();
        Updates.load();
        ShellUpdates.load(); // Touch singleton: the fork-update probe must run whether or not Settings is open
        FeatureDeps.checkCore(); // One late probe: notifies once if core packages are missing
        QuickshellRebuild.building; // Touch singleton: the pacman hook offers a Qt rebuild over its IPC
        // The summary owns an AiTextTask, which resolves the complete AI
        // catalog, Settings index and session store. Do not create that graph
        // when the optional summary is disabled; opening the About page still
        // loads it on demand through ShellUpdateSummaryCard.
        if (Config.options?.update?.aiSummary)
            ShellUpdateSummary.load();
        if (Config.options?.light?.darkMode?.automatic ?? false)
            DarkModeService.automatic;
        if (Config.options?.sounds?.enable)
            SoundService.indexReady; // Instantiate only if sound themes/effects are enabled
        if (Config.options?.background?.mediaMode?.musicVideo?.enable)
            VideoColorSampler.active;
        if (Config.options?.waterReminder?.enable)
            WaterReminderService.enabled;
        if (Config.options?.calendar?.timetable?.notifications?.enable)
            CalendarNotifier.enabled;
        SpecialDates.ready; // Touch singleton: moves the old countdowns out of config.json and serves their reminders
        WellbeingService.sessionStart; // Touch singleton: the break session and the Calendar app's wellbeing IPC
        SpaceSessions.running; // Space session IPC and Pomodoro completion
        StudyAutomations.enabled; // Dashboard focus-at-event-start and habit reminders; idles without automations in study.json
        Todo.list; // Touch singleton: monitors due task notifications and done history
        AlarmService.alarms; // Touch singleton: alarms ring, catch up after a suspend and schedule the wake timer
        BedtimeService.enabled; // Bedtime reminders and tracking; idles when off but keeps its IPC
        RemindersService.loaded; // Touch singleton: reminders alert, catch up after a suspend and schedule the wake timer
        if (Config.options?.clockApp?.reminders?.todoSync?.enable ?? false)
            RemindersSync.enabled; // Two-way Microsoft To Do sync
        if (Config.options?.clockApp?.phoneAlarm?.enable ?? true)
            PhoneAlarmService.enabled; // Mirrors the phone's next alarm over ADB
        if (Config.options?.health?.enable ?? true)
            HealthService.enabled; // Runs health_watch: failed services, crashes, new errors, disks
        if (Config.options?.monitorApp?.enable ?? true)
            MonitorHistory.enabled; // One reading a minute for the System Monitor app's 1 h and 24 h charts
        if (Config.options?.iiTools?.enable ?? true)
            IiLinkService.enabled; // ii tools phone link: reads peers.json, runs ii_link only with a paired phone
        if (Config.options?.iiToolsApp?.enable ?? true)
            PhoneAppLink.enabled; // The ii tools app's socket; nothing else runs until the app connects
        const timetable = Config.options?.calendar?.timetable;
        const hasCalendarSubscriptions = (timetable?.imports?.enable ?? false) || ((timetable?.subscriptions ?? []).length > 0);
        if (hasCalendarSubscriptions)
            CalendarSubscriptions.enabled;
        if (Config.options?.calendar?.timetable?.imports?.enable) {
            if (Config.options?.calendar?.timetable?.imports?.gmailIcs?.enable)
                GmailCalendarImport.enabled;
            if (Config.options?.calendar?.timetable?.imports?.outlook?.enable)
                OutlookCalendarImport.enabled;
            if (Config.options?.calendar?.timetable?.imports?.outlook?.icsAttachments?.enable)
                OutlookIcsImport.enabled;
        }
        if (Config.options?.calendar?.timetable?.birthdays?.enable)
            BirthdaysService.enabled;
        if (Config.options?.googleDrive?.enabled)
            GoogleDriveService.configured;
        if (Config.options?.appStats?.enable ?? false)
            AppStats.stateDir; // Instantiate only when usage tracking is enabled
        if ((Config.options?.appStats?.enable ?? false) && (Config.options?.screenTime?.enable ?? true))
            ScreenTimeLimits.enabled; // Daily limits: counts focused time and opens the block screen
        if (Config.options?.notes?.enable ?? true)
            NotesService.ready; // Touch singleton only when the notes feature is enabled
        if (Config.options?.modes?.enable ?? false)
            Modes.ready; // Touch singleton only when modes are enabled
        if (Config.options?.tiling?.enable)
            TilingAssistant.enabled; // Touch singleton: watches for window drags, does nothing while disabled
        if (Config.options?.launcher?.typeToSearch?.enable ?? false)
            TypeToSearch.armed; // Register binds only when type-to-search is enabled
        StaleFocusRelease.active; // Drops the keyboard from a window silently sent off screen
        ClosedWindows.count; // Registers the reopen bind and keeps the closed-window stack; idle while disabled
        if (Config.options?.interactions?.touchGestures?.enable ?? true)
            TouchGestureService.enabled; // Start the touch helper only when gestures are enabled
        TabletButtons.enabled; // Registers the tablet button binds and IPC; idle while disabled
        TouchpadGestures.enabled; // Keeps the compositor's touchpad gesture snapshot in step with the config
        if (Config.options?.bar?.workspaces?.arranger?.autoCloseGaps ?? false)
            WorkspaceArranger.enabled; // Start the arranger's watcher only when auto-close gaps is enabled
        WorkspaceHomes.count; // Keeps Hyprland's copy of the home workspaces in step with config and Modes
        // IconThemes is loaded by the settings page when its data is actually needed.
        ExtensionManager.load(); // Touch singleton: runs the services of enabled extensions; one missing file without any
        IiIconPack.busy; // Touch singleton: registers the iconPack IPC; idle until Settings or IPC asks for something
        if (Config.options?.dictation?.enabled)
            DictationService.installed; // Touch singleton: registers the dictation keybind, whose surfaces are all optional
        if (Config.options?.budsLink?.enabled)
            BudsLinkService.serviceAvailable; // Touch singleton: candidate-aware BudsLink lifecycle
        // EarbudsControlService is created by the media/Bluetooth surfaces on demand.
        if (Config.options && Config.options.policies && Config.options.policies.phone !== 0) {
            KdeConnectService.available;
            PhoneContactsService.available;
            PhoneScrcpyService.available;
        }
        if (Config.options?.localMedia?.enabled) {
            LocalMediaService.hasSession; // Touch singleton: local media player service
            LocalMediaSelection.lastSelectionDescription; // Touch singleton: local media picker
        }
    }

}
