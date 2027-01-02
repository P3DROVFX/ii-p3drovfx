pragma Singleton
pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.functions
import qs.services
import qs.services.notes
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

Singleton {
    id: root

    property alias sidebarLeftOpen: root.policiesPanelOpen // Until all sidebars naming is fixed
    property alias sidebarRightOpen: root.dashboardPanelOpen // Until all sidebars naming is fixed

    property bool barOpen: true
    // Driven by PresetTransition while a preset is being applied. The bar slides
    // off its edge (presetBarHidden) during the reload + widget stages and the
    // palette crossfades (presetRecoloring) instead of snapping. They live here,
    // not on PresetTransition, because the bar and MaterialThemeLoader already
    // react to GlobalStates reliably.
    property bool presetBarHidden: false
    property bool presetRecoloring: false
    // True while the preset's heavy work runs (config sections, panel windows,
    // palette). Nothing on screen may start moving then — the work stalls the
    // GUI thread and anything animating through it stutters — so widgets keep
    // their places, the wallpaper transition waits and the palette snaps in
    // instead of crossfading, and everything moves once this drops.
    property bool presetHoldMotion: false
    // The first part of that hold, while the bar is still leaving: external
    // config changes wait for it, so the slide-out runs on an idle thread.
    property bool presetWorkDeferred: false
    property bool phoneCameraRunning: false
    property bool phoneMicRunning: false
    property int mediaModeCount: 0
    readonly property bool mediaModeActive: mediaModeCount > 0
    property var mediaModeMonitors: []
    property int mediaModeCloseAllTrigger: 0
    property bool mediaModeActivatedKeepAwake: false
    // A serial keeps repeated requests observable, including two quick-toggle
    // presses while the same Media Mode window is already open. BackgroundRoot
    // remains the per-screen lifecycle owner; this singleton only carries the
    // intent so shortcuts, future quick toggles and MPRIS Raise share a route.
    property int mediaModeRequestSerial: 0
    property string mediaModeRequestedAction: ""
    // Immersive Media Mode's player options sheet; a global flag so IPC can open it for testing.
    property bool mediaModeImmersiveOptionsOpen: false

    /// Every lock says where it came from, with the QML call stack: an unexpected lock is
    /// then traceable in the log (`qs log -c ii --log-times | grep -A12 "\[Lock\]"`).
    function noteLock(source: string): void {
        console.info(`[Lock] locking: ${source}`);
        console.trace();
    }

    function requestMediaMode(action = "toggle") {
        if (action !== "toggle" && action !== "open" && action !== "close")
            return;
        root.mediaModeRequestedAction = action;
        root.mediaModeRequestSerial++;
    }

    readonly property bool activeWorkspaceHasWindows: {
        const activeWsId = Hyprland.focusedMonitor?.activeWorkspace?.id ?? HyprlandData.activeWorkspace?.id;
        if (activeWsId === undefined || activeWsId === null) return false;
        return (HyprlandData.windowList ?? []).some(w => w.workspace?.id === activeWsId);
    }

    function setMediaModeActiveForScreen(screenName, active) {
        if (!screenName)
            return;
        var list = mediaModeMonitors.slice();
        var index = list.indexOf(screenName);
        if (active && index === -1) {
            list.push(screenName);
        } else if (!active && index !== -1) {
            list.splice(index, 1);
        }
        mediaModeMonitors = list;
    }

    function isMediaModeActiveForScreen(screenName) {
        if (!Config.options.background.mediaMode.togglePerMonitor) {
            return mediaModeActive;
        }
        if (!screenName)
            return false;
        return mediaModeMonitors.includes(screenName);
    }
    property bool alarmRinging: false
    property bool cheatsheetOpen: false
    // A stable tab id makes deep links independent from the user-configurable
    // tab order. Cheatsheet consumes this intent as soon as it opens.
    property string cheatsheetPendingTab: ""
    // Notification actions can ask the lazily-loaded timetable to land on a
    // concrete local date. A serial makes two clicks for the same day visible.
    property string timetableRequestedDate: ""
    property int timetableNavigationRequest: 0
    property bool crosshairOpen: false
    property bool notesOpen: false
    /**
     * The notes app window.
     *
     * Deliberately not `notesOpen`, which is the small notes widget on the game overlay
     * and has meant that for a long time. Two different surfaces; giving them one flag
     * would make opening the app close the overlay note somebody was reading.
     */
    property bool notesAppOpen: false
    /// A note the app should show as soon as it opens, consumed on arrival. Same shape as
    /// `cheatsheetPendingTab`: an intent, not a command, so a request made while the app
    /// is closed is not lost.
    property string notesAppPendingNote: ""

    /// Standalone Notes app (apps/notes.qml). Runs in its own qs -p process so closing it
    /// returns 100% of its memory to the OS while NotesService stays active in the shell
    /// for desktop widgets, overlay, search, reminders, IPC capture/trash/list, and AI.
    function openNotes(noteId = ""): void {
        if (!(Config.options?.notes?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/notes.qml");
        const cleanNote = String(noteId ?? "").trim();
        const floating = Config.options?.notes?.openFloating ?? true;
        const launchScript = floating
            ? "hyprctl dispatch \"hl.dsp.exec_cmd(\\\"[float; center] env II_NOTES_INITIAL_NOTE=$NOTE qs -p $ENTRY\\\")\" 2>/dev/null | grep -qi '^ok' || hyprctl dispatch exec \"[float; center] env II_NOTES_INITIAL_NOTE=$NOTE qs -p $ENTRY\" 2>/dev/null | grep -qi '^ok' || II_NOTES_INITIAL_NOTE=\"$NOTE\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null"
            : "II_NOTES_INITIAL_NOTE=\"$NOTE\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null";
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; NOTE=\"$2\"; qs -p \"$ENTRY\" ipc call notes open \"$NOTE\" >/dev/null 2>&1 || { " + launchScript + "; }",
            "--", entry, cleanNote
        ]);
    }

    function closeNotesApp(): void {
        Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/notes.qml"), "ipc", "call", "notes", "quit"]);
    }

    function toggleNotesApp(): void {
        if (!(Config.options?.notes?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/notes.qml");
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; qs -p \"$ENTRY\" ipc call notes quit >/dev/null 2>&1 || qs -c ii ipc call notes open >/dev/null 2>&1",
            "--", entry
        ]);
    }

    /// The clock app window. Built on demand and destroyed on close, like the notes app.
    property bool clockAppOpen: false
    /// A tab the clock app should land on when it opens, consumed on arrival.
    property string clockAppPendingTab: ""

    /// A reminder the Reminders tab should open in its editor, consumed on arrival.
    property string reminderToOpen: ""

    /// Standalone Clock app (apps/clock.qml). Runs in its own qs -p process so closing it
    /// returns 100% of its memory to the OS while alarms/timers keep running in the shell.
    function openClockApp(tab = ""): void {
        if (!(Config.options?.clockApp?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/clock.qml");
        const cleanTab = String(tab ?? "").trim();
        const floating = Config.options?.clockApp?.openFloating ?? true;
        const launchScript = floating
            ? "hyprctl dispatch \"hl.dsp.exec_cmd(\\\"[float; center] env II_CLOCK_INITIAL_TAB=$TAB qs -p $ENTRY\\\")\" 2>/dev/null | grep -qi '^ok' || hyprctl dispatch exec \"[float; center] env II_CLOCK_INITIAL_TAB=$TAB qs -p $ENTRY\" 2>/dev/null | grep -qi '^ok' || II_CLOCK_INITIAL_TAB=\"$TAB\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null"
            : "II_CLOCK_INITIAL_TAB=\"$TAB\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null";
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; TAB=\"$2\"; qs -p \"$ENTRY\" ipc call clock open \"$TAB\" >/dev/null 2>&1 || { " + launchScript + "; }",
            "--", entry, cleanTab
        ]);
    }

    function closeClockApp(): void {
        Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/clock.qml"), "ipc", "call", "clock", "quit"]);
    }

    function toggleClockApp(): void {
        const entry = Quickshell.shellPath("apps/clock.qml");
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; qs -p \"$ENTRY\" ipc call clock quit >/dev/null 2>&1 || qs -c ii ipc call clock open >/dev/null 2>&1",
            "--", entry
        ]);
    }

    /// The EasyEffects app window, built on demand like the clock app.
    property bool easyEffectsAppOpen: false
    /// A tab the EasyEffects app should land on when it opens, consumed on arrival.
    property string easyEffectsAppPendingTab: ""

    function openEasyEffectsApp(tab = ""): void {
        root.easyEffectsAppPendingTab = String(tab ?? "");
        root.easyEffectsAppOpen = true;
    }

    /// The App usage window (Super+U), built on demand like the clock app.
    property bool usageOpen: false
    /// A tab the usage app should land on when it opens, consumed on arrival.
    property string usageAppPendingTab: ""

    function openUsageApp(tab = ""): void {
        root.usageAppPendingTab = String(tab ?? "");
        root.usageOpen = true;
    }

    /// The Modes & Routines window (Super+Y), built on demand like the clock app.
    property bool modesOpen: false
    /// A tab the modes app should land on when it opens, consumed on arrival.
    property string modesAppPendingTab: ""

    function openModesApp(tab = ""): void {
        root.modesAppPendingTab = String(tab ?? "");
        root.modesOpen = true;
    }

    /// The System Health window (Ctrl+Super+H), built on demand like the clock app.
    property bool healthAppOpen: false
    onHealthAppOpenChanged: {
        if (healthAppOpen && !(Config.options?.health?.enable ?? true))
            healthAppOpen = false;
    }
    /// A tab the health app should land on when it opens, consumed on arrival.
    property string healthAppPendingTab: ""
    /// A finding the health app should open in its sheet on arrival ("unit:user:x.service").
    property string healthAppPendingFinding: ""

    function openHealthApp(tab = "", findingId = ""): void {
        if (!(Config.options?.health?.enable ?? true))
            return;
        root.healthAppPendingTab = String(tab ?? "");
        root.healthAppPendingFinding = String(findingId ?? "");
        root.healthAppOpen = true;
    }

    /// Standalone Email app (apps/email.qml). Runs in its own qs -p process so closing it
    /// returns 100% of its memory to the OS; reuses the running instance via IPC when open.
    function openEmailApp(tab = "", composeTo = "", composeSubject = ""): void {
        if (!(Config.options?.emailApp?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/email.qml");
        const cleanTab = String(tab ?? "").trim();
        const cleanTo = String(composeTo ?? "").trim();
        const cleanSubject = String(composeSubject ?? "").trim();
        const floating = Config.options?.emailApp?.openFloating ?? true;
        const launchScript = floating
            ? "hyprctl dispatch \"hl.dsp.exec_cmd(\\\"[float; center] env II_EMAIL_INITIAL_TAB=$TAB qs -p $ENTRY\\\")\" 2>/dev/null | grep -qi '^ok' || hyprctl dispatch exec \"[float; center] env II_EMAIL_INITIAL_TAB=$TAB qs -p $ENTRY\" 2>/dev/null | grep -qi '^ok' || II_EMAIL_INITIAL_TAB=\"$TAB\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null"
            : "II_EMAIL_INITIAL_TAB=\"$TAB\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null";
        if (cleanTo.length > 0 || cleanSubject.length > 0) {
            Quickshell.execDetached([
                "bash", "-c",
                "ENTRY=\"$1\"; TAB=compose; qs -p \"$ENTRY\" ipc call email compose \"$2\" \"$3\" >/dev/null 2>&1 || { " + launchScript + "; }",
                "--", entry, cleanTo, cleanSubject
            ]);
            return;
        }
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; TAB=\"$2\"; qs -p \"$ENTRY\" ipc call email open \"$TAB\" >/dev/null 2>&1 || { " + launchScript + "; }",
            "--", entry, cleanTab
        ]);
    }

    function openEmailMessage(account = "", messageId = ""): void {
        if (!(Config.options?.emailApp?.enable ?? true))
            return;
        // Reuse a running window; otherwise launch it, then deliver the
        // message once its IPC answers (up to ~6 s).
        root.openEmailApp("");
        Quickshell.execDetached([
            "bash", "-c",
            "for i in $(seq 1 24); do qs -p \"$1\" ipc call email openMessage \"$2\" \"$3\" >/dev/null 2>&1 && exit 0; sleep 0.25; done",
            "--", Quickshell.shellPath("apps/email.qml"), String(account ?? ""), String(messageId ?? "")
        ]);
    }

    /// Standalone Calendar app (apps/calendar.qml). Runs in its own qs -p process so closing it
    /// returns 100% of its memory to the OS; reuses the running instance via IPC when open.
    function openCalendarApp(dateStr = "", mode = ""): void {
        if (!(Config.options?.calendarApp?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/calendar.qml");
        const cleanDate = String(dateStr ?? "").trim();
        const cleanMode = String(mode ?? "").trim();
        const floating = Config.options?.calendarApp?.openFloating ?? true;
        const launchScript = floating
            ? "hyprctl dispatch \"hl.dsp.exec_cmd(\\\"[float; center] env II_CALENDAR_INITIAL_DATE=$DATE II_CALENDAR_INITIAL_MODE=$MODE qs -p $ENTRY\\\")\" 2>/dev/null | grep -qi '^ok' || hyprctl dispatch exec \"[float; center] env II_CALENDAR_INITIAL_DATE=$DATE II_CALENDAR_INITIAL_MODE=$MODE qs -p $ENTRY\" 2>/dev/null | grep -qi '^ok' || II_CALENDAR_INITIAL_DATE=\"$DATE\" II_CALENDAR_INITIAL_MODE=\"$MODE\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null"
            : "II_CALENDAR_INITIAL_DATE=\"$DATE\" II_CALENDAR_INITIAL_MODE=\"$MODE\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null";
        if (cleanDate.length > 0) {
            Quickshell.execDetached([
                "bash", "-c",
                "ENTRY=\"$1\"; DATE=\"$2\"; MODE=\"$3\"; qs -p \"$ENTRY\" ipc call calendar openDate \"$DATE\" >/dev/null 2>&1 || { " + launchScript + "; }",
                "--", entry, cleanDate, cleanMode
            ]);
            return;
        }
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; DATE=\"\"; MODE=\"$2\"; qs -p \"$ENTRY\" ipc call calendar open \"$MODE\" >/dev/null 2>&1 || { " + launchScript + "; }",
            "--", entry, cleanMode
        ]);
    }

    /// The calendar app's Dashboard section. `fn` is the app's IPC function
    /// (openDashboard | openSpace | openTask | openHabit) and `arg` its argument;
    /// a cold start carries the same target in II_CALENDAR_DASHBOARD.
    function openCalendarDashboard(fn = "openDashboard", arg = ""): void {
        if (!(Config.options?.calendarApp?.enable ?? true))
            return;
        const functions = { openDashboard: "", openSpace: "space:", openTask: "task:", openHabit: "habit:", openDates: "dates:" };
        const cleanFn = Object.prototype.hasOwnProperty.call(functions, fn) ? fn : "openDashboard";
        const cleanArg = String(arg ?? "").trim();
        const target = cleanFn === "openDashboard" ? (cleanArg || "overview") : functions[cleanFn] + cleanArg;
        const entry = Quickshell.shellPath("apps/calendar.qml");
        const floating = Config.options?.calendarApp?.openFloating ?? true;
        const launchScript = floating
            ? "hyprctl dispatch \"hl.dsp.exec_cmd(\\\"[float; center] env II_CALENDAR_INITIAL_MODE=dashboard II_CALENDAR_DASHBOARD=$TARGET qs -p $ENTRY\\\")\" 2>/dev/null | grep -qi '^ok' || hyprctl dispatch exec \"[float; center] env II_CALENDAR_INITIAL_MODE=dashboard II_CALENDAR_DASHBOARD=$TARGET qs -p $ENTRY\" 2>/dev/null | grep -qi '^ok' || II_CALENDAR_INITIAL_MODE=dashboard II_CALENDAR_DASHBOARD=\"$TARGET\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null"
            : "II_CALENDAR_INITIAL_MODE=dashboard II_CALENDAR_DASHBOARD=\"$TARGET\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null";
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; FN=\"$2\"; ARG=\"$3\"; TARGET=\"$4\"; qs -p \"$ENTRY\" ipc call calendar \"$FN\" \"$ARG\" >/dev/null 2>&1 || { " + launchScript + "; }",
            "--", entry, cleanFn, cleanArg, target
        ]);
    }

    /// Standalone Gallery app (apps/gallery.qml). Runs in its own qs -p process so closing it
    /// returns 100% of its memory to the OS; reuses the running instance via IPC when open.
    function openGalleryApp(tab = "", path = ""): void {
        if (!(Config.options?.galleryApp?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/gallery.qml");
        const cleanTab = String(tab ?? "").trim();
        const cleanPath = String(path ?? "").trim();
        const floating = Config.options?.galleryApp?.openFloating ?? true;
        const launchScript = floating
            ? "hyprctl dispatch \"hl.dsp.exec_cmd(\\\"[float; center] env II_GALLERY_INITIAL_TAB=$TAB qs -p $ENTRY\\\")\" 2>/dev/null | grep -qi '^ok' || hyprctl dispatch exec \"[float; center] env II_GALLERY_INITIAL_TAB=$TAB qs -p $ENTRY\" 2>/dev/null | grep -qi '^ok' || II_GALLERY_INITIAL_TAB=\"$TAB\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null"
            : "II_GALLERY_INITIAL_TAB=\"$TAB\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null";
        if (cleanPath.length > 0) {
            Quickshell.execDetached([
                "bash", "-c",
                "ENTRY=\"$1\"; TAB=\"$2\"; FILE=\"$3\"; qs -p \"$ENTRY\" ipc call gallery openPath \"$FILE\" >/dev/null 2>&1 || { " + launchScript + "; }",
                "--", entry, cleanTab, cleanPath
            ]);
            return;
        }
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; TAB=\"$2\"; qs -p \"$ENTRY\" ipc call gallery open \"$TAB\" >/dev/null 2>&1 || { " + launchScript + "; }",
            "--", entry, cleanTab
        ]);
    }

    function openVideoApp(path = ""): void {
        if (!(Config.options?.videoApp?.enable ?? true))
            return;
        const launcher = Quickshell.shellPath("scripts/video/launch.sh");
        const cleanPath = String(path ?? "").trim();
        const floating = Config.options?.videoApp?.openFloating ?? true;
        const args = [launcher, floating ? "--floating" : "--tiling"];
        if (cleanPath.length > 0)
            args.push("--", cleanPath);
        Quickshell.execDetached(args);
    }

    function openMusicApp(): void {
        if (!(Config.options?.musicApp?.enable ?? true))
            return;
        const floating = Config.options?.musicApp?.openFloating ?? true;
        Quickshell.execDetached([Directories.scriptPath + "/ytmusic/launch.sh", floating ? "--floating" : "--tiling"]);
    }

    /// Standalone Camera app (apps/camera.qml). Runs in its own qs -p process so
    /// QtMultimedia's FFmpeg backend and capture buffers never cost memory in the shell.
    function openCameraApp(): void {
        if (!(Config.options?.cameraApp?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/camera.qml");
        const floating = Config.options?.cameraApp?.openFloating ?? true;
        const launchScript = floating
            ? "hyprctl dispatch exec \"[float; center] qs -p $ENTRY\" 2>/dev/null | grep -qi '^ok' || setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null"
            : "setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null";
        Quickshell.execDetached(["bash", "-c",
            "ENTRY=\"$1\"; qs -p \"$ENTRY\" ipc call camera open >/dev/null 2>&1 || { " + launchScript + "; }",
            "--", entry]);
    }

    /// Standalone File Manager app (apps/filemanager.qml). Runs in its own qs -p process so closing
    /// it returns 100% of its memory to the OS; allows multiple simultaneous windows and respects
    /// `fileManagerApp.openFloating` from Settings -> Apps & overlays.
    function openFileManagerApp(path = "", newTab = false): void {
        if (!(Config.options?.fileManagerApp?.enable ?? true))
            return;
        const launcher = Quickshell.shellPath("scripts/filemanager/launch.sh");
        const cleanPath = String(path ?? "").trim();
        const floating = Config.options?.fileManagerApp?.openFloating ?? true;
        const args = [launcher, floating ? "--floating" : "--tiling"];
        if (newTab)
            args.push("--new-tab");
        else
            args.push("--new-window");
        if (cleanPath.length > 0)
            args.push(cleanPath);
        Quickshell.execDetached(args);
    }

    /// Standalone ii Text Editor app (apps/texteditor.qml). Runs in its own qs -p process so closing
    /// it returns 100% of its memory to the OS; single-instance via IPC and respects
    /// `textEditorApp.openFloating` from Settings -> Apps & overlays.
    function openTextEditorApp(path = ""): void {
        if (!(Config.options?.textEditorApp?.enable ?? true))
            return;
        const launcher = Quickshell.shellPath("scripts/texteditor/launch.sh");
        const cleanPath = String(path ?? "").trim();
        const floating = Config.options?.textEditorApp?.openFloating ?? true;
        const args = [launcher, floating ? "--floating" : "--tiling"];
        if (cleanPath.length > 0)
            args.push(cleanPath);
        Quickshell.execDetached(args);
    }

    /// Standalone ii Vitals app (apps/vitals.qml). Runs in its own qs -p process so closing it
    /// returns 100% of its memory to the OS while VitalsService keeps syncing in the shell.
    property bool vitalsAppOpen: false
    property string vitalsAppPendingPage: ""

    function openVitalsApp(page = ""): void {
        if (!(Config.options?.vitals?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/vitals.qml");
        const cleanPage = String(page ?? "").trim();
        const floating = Config.options?.vitals?.openFloating ?? true;
        const launchScript = floating
            ? "hyprctl dispatch \"hl.dsp.exec_cmd(\\\"[float; center] env II_VITALS_INITIAL_PAGE=$PAGE qs -p $ENTRY\\\")\" 2>/dev/null | grep -qi '^ok' || hyprctl dispatch exec \"[float; center] env II_VITALS_INITIAL_PAGE=$PAGE qs -p $ENTRY\" 2>/dev/null | grep -qi '^ok' || II_VITALS_INITIAL_PAGE=\"$PAGE\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null"
            : "II_VITALS_INITIAL_PAGE=\"$PAGE\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null";
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; PAGE=\"$2\"; qs -p \"$ENTRY\" ipc call vitals open \"$PAGE\" >/dev/null 2>&1 || { " + launchScript + "; }",
            "--", entry, cleanPage
        ]);
    }

    function closeVitalsApp(): void {
        Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/vitals.qml"), "ipc", "call", "vitals", "quit"]);
    }

    function toggleVitalsApp(): void {
        if (!(Config.options?.vitals?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/vitals.qml");
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; qs -p \"$ENTRY\" ipc call vitals quit >/dev/null 2>&1 || qs -c ii ipc call vitals open >/dev/null 2>&1",
            "--", entry
        ]);
    }

    /// Standalone ii Calculator app (apps/calculator.qml). Runs in its own qs -p process so closing it
    /// returns 100% of its memory to the OS.
    property bool calculatorAppOpen: false
    property string calculatorAppPendingPage: ""

    function openCalculatorApp(page = "", expression = ""): void {
        if (!(Config.options?.calculatorApp?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/calculator.qml");
        const cleanPage = ["calc", "history", "convert", "settings"].includes(page) ? page : "";
        // Pass only encoded data through the compositor's command string.
        const encoded = encodeURIComponent(expression).replace(/[!'()*]/g, c => "%" + c.charCodeAt(0).toString(16));
        const floating = Config.options?.calculatorApp?.openFloating ?? true;
        const launchScript = floating
            ? "hyprctl dispatch \"hl.dsp.exec_cmd(\\\"[float; center; size 420 820] env II_CALCULATOR_EXPR=$3 II_CALCULATOR_INITIAL_PAGE=$PAGE qs -p $ENTRY\\\")\" 2>/dev/null | grep -qi '^ok' || hyprctl dispatch exec \"[float; center; size 420 820] env II_CALCULATOR_EXPR=$3 II_CALCULATOR_INITIAL_PAGE=$PAGE qs -p $ENTRY\" 2>/dev/null | grep -qi '^ok' || II_CALCULATOR_EXPR=$3 II_CALCULATOR_INITIAL_PAGE=\"$PAGE\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null"
            : "II_CALCULATOR_EXPR=$3 II_CALCULATOR_INITIAL_PAGE=\"$PAGE\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null";
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; PAGE=\"$2\"; qs -p \"$ENTRY\" ipc call calculator \"$4\" \"$5\" >/dev/null 2>&1 || { " + launchScript + "; }",
            "--", entry, cleanPage, encoded, expression ? "openExpr" : "open", expression || cleanPage
        ]);
    }

    function closeCalculatorApp(): void {
        Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/calculator.qml"), "ipc", "call", "calculator", "quit"]);
    }

    function toggleCalculatorApp(): void {
        if (!(Config.options?.calculatorApp?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/calculator.qml");
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; qs -p \"$ENTRY\" ipc call calculator quit >/dev/null 2>&1 || qs -c ii ipc call calculatorApp open >/dev/null 2>&1",
            "--", entry
        ]);
    }

    /// Standalone ii Programs app (apps/programs.qml). Runs in its own qs -p process so closing it
    /// returns 100% of its memory to the OS. With a desktop id it opens on that program's
    /// uninstall sheet, where the removal still has to be confirmed.
    function openProgramsApp(desktopId = ""): void {
        if (!(Config.options?.programsApp?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/programs.qml");
        const id = String(desktopId ?? "");
        // Pass only encoded data through the compositor's command string.
        const encoded = encodeURIComponent(id).replace(/[!'()*]/g, c => "%" + c.charCodeAt(0).toString(16));
        const floating = Config.options?.programsApp?.openFloating ?? true;
        const plain = "II_PROGRAMS_UNINSTALL=\"$2\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null";
        const launchScript = floating
            ? "hyprctl dispatch \"hl.dsp.exec_cmd(\\\"[float; center] env II_PROGRAMS_UNINSTALL=$2 qs -p $ENTRY\\\")\" 2>/dev/null | grep -qi '^ok' || hyprctl dispatch exec \"[float; center] env II_PROGRAMS_UNINSTALL=$2 qs -p $ENTRY\" 2>/dev/null | grep -qi '^ok' || " + plain
            : plain;
        const reuse = id.length > 0 ? "ipc call programs uninstall \"$3\"" : "ipc call programs open";
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; qs -p \"$ENTRY\" " + reuse + " >/dev/null 2>&1 || { " + launchScript + "; }",
            "--", entry, encoded, id
        ]);
    }

    function closeProgramsApp(): void {
        Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/programs.qml"), "ipc", "call", "programs", "quit"]);
    }

    function toggleProgramsApp(): void {
        if (!(Config.options?.programsApp?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/programs.qml");
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; qs -p \"$ENTRY\" ipc call programs quit >/dev/null 2>&1 || qs -c ii ipc call programsApp open >/dev/null 2>&1",
            "--", entry
        ]);
    }

    /// Standalone ii System Monitor (apps/monitor.qml). Runs in its own qs -p process so closing it
    /// returns 100% of its memory to the OS and stops its readings. `page` is one of its pages:
    /// home, proc, cpu, mem, gpu, npu, disk, net, bat, hw, sys.
    function openMonitorApp(page = ""): void {
        if (!(Config.options?.monitorApp?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/monitor.qml");
        const id = /^[a-z]+$/.test(String(page ?? "")) ? String(page) : "";
        const floating = Config.options?.monitorApp?.openFloating ?? true;
        const plain = "II_MONITOR_PAGE=\"$2\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null";
        const launchScript = floating
            ? "hyprctl dispatch \"hl.dsp.exec_cmd(\\\"[float; center] env II_MONITOR_PAGE=$2 qs -p $ENTRY\\\")\" 2>/dev/null | grep -qi '^ok' || hyprctl dispatch exec \"[float; center] env II_MONITOR_PAGE=$2 qs -p $ENTRY\" 2>/dev/null | grep -qi '^ok' || " + plain
            : plain;
        const reuse = id.length > 0 ? "ipc call monitor page \"$2\"" : "ipc call monitor open";
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; qs -p \"$ENTRY\" " + reuse + " >/dev/null 2>&1 || { " + launchScript + "; }",
            "--", entry, id
        ]);
    }

    function closeMonitorApp(): void {
        Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/monitor.qml"), "ipc", "call", "monitor", "quit"]);
    }

    function toggleMonitorApp(): void {
        if (!(Config.options?.monitorApp?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/monitor.qml");
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; qs -p \"$ENTRY\" ipc call monitor quit >/dev/null 2>&1 || qs -c ii ipc call monitorApp open >/dev/null 2>&1",
            "--", entry
        ]);
    }

    /// Standalone ii tools (apps/iitools.qml): the phone in a window of its own. Runs in its own
    /// qs -p process; what it shows comes from this shell through PhoneAppLink. `page` is home,
    /// screen, camera, gallery, people or settings.
    function openIiToolsApp(page = ""): void {
        if (!(Config.options?.iiToolsApp?.enable ?? true))
            return;
        const floating = Config.options?.iiToolsApp?.openFloating ?? true;
        Quickshell.execDetached([Quickshell.shellPath("scripts/iitools/launch.sh"), floating ? "--floating" : "--tiling", String(page ?? "")]);
    }

    function closeIiToolsApp(): void {
        Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/iitools.qml"), "ipc", "call", "iitools", "quit"]);
    }

    function toggleIiToolsApp(): void {
        if (Config.options?.iiToolsApp?.enable ?? true)
            Quickshell.execDetached([Quickshell.shellPath("scripts/iitools/launch.sh"), "--toggle"]);
    }

    /// Standalone ii Weather app (apps/weather.qml). Runs in its own qs -p process so closing it
    /// returns 100% of its memory to the OS.
    property bool weatherAppOpen: false
    property string weatherAppPendingPage: ""

    function openWeatherApp(page = ""): void {
        if (!(Config.options?.weatherApp?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/weather.qml");
        const cleanPage = String(page ?? "").trim();
        const floating = Config.options?.weatherApp?.openFloating ?? true;
        const launchScript = floating
            ? "hyprctl dispatch \"hl.dsp.exec_cmd(\\\"[float; center] env II_WEATHER_INITIAL_PAGE=$PAGE qs -p $ENTRY\\\")\" 2>/dev/null | grep -qi '^ok' || hyprctl dispatch exec \"[float; center] env II_WEATHER_INITIAL_PAGE=$PAGE qs -p $ENTRY\" 2>/dev/null | grep -qi '^ok' || II_WEATHER_INITIAL_PAGE=\"$PAGE\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null"
            : "II_WEATHER_INITIAL_PAGE=\"$PAGE\" setsid -f qs -p \"$ENTRY\" >/dev/null 2>&1 </dev/null";
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; PAGE=\"$2\"; qs -p \"$ENTRY\" ipc call weather open \"$PAGE\" >/dev/null 2>&1 || { " + launchScript + "; }",
            "--", entry, cleanPage
        ]);
    }

    function closeWeatherApp(): void {
        Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/weather.qml"), "ipc", "call", "weather", "quit"]);
    }

    function toggleWeatherApp(): void {
        if (!(Config.options?.weatherApp?.enable ?? true))
            return;
        const entry = Quickshell.shellPath("apps/weather.qml");
        Quickshell.execDetached([
            "bash", "-c",
            "ENTRY=\"$1\"; qs -p \"$ENTRY\" ipc call weather quit >/dev/null 2>&1 || qs -c ii ipc call weatherApp open >/dev/null 2>&1",
            "--", entry
        ]);
    }

    property bool mediaControlsOpen: false
    property bool mediaControlsPinned: false
    // Names of screens showing the Always On Display (the OLED saver). Read by the desktop
    // overlay (OledSaver) and, while locked, by LockSurface, BackgroundRoot and the
    // widgets window.
    property var oledSaverMonitors: []

    function toggleOledSaver(): void {
        if (!(Config.options?.oledSaver?.enable ?? true))
            return;
        const all = Quickshell.screens.map(s => s.name);
        root.oledSaverMonitors = (root.oledSaverMonitors ?? []).length > 0 ? [] : all;
    }

    function closeOledSaver(): void {
        root.oledSaverMonitors = [];
    }
    // The AOD draws one of its own clocks (AodClockFace) instead of the lock's widgets.
    readonly property bool aodUsesClockFace: ["flip", "dial", "expressive", "dots", "analog", "info", "almanac", "petal", "lock"].includes(root.aodStyle)
    // "widgets" is the lock itself in grey. The lock styles with no widgets on them have
    // their own numerals for it, in the lock's face.
    readonly property string aodStyle: {
        const style = Config.options?.oledSaver?.clockStyle ?? "widgets";
        return style === "widgets" && Config.numeralLockLayout ? "lock" : style;
    }
    // Anti burn-in pixel shift for Always On Display (OLED saver).
    // Shifts widgets every minute to a nearby position to prevent OLED burn-in.
    property real aodBurnInShiftX: 0
    property real aodBurnInShiftY: 0
    readonly property bool aodBurnInActive: (Config.options?.oledSaver?.enable ?? true)
        && (Config.options?.oledSaver?.antiBurnIn ?? true)
        && root.oledSaverMonitors.length > 0

    function stepAodBurnIn(): void {
        const maxRadius = 24;
        const minStep = 8;
        let nx = 0;
        let ny = 0;
        for (let i = 0; i < 30; i++) {
            const angle = Math.random() * 2 * Math.PI;
            const dist = 6 + Math.random() * (maxRadius - 6);
            nx = Math.round(Math.cos(angle) * dist);
            ny = Math.round(Math.sin(angle) * dist);
            if (Math.hypot(nx - root.aodBurnInShiftX, ny - root.aodBurnInShiftY) >= minStep) {
                break;
            }
        }
        root.aodBurnInShiftX = nx;
        root.aodBurnInShiftY = ny;
    }

    Timer {
        id: aodBurnInTimer
        interval: 60000
        repeat: true
        running: root.aodBurnInActive
        onRunningChanged: {
            if (!running) {
                root.aodBurnInShiftX = 0;
                root.aodBurnInShiftY = 0;
            }
        }
        onTriggered: root.stepAodBurnIn()
    }
    // The island's window, published so the OLED saver's focus grab can let the pointer
    // reach it; a grab refuses pointer focus to every surface it does not list.
    property var islandWindow: null
    property bool osdBrightnessOpen: false
    property bool osdVolumeOpen: false
    // True while the interactive Android-style OSD window is active, so bar/corner
    // scroll areas do not dismiss it when the pointer moves toward the OSD.
    property bool osdInteractiveActive: false
    property bool oskOpen: false
    property bool overlayOpen: false
    property bool overviewOpen: false
    /** A clipboard entry's text is being dragged toward the island's drop area. */
    property bool islandTextDragActive: false
    /** A file is being dragged out of a utility widget (e.g. drop shelf). Keeps cards standing during native drag. */
    property bool fileDragActive: false
    // The ii family can route its Overview entry points to the Tablet Family's
    // existing app drawer. overviewOpen remains the canonical public intent so
    // legacy close/toggle assignments still affect whichever surface is active;
    // overviewSurfaceOpen answers what the user can currently see.
    readonly property bool overviewUsesAppDrawer: PanelFamily.isIi
        && (Config.options?.overview?.useAppDrawer ?? false)
    readonly property bool classicOverviewOpen: root.overviewOpen
        && !root.overviewUsesAppDrawer
    readonly property bool overviewSurfaceOpen: root.overviewUsesAppDrawer
        ? root.appDrawerOpen : root.overviewOpen
    property bool searchOnlyMode: false
    // Snapshot before the Overview receives focus. Window-management actions
    // must never target the layer-shell surface that hosts Search itself.
    property string searchTargetWindowAddress: ""

    function captureSearchTargetWindow(): void {
        let rawAddress = String(ToplevelManager.activeToplevel?.HyprlandToplevel?.address ?? "").trim();
        // Foreign-toplevel focus can be momentarily empty during a global
        // shortcut. Fall back to Hyprland's most recently focused client on
        // the current workspace instead of making every action unavailable.
        if (rawAddress.length === 0) {
            const workspaceId = Number(HyprlandData.activeWorkspace?.id ?? -1);
            const candidates = Array.from(HyprlandData.windowList ?? [])
                .filter(window => Number(window?.workspace?.id ?? -2) === workspaceId)
                .sort((left, right) => Number(left?.focusHistoryID ?? 9999) - Number(right?.focusHistoryID ?? 9999));
            rawAddress = String(candidates[0]?.address ?? "").trim();
        }
        root.searchTargetWindowAddress = rawAddress.length === 0
            ? ""
            : (rawAddress.startsWith("0x") ? rawAddress : `0x${rawAddress}`);
    }

    function openTimetableAt(dateValue): void {
        let text = "";
        if (dateValue instanceof Date && !isNaN(dateValue.getTime()))
            text = Qt.formatDate(dateValue, "yyyy-MM-dd");
        else
            text = String(dateValue ?? "").trim();
        if (!/^\d{4}-\d{2}-\d{2}$/.test(text)) {
            if (PanelFamily.nativeAppWindows)
                root.openTabletApp("timetable");
            else
                root.openCalendarApp("");
            return;
        }
        const parts = text.split("-").map(Number);
        const date = new Date(parts[0], parts[1] - 1, parts[2]);
        if (Qt.formatDate(date, "yyyy-MM-dd") !== text)
            return;
        root.timetableRequestedDate = text;
        root.timetableNavigationRequest++;
        if (PanelFamily.nativeAppWindows)
            root.openTabletApp("timetable");
        else
            root.openCalendarApp(text, "month");
    }

    // Legacy Gnome-like window transition state.  These values intentionally
    // remain global because the transition layer and the focused background
    // share the same transform clock in the original implementation.
    property real overviewZoomScale: 1.0
    property real overviewZoomOriginX: 0.5
    property real overviewZoomOriginY: 0.5

    // Shared trigger state for the per-monitor overview background controllers.
    // Scratchpad is derived here so wallpaper, widgets, blur and transitions do
    // not implement subtly different versions of the same predicate.
    readonly property bool scratchpadOpen: {
        const monitors = HyprlandData.monitors;
        if (!monitors)
            return false;
        // Name only: since Hyprland 0.57 a special workspace carries no numeric id.
        return monitors.some(mon => mon.specialWorkspace && mon.specialWorkspace.name !== "");
    }
    property bool scratchpadEmptyOverlayActive: false
    readonly property bool overviewBackgroundActive: {
        const background = Config.options && Config.options.background;
        const allowOverviewBg = Config.options && Config.options.overview && Config.options.overview.animationStyle !== "none";
        return Boolean(background && (background.useBackgroundOverviewAlways
            || (background.zoomOutEnabled
                // On the scrolling layouts the scrolloverview plugin draws the
                // overview, and the wallpaper stays where it is.
                && ((root.classicOverviewOpen && allowOverviewBg && !root.scrollingLayoutActive) || root.cheatsheetOpen))));
    }

    // BackgroundRoot owns one controller per monitor. Other background surfaces
    // retrieve that same object instead of reimplementing its preset formulas.
    property var overviewBackgroundControllers: ({})

    function registerOverviewBackgroundController(screenName, controller) {
        if (!screenName || !controller)
            return;
        const next = ({})
        for (const key in root.overviewBackgroundControllers)
            next[key] = root.overviewBackgroundControllers[key];
        next[screenName] = controller;
        root.overviewBackgroundControllers = next;
    }

    function unregisterOverviewBackgroundController(screenName, controller) {
        if (!screenName || root.overviewBackgroundControllers[screenName] !== controller)
            return;
        const next = ({})
        for (const key in root.overviewBackgroundControllers) {
            if (key !== screenName)
                next[key] = root.overviewBackgroundControllers[key];
        }
        root.overviewBackgroundControllers = next;
    }

    function overviewBackgroundControllerFor(screenName) {
        return root.overviewBackgroundControllers[screenName] ?? null;
    }

    property bool regionSelectorOpen: false
    property bool searchOpen: false
    property bool screenLocked: false
    // Lock surfaces receive all input. Share only the visual hover position
    // with the widget canvas on the same output, never clicks or key events.
    property string lockHoverScreen: ""
    property point lockHoverPosition: Qt.point(-1, -1)
    // The real lock runs on every monitor. Keep the editor's preview clock
    // separate so switching tabs never forces a dock or a notch open.
    property var lockEdges: []
    readonly property int lockEdgeDuration: Math.round(510 * Appearance.animMultiplier)
    property real lockEdgeProgress: screenLocked ? 1 : 0
    Behavior on lockEdgeProgress {
        enabled: !Appearance.reducedMotion
        NumberAnimation {
            duration: root.lockEdgeDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.30, 0, 0.43, 1, 1, 1]
        }
    }
    // Media mode normally unmaps entire panels. Restore them behind the lock
    // and give them time to slide away before their loaders are released.
    readonly property bool revealMediaEdges: mediaModeActive && !screenLocked
        && (workspaceRestoreInProgress || lockEdgeProgress > 0)
    property real mediaEdgeReveal: revealMediaEdges ? 1 : 0
    Behavior on mediaEdgeReveal {
        enabled: !root.revealMediaEdges && !root.screenLocked && !Appearance.reducedMotion
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(root)
    }
    function mediaEdgeHideFor(screenName) {
        return root.isMediaModeActiveForScreen(screenName) ? 1 - root.mediaEdgeReveal : 0;
    }

    property real lockBarTransitionProgress: editLockLayout ? 1 : 0
    Behavior on lockBarTransitionProgress {
        animation: Appearance.animation.elementMoveSlow.numberAnimation.createObject(root)
    }
    // ── Bar widget lifecycle ─────────────────────────────────────────────
    // Assigning `Config.options.bar.layouts.<group>` replaces the whole JS
    // array, so the Repeater backing that group destroys and recreates *every*
    // delegate — not only the one that changed. With no way to tell an arrival
    // from a rebuild, all of them replayed their entry animation and grew from
    // zero width at once: that is the flicker when a single widget is added or
    // removed, and it happened on every config reload too.
    //
    // This is the id census of the layout as it stood *before* the current
    // change. Delegates are recreated synchronously when the array is
    // reassigned, so they read this while it still describes the old layout;
    // the refresh is deferred to the next event loop pass on purpose.
    property var barLayoutSnapshot: ({})
    readonly property var _barLayoutIds: {
        const out = {};
        const groups = [Config.options.bar.layouts.left, Config.options.bar.layouts.center, Config.options.bar.layouts.right];
        for (let g = 0; g < groups.length; g++) {
            const group = groups[g];
            if (!group)
                continue;
            for (let i = 0; i < group.length; i++) {
                const id = group[i] ? group[i].id : "";
                if (!id)
                    continue;
                out[id] = (out[id] ?? 0) + 1;
            }
        }
        return out;
    }
    on_BarLayoutIdsChanged: Qt.callLater(() => root.barLayoutSnapshot = root._barLayoutIds)

    // The snapshot is filled in a deferred pass, which lands long before the bar
    // is first built — so without this the whole bar would come up silently at
    // startup. The first build flips it (deferred too, so every delegate in that
    // same build still counts as arriving) and from then on the census rules.
    property bool barWidgetsIntroduced: false

    // False for a widget that was already on the bar a moment ago — it is being
    // rebuilt, not arriving, and must land silently.
    function isNewBarWidget(widgetId) {
        if (!root.barWidgetsIntroduced)
            return true;
        if (!widgetId)
            return false;
        return (root.barLayoutSnapshot[widgetId] ?? 0) === 0;
    }

    // ── Bar placement swap ───────────────────────────────────────────────
    // Moving the bar between edges used to be a hard cut: the loaders were
    // destroyed and rebuilt on the other side. This is the shared clock that
    // turns it into a round trip — the shell retracts through the edge it is
    // on, the placement is written while it is off screen, and it comes back
    // in through the new edge. Every host multiplies its own outward direction
    // by this, so the direction flips on its own when the config does.
    property real barPlacementSwapProgress: 0
    property bool barPlacementSwapping: false
    property bool _pendingBarBottom: false
    property bool _pendingBarVertical: false

    // Returns false when there is nothing to do, so callers can fall back to a
    // plain write. Config is only touched from inside the animation.
    function requestBarPlacement(bottom, vertical) {
        if (!Config.ready)
            return false;
        if (Config.options.bar.bottom === bottom && Config.options.bar.vertical === vertical)
            return false;
        root._pendingBarBottom = bottom;
        root._pendingBarVertical = vertical;
        barPlacementSwapAnim.restart();
        return true;
    }

    SequentialAnimation {
        id: barPlacementSwapAnim
        PropertyAction {
            target: root
            property: "barPlacementSwapping"
            value: true
        }
        NumberAnimation {
            target: root
            property: "barPlacementSwapProgress"
            to: 1
            duration: Appearance.animation.shellEdgeSlide.exitDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        }
        ScriptAction {
            script: {
                Config.options.bar.bottom = root._pendingBarBottom;
                Config.options.bar.vertical = root._pendingBarVertical;
            }
        }
        // The bar loaders are torn down and rebuilt on the config change
        // (see barExtraCondition in IllogicalImpulseFamily). Hold off screen
        // long enough for the new ones to exist before sliding them in.
        PauseAnimation {
            duration: Appearance.animation.shellEdgeSlide.swapHold
        }
        NumberAnimation {
            target: root
            property: "barPlacementSwapProgress"
            to: 0
            duration: Appearance.animation.shellEdgeSlide.enterDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
        }
        PropertyAction {
            target: root
            property: "barPlacementSwapping"
            value: false
        }
    }

    property bool lockScreenCentered: false
    property bool lockAnimationActive: false
    property bool workspaceRestoreInProgress: false
    property bool capsLockActive: false
    property bool screenLockContainsCharacters: false
    property bool screenUnlockFailed: false
    // True for a moment after a wrong password: how long a lock style wears its failure colours.
    property bool lockFailureShown: false
    onScreenUnlockFailedChanged: {
        root.lockFailureShown = root.screenUnlockFailed;
        if (root.screenUnlockFailed)
            lockFailureTimer.restart();
    }
    Timer {
        id: lockFailureTimer
        interval: 1500
        onTriggered: root.lockFailureShown = false
    }
    // The clock face under the pointer in a picker. Only previews draw it.
    property string lockFaceTrial: ""
    // Active LockScreen's LockContext while mounted, so IiLinkService can verify
    // a remote unlock password through the lock screen's own PAM flow.
    property var activeLockContext: null
    signal remoteUnlockFinished(bool ok, string code)
    property bool screenTranslatorOpen: false
    // Normalized on the lock surface, consumed by the wallpaper on that output.
    signal unlockRippleRequested(screenName: string, origin: point)
    // Asked for by the AI composer's screenshot button, answered by the region
    // selector. The composer has no way of reaching it otherwise: it is a
    // Scope in the shell tree, not a singleton.
    signal snipForAiRequested
    property bool sessionOpen: false
    // The panel-family chooser. Every family loads it, because a family with no way out of
    // itself is a family the user can be stuck in — and until this existed, the only ways
    // between them were an IPC call and a keybind, neither of which is discoverable.
    property bool shellSwitcherOpen: false
    property bool superDown: false
    // Transient "Work mode on" banner: set by the Modes engine for ~3 s.
    // Payload: { kind: "mode"|"routine", id, icon, color, title, subtitle }
    property bool modeFlashActive: false
    property var modeFlashPayload: null
    property bool superReleaseMightTrigger: true
    // Whether a hosted panel (or the AI chat) currently owns the Search
    // surface. The Super shortcut lives outside any PanelWindow, so it cannot
    // ask a SearchWidget directly, and closing the whole Overview from inside
    // a panel loses a level of navigation the user expects Super to walk back.
    property bool searchPanelActive: false
    /// True while the launcher is hosting a search panel that was opened
    /// directly (keybind/IPC) rather than by searching. A direct open has no
    /// "plain search" step below it, so the first Esc/Backspace should close
    /// the whole surface instead of revealing the empty overview grid.
    property bool panelOpenedDirectly: false
    property bool wallpaperSelectorOpen: false
    // A bar popup with a text field is open (Passwords): type-to-search must not bind the letters.
    property bool barPopupTypingOpen: false
    property string wallpaperSelectorTarget: "desktop" // "desktop", "lockscreen", "lightmode" or "screen:<name>" (one screen's own, WallpaperLayout)
    property bool workspaceShowNumbers: false
    property bool filePickerOpen: false
    property bool videoEditorPopupOpen: false
    property bool videoEditorOpen: false
    property string videoEditorPath: ""
    property bool screenshotOverlayOpen: false
    property string screenshotOverlayImagePath: ""
    // Monitor that owns the current screenshot preview overlay.
    property string screenshotOverlayMonitor: ""
    property real screenshotOverlayRegionX: 0
    property real screenshotOverlayRegionY: 0
    property real screenshotOverlayRegionW: 0
    property real screenshotOverlayRegionH: 0
    property bool settingsOpen: false
    property bool settingsSuspendedForScreenshot: false
    property int settingsPendingPage: -1
    property string settingsPendingSubPage: ""
    property string settingsPendingPageName: ""
    // Section to land on inside the page. Held here rather than passed along,
    // because the settings window may not exist yet when the deep link is
    // made — the same reason the page and sub-page wait here.
    property string settingsPendingSection: ""
    // Which tab the Network page was left on. The page itself is destroyed the
    // moment another settings page is picked, so it cannot remember anything;
    // held here it survives until the shell reloads, which is where the Wi-Fi
    // default comes back.
    property int settingsNetworkTab: 0
    // Welcome is an in-process window. Keep its lifecycle in the shared state
    // graph so first-run, keybinds and Settings deep links all use one owner.
    property bool welcomeOpen: false
    // A serial makes repeated requests observable even when the same page is
    // requested twice while Settings is already visible.
    property int settingsNavigationRequest: 0
    property string activeLeftSidebarMonitor: ""
    property string activeRightSidebarMonitor: ""

    // ── Edit Mode ────────────────────────────────────────────────────────────
    // `editMode` is the switch: the keybind, the IPC target, the Escape ladder
    // and the toolbar's Done flip it, and everything the mode does hangs off
    // the change handler below.
    // The history below is inert outside the mode: entries are only recorded
    // while it is on and dropped when it ends, so an edit made on the plain
    // desktop is exactly as unrecorded as it always was.
    property bool editMode: false

    // The screen the mode is on (decision D4: only the desktop focused at
    // entry shrinks). Left pointing at it through the exit animation so the
    // desktop that shrank is the one that grows back; the next entry re-points
    // it.
    property string editModeMonitor: ""
    // The per-widget menu, one at a time shell-wide. It is drawn by the edit
    // chrome of the screen it was summoned on (the canvas sits on Bottom, under
    // the bar and dock, so a menu drawn there could be covered) and acts on
    // the widget through the canvas that announced the right-click, which is
    // the one that knows the widget by its instance id. Screen coordinates.
    property bool editWidgetMenuOpen: false
    property string editWidgetMenuInstanceId: ""
    property string editWidgetMenuScreenName: ""
    property real editWidgetMenuX: 0
    property real editWidgetMenuY: 0
    property var editWidgetMenuCanvas: null

    // The drawer - the mode's catalogue - and its own animated scalar, beside
    // `editProgress` rather than a second animation of it: this one carries
    // the slide and the desktop's sideways travel, that one the shrink.
    // `&& editMode` so the exit closes the drawer even if nothing wrote the
    // flag back, and both scalars run down together on the same tier.
    property bool editDrawerOpen: false
    // Which of the drawer's catalogues it shows. Here rather than in the drawer
    // itself because a right-click asks for one before the drawer that will
    // show it exists: the chrome is built on the way into the mode.
    property string editDrawerSection: "widgets"
    // Which sub-page of that catalogue, "" for the section's own root. The
    // panel navigates in place rather than expanding sections in a list, and
    // the toolbar can send it straight to one (the bar's appearance page), so
    // the address lives beside the section rather than inside the panel.
    //
    // Vocabulary, by section:
    //   widgets  "category:<key>"
    //   bar      "appearance" | "component:<id>"
    //   dock     "appearance" | "widgets" | "apps:<key>"
    //   wallpaper "wallpapers" | "wallpapers:lockscreen" | "wallpapers:lightmode" | "wallpapers:screen"
    //   style    "colours"
    //
    // A page address belongs to the section that minted it, and the panel
    // ignores one that does not - rather than this clearing it on every
    // section change, which made "go to the bar's appearance page" depend on
    // the order two assignments happen to be written in.
    property string editDrawerPage: ""
    // Whether the catalogue's search field holds the keyboard. The chrome's
    // surface raises it while the field is focused; the desktop's canvas - the
    // mode's real key surface - reads it to know when to take the keyboard back
    // (BackgroundWidgetsWindow).
    property bool editSearchFocused: false
    // A desktop widget's text field that is being typed into (To-Do, Translator),
    // as "<screen>|<owner>". The desktop's surface on that screen takes the
    // keyboard while it is set (BackgroundWidgetsWindow); WidgetTextEntry owns it.
    property string widgetTypingOwner: ""
    // Ctrl+F. The key arrives on the canvas, which is the only surface in the
    // mode holding a keyboard, and the drawer on the edited screen answers it.
    signal editSearchFocusRequested()
    // The other direction: a press that is not on the field lets it go. The
    // chrome's own catcher answers presses on its surface; this carries the
    // ones that land on the desktop, which is a surface the drawer cannot see.
    signal editSearchReleaseRequested()
    property real editDrawerProgress: root.editMode && root.editDrawerOpen ? 1 : 0
    Behavior on editDrawerProgress {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMove.numberAnimation.createObject(root)
    }
    // The drawer's reveal in screen coordinates, keyed by screen name and
    // published by the chrome surface: the widget being carried back into it
    // is on another layer surface and cannot read the chrome's items.
    property var editDrawerReveals: ({})
    // The screen whose drawer a dragged desktop widget is over, "" for none -
    // what the drawer paints its remove tint from.
    property string editDrawerDropScreen: ""
    // The drop itself, answered by the chrome side. A signal, because dropping
    // the same widget twice is two gestures.
    signal editWidgetDroppedOnDrawer(string instanceId)

    // The desktop's right-click menu: which screen, where on it. Session
    // state like the widget menu's; exists in and out of Edit Mode.
    property bool desktopMenuOpen: false
    // Desktop icon dialogs alive (the item menu and its rename field). They
    // take the keyboard through a layer surface, which leaves no focused
    // window behind: type-to-search reads this to leave their keys alone.
    property int desktopDialogCount: 0
    readonly property bool desktopDialogOpen: root.desktopDialogCount > 0
    // The exit runs inside the live surface (DesktopMenuCard's reveal), so
    // `open` stays true while the card plays out; only the card's
    // exitFinished may clear it, through finishDesktopMenuClose.
    property bool desktopMenuClosing: false
    property string desktopMenuScreenName: ""
    property real desktopMenuX: 0
    property real desktopMenuY: 0
    // Where the click landed: "desktop", "bar" or "dock". The bar and the dock
    // ask for the menu too, and the origin decides what it offers - a bar is
    // not a place to pick a wallpaper from, the dock's row opens the dock's
    // own page - and which catalogue its widgets row opens.
    property string desktopMenuOrigin: "desktop"
    readonly property bool desktopMenuOnBar: root.desktopMenuOrigin === "bar"

    function openDesktopMenu(screenName, x, y, origin = "desktop") {
        root.closeEditWidgetMenu();
        root.closeEditBarMenu();
        // The bar used to pass a boolean for "on the bar"; still honoured.
        if (origin === true)
            origin = "bar";
        root.desktopMenuOrigin = (origin === "bar" || origin === "dock") ? origin : "desktop";
        root.desktopMenuScreenName = screenName;
        root.desktopMenuX = x;
        root.desktopMenuY = y;
        root.desktopMenuClosing = false;
        root.desktopMenuOpen = true;
    }

    function closeDesktopMenu() {
        if (!root.desktopMenuOpen || root.desktopMenuClosing)
            return;
        root.desktopMenuClosing = true;
    }

    function finishDesktopMenuClose() {
        root.desktopMenuClosing = false;
        root.desktopMenuOpen = false;
    }

    // The bar, edited in place: a reorder drag in flight (a gesture for the
    // Escape ladder) and the per-widget menu, which the chrome surface draws
    // because the bar's own window is too thin to hold it. The point is in
    // the bar window's coordinates with that window's size alongside, so the
    // host can place it from whichever screen edge the bar sits on.
    property bool editBarDragActive: false
    signal editBarDragCancel()

    // Which controller answers for a screen's bar. Edit Mode's catalogue is
    // drawn on the chrome's surface and a row dragged out of it onto the bar
    // crosses into another layer surface, which it has no way to reach; the
    // chrome looks the bar up here and hands it the pointer. A list per screen
    // because both orientations declare a controller and the plain bar window
    // and Connect Mode's panel can hold one each - the drawn one is the one
    // that reports itself usable.
    property var editBarControllers: ({})

    function registerBarEditController(screenName, controller) {
        const next = {};
        for (const key in root.editBarControllers) {
            const kept = root.editBarControllers[key].filter(c => c && c !== controller);
            if (kept.length > 0)
                next[key] = kept;
        }
        if (screenName !== "")
            next[screenName] = (next[screenName] ?? []).concat([controller]);
        root.editBarControllers = next;
    }

    function unregisterBarEditController(controller) {
        root.registerBarEditController("", controller);
    }

    function barEditControllerFor(screenName) {
        return (root.editBarControllers[screenName] ?? []).find(c => c && c.usable) ?? null;
    }
    property bool editBarMenuOpen: false
    property string editBarMenuScreenName: ""
    property var editBarMenuController: null
    property int editBarMenuBucket: -1
    property int editBarMenuIndex: -1
    property bool editBarMenuCentered: false
    property real editBarMenuX: 0
    property real editBarMenuY: 0
    property real editBarMenuWindowWidth: 0
    property real editBarMenuWindowHeight: 0

    function openEditBarMenu(screenName, controller, bucket, index, centered, x, y, windowWidth, windowHeight) {
        if (!root.editMode)
            return;
        root.closeDesktopMenu();
        root.closeEditWidgetMenu();
        root.editBarMenuScreenName = screenName;
        root.editBarMenuController = controller;
        root.editBarMenuBucket = bucket;
        root.editBarMenuIndex = index;
        root.editBarMenuCentered = centered;
        root.editBarMenuX = x;
        root.editBarMenuY = y;
        root.editBarMenuWindowWidth = windowWidth;
        root.editBarMenuWindowHeight = windowHeight;
        root.editBarMenuOpen = true;
    }

    function closeEditBarMenu() {
        root.editBarMenuOpen = false;
        root.editBarMenuController = null;
    }

    // ── Bar widget name on hover ──────────────────────────────────────────
    // Several bar widgets are a bare icon, and while Edit Mode is on the idle
    // ones are standing in for something that is not happening, so the name is
    // worth having under the pointer. It cannot be a tooltip drawn in the bar:
    // Edit Mode's toolbar sits right under the bar on a surface of its own and
    // covers it. The bar reports which widget is hovered and where, and the
    // chrome draws the label on the surface that is on top.
    property var editBarHoverSlot: null
    property string editBarHoverName: ""
    property string editBarHoverScreenName: ""
    property real editBarHoverX: 0
    property real editBarHoverY: 0
    property real editBarHoverWindowWidth: 0
    property real editBarHoverWindowHeight: 0
    readonly property bool editBarHoverShown: root.editBarHoverSlot !== null && root.editBarHoverName.length > 0

    function showEditBarHover(slot, screenName, name, x, y, windowWidth, windowHeight) {
        if (!root.editMode || root.editBarDragActive)
            return;
        root.editBarHoverName = name;
        root.editBarHoverScreenName = screenName;
        root.editBarHoverX = x;
        root.editBarHoverY = y;
        root.editBarHoverWindowWidth = windowWidth;
        root.editBarHoverWindowHeight = windowHeight;
        root.editBarHoverSlot = slot;
    }

    function clearEditBarHover(slot) {
        // Only whoever put the label up may take it down: crossing from one
        // widget straight onto the next fires the arrival before the departure,
        // and the departure would otherwise clear the label just raised.
        if (slot !== null && root.editBarHoverSlot !== slot)
            return;
        root.editBarHoverSlot = null;
    }

    function openEditWidgetMenu(canvas, instanceId, screenName, x, y) {
        if (!root.editMode)
            return;
        root.closeDesktopMenu();
        root.closeEditBarMenu();
        root.editWidgetMenuCanvas = canvas;
        root.editWidgetMenuInstanceId = instanceId;
        root.editWidgetMenuScreenName = screenName;
        root.editWidgetMenuX = x;
        root.editWidgetMenuY = y;
        root.editWidgetMenuOpen = true;
    }

    function closeEditWidgetMenu() {
        root.editWidgetMenuOpen = false;
        root.editWidgetMenuCanvas = null;
        root.editWidgetMenuInstanceId = "";
    }

    // The entry and the exit as ONE animated scalar. The desktop lives on two
    // layer surfaces (the wallpaper and the widgets, two scene graphs) and the
    // chrome framing it on a third; all three derive their geometry from this
    // number, so a Behavior anywhere else would be two values that have to
    // agree - and the frames where they do not are the ones where the chrome
    // frames a rectangle the desktop is not at. `elementMove` whole, not an
    // enter/exit tier: those carry alwaysRunToEnd, and a mode toggled twice
    // inside its own duration would finish arriving before it started leaving.
    property real editProgress: root.editMode ? 1 : 0
    Behavior on editProgress {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMove.numberAnimation.createObject(root)
    }

    // Which face of the desktop the viewport shows: a FILTER, never a mode of
    // its own - one entry, one exit ladder. The Lockscreen tab arrives with
    // stage 7b; until then this only ever holds the desktop.
    property string editTab: EditModeLogic.desktopTab
    readonly property bool editLockPreview: root.editMode && root.editTab === EditModeLogic.lockscreenTab
    // The AOD tab: the lock's layout again (the AOD keeps the lock's widgets where
    // the lock keeps them), on black and in grey, or the AOD's own clock instead.
    readonly property bool editAodPreview: root.editMode && root.editTab === EditModeLogic.aodTab
    // Either face that places widgets where the lock does.
    readonly property bool editLockLayout: root.editLockPreview || root.editAodPreview
    property real editAodProgress: root.editAodPreview ? 1 : 0
    Behavior on editAodProgress {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMove.numberAnimation.createObject(root)
    }
    // The tab's own scalar, beside the boolean rather than instead of it.
    //
    // The Lockscreen tab is a FILTER on the same desktop, and flipping it used
    // to swap two faces in one frame: the lock's islands appeared and vanished
    // with the Loader that builds them, which is the one part of the mode that
    // arrived without any motion at all. Everything else about the swap was
    // already animated - the widgets fade on their own `opacity` Behavior, the
    // wallpaper's blur, wash and vignette each ramp their own - so the tab
    // needed a scalar to fade the surface ON, and to keep it alive long enough
    // to fade it back OFF.
    property real editTabProgress: root.editLockPreview ? 1 : 0
    Behavior on editTabProgress {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(root)
    }
    // "The lock's LOOK is on screen": the real lock session or the preview of
    // it. The one derivation the theme sites are meant to read, so the preview
    // can never show the lock's wallpaper under the desktop's palette.
    readonly property bool lockLookActive: root.screenLocked || root.editLockLayout
    // The lock's look on ONE screen. The real lock is every screen; Edit
    // Mode's preview is only the screen being edited. Read globally, the
    // other monitor ran the lock's blur, vignette, widget layout and bar
    // transition for a tab it does not show - every window on both screens
    // redrew on each tab switch. Theme sites stay on lockLookActive: there is
    // one palette.
    function lockLookFor(screenName) {
        return root.screenLocked || (root.editLockLayout && root.editModeMonitor === screenName);
    }
    // The bars' lock transition per screen. The progress is one animated
    // scalar, so the screen a preview belongs to is latched while it runs and
    // kept until the bars are back: unlatched the moment the tab flips, the
    // other screens would snap to the progress mid-fade.
    property string _lockBarPreviewScreen: ""
    function _latchLockBarPreviewScreen() {
        if (root.editLockLayout && !root.screenLocked)
            root._lockBarPreviewScreen = root.editModeMonitor;
    }
    onEditLockLayoutChanged: root._latchLockBarPreviewScreen()
    onEditModeMonitorChanged: root._latchLockBarPreviewScreen()
    onLockBarTransitionProgressChanged: {
        if (root.lockBarTransitionProgress === 0 && !root.editLockLayout)
            root._lockBarPreviewScreen = "";
    }
    function lockBarProgressFor(screenName) {
        if (root.screenLocked || root.lockEdgeProgress > 0)
            return root.lockEdgeProgress;
        if (root._lockBarPreviewScreen !== "" && screenName !== root._lockBarPreviewScreen)
            return 0;
        return root.lockBarTransitionProgress;
    }

    // The edge each dock occupies, published by the dock window itself
    // (screen name -> { side, thickness }). The dock is the one place that
    // knows its padding and style, so the mode's viewport reads this rather
    // than deriving the dock's size a second time.
    property var dockInsets: ({})
    // Live visible width of the vertical bar per monitor (0 when auto-hidden,
    // Appearance.sizes.verticalBarWindowWidth when revealed). Sidebars on the
    // same edge follow this live so they sit at the screen edge while the bar
    // is hidden and slide aside as it reveals.
    property var verticalBarVisibleWidths: ({})
    function setVerticalBarVisibleWidth(screenName, width) {
        if (!screenName)
            return;
        const clamped = Math.max(0, width || 0);
        if (root.verticalBarVisibleWidths[screenName] === clamped)
            return;
        const next = Object.assign({}, root.verticalBarVisibleWidths);
        next[screenName] = clamped;
        root.verticalBarVisibleWidths = next;
    }
    function verticalBarVisibleWidthFor(screenName) {
        if (!BarPlacement.vertical || !root.barOpen)
            return 0;
        if (screenName && root.verticalBarVisibleWidths[screenName] !== undefined)
            return root.verticalBarVisibleWidths[screenName];
        return Config.options?.bar?.autoHide?.enable ? 0 : Appearance.sizes.verticalBarWindowWidth;
    }
    // Live visible height of the horizontal bar per monitor (0 when auto-hidden,
    // Appearance.sizes.barHeight when revealed). Popups and notifications follow
    // this live so they sit at the screen edge while the bar is hidden and slide
    // aside as it reveals.
    property var horizontalBarVisibleHeights: ({})
    function setHorizontalBarVisibleHeight(screenName, height) {
        if (!screenName)
            return;
        const clamped = Math.max(0, height || 0);
        if (root.horizontalBarVisibleHeights[screenName] === clamped)
            return;
        const next = Object.assign({}, root.horizontalBarVisibleHeights);
        next[screenName] = clamped;
        root.horizontalBarVisibleHeights = next;
    }
    function horizontalBarVisibleHeightFor(screenName) {
        if (BarPlacement.vertical || !root.barOpen)
            return 0;
        if (screenName && root.horizontalBarVisibleHeights[screenName] !== undefined)
            return root.horizontalBarVisibleHeights[screenName];
        return BarInteraction.autoHide ? 0 : Appearance.sizes.barHeight;
    }
    // `reserved` is the exclusive zone the dock holds for windows right now: its
    // thickness while pinned and revealed, 0 otherwise. A surface that ignores the
    // compositor's zones reads it to stay clear of the dock the way zone-respecting
    // ones do. `shown` is the thickness a full-width tray covers right now, pinned
    // or not: the top layer paints that tray as part of the wrapped frame.
    // `length` is the dock's extent along its edge (0: unknown).
    // `concave` is the radius of the full-width rounded style's inward corners, which the
    // top layer draws at the ends of that tray.
    function setDockInset(screenName, side, thickness, reserved, shown, concave, revealed, blurExtent, length) {
        if (!screenName)
            return;
        const next = Object.assign({}, root.dockInsets);
        if (!side || !(thickness > 0))
            delete next[screenName];
        else
            next[screenName] = {
                "side": side,
                "thickness": thickness,
                "reserved": reserved > 0 ? reserved : 0,
                "shown": shown > 0 ? shown : 0,
                "concave": concave > 0 ? concave : 0,
                "revealed": !!revealed,
                "blurExtent": blurExtent > 0 ? blurExtent : thickness,
                "length": length > 0 ? length : 0
            };
        root.dockInsets = next;
    }

    // A connected sidebar pushes a pinned vertical dock, but the dock is its own layer
    // surface and the compositor pairs its frames with the top layer's a tick apart:
    // followed live, it flickered beside the sliding sidebar. For the slide the dock
    // hands a snapshot of itself to the top layer, which draws it glued to the sidebar
    // (screen name -> { url, side, inset, y, width, height }; inset is the gap between
    // the screen edge and the dock at rest). The top layer answers in dockPushCopyShown
    // once a frame with the copy is on screen, and only then does the real dock hide.
    property var dockPushCopies: ({})
    property var dockPushCopyShown: ({})
    function setDockPushCopy(screenName, copy) {
        if (!screenName)
            return;
        const next = Object.assign({}, root.dockPushCopies);
        if (copy)
            next[screenName] = copy;
        else
            delete next[screenName];
        root.dockPushCopies = next;
        if (!copy)
            root.setDockPushCopyShown(screenName, false);
    }
    function setDockPushCopyShown(screenName, shown) {
        if (!screenName || !!root.dockPushCopyShown[screenName] === shown)
            return;
        const next = Object.assign({}, root.dockPushCopyShown);
        if (shown)
            next[screenName] = true;
        else
            delete next[screenName];
        root.dockPushCopyShown = next;
    }

    // Screens whose top layer paints the wrapped frame's band under a top/bottom dock
    // (screen name -> true). The dock leaves its tray to the band there: Hyprland blurs
    // every surface on its own, so a tray of its own never matched the frame beside it,
    // and stacked on the band the translucent fill read as a second, darker shade.
    property var dockBandScreens: ({})
    function setDockBand(screenName, banded) {
        if (!screenName || !!root.dockBandScreens[screenName] === banded)
            return;
        const next = Object.assign({}, root.dockBandScreens);
        if (banded)
            next[screenName] = true;
        else
            delete next[screenName];
        root.dockBandScreens = next;
    }
    // While search lifts the top layer to Overlay, over the dock, the frame keeps the band's
    // shape and its rounded joins but leaves the band itself hollow (screen name -> the
    // frame's colour), and the dock fills its tray with that colour. Dropping the band
    // instead flattened the joins and swapped two surfaces in one frame (a flicker).
    property var dockBandCover: ({})
    function setDockBandCover(screenName, color) {
        if (!screenName)
            return;
        const next = Object.assign({}, root.dockBandCover);
        if (color)
            next[screenName] = color;
        else if (next[screenName] === undefined)
            return;
        else
            delete next[screenName];
        root.dockBandCover = next;
    }

    // What the Dynamic Island bar style really occupies of its edge, published by the
    // real bar window (screen name -> { edge, extent, reserve }). The style reserves a
    // full strip for windows but draws only a pill centred in it, so a full-width dock
    // reads this to take the strip back where the pill is not.
    //   extent  the pill's length along the edge, concave fillets included
    //   reserve the strip's thickness beyond the wrapped frame's own ring
    property var barIslands: ({})
    function setBarIsland(screenName, edge, extent, reserve) {
        if (!screenName)
            return;
        const prev = root.barIslands[screenName];
        if (!edge || !(extent > 0)) {
            if (!prev)
                return;
            const gone = Object.assign({}, root.barIslands);
            delete gone[screenName];
            root.barIslands = gone;
            return;
        }
        // Whole pixels: the pill's height follows widgets that animate, and every
        // publish wakes each dock's sizing.
        const e = Math.round(extent);
        const r = Math.round(reserve);
        if (prev && prev.edge === edge && prev.extent === e && prev.reserve === r)
            return;
        const next = Object.assign({}, root.barIslands);
        next[screenName] = { "edge": edge, "extent": e, "reserve": r };
        root.barIslands = next;
    }

    // The live docks, newest last: the Settings dock preview reads the first one's
    // model (`modelItems`) and helpers instead of deriving the dock's contents again.
    property var dockContents: []
    function registerDockContent(item) {
        if (item && root.dockContents.indexOf(item) < 0)
            root.dockContents = root.dockContents.concat([item]);
    }
    function unregisterDockContent(item) {
        root.dockContents = root.dockContents.filter(entry => entry !== item);
    }

    // The screen a right-click asked the mode for, read once by the entry
    // below and cleared there: the menu knows which desktop or bar was
    // clicked, and it is not always the focused one.
    // ── Edit Mode as a guided step ────────────────────────────────────────
    // The Welcome hosts one on its bar step: the mode runs for real and the
    // Welcome sits beside it as the guide. Two things behave differently while
    // this is on — the toolbar's Done means "next step of the guide" rather
    // than "close the mode", and the chrome shows the tour of its own toolbar.
    property bool editGuideActive: false
    // The Welcome, stepped aside. While it guides a live Edit Mode a
    // full-size window sits on top of the thing it is guiding, so it collapses
    // to a pill beside the toolbar. Here rather than in the window because the
    // pill is a layer surface of its own — a window cannot place itself on a
    // Wayland desktop, and a layer surface can.
    property bool welcomeCollapsed: false
    // Done, while a guide is hosting the session. Whoever set the flag answers
    // it; the chrome only reports the press.
    signal editGuideDoneRequested()
    // The toolbar's rectangle on the edited screen, in that screen's
    // coordinates, published by the chrome. A surface that is not the chrome —
    // the Welcome's collapsed pill — has no other way to sit beside it.
    property rect editToolbarRect: Qt.rect(0, 0, 0, 0)

    property string _editRequestedMonitor: ""
    // Whether this entry leaves the workspace where it found it. The mode
    // normally parks the desktop on an empty workspace because windows cover
    // the thing being edited — but the Welcome is itself that window, and
    // parking away from it takes the guide off the screen it is guiding.
    property bool _editKeepWorkspace: false

    // Emitted just before `editMode` turns true, so work that has to be done
    // before the mode's entrance animation starts (the chrome compiling its
    // surface on the first entry) runs ahead of `editProgress` moving.
    signal editModeOpening()

    function openEditMode(monitor = "", keepWorkspace = false) {
        if (root.editMode)
            return;
        // Nothing to edit without a desktop, and nothing to see while the
        // lock or media mode holds the screen.
        if (!Config.options.background.enable || root.screenLocked || root.mediaModeActive)
            return;
        // Full-screen modes over the same desktop close first rather than
        // having the mode layered under them.
        root.closeOverview();
        root.sessionOpen = false;
        root._editRequestedMonitor = monitor;
        root.editModeMonitor = monitor !== "" ? monitor
            : (Hyprland.focusedMonitor?.name ?? Quickshell.primaryScreen?.name ?? "");
        root._editKeepWorkspace = keepWorkspace;
        root.editModeOpening();
        root.editMode = true;
    }

    // A right-click's way in: the mode, with the drawer already showing the
    // catalogue for what was clicked. Also the way to change catalogues when
    // the mode is already on, which is what a second right-click does.
    function openEditCatalogue(section, screenName = "", page = "", keepWorkspace = false) {
        root.editDrawerSection = section;
        root.editDrawerPage = page;
        root.openEditMode(screenName, keepWorkspace);
        if (!root.editMode)
            return;
        // The bar and the dock are no part of the lock's face: asking for one
        // of them from the lock preview means the desktop.
        if (root.editLockPreview && section !== "widgets" && section !== "lock")
            root.editTab = EditModeLogic.desktopTab;
        if (root.editAodPreview && section !== "widgets" && section !== "aod")
            root.editTab = EditModeLogic.desktopTab;
        root.editDrawerOpen = true;
    }

    function closeEditMode() {
        root.editMode = false;
    }

    // The hand-off out of the mode. Settings is a window: it would open on
    // the workspace the mode parked the desktop on, under the mode's chrome,
    // so the mode closes first.
    function openSettingsFromEditMode(pageId, subPageId, sectionId) {
        if (root.editMode)
            root.closeEditMode();
        root.openSettingsPage(pageId, subPageId, sectionId);
    }

    // The wallpaper selector is a layer surface like the mode's own chrome,
    // so it opens over the mode and the mode stays: pick a wallpaper, keep
    // editing. A click back on the chrome or the desktop dismisses it.
    function openWallpaperSelectorFromEditMode(target = "desktop") {
        root.wallpaperSelectorTarget = target;
        root.wallpaperSelectorOpen = true;
    }

    function toggleEditMode() {
        if (root.editMode)
            root.closeEditMode();
        else
            root.openEditMode();
    }

    // Another screen, without the round trip: the mode is one screen at a
    // time (decision D4), so moving it is an exit and a fresh entry. The
    // entry waits for the exit's animation, since a mode that is still on
    // the way out refuses to open.
    property string _editReopenMonitor: ""
    // The Wallpaper catalogue survives the hop: going from one screen's
    // picture to the next is the whole point of having one per screen, and
    // the exit would otherwise close the panel on the way.
    property string _editReopenPage: ""
    property bool _editReopenWallpaper: false
    function switchEditMonitor(monitorName) {
        if (!root.editMode || !monitorName || monitorName === root.editModeMonitor)
            return;
        root._editReopenMonitor = monitorName;
        root._editReopenWallpaper = root.editDrawerOpen && root.editDrawerSection === "wallpaper"
            && !root.editLockLayout;
        root._editReopenPage = root._editReopenWallpaper ? root.editDrawerPage : "";
        root.closeEditMode();
        editReopenTimer.restart();
    }
    Timer {
        id: editReopenTimer
        interval: Appearance.reducedMotion ? 50 : Appearance.animation.elementMove.duration + 80
        repeat: false
        onTriggered: {
            const monitor = root._editReopenMonitor;
            const wallpaper = root._editReopenWallpaper;
            const page = root._editReopenPage;
            root._editReopenMonitor = "";
            root._editReopenWallpaper = false;
            root._editReopenPage = "";
            if (monitor === "")
                return;
            if (wallpaper)
                root.openEditCatalogue("wallpaper", monitor, page);
            else
                root.openEditMode(monitor);
        }
    }

    function _enterEditMode() {
        root.editTab = EditModeLogic.desktopTab;
        root.editModeMonitor = root._editRequestedMonitor !== "" ? root._editRequestedMonitor
            : (Hyprland.focusedMonitor?.name ?? Quickshell.primaryScreen?.name ?? "");
        root._editRequestedMonitor = "";
        root._editKnownWindows = new Set(Array.from(HyprlandData.windowList ?? []).map(w => w.address));
        // Panels covering the desktop being edited close, and stay closed: the
        // sidebar open handlers refuse them for the length of the mode.
        root.policiesPanelOpen = false;
        root.dashboardPanelOpen = false;
        root.mediaControlsOpen = false;
        root._editWorkspaceGuardArmed = false;
        editWorkspaceGuardTimer.stop();
        if (!root._editKeepWorkspace) {
            root._editClearWorkspace();
            editWorkspaceGuardTimer.restart();
        }
    }

    function _leaveEditMode() {
        root._editWorkspaceGuardArmed = false;
        editWorkspaceGuardTimer.stop();
        root._editKeepWorkspace = false;
        root.closeEditWidgetMenu();
        root.closeEditBarMenu();
        root.closeDesktopMenu();
        root.clearEditBarHover(null);
        root.editBarDragActive = false;
        // The drawer and its drop hint are the mode's: one left open would
        // greet the next entry mid-slide.
        root.editDrawerOpen = false;
        root.editDrawerSection = "widgets";
        root.editDrawerPage = "";
        root.editDrawerDropScreen = "";
        // The lock now owns every monitor's workspace - it parks them itself
        // and restores its own record on unlock - so a restore fired here
        // would fight it. The saved pair waits for the unlock instead.
        if (root.screenLocked)
            return;
        root._editRestoreWorkspace();
    }

    // ---- the workspace under the mode ------------------------------------
    //
    // The mode can be entered over windows (the keybind), and windows cover
    // the desktop being edited. The lock's route: the focused monitor moves to
    // an empty workspace for the length of the mode and comes back on exit.
    // The empty workspace is the lock's own temp id for the workspace it
    // replaces (2147483647 - id), which the parallax and the workspace
    // indicator already map back to the real one, so nothing visibly jumps.
    // Pinned windows are ignored: they follow to the temp workspace anyway.
    property var lockSavedWorkspaces: ({})
    property var lockTempWorkspaces: ({})
    property int _editSavedWorkspace: 0
    property int _editTempWorkspace: 0
    property int _editActiveWorkspace: 0
    property bool _editWorkspaceGuardArmed: false

    Timer {
        id: editWorkspaceGuardTimer
        // Wait for _editClearWorkspace()'s hyprctl batch to land before
        // treating workspace changes on editModeMonitor as a user switch.
        interval: 550
        repeat: false
        onTriggered: {
            if (!root.editMode || root._editKeepWorkspace)
                return;
            root._editWorkspaceGuardArmed = true;
            root._checkEditWorkspaceSwitched();
        }
    }

    function _checkEditWorkspaceSwitched() {
        if (!root.editMode || root._editKeepWorkspace)
            return;
        const mon = root.editModeMonitor;
        if (mon === "")
            return;
        const mData = HyprlandData.monitors.find(m => m.name === mon);
        const ws = mData?.activeWorkspace?.id;
        if (ws === undefined || ws === null)
            return;
        if (!root._editWorkspaceGuardArmed) {
            if (root._editTempWorkspace !== 0 && ws === root._editTempWorkspace) {
                editWorkspaceGuardTimer.stop();
                root._editWorkspaceGuardArmed = true;
            }
            return;
        }
        const hasSpecial = (mData.specialWorkspace?.name ?? "") !== "";
        const switchedAway = root._editActiveWorkspace !== 0 && ws !== root._editActiveWorkspace;
        if (!hasSpecial && !switchedAway)
            return;
        const hasWindows = (HyprlandData.windowList ?? []).some(w => w.workspace?.id === ws && !w.pinned);
        if (hasSpecial || hasWindows) {
            // The user switched to another workspace that has windows (or
            // opened a special workspace over the canvas): exit edit mode
            // without yanking them back to the pre-edit workspace.
            root._editSavedWorkspace = 0;
            root._editTempWorkspace = 0;
            root._editActiveWorkspace = 0;
            root.editMode = false;
        }
    }

    Connections {
        target: HyprlandData
        enabled: root.editMode && !root._editKeepWorkspace

        function onMonitorsChanged() {
            root._checkEditWorkspaceSwitched();
        }
    }

    // The tablet's taskbar and app drawer stay in reach while editing, so an app can open
    // under the mode's chrome. It ends the mode, and comes back with the user when the
    // mode had parked the desktop on a workspace of its own. Dialogs the mode itself
    // opens (a picture for a widget) are not apps, and neither is what was already open.
    property var _editKnownWindows: null
    readonly property var _editDialogClasses: /^(xdg-desktop-portal.*|zenity|kdialog|org\.kde\.kdialog)$/i

    function _checkEditWindowOpened() {
        if (!root.editMode || root._editKeepWorkspace || !PanelFamily.isTablet)
            return;
        const windows = Array.from(HyprlandData.windowList ?? []);
        const known = root._editKnownWindows;
        root._editKnownWindows = new Set(windows.map(w => w.address));
        if (known === null)
            return;
        const ws = HyprlandData.monitors.find(m => m.name === root.editModeMonitor)?.activeWorkspace?.id;
        const opened = windows.find(w => !known.has(w.address) && !w.pinned && w.workspace?.id === ws
            && !root._editDialogClasses.test(w.class ?? "")
            && !(w.class === "org.quickshell" && (w.title ?? "").startsWith("File Chooser")));
        if (!opened)
            return;
        if (root._editSavedWorkspace !== 0 && ws === root._editTempWorkspace)
            Quickshell.execDetached(["hyprctl", "dispatch",
                `hl.dsp.window.move({ workspace = ${root._editSavedWorkspace}, follow = false, window = "address:${opened.address}" })`]);
        root.editMode = false;
    }

    Connections {
        target: HyprlandData
        enabled: root.editMode && PanelFamily.isTablet
        function onWindowListChanged() {
            root._checkEditWindowOpened();
        }
    }

    function _editClearWorkspace() {
        root._editSavedWorkspace = 0;
        root._editTempWorkspace = 0;
        root._editActiveWorkspace = 0;
        root._editActiveWorkspace = 0;
        const mon = root.editModeMonitor;
        if (mon === "")
            return;
        const mData = HyprlandData.monitors.find(m => m.name === mon);
        const ws = mData?.activeWorkspace?.id;
        if (ws === undefined || ws === null)
            return;
        root._editActiveWorkspace = ws;
        let batch = "";
        // A special workspace is summoned over the desktop; close it first,
        // as the lock does.
        const specName = mData.specialWorkspace?.name ?? "";
        if (specName !== "") {
            let clean = specName.startsWith("special:") ? specName.substring(8) : specName;
            if (!clean)
                clean = "special";
            batch += ` ; dispatch hl.dsp.focus {monitor="${mon}"} ; dispatch hl.dsp.workspace.toggle_special('${clean}')`;
        }
        // Already parked on a temp workspace (the lock's, or ours): nothing to
        // clear, and nothing of ours to restore.
        if (ws <= 1000000) {
            const hasWindows = (HyprlandData.windowList ?? []).some(w => w.workspace?.id === ws && !w.pinned);
            if (hasWindows) {
                const emptyMap = WorkspaceLockUtils.allocateEmptyWorkspaces({
                    monitors: [{
                        name: mon,
                        activeWorkspaceId: ws,
                        index: HyprlandData.workspaceMapIndex(mon)
                    }],
                    windowList: HyprlandData.windowList || [],
                    allMonitors: HyprlandData.monitors || [],
                    useWorkspaceMap: HyprlandData.workspaceMapActive,
                    workspaceMap: Config.options?.bar?.workspaces?.workspaceMap ?? [],
                    workspacesShown: Config.options?.bar?.workspaces?.shown || 10
                });
                const temp = emptyMap[mon] || (ws + 1);
                batch += ` ; dispatch hl.dsp.focus {monitor="${mon}"} ; dispatch hl.dsp.focus {workspace=${temp}}`;
                root._editSavedWorkspace = ws;
                root._editTempWorkspace = temp;
                root._editActiveWorkspace = temp;
            }
        }
        if (batch !== "")
            Quickshell.execDetached(["hyprctl", "--batch", batch.substring(3)]);
    }

    function _editRestoreWorkspace() {
        const mon = root.editModeMonitor;
        const saved = root._editSavedWorkspace;
        const temp = root._editTempWorkspace;
        root._editSavedWorkspace = 0;
        root._editTempWorkspace = 0;
        root._editActiveWorkspace = 0;
        if (saved === 0 || mon === "")
            return;
        // Only put back a monitor still parked where the entry left it: a
        // user who switched workspaces during the mode has moved on. The saved
        // id is accepted too, because HyprlandData refreshes asynchronously
        // and a mode left within that window still reads the pre-entry state;
        // focusing a workspace the monitor is already on is a no-op.
        const mData = HyprlandData.monitors.find(m => m.name === mon);
        const current = mData?.activeWorkspace?.id ?? 0;
        if (current !== temp && current !== saved)
            return;
        Quickshell.execDetached(["hyprctl", "--batch", `dispatch hl.dsp.focus {monitor="${mon}"} ; dispatch hl.dsp.focus {workspace=${saved}}`]);
    }

    Timer {
        id: editUnlockRestoreTimer
        // After the lock's own restore (Lock.qml waits 450 ms for its zoom-in
        // before dispatching), so the two batches never race.
        interval: 800
        repeat: false
        onTriggered: root._editRestoreWorkspace()
    }

    Connections {
        target: root

        // Anything that takes the desktop off the screen ends the mode: the
        // lock repurposes the background as its own backdrop, the overview and
        // the session menu cover it, media mode promotes the wallpaper over
        // everything, and Connect mode rebuilds the bar the mode will edit.
        function onScreenLockedChanged() {
            root.lockHoverScreen = "";
            // The lock grabs the keyboard, so the Super release from Super+L
            // never reaches the workspaceNumber shortcut and superDown latches.
            root.superDown = false;
            if (root.screenLocked) {
                root._lockBarPreviewScreen = "";
                root.editMode = false;
                return;
            }
            if (root._editSavedWorkspace !== 0)
                editUnlockRestoreTimer.restart();
        }

        function onOverviewOpenChanged() {
            if (root.overviewOpen)
                root.editMode = false;
        }

        function onSessionOpenChanged() {
            if (root.sessionOpen)
                root.editMode = false;
        }

        function onMediaModeActiveChanged() {
            if (root.mediaModeActive) {
                root.editMode = false;
            } else if (root.mediaModeActivatedKeepAwake) {
                root.mediaModeActivatedKeepAwake = false;
                if (Idle.inhibit && !Idle.timed)
                    Idle.toggleInhibit(false);
            }
        }

        function onConnectModeActiveChanged() {
            if (root.connectModeActive) {
                if (PresetTransition.active || Config.applyingExternal) {
                    // Switching to a Connect-mode preset while in Edit Mode:
                    // keep Edit Mode open so the session is not dropped mid-swap
                    // (which also avoids tearing down EditModeChromeSurface and
                    // running workspace restore right next to TopLayer creation).
                    root.editBarMenuOpen = false;
                    root.editBarDragActive = false;
                    root.clearEditBarHover(null);
                    return;
                }
                root.editMode = false;
            }
        }
    }

    // Undo and redo, as two stacks of {undo, redo} closures. Closures rather
    // than diffs: each commit site knows how to reverse and replay its own
    // store write, and no one serialiser covers every store the mode edits.
    // The stacks are reassigned, never mutated in place - a `property var`
    // only notifies on reassignment, so an in-place push would leave every
    // observer of `editCanUndo` reading a depth that never moves.
    property var editUndoStack: []
    property var editRedoStack: []
    readonly property bool editCanUndo: editUndoStack.length > 0
    readonly property bool editCanRedo: editRedoStack.length > 0

    // While a batch is open, pushes collect; closing it folds them into ONE
    // entry, so a gesture that commits several writes (a group drag, a burst
    // of arrow keys, a resize with its re-centre) is one Ctrl+Z. Undo replays
    // a batch backwards and redo forwards: three arrow steps on one widget
    // push "back to 36", "back to 48", "back to 60", and reversing them in
    // push order would leave the widget at 60.
    property var _editHistoryBatch: null
    property bool _editHistoryReplaying: false
    // Sent before an undo or redo: a store still holding an edit it has not
    // written yet (a run of wheel steps waiting for its timer) writes it now,
    // so Ctrl+Z takes that edit back instead of reverting under it.
    signal editHistoryWillReplay()

    property int _editHistoryBatchDepth: 0

    function editHistoryBeginBatch() {
        if (root._editHistoryBatch === null)
            root._editHistoryBatch = [];
        root._editHistoryBatchDepth++;
    }

    function editHistoryEndBatch() {
        if (root._editHistoryBatchDepth > 0)
            root._editHistoryBatchDepth--;
        if (root._editHistoryBatchDepth > 0)
            return;
        const entries = root._editHistoryBatch;
        root._editHistoryBatch = null;
        if (entries === null || entries.length === 0)
            return;
        if (entries.length === 1) {
            root._editHistoryCommit(entries[0]);
            return;
        }
        root._editHistoryCommit({
            "undo": () => {
                for (let i = entries.length - 1; i >= 0; i--)
                    entries[i].undo();
            },
            "redo": () => {
                for (let i = 0; i < entries.length; i++)
                    entries[i].redo();
            }
        });
    }

    // entry: {undo: function, redo: function}. Recorded only while the mode
    // is on, and never while a replay runs - an undo that re-recorded the
    // write it reverses would never converge.
    function editHistoryPush(entry) {
        if (!root.editMode || root._editHistoryReplaying)
            return;
        if (!entry || typeof entry.undo !== "function" || typeof entry.redo !== "function")
            return;
        if (root._editHistoryBatch !== null) {
            root._editHistoryBatch.push(entry);
            return;
        }
        root._editHistoryCommit(entry);
    }

    // A new edit invalidates the redo stack: what it held was a future the
    // user has now diverged from.
    function _editHistoryCommit(entry) {
        root.editUndoStack = EditModeLogic.undoPush(root.editUndoStack, entry);
        root.editRedoStack = [];
    }

    function editUndo() {
        root.editHistoryWillReplay();
        if (root._editHistoryBatch !== null)
            root.editHistoryEndBatch();
        const popped = EditModeLogic.undoPop(root.editUndoStack);
        root.editUndoStack = popped.stack;
        if (popped.entry === null)
            return;
        root._editHistoryReplay(popped.entry.undo);
        root.editRedoStack = EditModeLogic.undoPush(root.editRedoStack, popped.entry);
    }

    function editRedo() {
        root.editHistoryWillReplay();
        const popped = EditModeLogic.undoPop(root.editRedoStack);
        root.editRedoStack = popped.stack;
        if (popped.entry === null)
            return;
        root._editHistoryReplay(popped.entry.redo);
        root.editUndoStack = EditModeLogic.undoPush(root.editUndoStack, popped.entry);
    }

    function _editHistoryReplay(fn) {
        root._editHistoryReplaying = true;
        try {
            fn();
        } finally {
            root._editHistoryReplaying = false;
        }
    }

    function editHistoryClear() {
        root._editHistoryBatch = null;
        root.editUndoStack = [];
        root.editRedoStack = [];
    }

    onEditModeChanged: {
        if (root.editMode) {
            root._enterEditMode();
            return;
        }
        root._leaveEditMode();
        // Done means "stop": the history is about this session of the mode,
        // and a stack surviving it would let the next entry undo edits made
        // outside it.
        root.editHistoryClear();
    }

    function isScreenAllowedForBar(screen) {
        if (!screen || !root.barEnabled)
            return false;
        if (!Config.ready)
            return true;
        if (Config.options.bar.onlyShowOnSingleMonitor) {
            const target = Config.options.bar.singleMonitorName;
            if (!target || !Quickshell.screens.some(s => s.name === target))
                return Quickshell.screens.length > 0 && screen.name === Quickshell.screens[0].name;
            return screen.name === target;
        }
        const list = Config.options.bar.screenList;
        if (list && list.length > 0) {
            return list.includes(screen.name);
        }
        return true;
    }

    readonly property var allowedScreens: {
        if (!Config.ready)
            return Quickshell.screens;
        return Quickshell.screens.filter(screen => root.isScreenAllowedForBar(screen));
    }

    readonly property string effectiveLeftMonitor: {
        if (!Config.ready)
            return "";
        switch (Config.sidebarPosition) {
        case "default":
            return activeLeftSidebarMonitor;
        case "inverted":
            return activeRightSidebarMonitor;
        case "left":
            return policiesPanelOpen ? activeLeftSidebarMonitor : activeRightSidebarMonitor;
        case "right":
            return "";
        default:
            return activeLeftSidebarMonitor;
        }
    }

    readonly property string effectiveRightMonitor: {
        if (!Config.ready)
            return "";
        switch (Config.sidebarPosition) {
        case "default":
            return activeRightSidebarMonitor;
        case "inverted":
            return activeLeftSidebarMonitor;
        case "left":
            return "";
        case "right":
            return policiesPanelOpen ? activeLeftSidebarMonitor : activeRightSidebarMonitor;
        default:
            return activeRightSidebarMonitor;
        }
    }
    property string activeSearchMonitor: ""
    // The monitor the overview opened on, held while it is open and through its
    // close. The zoom, the window captures and the Real Gnome picker belong to
    // it, not to whichever monitor the pointer is over: following Hyprland's
    // focus moved the overview mid-gesture as soon as a dragged window crossed
    // to another monitor. Empty while nothing holds it; then the focused one.
    property string overviewMonitorLatch: ""
    readonly property string overviewMonitor: root.overviewMonitorLatch !== ""
        ? root.overviewMonitorLatch : (Hyprland.focusedMonitor?.name ?? "")
    Timer {
        id: overviewMonitorReleaseTimer
        // Outlives the close animation, so the closing zoom stays where it opened.
        interval: 1500
        onTriggered: {
            if (!root.overviewOpen)
                root.overviewMonitorLatch = "";
        }
    }
    property real activeSearchHeight: 0
    property real activeSearchWidth: 0
    property string activeSearchQuery: ""
    // Real Gnome overview: screen name -> the free area under the workspace
    // thumbnails (screen coordinates), where the wallpaper plane lands.
    property var realGnomeAreas: ({})
    // The screen that last measured its own area (the one holding the search): the
    // others derive theirs from it so every monitor's plane lands the same way.
    property string realGnomeAreaScreen: ""
    // Real Gnome opens on every monitor, not only the one under the pointer.
    readonly property bool realGnomeMirrored: Quickshell.screens.length > 1
        && (Config.options?.background?.overviewBackgroundStyle ?? "") === "real-gnome"
        && (Config.options?.background?.realGnomeAllMonitors ?? false)
        && !root.scrollingLayoutActive
        && !(Config.options?.background?.useBackgroundOverviewAlways ?? false)
    function realGnomeAreaFor(screenName) {
        const own = root.realGnomeAreas[screenName];
        const source = root.realGnomeAreaScreen;
        if (source === "" || source === screenName)
            return own;
        const sourceRect = root.realGnomeAreas[source];
        const sourceScreen = Quickshell.screens.find(s => s.name === source);
        const screen = Quickshell.screens.find(s => s.name === screenName);
        if (!sourceRect || !sourceScreen || !screen)
            return own;
        const monitors = HyprlandData.monitors ?? [];
        const sourceReserved = monitors.find(m => m.name === source)?.reserved ?? [0, 0, 0, 0];
        const reserved = monitors.find(m => m.name === screenName)?.reserved ?? [0, 0, 0, 0];
        const topInset = sourceRect.y - sourceReserved[1];
        const bottomInset = (sourceScreen.height - sourceReserved[3]) - (sourceRect.y + sourceRect.height);
        return Qt.rect(reserved[0], reserved[1] + topInset,
            screen.width - reserved[0] - reserved[2],
            screen.height - reserved[1] - reserved[3] - topInset - bottomInset);
    }
    function setRealGnomeArea(screenName, rect) {
        root.realGnomeAreaScreen = screenName;
        const current = root.realGnomeAreas[screenName];
        if (current && Math.abs(current.x - rect.x) < 0.5 && Math.abs(current.y - rect.y) < 0.5
                && Math.abs(current.width - rect.width) < 0.5 && Math.abs(current.height - rect.height) < 0.5)
            return;
        const next = Object.assign({}, root.realGnomeAreas);
        next[screenName] = rect;
        root.realGnomeAreas = next;
        const stored = Persistent.states.overview?.realGnomeAreas?.[screenName];
        if (!stored || Math.abs(stored.x - rect.x) >= 0.5 || Math.abs(stored.y - rect.y) >= 0.5
                || Math.abs(stored.width - rect.width) >= 0.5 || Math.abs(stored.height - rect.height) >= 0.5) {
            const saved = Object.assign({}, Persistent.states.overview.realGnomeAreas);
            saved[screenName] = { x: rect.x, y: rect.y, width: rect.width, height: rect.height };
            Persistent.states.overview.realGnomeAreas = saved;
        }
    }
    // Real Gnome window picker: screen name -> [{ address, title, x, y, width, height }]
    // of each window's slot at full open (screen coordinates), and the window
    // the pointer is over, shared by the capture layer and the overview's input.
    property var realGnomePickerSlots: ({})
    function setRealGnomePickerSlots(screenName, slots) {
        const next = Object.assign({}, root.realGnomePickerSlots);
        next[screenName] = slots;
        root.realGnomePickerSlots = next;
    }
    property string realGnomeHoveredWindow: ""
    // Real Gnome workspace slide: the plane's wallpaper exactly as the background draws
    // it (screen name -> { source, x, y, width, height, decodeWidth, decodeHeight, mipmap },
    // unscaled screen coordinates), so the strip's cards paint the same pixels; and the
    // screen whose plane steps aside while the cards carry the whole strip.
    property var realGnomePlaneWallpapers: ({})
    function setRealGnomePlaneWallpaper(screenName, value) {
        const current = root.realGnomePlaneWallpapers[screenName];
        if (current && JSON.stringify(current) === JSON.stringify(value))
            return;
        const next = Object.assign({}, root.realGnomePlaneWallpapers);
        next[screenName] = value;
        root.realGnomePlaneWallpapers = next;
    }
    // Screens whose plane is hidden while the strip's cards carry the workspaces.
    property var realGnomePlaneHiddenScreens: ({})
    function setRealGnomePlaneHidden(screenName, hidden) {
        if (Boolean(root.realGnomePlaneHiddenScreens[screenName]) === hidden)
            return;
        const next = Object.assign({}, root.realGnomePlaneHiddenScreens);
        if (hidden)
            next[screenName] = true;
        else
            delete next[screenName];
        root.realGnomePlaneHiddenScreens = next;
    }
    // Real Gnome window drag. The held window (hidden at its slot), the screen it is
    // being dragged over, how many workspaces that screen's strip is previewed away
    // from its active one (a real switch would end the drag, so it only happens on
    // drop), and the workspace a drop is switching to, so the strip lands there
    // without sliding again. The proxy is drawn by every monitor's picker from one
    // rect in global (layout) coordinates.
    property string realGnomeDraggedWindow: ""
    property string realGnomePressedWindow: ""
    // "", "drag" (held), "return" (springing back to its slot) or "drop" (landed elsewhere).
    property string realGnomeDragPhase: ""
    property string realGnomeDragTargetScreen: ""
    property int realGnomeDragShift: 0
    property int realGnomeDragCommitWs: 0
    property string realGnomeDragCommitScreen: ""
    property rect realGnomeDragRect: Qt.rect(0, 0, 0, 0)
    property real realGnomeDragOpacity: 1.0
    property real realGnomeDragScale: 1.0
    // Gnome-like overviews: the focused monitor's zoom waits at 0 until the window
    // captures have a frame and Hyprland has hidden the real windows under them.
    property bool overviewZoomHeld: false
    // Search panels are lazy and may be hosted on any monitor. Keep a small
    // transient intent here so callers do not need to know which SearchWidget
    // instance will render it.
    property string searchPendingPanel: ""
    property string searchPendingPanelQuery: ""
    property int searchPanelNavigationRequest: 0
    // A search result snapshot belongs to the File Browser surface, not to a
    // second LauncherSearch provider. The monotonically increasing request lets
    // a kept-alive panel consume each transient handoff exactly once.
    property var fileBrowserSearchResults: []
    property string fileBrowserSearchQuery: ""
    property int fileBrowserSearchRequest: 0
    property bool searchDropActive: false
    property real searchDropExclusionX: 0
    property real searchDropExclusionY: 0
    property real searchDropExclusionWidth: 0
    property real searchDropExclusionHeight: 0
    property real searchDropTopRadius: 0
    property real searchDropBottomRadius: 0

    property bool osdDropActive: false
    property real osdDropExclusionX: 0
    property real osdDropExclusionY: 0
    property real osdDropExclusionWidth: 0
    property real osdDropExclusionHeight: 0
    property real osdDropTopRadius: 0
    property real osdDropBottomRadius: 0

    property string osdCurrentIndicator: "volume"
    // What the "toggle" OSD indicator draws: { icon, label, state: "on" | "off" | "", caption }.
    property var osdPill: ({ icon: "", label: "", state: "", caption: "" })
    // A pill asked for over IPC (`osd pill`); OnScreenDisplay decides whether it shows.
    signal osdPillRequested(string icon, string label, string state)
    // A plain notice that names its sender: the Tuner style prints `caption` above `label`.
    signal osdNoticeRequested(string icon, string caption, string label)
    property string osdProtectionMessage: ""
    signal osdInteraction
    property bool policiesExtended: false
    property bool policiesPinned: false
    property bool policiesDetached: false

    // Bluetooth connection OSD override
    property bool blockVolumeOsdForBluetooth: false
    Connections {
        target: BluetoothStatus
        ignoreUnknownSignals: true
        function onDeviceConnected(device) {
            root.blockVolumeOsdForBluetooth = true;
            blockOsdTimer.restart();
        }
        function onDeviceDisconnected(device) {
            root.blockVolumeOsdForBluetooth = true;
            blockOsdTimer.restart();
        }
    }
    property Timer blockOsdTimer: Timer {
        id: blockOsdTimer
        interval: 4000
        onTriggered: root.blockVolumeOsdForBluetooth = false
    }

    // Bluetooth connection popup
    property bool bluetoothConnectionPopupOpen: false
    property var bluetoothConnectionPopupDevice: null

    // Floating Notch Bluetooth notification
    property var floatingNotchBtDevice: null
    property string floatingNotchBtAction: "connected"
    property bool floatingNotchBtNotifActive: false

    // LocalSend transfer popup
    property bool localSendPopupOpen: false
    /** A file arriving from the ii tools app ("Send to PC"); IiLinkService.transfer has it. */
    property bool phoneFilePopupOpen: false
    property var localSendPopupTransfer: null
    // Search's "Send with LocalSend" asks the dashboard to show its dialog. A
    // flag rather than a signal: the dashboard content may not exist until the
    // sidebar that hosts it opens, and it consumes the request once it does.
    property bool localSendDialogPending: false

    // Media Popup placement (transient, non-persistent)
    property rect mediaPopupRect: Qt.rect(0, 0, 0, 0)
    // Raw hover of the bar media widget. MediaControls owns the open debounce
    // and the close grace, exactly as StyledPopup does for the other popups.
    property bool mediaWidgetHovered: false

    function setMediaWidgetHovered(hovered) {
        root.mediaWidgetHovered = hovered;
    }

    // Color Picker Popup
    property bool colorPickerPopupOpen: false
    property string colorPickerPopupColor: ""

    function pickColor(hex) {
        if (hex && hex.startsWith("#")) {
            root.colorPickerPopupColor = hex;
            if (Config.options && Config.options.bar && Config.options.bar.tooltips && Config.options.bar.tooltips.enablePopups && Config.options.bar.tooltips.enableColorPickerPopup) {
                root.colorPickerPopupOpen = false;
                Qt.callLater(() => {
                    root.colorPickerPopupOpen = true;
                });
            }
        }
    }

    // Display modes popup (Win+P style: extend, duplicate, only on one screen)
    property bool displayModesPopupOpen: false

    function toggleDisplayModes() {
        root.displayModesPopupOpen = !root.displayModesPopupOpen;
    }

    function launchColorPicker() {
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "colorPickerLaunch", "trigger"]);
    }

    /// The mirror session the dock widget drives: scrcpy running either as a
    /// normal window or launched through KDE Connect's lifecycle.
    // Read only once the shell exists. Qt gives up on creating a component 10 levels
    // deep ("Component creation is recursing") and leaves that singleton without its
    // functions; read here at creation, the phone services sat at the end of
    // Config > Appearance > BarInteraction > GlobalStates and used the rest of it up.
    readonly property bool phoneMirrorRunning: root._phoneServicesWanted
        && (PhoneScrcpyService.mirrorRunning || KdeConnectService.scrcpyRunning)
    property bool _phoneServicesWanted: false
    Timer {
        interval: 0
        running: true
        onTriggered: root._phoneServicesWanted = true
    }

    IpcHandler {
        target: "pickColor"
        function handle(hex: string): void {
            root.pickColor(hex);
        }
    }

    function launchLosslessCut(path) {
        root.videoEditorPath = path;
        root.videoEditorPopupOpen = false;
        root.videoEditorOpen = false;
        Quickshell.execDetached(["gio", "launch", Directories.losslessCutDesktopPath, path]);
    }

    function launchVideoEditor(path) {
        root.videoEditorPath = path;
        // The "Recording Finished" prompt is opt-out: keep the path around so the
        // editor can still be opened manually, just don't pop anything up.
        if (!Config.options.screenRecord.showEditPrompt)
            return;
        root.videoEditorPopupOpen = true;
    }

    property bool videoEditorRenderPageOpen: false
    property string videoEditorRenderState: "rendering"
    property real videoEditorRenderProgress: 0.0
    property string videoEditorRenderFormat: "mp4"
    property string videoEditorRenderError: ""

    signal videoEditorMockRender(state: string, progress: real, format: string, errorMsg: string)
    signal videoEditorBackRequested()

    IpcHandler {
        target: "launchVideoEditor"
        function handle(path: string): void {
            root.launchVideoEditor(path);
        }
    }

    function toggleVideoEditor(path) {
        if (root.videoEditorOpen) {
            root.videoEditorRenderPageOpen = false;
            root.videoEditorPopupOpen = false;
            root.videoEditorOpen = false;
        } else {
            root.videoEditorRenderPageOpen = false;
            root.videoEditorPath = (path && typeof path === "string" && path !== "") ? path : "";
            root.videoEditorPopupOpen = false;
            root.videoEditorOpen = true;
        }
    }

    IpcHandler {
        target: "videoEditorRender"
        function mock(state: string, progress: real, format: string, errorMsg: string): void {
            if (!root.videoEditorPath || root.videoEditorPath === "") {
                root.videoEditorPath = "/home/pedro/Videos/recording_2026-09-01_00.52.23.mp4";
            }
            root.videoEditorRenderState = state || "rendering";
            root.videoEditorRenderProgress = Number(progress >= 0 ? progress : 0);
            root.videoEditorRenderFormat = format || "mp4";
            root.videoEditorRenderError = errorMsg || "";
            root.videoEditorRenderPageOpen = true;
            root.videoEditorPopupOpen = false;
            root.videoEditorOpen = true;
            root.videoEditorMockRender(state, progress, format, errorMsg);
        }
        function open(): void {
            root.videoEditorRenderPageOpen = false;
            root.videoEditorPath = "";
            root.videoEditorPopupOpen = false;
            root.videoEditorOpen = true;
        }
        function openFile(path: string): void {
            root.videoEditorRenderPageOpen = false;
            root.videoEditorPath = (path && typeof path === "string" && path !== "") ? path : "";
            root.videoEditorPopupOpen = false;
            root.videoEditorOpen = true;
        }
        function toggle(): void {
            root.toggleVideoEditor();
        }
        function toggleFile(path: string): void {
            root.toggleVideoEditor(path);
        }
        function close(): void {
            root.videoEditorRenderPageOpen = false;
            root.videoEditorPopupOpen = false;
            root.videoEditorOpen = false;
        }
        function back(): void {
            root.videoEditorRenderPageOpen = false;
            root.videoEditorBackRequested();
        }
    }

    IpcHandler {
        target: "videoEditor"
        function toggle(): void {
            root.toggleVideoEditor();
        }
        function toggleFile(path: string): void {
            root.toggleVideoEditor(path);
        }
        function open(): void {
            root.videoEditorRenderPageOpen = false;
            root.videoEditorPath = "";
            root.videoEditorPopupOpen = false;
            root.videoEditorOpen = true;
        }
        function openFile(path: string): void {
            root.videoEditorRenderPageOpen = false;
            root.videoEditorPath = (path && typeof path === "string" && path !== "") ? path : "";
            root.videoEditorPopupOpen = false;
            root.videoEditorOpen = true;
        }
        function close(): void {
            root.videoEditorRenderPageOpen = false;
            root.videoEditorPopupOpen = false;
            root.videoEditorOpen = false;
        }
    }

    GlobalShortcut {
        name: "videoEditorToggle"
        description: "Toggles the video editor"
        onPressed: root.toggleVideoEditor()
    }

    // Floating Recording Toolbar
    property bool recordingToolbarOpen: false
    property bool recordingToolbarOptionsOpen: false

    function openRecordingToolbar() {
        root.recordingToolbarOpen = true;
    }

    function closeRecordingToolbar() {
        root.recordingToolbarOpen = false;
        root.recordingToolbarOptionsOpen = false;
    }

    function toggleRecordingToolbar() {
        root.recordingToolbarOpen = !root.recordingToolbarOpen;
        if (!root.recordingToolbarOpen) {
            root.recordingToolbarOptionsOpen = false;
        }
    }

    function toggleRecordingToolbarOptions() {
        root.recordingToolbarOpen = true;
        root.recordingToolbarOptionsOpen = !root.recordingToolbarOptionsOpen;
    }

    function openRecordingToolbarOptions() {
        root.recordingToolbarOpen = true;
        root.recordingToolbarOptionsOpen = true;
    }

    property string recordingToolbarSection: ""

    function setRecordingToolbarSection(section: string) {
        root.recordingToolbarOpen = true;
        root.recordingToolbarSection = (root.recordingToolbarSection === section) ? "" : section;
    }

    signal recordRegionRequested(sound: bool)

    function startRegionRecording(sound) {
        root.recordRegionRequested(!!sound);
    }

    IpcHandler {
        target: "recordingToolbar"

        function toggle(): void {
            root.toggleRecordingToolbar();
        }

        function open(): void {
            root.openRecordingToolbar();
        }

        function close(): void {
            root.closeRecordingToolbar();
        }

        function toggleOptions(): void {
            root.toggleRecordingToolbarOptions();
        }

        function openOptions(): void {
            root.openRecordingToolbarOptions();
        }

        function toggleSection(section: string): void {
            root.setRecordingToolbarSection(section);
        }

        function openSection(section: string): void {
            root.recordingToolbarOpen = true;
            root.recordingToolbarSection = section;
        }

        function recordRegion(sound: string): void {
            root.startRegionRecording(sound === "true" || sound === "1");
        }
    }

    GlobalShortcut {
        name: "recordingToolbarToggle"
        description: "Toggles the floating recording toolbar"
        onPressed: root.toggleRecordingToolbar()
    }

    function _launchSettingsApp(pageId = "", subPageId = "", sectionId = ""): void {
        const launcher = Quickshell.shellPath("scripts/apps/launch-settings.sh");
        const p = String(pageId ?? "").trim();
        const sp = String(subPageId ?? "").trim();
        const sec = String(sectionId ?? "").trim();
        Quickshell.execDetached(["bash", launcher, "open", p, sp, sec]);
    }

    function toggleSettings(): void {
        const launcher = Quickshell.shellPath("scripts/apps/launch-settings.sh");
        Quickshell.execDetached(["bash", launcher, "toggle"]);
    }

    function openSettings(): void {
        root._launchSettingsApp("", "", "");
    }

    function closeSettings(): void {
        const launcher = Quickshell.shellPath("scripts/apps/launch-settings.sh");
        Quickshell.execDetached(["bash", launcher, "quit"]);
    }

    /**
     * Opens the standalone settings app at a page, and optionally at a sub-page
     * and a section within it.
     */
    function openSettingsPage(pageId, subPageId, sectionId): void {
        const targetPage = String(pageId ?? "").trim();
        const targetSubPage = String(subPageId ?? "").trim();
        const targetSection = String(sectionId ?? "").trim();
        if (targetPage === "") {
            root._launchSettingsApp("", targetSubPage, targetSection);
            return;
        }
        if (targetPage !== "clipboard" && targetPage !== "iiTools"
                && SettingsPageRegistry.pageIndexById(targetPage) < 0)
            return;

        root._launchSettingsApp(targetPage, targetSubPage, targetSection);
    }

    function consumePendingSettingsPage() {
        const pending = root.settingsPendingPageName;
        root.settingsPendingPageName = "";
        return pending;
    }

    /**
     * Move the focused monitor to the nearest empty workspace.
     *
     * The Welcome opens moments after an install that ran in a terminal
     * filling the screen, and a first-run guide underneath the terminal that
     * installed it is a guide nobody sees.
     *
     * Unlike Edit Mode's version of this, nothing is saved and nothing is put
     * back: the user is meant to stay on the clean workspace. Skipped when the
     * current one is already empty, so opening the guide on a bare desktop
     * does not jump for no reason.
     *
     * Returns whether it actually asked for a switch, because the caller has
     * to wait for one.
     */
    function focusNearestEmptyWorkspace(): bool {
        const mon = Hyprland.focusedMonitor?.name ?? "";
        if (mon === "")
            return false;
        const mData = HyprlandData.monitors.find(m => m.name === mon);
        const ws = mData?.activeWorkspace?.id;
        // Already parked on a temp workspace (the lock's, or Edit Mode's).
        if (ws === undefined || ws === null || ws > 1000000)
            return false;
        const hasWindows = (HyprlandData.windowList ?? []).some(w => w.workspace?.id === ws && !w.pinned);
        if (!hasWindows)
            return false;

        const emptyMap = WorkspaceLockUtils.allocateEmptyWorkspaces({
            monitors: [{
                name: mon,
                activeWorkspaceId: ws,
                index: HyprlandData.workspaceMapIndex(mon)
            }],
            windowList: HyprlandData.windowList || [],
            allMonitors: HyprlandData.monitors || [],
            useWorkspaceMap: HyprlandData.workspaceMapActive,
            workspaceMap: Config.options?.bar?.workspaces?.workspaceMap ?? [],
            workspacesShown: Config.options?.bar?.workspaces?.shown || 10
        });
        const target = emptyMap[mon] || (ws + 1);
        Quickshell.execDetached(["hyprctl", "--batch",
            `dispatch hl.dsp.focus {monitor="${mon}"} ; dispatch hl.dsp.focus {workspace=${target}}`]);
        return true;
    }

    // ── The displays step's "which screen is which" ───────────────────────
    // A number on every physical panel, the way macOS does it. Read by the
    // per-screen overlay the shell loads for it.
    property bool displayIdentifyActive: false

    function toggleWelcome() {
        if (root.welcomeOpen) {
            root.closeWelcome();
            return;
        }
        root.openWelcome();
    }

    /**
     * The guide always opens on a clean workspace.
     *
     * It is a window that covers the middle of the screen and, on its bar
     * step, hands the desktop over to Edit Mode — both of which are about a
     * desktop nobody can see under the terminal that installed the shell, or
     * under whatever else happens to be open. The jump is skipped when the
     * current workspace is already empty, so this is only ever a jump away
     * from clutter.
     */
    function openWelcome() {
        // A collapsed pill left over from the last session would be the only
        // thing a fresh "open the Welcome" produced.
        root.welcomeCollapsed = false;
        if (root.focusNearestEmptyWorkspace()) {
            // A window maps on whatever workspace is active when it maps, so
            // opening in the same tick as the switch is a race the window
            // loses about as often as it wins — and losing means the guide is
            // left behind on the workspace it was moving away from.
            welcomeWorkspaceSettle.restart();
            return;
        }
        root.welcomeOpen = true;
    }

    Timer {
        id: welcomeWorkspaceSettle
        interval: 220
        repeat: false
        onTriggered: root.welcomeOpen = true
    }

    function closeWelcome() {
        root.welcomeCollapsed = false;
        root.welcomeOpen = false;
    }

    function toggleCheatsheet() {
        if (PanelFamily.nativeAppWindows) {
            root.toggleTabletApp("keybinds");
            return;
        }
        root.cheatsheetOpen = !root.cheatsheetOpen;
    }

    function openCheatsheet(tabId) {
        const requestedTab = String(tabId ?? "").trim();
        if (requestedTab === "email") {
            root.openEmailApp("");
            return;
        }
        if (requestedTab === "timetable" || requestedTab === "calendar") {
            root.openCalendarApp("");
            return;
        }
        if (PanelFamily.nativeAppWindows) {
            root.openTabletApp(requestedTab.length > 0 ? requestedTab : "keybinds");
            return;
        }
        root.cheatsheetPendingTab = requestedTab;
        if (root.cheatsheetOpen) {
            root.cheatsheetOpen = false;
        }
        root.cheatsheetOpen = true;
    }

    function closeCheatsheet() {
        if (PanelFamily.nativeAppWindows && root.isTabletCheatsheetApp(root.tabletAppId)) {
            root.closeTabletApp();
            return;
        }
        root.cheatsheetOpen = false;
    }

    IpcHandler {
        target: "settings"

        function toggle(): void {
            root.toggleSettings();
        }

        function open(): void {
            root.openSettings();
        }

        function openPage(pageId: string): void {
            root.openSettingsPage(pageId);
        }

        function openSection(pageId: string, sectionTitle: string): void {
            root.openSettingsPage(pageId, "", sectionTitle);
        }

        function openSubPage(pageId: string, subPage: string): void {
            root.openSettingsPage(pageId, subPage || "");
        }

        function close(): void {
            root.closeSettings();
        }

        // Lifecycle notifications & shell-side bridges from standalone apps/settingsApp/settings.qml
        function notifyOpen(): void {
            root.settingsOpen = true;
        }

        function notifyClosed(): void {
            root.settingsOpen = false;
        }

        function setEditTab(tab: string): void {
            if (root.editMode)
                root.editTab = tab;
        }

        function setHubModePreview(enabled: string): void {
            root.hubModePreview = (enabled === "true" || enabled === "1");
        }

        function toggleOledSaver(monitor: string): void {
            root.toggleOledSaver(monitor || "");
        }

        function setOskOpen(enabled: string): void {
            root.oskOpen = (enabled === "true" || enabled === "1");
        }

        function toggleSearchOnly(): void {
            root.toggleSearchOnly();
        }

        function openEasyEffects(tab: string): void {
            root.openEasyEffectsApp(tab || "");
        }

        function openUsage(tab: string): void {
            root.openUsageApp(tab || "");
        }

        function openModes(tab: string): void {
            root.openModesApp(tab || "");
        }

        function openHealth(tab: string): void {
            root.openHealthApp(tab || "");
        }

        function openVitals(page: string): void {
            root.openVitalsApp(page || "");
        }

    }
    IpcHandler {
        target: "welcome"

        function toggle(): void {
            root.toggleWelcome();
        }

        function open(): void {
            root.openWelcome();
        }

        function close(): void {
            root.closeWelcome();
        }
    }

    IpcHandler {
        target: "cheatsheet"

        function toggle(): void {
            root.toggleCheatsheet();
        }

        function open(): void {
            root.openCheatsheet();
        }

        function openTab(tabId: string): void {
            root.openCheatsheet(tabId);
        }

        function close(): void {
            root.closeCheatsheet();
        }
    }

    IpcHandler {
        target: "email"

        function open(): void {
            root.openEmailApp("");
        }

        function openTab(tab: string): void {
            root.openEmailApp(tab);
        }

        function compose(to: string, subject: string): void {
            root.openEmailApp("compose", to, subject);
        }

        // One message by id; used by the calendar dashboard's email links.
        function openMessage(account: string, messageId: string): void {
            root.openEmailMessage(account, messageId);
        }

        function quit(): void {
            Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/email.qml"), "ipc", "call", "email", "quit"]);
        }
    }

    GlobalShortcut {
        name: "emailOpen"
        description: "Opens the standalone Email app"
        onPressed: root.openEmailApp("")
    }

    GlobalShortcut {
        name: "calendarOpen"
        description: "Opens the standalone Calendar app"
        onPressed: root.openCalendarApp("")
    }

    IpcHandler {
        target: "clock"

        function open(): void {
            root.openClockApp("");
        }

        function openTab(tab: string): void {
            root.openClockApp(String(tab ?? ""));
        }

        function close(): void {
            root.closeClockApp();
        }

        function quit(): void {
            root.closeClockApp();
        }

        function toggle(): void {
            root.toggleClockApp();
        }
    }

    GlobalShortcut {
        name: "clockOpen"
        description: "Opens the standalone Clock app"
        onPressed: root.openClockApp("")
    }

    GlobalShortcut {
        name: "clockToggle"
        description: "Toggles the standalone Clock app"
        onPressed: root.toggleClockApp()
    }

    GlobalShortcut {
        name: "clockClose"
        description: "Closes the standalone Clock app"
        onPressed: root.closeClockApp()
    }

    IpcHandler {
        target: "vitals"

        function open(): void {
            root.openVitalsApp("");
        }

        function openPage(page: string): void {
            root.openVitalsApp(String(page ?? ""));
        }

        function close(): void {
            root.closeVitalsApp();
        }

        function quit(): void {
            root.closeVitalsApp();
        }

        function toggle(): void {
            root.toggleVitalsApp();
        }

        function syncNow(): void {
            if (Config.options?.iiTools?.vitals?.enable ?? false)
                VitalsService.syncNow();
        }

        function setStepsFrom(v: string): void {
            VitalsService.setStepsFrom(String(v ?? ""));
        }

        function setRetention(days: int): void {
            VitalsService.setRetention(days);
        }

        function deleteLocalCopy(): void {
            VitalsService.deleteLocalCopy();
        }

        function requestRoute(id: string): void {
            const clean = String(id ?? "").trim();
            if (clean.length > 0 && (Config.options?.iiTools?.vitals?.enable ?? false))
                VitalsService.route(clean);
        }

        function setConfig(path: string, valueJson: string): void {
            if (!Config.ready)
                return;
            let val;
            try {
                val = JSON.parse(valueJson);
            } catch (e) {
                return;
            }
            const clean = String(path ?? "").trim();
            if (clean === "iiTools.vitals.enable" && Config.options?.iiTools?.vitals)
                Config.options.iiTools.vitals.enable = Boolean(val);
            else if (clean === "vitals.bedtime.enable" && Config.options?.vitals?.bedtime)
                Config.options.vitals.bedtime.enable = Boolean(val);
            else if (clean === "vitals.assistant.enable" && Config.options?.vitals?.assistant)
                Config.options.vitals.assistant.enable = Boolean(val);
            else if (clean === "vitals.stepsFrom" && Config.options?.vitals)
                VitalsService.setStepsFrom(String(val ?? ""));
            else if (clean === "vitals.retentionDays" && Config.options?.vitals)
                VitalsService.setRetention(Number(val) || 0);
        }

        function setState(key: string, valueJson: string): void {
            const clean = String(key ?? "").trim();
            if (!clean || !Persistent.ready || !Persistent.states.vitalsApp)
                return;
            let val;
            try {
                val = JSON.parse(valueJson);
            } catch (e) {
                return;
            }
            if (clean === "page")
                Persistent.states.vitalsApp.page = String(val ?? "today");
            else if (clean === "railExpanded")
                Persistent.states.vitalsApp.railExpanded = Boolean(val);
        }

        function status(): string {
            const phoneConnected = IiLinkService.phoneConnected;
            const hasPeers = IiLinkService.hasPeers;
            const enabled = Config.options?.iiTools?.vitals?.enable ?? false;
            if (!enabled) {
                return JSON.stringify({
                    linked: false,
                    phoneConnected: phoneConnected,
                    hasPeers: hasPeers,
                    syncing: false,
                    progress: 0,
                    lastError: ""
                });
            }
            return JSON.stringify({
                linked: VitalsService.linked,
                phoneConnected: phoneConnected,
                hasPeers: hasPeers,
                syncing: VitalsService.syncing,
                progress: VitalsService.progress,
                lastError: VitalsService.lastError
            });
        }
    }

    GlobalShortcut {
        name: "vitalsOpen"
        description: "Opens the standalone ii Vitals app"
        onPressed: root.openVitalsApp("")
    }

    GlobalShortcut {
        name: "vitalsToggle"
        description: "Toggles the standalone ii Vitals app"
        onPressed: root.toggleVitalsApp()
    }

    IpcHandler {
        target: "calculatorApp"

        function open(): void {
            root.openCalculatorApp("");
        }

        function openPage(page: string): void {
            root.openCalculatorApp(String(page ?? ""));
        }

        function close(): void {
            root.closeCalculatorApp();
        }

        function quit(): void {
            root.closeCalculatorApp();
        }

        function toggle(): void {
            root.toggleCalculatorApp();
        }
    }

    GlobalShortcut {
        name: "calculatorAppOpen"
        description: "Opens the standalone ii Calculator app"
        onPressed: root.openCalculatorApp("")
    }

    GlobalShortcut {
        name: "calculatorAppToggle"
        description: "Toggles the standalone ii Calculator app"
        onPressed: root.toggleCalculatorApp()
    }

    IpcHandler {
        target: "programsApp"

        function open(): void {
            root.openProgramsApp("");
        }

        function uninstall(desktopId: string): void {
            root.openProgramsApp(desktopId);
        }

        function close(): void {
            root.closeProgramsApp();
        }

        function quit(): void {
            root.closeProgramsApp();
        }

        function toggle(): void {
            root.toggleProgramsApp();
        }
    }

    GlobalShortcut {
        name: "programsAppOpen"
        description: "Opens the standalone ii Programs app"
        onPressed: root.openProgramsApp("")
    }

    GlobalShortcut {
        name: "programsAppToggle"
        description: "Toggles the standalone ii Programs app"
        onPressed: root.toggleProgramsApp()
    }

    IpcHandler {
        target: "monitorApp"

        function open(): void {
            root.openMonitorApp("");
        }

        function openPage(page: string): void {
            root.openMonitorApp(page);
        }

        function close(): void {
            root.closeMonitorApp();
        }

        function quit(): void {
            root.closeMonitorApp();
        }

        function toggle(): void {
            root.toggleMonitorApp();
        }
    }

    GlobalShortcut {
        name: "monitorAppOpen"
        description: "Opens the standalone ii System Monitor app"
        onPressed: root.openMonitorApp("")
    }

    GlobalShortcut {
        name: "monitorAppToggle"
        description: "Toggles the standalone ii System Monitor app"
        onPressed: root.toggleMonitorApp()
    }

    IpcHandler {
        target: "iiToolsApp"

        function open(): void {
            root.openIiToolsApp("");
        }

        function openPage(page: string): void {
            root.openIiToolsApp(page);
        }

        function close(): void {
            root.closeIiToolsApp();
        }

        function quit(): void {
            root.closeIiToolsApp();
        }

        function toggle(): void {
            root.toggleIiToolsApp();
        }
    }

    GlobalShortcut {
        name: "iiToolsAppOpen"
        description: "Opens the standalone ii tools app"
        onPressed: root.openIiToolsApp("")
    }

    GlobalShortcut {
        name: "iiToolsAppToggle"
        description: "Toggles the standalone ii tools app"
        onPressed: root.toggleIiToolsApp()
    }

    IpcHandler {
        target: "weatherApp"

        function open(): void {
            root.openWeatherApp("");
        }

        function openPage(page: string): void {
            root.openWeatherApp(String(page ?? ""));
        }

        function close(): void {
            root.closeWeatherApp();
        }

        function quit(): void {
            root.closeWeatherApp();
        }

        function toggle(): void {
            root.toggleWeatherApp();
        }
    }

    GlobalShortcut {
        name: "weatherAppOpen"
        description: "Opens the standalone ii Weather app"
        onPressed: root.openWeatherApp("")
    }

    GlobalShortcut {
        name: "weatherAppToggle"
        description: "Toggles the standalone ii Weather app"
        onPressed: root.toggleWeatherApp()
    }

    IpcHandler {
        target: "notes"

        function open(): void {
            root.openNotes("");
        }

        function openNote(noteId: string): void {
            root.openNotes(String(noteId ?? ""));
        }

        function close(): void {
            root.closeNotesApp();
        }

        function quit(): void {
            root.closeNotesApp();
        }

        function toggle(): void {
            root.toggleNotesApp();
        }

        function capture(text: string): string {
            const result = NotesService.create("", String(text ?? ""), null);
            return result.ok ? "ok" : String(result.error ?? "failed");
        }

        function trash(noteId: string): string {
            return NotesService.deleteNote(String(noteId ?? "")) ? "ok" : "unknownNote";
        }

        function list(): string {
            return NotesService.notes
                .map(note => `${note.id}\t${note.title}`)
                .join("\n");
        }

        function setState(key: string, valueJson: string): void {
            const clean = String(key ?? "").trim();
            if (!clean || !Persistent.ready || !Persistent.states.notes)
                return;
            let val;
            try {
                val = JSON.parse(valueJson);
            } catch (e) {
                return;
            }
            if (Persistent.states.notes[clean] !== undefined)
                Persistent.states.notes[clean] = val;
        }

        function toggleDriveBackup(): void {
            NotesSync.toggleDriveBackup();
        }

        function toggleDictation(): void {
            DictationService.toggle();
        }
    }

    IpcHandler {
        target: "aiTask"

        function info(): string {
            return Ai.aiTaskInfo();
        }

        function start(taskId: string, specPath: string): string {
            return Ai.startBridgeTask(String(taskId ?? ""), String(specPath ?? ""));
        }

        function cancel(taskId: string): string {
            return Ai.cancelBridgeTask(String(taskId ?? ""));
        }
    }

    GlobalShortcut {
        name: "notesOpen"
        description: "Opens the standalone Notes app"
        onPressed: root.openNotes("")
    }

    GlobalShortcut {
        name: "notesToggle"
        description: "Toggles the standalone Notes app"
        onPressed: root.toggleNotesApp()
    }

    GlobalShortcut {
        name: "notesClose"
        description: "Closes the standalone Notes app"
        onPressed: root.closeNotesApp()
    }

    IpcHandler {
        target: "gallery"

        function open(): void {
            root.openGalleryApp("");
        }

        function openTab(tab: string): void {
            root.openGalleryApp(tab);
        }

        function openPath(path: string): void {
            root.openGalleryApp("", path);
        }

        function quit(): void {
            Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/gallery.qml"), "ipc", "call", "gallery", "quit"]);
        }

        function setAvatar(path: string): void {
            const src = String(path ?? "").trim();
            if (!src || !Config.ready || !Config.options?.userProfile)
                return;
            const extMatch = /\.([a-zA-Z0-9]+)$/.exec(src);
            const ext = extMatch ? extMatch[1].toLowerCase() : "png";
            const dest = `${Directories.shellConfig}/profile.${ext}`;
            const pngDest = `${Directories.shellConfig}/profile.png`;
            Quickshell.execDetached([
                "sh", "-c",
                'mkdir -p "$1" && cp -f -- "$2" "$3" && cp -f -- "$2" "$4" && cp -f -- "$2" "$HOME/.face" 2>/dev/null || true',
                "sh", Directories.shellConfig, src, dest, pngDest
            ]);
            Config.options.userProfile.imageStyle = "custom";
            Config.options.userProfile.imagePath = "";
            Config.options.userProfile.imagePath = dest;
        }
    }

    GlobalShortcut {
        name: "galleryOpen"
        description: "Opens the standalone Gallery app"
        onPressed: root.openGalleryApp("")
    }

    IpcHandler {
        target: "video"

        function open(): void {
            root.openVideoApp("");
        }

        function openPath(path: string): void {
            root.openVideoApp(path);
        }

        function quit(): void {
            Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/video.qml"), "ipc", "call", "video", "quit"]);
        }
    }

    GlobalShortcut {
        name: "videoOpen"
        description: "Opens the standalone Video app"
        onPressed: root.openVideoApp("")
    }

    IpcHandler {
        target: "camera"

        function open(): void {
            root.openCameraApp();
        }

        function quit(): void {
            Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/camera.qml"), "ipc", "call", "camera", "quit"]);
        }
    }

    IpcHandler {
        target: "music"

        function _call(action: string): void {
            Quickshell.execDetached([
                "bash", "-c",
                "qs -p \"$(realpath \"$1\")\" ipc call music \"$2\" >/dev/null 2>&1 || true",
                "--", Quickshell.shellPath("apps/music.qml"), action
            ]);
        }

        function open(): void {
            root.openMusicApp();
        }

        function quit(): void {
            _call("quit");
        }

        function toggle(): void {
            _call("toggle");
        }

        function next(): void {
            _call("next");
        }

        function previous(): void {
            _call("previous");
        }
    }

    GlobalShortcut {
        name: "musicOpen"
        description: "Opens the standalone Music app"
        onPressed: root.openMusicApp()
    }

    GlobalShortcut {
        name: "cameraOpen"
        description: "Opens the standalone Camera app"
        onPressed: root.openCameraApp()
    }

    IpcHandler {
        target: "filemanager"

        function open(): void {
            root.openFileManagerApp("");
        }

        function openPath(path: string): void {
            root.openFileManagerApp(String(path ?? ""), false);
        }

        function openTab(path: string): void {
            root.openFileManagerApp(String(path ?? ""), true);
        }

        function quit(): void {
            Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/filemanager.qml"), "ipc", "call", "filemanager", "quit"]);
        }
    }

    GlobalShortcut {
        name: "fileManagerOpen"
        description: "Opens the standalone File Manager app"
        onPressed: root.openFileManagerApp("")
    }

    IpcHandler {
        target: "texteditor"

        function open(path: string): void {
            root.openTextEditorApp(String(path ?? ""));
        }

        function quit(): void {
            Quickshell.execDetached(["qs", "-p", Quickshell.shellPath("apps/texteditor.qml"), "ipc", "call", "texteditor", "quit"]);
        }
    }

    GlobalShortcut {
        name: "textEditorOpen"
        description: "Opens the standalone Text Editor"
        onPressed: root.openTextEditorApp("")
    }

    IpcHandler {
        target: "osd"

        function trigger(): void {
            root.osdCurrentIndicator = "volume";
            root.osdVolumeOpen = true;
            root.osdInteraction();
        }

        function toggle(): void {
            root.osdVolumeOpen = !root.osdVolumeOpen;
            if (root.osdVolumeOpen) {
                root.osdInteraction();
            }
        }

        function hide(): void {
            root.osdVolumeOpen = false;
        }

        function open(): void {
            root.osdCurrentIndicator = "volume";
            root.osdVolumeOpen = true;
            root.osdInteraction();
        }

        // An on/off pill for things the shell cannot see by itself (a touchpad toggle
        // script, a vendor hotkey daemon). `state` is "on", "off" or "" for a plain notice;
        // `icon` is a Material Symbols name.
        //   qs -c ii ipc call osd pill touch_app "Touchpad enabled" on
        function pill(icon: string, label: string, state: string): void {
            root.osdPillRequested(icon, label, state);
        }
    }

    GlobalShortcut {
        name: "settingsToggle"
        description: "Toggles the settings window"
        onPressed: root.toggleSettings()
    }

    readonly property bool connectModeActive: ShellModePolicy.connectModeActive

    // With a horizontal Float bar (cornerStyle 1), sidebars remain as separate PanelWindows
    // rather than being embedded in the TopLayer. Only search/OSD are integrated.
    // A vertical Float bar embeds them as floating cards that fuse with the bar.
    readonly property bool connectSidebarsSeparate: {
        return connectModeActive && Config.options.bar.cornerStyle === 1 && !Config.options.bar.vertical;
    }

    readonly property bool searchCenterMode: {
        if (!Config.ready)
            return false;
        return Config.options.search.positionStyle === "center";
    }

    readonly property bool searchConnectActive: {
        if (root.overviewUsesAppDrawer)
            return false;
        if (!connectModeActive)
            return false;
        if (root.searchCenterMode)
            return false;
        if (Config.options.search.connectStyle !== "connect")
            return false;

        // All corner styles supported
        return true;
    }

    /**
     * Whether the Dynamic Island is drawing search right now.
     *
     * Written by IslandPolicy, which is the one place that decides what the island owns;
     * this is a plain property rather than a binding because IslandPolicy reads
     * GlobalStates, and a singleton that reads back would be a cycle - which fails
     * silently and would leave the island unloaded.
     *
     * The island is the search surface whenever it is enabled. It used to bow out in
     * bar-centre mode, which meant the same keybind opened two visually different
     * launchers depending on a setting that has nothing to do with search.
     */
    property bool islandOwnsSearch: false

    /**
     * Whether search would open in the island if it were opened now. `islandOwnsSearch`
     * only turns true once it has; this is the answer beforehand, for a caller that has to
     * choose how to open it. Written by IslandPolicy as well.
     */
    property bool islandHostsSearch: false

    /**
     * Whether the island draws the wallpaper picker instead of the standalone selector.
     * Written by IslandPolicy, for the same reason as `islandOwnsSearch` above.
     */
    property bool islandOwnsWallpaper: false

    /**
     * Whether the island lays out the workspace overview itself, instead of showing the
     * desktop overview at its own size with its own animations. Written by IslandPolicy.
     */
    property bool islandOwnsOverview: false

    /**
     * Whether the island draws the session menu instead of the full-screen session
     * screen. Written by IslandPolicy, like the flags above.
     */
    property bool islandOwnsSession: false

    /**
     * The island is on and draws password prompts for the routes the user opted into;
     * see AskpassService. Written by IslandPolicy, like the flags above.
     */
    property bool islandOwnsAskpass: false

    /**
     * Whether the island shows a picked colour, and an incoming file transfer, in place
     * of their floating popups. Written by IslandPolicy, like the flags above.
     */
    property bool islandOwnsColorPicker: false
    property bool islandOwnsLocalSendRequest: false
    /** The display modes card is drawn on the island instead of floating. */
    property bool islandOwnsDisplayModes: false
    /** A ringing alarm is the island's, not the fullscreen popup's or a notification's. */
    property bool islandOwnsAlarm: false
    /** Alt+Tab draws on the island rather than as the floating panel. See WindowSwitcher. */
    property bool islandOwnsWindowSwitcher: false
    /** A reminder's full-screen alert shows on the island instead. */
    property bool islandOwnsReminder: false
    /** Music recognition reports on the island instead of in notifications. */
    property bool islandOwnsSongRec: false
    /**
     * The island shows background jobs, so the shell's own long jobs (a media download,
     * a speed test) report there. Read before touching ProgressService, which would
     * otherwise start its job monitor for someone who never sees it.
     */
    property bool islandOwnsProgress: false
    /**
     * The shell itself holds the fingerprint reader (enrolling or testing a finger in
     * Settings), which draws its own prompt. Written by the Fingerprint service.
     */
    property bool fingerprintClaimedByShell: false
    /**
     * A Discord client (Discord, Vesktop, Equibop, ...) has had a window this session.
     *
     * DiscordVoice is a Python bridge retrying Discord's RPC socket every few seconds, so
     * anything that merely reads it starts that for good. The island and the dashboard
     * tile only touch it once this is set. A latch: a client closed to the tray is still
     * running, and once seen the check below stops walking the window list.
     */
    property bool discordClientSeen: false
    readonly property var _discordClasses: ["discord", "discord-canary", "discordcanary", "discord-ptb",
        "discordptb", "vesktop", "equibop", "webcord", "legcord", "armcord"]
    readonly property bool _discordWindowOpen: !root.discordClientSeen
        && (HyprlandData.windowList ?? []).some(client =>
            root._discordClasses.indexOf(String(client?.class ?? "").toLowerCase()) !== -1)
    // Latched a turn later: setting it here re-evaluated `_discordWindowOpen`, which
    // reads it, from inside its own change notification (a binding loop).
    on_DiscordWindowOpenChanged: if (root._discordWindowOpen) Qt.callLater(() => root.discordClientSeen = true)

    // Kept for the surfaces that still read the old name.
    readonly property bool floatingNotchOwnsSearch: root.islandOwnsSearch

    readonly property bool osdConnectActive: {
        if (!connectModeActive)
            return false;

        // All corner styles supported
        return true;
    }

    function enforceSidebarStyle() {
        if (!Config.ready)
            return;
        if (ShellModePolicy.shouldForceDefault) {
            Config.options.sidebar.sidebarStyle = "default";
        }
    }

    Connections {
        target: Config
        function onReadyChanged() {
            if (Config.ready)
                root.enforceSidebarStyle();
        }
    }

    /**
     * Hyprland's native scrolling layout and zscroll (`lua:zscroll`, rows of
     * windows on a vertical tape) both keep a workspace larger than the screen.
     * Everything that lays itself out for "the scrolling layout" - the plugin
     * overview behind the search, the wallpaper - asks this, not the raw layout name.
     */
    readonly property bool scrollingLayoutActive: Persistent.states.hyprland.layout === "scrolling"
        || root.zscrollLayoutActive
    readonly property bool zscrollLayoutActive: Persistent.states.hyprland.layout === "lua:zscroll"

    Connections {
        target: ShellModePolicy
        function onShouldForceDefaultChanged() {
            root.enforceSidebarStyle();
        }
    }

    property real _lastPoliciesWidth: Appearance.sizes.sidebarWidth + 300

    onPoliciesWidthChanged: {
        if (Config.ready && !policiesExtended) {
            _lastPoliciesWidth = policiesWidth;
        }
    }

    readonly property real policiesWidth: {
        if (policiesExtended)
            return Appearance.sizes.sidebarWidthExtended;

        if (!Config.ready)
            return _lastPoliciesWidth;

        const p = Config.options.policies;
        let activeCount = 0;
        if (p.ai !== 0)
            activeCount++;
        if (p.translator !== 0)
            activeCount++;
        if (p.player !== 0)
            activeCount++;
        if (p.wallpapers !== 0)
            activeCount++;
        if (p.weeb !== 0 && p.weeb !== 2)
            activeCount++;
        if (p.phone !== 0)
            activeCount++;

        const minTabs = 3;
        const perTabWidth = 100;
        return Appearance.sizes.sidebarWidth + Math.max(0, activeCount - minTabs) * perTabWidth;
    }

    // Whether each sidebar exists at all. Off, its panel is never loaded and its open flag
    // is refused (onDashboardPanelOpenChanged / onPoliciesPanelOpenChanged), so keybinds,
    // IPC and buttons open nothing instead of an empty window. Policies has no switch of
    // its own: it is off when none of its tabs is (mirrors SidebarPoliciesContent.tabs).
    // ii family only: the tablet drives its own shade through the same flags.
    readonly property bool barEnabled: !Config.ready || !PanelFamily.isIi || (Config.options.bar.enable ?? true)
    readonly property bool dashboardEnabled: !Config.ready || !PanelFamily.isIi || (Config.options.sidebar.dashboardEnabled ?? true)
    readonly property bool policiesEnabled: {
        if (!Config.ready || !PanelFamily.isIi)
            return true;
        const p = Config.options.policies;
        return SearchPanelRegistry.aiPolicyEnabled || p.translator !== 0 || p.player !== 0
            || p.wallpapers !== 0 || (p.weeb !== 0 && p.weeb !== 2) || p.anki !== 0 || p.phone !== 0;
    }
    onDashboardEnabledChanged: if (!dashboardEnabled) dashboardPanelOpen = false
    onPoliciesEnabledChanged: if (!policiesEnabled) policiesPanelOpen = false

    // The control center: in the Default shell mode the dashboard can open as a floating
    // card by the bar's dashboard button instead of the sidebar. It keeps dashboardPanelOpen
    // as its open flag (keybinds, IPC and every button already drive it) but takes no screen
    // edge: no sidebar width for the frame/popups to make room for, and no wallpaper parallax.
    readonly property bool controlCenterActive: Config.ready && PanelFamily.isIi && root.dashboardEnabled
        && Config.options.sidebar.dashboardStyle === "controlCenter"
        && !root.connectModeActive

    readonly property real dashboardWidth: root.controlCenterActive ? 0 : Appearance.sizes.sidebarWidth

    // Where the control center drops from: the bar's dashboard button on each screen,
    // published by BarComponent. Items, not rects: the card maps them when it opens.
    property var dashboardAnchorItems: ({})
    property int dashboardAnchorRevision: 0

    function setDashboardAnchor(screenName, item) {
        if (!screenName)
            return;
        const next = Object.assign({}, root.dashboardAnchorItems);
        next[screenName] = item;
        root.dashboardAnchorItems = next;
        root.dashboardAnchorRevision++;
    }

    function clearDashboardAnchor(screenName, item) {
        if (!screenName || root.dashboardAnchorItems[screenName] !== item)
            return;
        const next = Object.assign({}, root.dashboardAnchorItems);
        delete next[screenName];
        root.dashboardAnchorItems = next;
        root.dashboardAnchorRevision++;
    }

    readonly property real leftSidebarTargetWidth: {
        if (!effectiveLeftOpen)
            return 0;
        switch (Config.sidebarPosition) {
        case "default":
            return policiesDetached ? 0 : policiesWidth;
        case "inverted":
            return dashboardWidth;
        case "left":
            if (policiesPanelOpen)
                return policiesDetached ? 0 : policiesWidth;
            if (dashboardPanelOpen)
                return dashboardWidth;
            return 0;
        default:
            return policiesDetached ? 0 : policiesWidth;
        }
    }

    readonly property real rightSidebarTargetWidth: {
        if (!effectiveRightOpen)
            return 0;
        switch (Config.sidebarPosition) {
        case "default":
            return dashboardWidth;
        case "inverted":
            return policiesDetached ? 0 : policiesWidth;
        case "right":
            if (policiesPanelOpen)
                return policiesDetached ? 0 : policiesWidth;
            if (dashboardPanelOpen)
                return dashboardWidth;
            return 0;
        default:
            return dashboardWidth;
        }
    }

    function sidebarKeepsBarVisibleFor(screenName: string, barEdge: string): bool {
        if (!screenName)
            return false;
        // The target widths follow open state and physical side, including
        // in inverted layouts. Floating panels have no sidebar target width.
        return (barEdge !== "right" && root.effectiveLeftMonitor === screenName && root.leftSidebarTargetWidth > 0)
            || (barEdge !== "left" && root.effectiveRightMonitor === screenName && root.rightSidebarTargetWidth > 0);
    }

    property real animatedLeftSidebarWidth: 0
    property real animatedRightSidebarWidth: 0

    // Exposed for TopLayerPanel/WrappedFrameVisuals to gate `layer.enabled`
    // so the FBO layer is only active during the open/close animation, NOT
    // while the sidebar is statically open. Keeping the layer enabled while
    // open caused massive CPU usage (380%+) because every minor visual
    // change (timer ticks, notification syncs, infinite pulse animations)
    // forced a full FBO re-render of the entire sidebar subtree.
    readonly property bool leftSidebarAnimating: leftSidebarAnimation.running || leftSidebarDragging
    readonly property bool rightSidebarAnimating: rightSidebarAnimation.running || rightSidebarDragging

    // ── Surfaces held by a touchpad gesture (services/TouchpadGestures.qml) ─
    // A panel that follows the fingers is opened for real the moment the swipe starts -
    // its flag, focus and content all behave as for any other open - and only its reveal
    // is taken away from the animation and held at `gestureDragProgress` until the fingers
    // lift and the service has settled it. Everything below that draws a reveal reads one
    // of the three `*Dragging` flags to know its own clock is not the one in charge.
    /// "sidebarLeft", "sidebarRight", "overview", or "" when nothing is held.
    property string gestureDragSurface: ""
    /// How far open the held surface is, 0..1.
    property real gestureDragProgress: 0
    readonly property bool policiesDragging: gestureDragSurface === "sidebarLeft"
    readonly property bool dashboardDragging: gestureDragSurface === "sidebarRight"
    readonly property bool overviewDragging: gestureDragSurface === "overview"
    /// The same two sidebars by the screen edge they occupy, as Connect mode draws them.
    readonly property bool leftSidebarDragging: {
        switch (Config.sidebarPosition) {
        case "inverted":
            return dashboardDragging;
        case "left":
            return dashboardDragging || policiesDragging;
        case "right":
            return false;
        default:
            return policiesDragging;
        }
    }
    readonly property bool rightSidebarDragging: {
        switch (Config.sidebarPosition) {
        case "inverted":
            return policiesDragging;
        case "left":
            return false;
        case "right":
            return dashboardDragging || policiesDragging;
        default:
            return dashboardDragging;
        }
    }

    // ── Sidebar slide ───────────────────────────────────────────────────────
    // 0 = off screen, 1 = seated. A Behavior rather than a handler (the open flags already
    // have theirs below). The Default-style sidebar windows stay mapped until their
    // progress is back at 0.
    property real dashboardSlideProgress: dashboardDragging ? gestureDragProgress : (dashboardPanelOpen ? 1 : 0)
    property real policiesSlideProgress: policiesDragging ? gestureDragProgress : (policiesPanelOpen ? 1 : 0)

    Behavior on dashboardSlideProgress {
        id: dashboardSlideBehavior
        enabled: !Appearance.reducedMotion && !root.dashboardDragging
        NumberAnimation {
            id: dashboardSlideAnimation
            duration: Appearance.animation.sidebarSlide.enterDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animation.sidebarSlide.enterCurve
        }
    }

    Behavior on policiesSlideProgress {
        id: policiesSlideBehavior
        enabled: !Appearance.reducedMotion && !root.policiesDragging
        NumberAnimation {
            id: policiesSlideAnimation
            duration: Appearance.animation.sidebarSlide.enterDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animation.sidebarSlide.enterCurve
        }
    }

    // ── Sidebar parallax ────────────────────────────────────────────────────
    // The wallpaper's own clock, started by the same flags as the slide but on a longer
    // curve that is soft at both ends. Riding the slide progress made the wallpaper kick off
    // and stop as hard as the sidebar; a Behavior chasing the open flags in the wallpaper
    // itself would stack on the workspace chase. Consumers turn their own x Behaviors off
    // while this runs, so nothing smooths it twice.
    property real dashboardParallaxProgress: (dashboardPanelOpen && !controlCenterActive) ? 1 : 0
    property real policiesParallaxProgress: policiesPanelOpen ? 1 : 0

    Behavior on dashboardParallaxProgress {
        enabled: !Appearance.reducedMotion
        NumberAnimation {
            id: dashboardParallaxAnimation
            duration: Appearance.animation.sidebarSlide.parallaxDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animation.sidebarSlide.parallaxCurve
        }
    }

    Behavior on policiesParallaxProgress {
        enabled: !Appearance.reducedMotion
        NumberAnimation {
            id: policiesParallaxAnimation
            duration: Appearance.animation.sidebarSlide.parallaxDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animation.sidebarSlide.parallaxCurve
        }
    }

    readonly property bool sidebarParallaxAnimating: dashboardParallaxAnimation.running || policiesParallaxAnimation.running

    /// The parallax progress of whatever occupies each screen edge — the same mapping as
    /// effectiveLeftOpen/effectiveRightOpen.
    readonly property real effectiveLeftParallaxProgress: {
        if (PanelFamily.nativeAppWindows)
            return 0;
        switch (Config.sidebarPosition) {
        case "inverted":
            return dashboardParallaxProgress;
        case "left":
            return Math.max(dashboardParallaxProgress, policiesParallaxProgress);
        case "right":
            return 0;
        default:
            return policiesParallaxProgress;
        }
    }
    readonly property real effectiveRightParallaxProgress: {
        switch (Config.sidebarPosition) {
        case "inverted":
            return policiesParallaxProgress;
        case "left":
            return 0;
        case "right":
            return Math.max(dashboardParallaxProgress, policiesParallaxProgress);
        default:
            return dashboardParallaxProgress;
        }
    }

    NumberAnimation {
        id: leftSidebarAnimation
        target: root
        property: "animatedLeftSidebarWidth"
        easing.type: Easing.OutQuart
    }

    NumberAnimation {
        id: rightSidebarAnimation
        target: root
        property: "animatedRightSidebarWidth"
        easing.type: Easing.OutQuart
    }

    onLeftSidebarTargetWidthChanged: root._chaseLeftSidebarWidth()
    onRightSidebarTargetWidthChanged: root._chaseRightSidebarWidth()
    onLeftSidebarDraggingChanged: root._chaseLeftSidebarWidth()
    onRightSidebarDraggingChanged: root._chaseRightSidebarWidth()
    onGestureDragProgressChanged: {
        if (root.leftSidebarDragging)
            root._chaseLeftSidebarWidth();
        if (root.rightSidebarDragging)
            root._chaseRightSidebarWidth();
    }

    function _chaseLeftSidebarWidth() {
        leftSidebarAnimation.stop();
        if (root.leftSidebarDragging) {
            animatedLeftSidebarWidth = leftSidebarTargetWidth * root.gestureDragProgress;
            return;
        }
        if ((Config.options?.appearance?.animationMultiplier ?? 1.0) <= 0.25) {
            animatedLeftSidebarWidth = leftSidebarTargetWidth;
            return;
        }
        // Connect mode opens by width on the Default slide's enter curve, in both directions:
        // a shrinking panel stays on screen, so an accelerating exit would visibly stop dead.
        leftSidebarAnimation.duration = Appearance.animation.sidebarSlide.enterDuration;
        leftSidebarAnimation.easing.type = Easing.BezierSpline;
        leftSidebarAnimation.easing.bezierCurve = Appearance.animation.sidebarSlide.enterCurve;
        leftSidebarAnimation.to = leftSidebarTargetWidth;
        leftSidebarAnimation.start();
    }

    function _chaseRightSidebarWidth() {
        rightSidebarAnimation.stop();
        if (root.rightSidebarDragging) {
            animatedRightSidebarWidth = rightSidebarTargetWidth * root.gestureDragProgress;
            return;
        }
        if ((Config.options?.appearance?.animationMultiplier ?? 1.0) <= 0.25) {
            animatedRightSidebarWidth = rightSidebarTargetWidth;
            return;
        }
        rightSidebarAnimation.duration = Appearance.animation.sidebarSlide.enterDuration;
        rightSidebarAnimation.easing.type = Easing.BezierSpline;
        rightSidebarAnimation.easing.bezierCurve = Appearance.animation.sidebarSlide.enterCurve;
        rightSidebarAnimation.to = rightSidebarTargetWidth;
        rightSidebarAnimation.start();
    }

    Component.onCompleted: {
        animatedLeftSidebarWidth = leftSidebarTargetWidth;
        animatedRightSidebarWidth = rightSidebarTargetWidth;
        root.enforceSidebarStyle();
        // Warm the preset chain: touching PresetTransition instantiates it (and,
        // through its Connections, PresetStore), so the staged transition is
        // ready to catch applyFinished and the `presetStore` IPC is callable
        // whether or not the settings window has been opened yet.
        void PresetTransition.active;
        // Instantiate sidebars immediately on startup on the primary/focused screen to keep them warm
        Qt.callLater(() => {
            root.activeLeftSidebarMonitor = Hyprland.focusedMonitor?.name ?? Quickshell.primaryScreen?.name ?? "";
            root.activeRightSidebarMonitor = Hyprland.focusedMonitor?.name ?? Quickshell.primaryScreen?.name ?? "";
        });
    }

    property bool dashboardPanelOpen: false // formerly sidebarRightOpen
    property bool policiesPanelOpen: false  // formerly sidebarLeftOpen
    property int dashboardWifiDialogOpenCount: 0
    property int dashboardBluetoothDialogOpenCount: 0
    readonly property bool dashboardWifiDialogOpen: dashboardWifiDialogOpenCount > 0
    readonly property bool dashboardBluetoothDialogOpen: dashboardBluetoothDialogOpenCount > 0

    function adjustDashboardWifiDialogOpenCount(delta: int): void {
        root.dashboardWifiDialogOpenCount = Math.max(0, root.dashboardWifiDialogOpenCount + delta);
    }

    function adjustDashboardBluetoothDialogOpenCount(delta: int): void {
        root.dashboardBluetoothDialogOpenCount = Math.max(0, root.dashboardBluetoothDialogOpenCount + delta);
    }

    /**
     * Held above zero while something the left sidebar itself started — a file
     * dialog, the region snip — is holding focus. Losing focus normally closes
     * the sidebar, which meant its own buttons dismissed it and the work came
     * back to nothing. Raise it before opening such a thing, lower it when
     * that thing is gone.
     */
    property int policiesHoldOpen: 0

    /**
     * A rectangle the left sidebar cuts out of its own input region, in the
     * panel surface's own coordinates. The embedded phone mirror is the only
     * user: a real scrcpy window sits exactly there, under a picture the panel
     * paints over it, and the cut-out is what lets a click reach the phone
     * instead of stopping at the panel. Empty means no cut-out.
     */
    property rect policiesPointerHole: Qt.rect(0, 0, 0, 0)
    readonly property bool policiesPointerHoleActive: policiesPointerHole.width > 0 && policiesPointerHole.height > 0

    /** The left sidebar's live layer surface, for whatever asked for the
     *  cut-out to resolve its position against. Empty while it is unmapped. */
    property string policiesSurfaceNamespace: ""
    property string policiesSurfaceScreen: ""

    /**
     * One-shot navigation requests for the left sidebar: a tab to show, named
     * by its icon, and a sub-page for the Phone tab to open once it is there.
     * Whichever tab acts on one clears it, so a request that arrives before
     * the sidebar's content exists still lands when it does.
     */
    property string policiesRequestTabIcon: ""
    property url phoneRequestSubPage: ""

    /** Opens the phone's screen inside the left sidebar — or, when the sidebar
     *  mirror is switched off in Settings, as the scrcpy window it used to be. */
    function openPhoneMirror(): void {
        if (!(Config.options?.phone?.scrcpy?.embed?.enabled ?? true)) {
            PhoneScrcpyService.openMirrorWindow();
            return;
        }
        root.phoneRequestSubPage = Qt.resolvedUrl("modules/ii/sidebarPolicies/phone/PhoneMirrorPage.qml");
        root.policiesRequestTabIcon = "smartphone";
        root.openLeftSidebar();
    }

    /** The Phone tab's "Type on phone" pad: the PC keyboard typing into the phone. */
    function openPhoneKeyboard(): void {
        root.phoneRequestSubPage = Qt.resolvedUrl("modules/ii/sidebarPolicies/phone/PhoneKeyboardPage.qml");
        root.policiesRequestTabIcon = "smartphone";
        root.openLeftSidebar();
    }

    IpcHandler {
        target: "phone"

        /** Opens the pad that types on the phone from the PC keyboard. */
        function keyboard(): void {
            root.openPhoneKeyboard();
        }

        function mirror(): void {
            root.openPhoneMirror();
        }

        function closeMirror(): void {
            root.phoneRequestSubPage = "";
            root.sidebarLeftOpen = false;
        }

        /** The mirror in its own floating window, toolbar and all. */
        function mirrorWindow(): void {
            PhoneScrcpyService.openMirrorWindow();
        }

        /** Ends every mirror of the phone screen, windowed or in the sidebar. */
        function stopMirroring(): void {
            PhoneScrcpyService.stopMirroring();
        }

        /** Starts or stops recording the phone screen to ~/Videos. */
        function toggleRecording(): void {
            PhoneScrcpyService.toggleRecording();
        }
    }

    property bool requestVolumeDialog: false

    /**
     * A quick-toggle details page the island should open, by id.
     *
     * Surfaces that need a setting the island itself holds - the media card's audio
     * output pill - ask for the page here and the island's surface consumes it. They
     * used to send the user to the right sidebar instead, which is the wrong place
     * entirely when the island is the thing on screen.
     */
    property string islandDashboardPage: ""

    /** Whether the island, rather than the right sidebar, holds the quick settings. */
    property bool islandOwnsDashboard: false
    property bool islandDashboardOpen: false

    function openIslandPage(pageId) {
        root.islandDashboardPage = pageId;
    }

    /**
     * Open the audio output picker wherever the shell currently keeps it: a page inside
     * the island when it is on, the right sidebar's dialog otherwise.
     */
    function openAudioOutputSettings() {
        if (root.islandOwnsDashboard) {
            root.openIslandPage("audioOutput");
            return;
        }
        root.openRightSidebar();
        Qt.callLater(() => {
            root.requestVolumeDialog = true;
        });
    }

    readonly property bool effectiveLeftOpen: {
        if (PanelFamily.nativeAppWindows)
            return false;
        switch (Config.sidebarPosition) {
        case "default":
            return policiesPanelOpen;
        case "inverted":
            return dashboardPanelOpen;
        case "left":
            return dashboardPanelOpen || policiesPanelOpen;
        case "right":
            return false;
        default:
            return policiesPanelOpen;
        }
    }
    readonly property bool effectiveRightOpen: {
        switch (Config.sidebarPosition) {
        case "default":
            return dashboardPanelOpen;
        case "inverted":
            return policiesPanelOpen;
        case "left":
            return false;
        case "right":
            return dashboardPanelOpen || policiesPanelOpen;
        default:
            return dashboardPanelOpen;
        }
    }

    /// Set by a family that presents the policies panel as something other than a sidebar.
    /// Without it, a family with native app windows simply swallowed the keybind, which
    /// left the shortcut dead rather than redirected.
    property var leftSidebarHandler: null
    /// Android's back, installed by whichever family knows what "back" means there. Shared
    /// code cannot: modules/common must not import a family to find out.
    property var navigateBackHandler: null
    /// Same contract for home. "An empty workspace" is not a stable answer — the home
    /// screen's icons are stored per workspace, so the family has to name one.
    property var navigateHomeHandler: null

    /// Home screen app placement handlers, installed by the panel family owning home screen icons (Tablet).
    property var addAppToHomeScreenHandler: null
    property var addAppPairToHomeScreenHandler: null
    property var addFolderToHomeScreenHandler: null
    property var removeAppFromHomeScreenHandler: null
    property var isAppOnHomeScreenHandler: null
    property var clearHomeScreenAppsHandler: null
    property int homeScreenAppsRevision: 0

    /// Launches a DesktopEntry (or DesktopAction) through Hyprland's exec
    /// dispatcher pinned to the active workspace at launch time so switching
    /// workspaces while the app starts keeps the new window on its origin
    /// workspace. Falls back to `entry.execute()` when no command is exposed.
    function launchDesktopEntry(entry, monitorName = ""): bool {
        if (!entry)
            return false;
        const rawCmd = entry.command;
        const cmdList = rawCmd ? Array.from(rawCmd).map(a => String(a)).filter(a => a.length > 0) : [];
        if (cmdList.length === 0) {
            entry.execute();
            return true;
        }
        const quoteSh = s => "'" + String(s).replace(/'/g, "'\\''") + "'";
        const hasEnvPrefix = /^[A-Za-z_][A-Za-z0-9_]*=/.test(cmdList[0]);
        const quotedArgs = (hasEnvPrefix ? ["env"].concat(cmdList) : cmdList).map(quoteSh).join(" ");
        const runInTerminal = Boolean(entry.runInTerminal);
        let shellCmd = runInTerminal
            ? `exec ${Config.options.apps.terminal} -e ${quotedArgs}`
            : `exec ${quotedArgs}`;
        const workDir = String(entry.workingDirectory ?? "").trim();
        if (workDir.length > 0)
            shellCmd = `cd ${quoteSh(workDir)} && ${shellCmd}`;

        const mon = monitorName
            ? Hyprland.monitors.values.find(m => m.name === monitorName)
            : Hyprland.focusedMonitor;
        const wsId = mon?.activeWorkspace?.id ?? 0;
        const rulePrefix = wsId > 0 ? `[workspace ${wsId} silent] ` : "";
        const luaArg = (rulePrefix + shellCmd)
            .replace(/\\/g, "\\\\")
            .replace(/"/g, '\\"')
            .replace(/\n/g, "\\n")
            .replace(/\r/g, "\\r");
        Hyprland.dispatch(`hl.dsp.exec_cmd("${luaArg}")`);
        return true;
    }

    function toggleLeftSidebar(monitorName) {
        if (PanelFamily.nativeAppWindows) {
            if (root.leftSidebarHandler)
                root.leftSidebarHandler(monitorName);
            return;
        }
        if (root.policiesPanelOpen) {
            root.policiesPanelOpen = false;
        } else {
            root.activeLeftSidebarMonitor = monitorName || Hyprland.focusedMonitor?.name || "";
            root.policiesPanelOpen = true;
        }
    }

    function toggleRightSidebar(monitorName) {
        if (root.dashboardPanelOpen) {
            root.dashboardPanelOpen = false;
        } else {
            root.activeRightSidebarMonitor = monitorName || Hyprland.focusedMonitor?.name || "";
            root.dashboardPanelOpen = true;
        }
    }

    function openLeftSidebar(monitorName) {
        if (PanelFamily.nativeAppWindows)
            return;
        root.activeLeftSidebarMonitor = monitorName || Hyprland.focusedMonitor?.name || "";
        root.policiesPanelOpen = true;
    }

    // ── App drawer (tablet family) ───────────────────────────────────────────
    // The tablet's replacement for the launcher: every installed app in one grid, with a
    // search field that also reaches the shell's tool panels. Lives here rather than in the
    // family because IPC, keybinds and the dock all open it from outside the drawer itself.
    property bool appDrawerOpen: false
    property string activeAppDrawerMonitor: ""
    readonly property bool appDrawerAvailable: PanelFamily.isTablet || root.overviewUsesAppDrawer

    /// A search panel the drawer should open straight into, empty for the plain grid. Set
    /// by whatever asked for the drawer, so a dock button can be "clipboard" rather than
    /// "the drawer, then find clipboard".
    property string appDrawerTool: ""
    /// Initial query supplied by type-to-search or an external Search request.
    /// It is an intent, not a second live binding to the drawer's TextField.
    property string appDrawerQuery: ""
    property int appDrawerRequest: 0

    function openAppDrawer(monitorName) {
        root.appDrawerQuery = "";
        root.appDrawerTool = "";
        root._showAppDrawer(monitorName);
    }

    function openAppDrawerSearch(monitorName, query) {
        root.appDrawerTool = "";
        root.appDrawerQuery = String(query ?? "");
        root._showAppDrawer(monitorName);
    }

    function openAppDrawerTool(monitorName, toolId, initialQuery = "") {
        root.appDrawerTool = toolId ?? "";
        root.appDrawerQuery = String(initialQuery ?? "");
        root._showAppDrawer(monitorName);
    }

    function _showAppDrawer(monitorName) {
        if (!root.appDrawerAvailable)
            return;
        root.activeSearchQuery = "";
        // One full-screen tablet overlay at a time. Android never stacks the launcher on
        // Overview either, and here it is also a correctness matter: each of these surfaces
        // photographs the screen for its own blurred backdrop, so one opened over another
        // bakes the other into its background — the drawer ended up showing Recents where
        // the desktop should have been. See tabletOverlayVisible.
        root.recentsOpen = false;
        root.activeAppDrawerMonitor = monitorName || Hyprland.focusedMonitor?.name || "";
        root.appDrawerRequest++;
        root.appDrawerOpen = true;
        // Keep the shared file-search producer aligned after opening, so
        // Type-to-Search observes the seeded query on the active surface. A
        // freshly loaded empty TextField would not emit a change that clears a
        // query left by classic Search.
        LauncherSearch.query = root.appDrawerQuery;
    }

    // ── Which tablet overlays are actually on screen ─────────────────────────
    /**
     * The full-screen tablet surfaces currently painting, by name.
     *
     * Not the same question as "is it open": these surfaces animate out, so a closed one is
     * still on screen for the length of its transition. Anything that photographs the screen
     * has to wait for that, or it captures a surface that is on its way out and freezes it
     * into its own background.
     *
     * The surfaces register themselves; nothing here knows what they are.
     */
    property var tabletOverlaysOnScreen: ({})

    function setTabletOverlayOnScreen(name, onScreen) {
        const key = String(name ?? "");
        if (key.length === 0)
            return;
        const current = Object.assign({}, root.tabletOverlaysOnScreen);
        if (onScreen)
            current[key] = true;
        else
            delete current[key];
        root.tabletOverlaysOnScreen = current;
    }

    /// True when some *other* full-screen tablet overlay is still painting.
    function otherTabletOverlayOnScreen(exceptName) {
        const except = String(exceptName ?? "");
        for (const key in root.tabletOverlaysOnScreen) {
            if (key !== except)
                return true;
        }
        return false;
    }

    function toggleAppDrawer(monitorName) {
        if (!root.appDrawerAvailable)
            return;
        // Reopening on a different screen moves the drawer there instead of closing it, so
        // the gesture is never a no-op on the screen it was made on. Same rule as the
        // sidebars — see TouchGestureActionRegistry.shouldCloseOnScreen.
        const name = monitorName || Hyprland.focusedMonitor?.name || "";
        if (root.appDrawerOpen && (!name || root.activeAppDrawerMonitor === name)) {
            root.appDrawerOpen = false;
            return;
        }
        root.openAppDrawer(name);
    }

    function toggleAppDrawerTool(monitorName, toolId, initialQuery = "") {
        if (!root.appDrawerAvailable)
            return;
        const name = monitorName || Hyprland.focusedMonitor?.name || "";
        const sameMonitor = !name || !root.activeAppDrawerMonitor
            || root.activeAppDrawerMonitor === name;
        if (root.appDrawerOpen && sameMonitor && root.appDrawerTool === String(toolId ?? "")) {
            root.appDrawerOpen = false;
            return;
        }
        root.openAppDrawerTool(name, toolId, initialQuery);
    }

    // ── Hub mode (tablet family) ─────────────────────────────────────────────
    /**
     * A hub-mode session the user asked for, rather than one idling into existence.
     *
     * Hub mode's whole trigger is "charging and untouched for two minutes", which means
     * the only way to find out what it looks like was to plug the tablet in and walk
     * away — and then not touch it, because touching it is what dismisses it. Nobody
     * configures a feature they cannot see, so the preference gets a way to be shown on
     * demand: from Settings, from the floating bubble, or over IPC.
     *
     * A preview ignores every arming condition, including the feature being switched
     * off. Deciding whether to switch it on is exactly what someone is doing when they
     * ask for one.
     */
    property bool hubModePreview: false

    function toggleHubModePreview() {
        root.hubModePreview = !root.hubModePreview;
    }

    // ── Live draw (tablet family) ────────────────────────────────────────────
    /**
     * Installed by the family that owns the ink, so shared code can start a drawing
     * without importing a tablet module.
     *
     * The same shape as `navigateBackHandler` and the home-screen handlers above, and for
     * the same reason: modules/common may not reach into modules/tablet, and a family
     * that has no live draw simply installs nothing.
     */
    property var liveDrawHandler: null
    property int liveDrawSaveRequest: 0

    // ── Tablet app windows ───────────────────────────────────────────────────
    // Which shell surface the tablet family is currently showing as an app, or "" for none.
    // See TabletSystemApps for what an "app" means here.
    property string tabletAppId: ""
    property int tabletAppLaunchRequest: 0
    property bool tabletAppTransitioning: false

    function isTabletCheatsheetApp(appId) {
        return ["timetable", "keybinds", "elements", "aminoAcids", "commands", "workspaces", "email", "typingTest"]
            .includes(String(appId ?? ""));
    }

    function openTabletApp(appId) {
        const requestedAppId = String(appId ?? "").trim();
        if (requestedAppId.length === 0) {
            root.closeTabletApp();
            return;
        }

        // The IPC target remains available to every family, but only a family that owns
        // native app windows may change Hyprland's workspace as part of launching one.
        if (!PanelFamily.nativeAppWindows) {
            root.tabletAppId = requestedAppId;
            return;
        }

        // A tablet shell tool is a real client window. Free the current one, move focus to
        // an empty workspace, then map the next toplevel there on the following event turn.
        // The transition flag distinguishes that deliberate unmap from a compositor close.
        const request = ++root.tabletAppLaunchRequest;
        root.tabletAppTransitioning = true;
        root.appDrawerOpen = false;
        root.recentsOpen = false;
        root.tabletAppId = "";
        Hyprland.dispatch("hl.dsp.focus({ workspace = 'empty' })");
        Qt.callLater(() => {
            if (root.tabletAppLaunchRequest !== request)
                return;
            root.tabletAppId = requestedAppId;
            root.tabletAppTransitioning = false;
        });
    }

    function toggleTabletApp(appId) {
        const requestedAppId = String(appId ?? "").trim();
        if (requestedAppId.length > 0 && root.tabletAppId === requestedAppId && !root.tabletAppTransitioning) {
            root.closeTabletApp();
            return;
        }
        root.openTabletApp(requestedAppId);
    }

    function closeTabletApp() {
        root.tabletAppLaunchRequest++;
        root.tabletAppTransitioning = false;
        root.tabletAppId = "";
    }

    // ── Recents (tablet family) ──────────────────────────────────────────────
    // Android keeps home screens and recents as two separate surfaces; this is the second
    // one. Distinct from overviewOpen, which is the desktop shell's workspace grid.
    property bool recentsOpen: false
    property string activeRecentsMonitor: ""

    function openRecents(monitorName) {
        // See _showAppDrawer: two of these on screen at once means one photographs the other.
        root.appDrawerOpen = false;
        root.activeRecentsMonitor = monitorName || Hyprland.focusedMonitor?.name || "";
        root.recentsOpen = true;
    }

    function toggleRecents(monitorName) {
        const name = monitorName || Hyprland.focusedMonitor?.name || "";
        if (root.recentsOpen && (!name || root.activeRecentsMonitor === name)) {
            root.recentsOpen = false;
            return;
        }
        root.openRecents(name);
    }

    function openRightSidebar(monitorName) {
        root.activeRightSidebarMonitor = monitorName || Hyprland.focusedMonitor?.name || "";
        root.dashboardPanelOpen = true;
    }

    // ── Primary Overview routing (ii family) ───────────────────────────────
    // Callers asking for the Overview should not know which implementation is
    // selected. Dedicated tool/search requests are routed below as well, so the
    // experimental drawer remains a complete keyboard-first replacement.
    function toggleOverview(monitorName) {
        if (root.overviewUsesAppDrawer) {
            root.toggleAppDrawer(monitorName);
            return;
        }
        root.toggleClassicOverview(monitorName);
    }

    function openOverview(monitorName) {
        if (root.overviewUsesAppDrawer) {
            root.openAppDrawer(monitorName);
            return;
        }
        root.openClassicOverview(monitorName);
    }

    function closeOverview() {
        if (root.overviewUsesAppDrawer) {
            root.overviewOpen = false;
            root.appDrawerOpen = false;
        } else {
            root.overviewOpen = false;
        }
    }

    /**
     * Close whichever launcher a Search panel is hosted in.
     *
     * The panels are shared: the ii overview hosts them, and so does the app drawer — in
     * the ii family when it replaces the overview, and in the tablet family always. They
     * used to close with `overviewOpen = false`, which leaves the tablet drawer open, so
     * "open this file" or "paste this" happened behind the drawer that was still covering
     * the screen — and a paste typed Ctrl+V into the drawer's own search field.
     */
    function closeSearchSurfaces() {
        root.overviewOpen = false;
        if (root.appDrawerOpen)
            root.appDrawerOpen = false;
    }

    function toggleClassicOverview(monitorName) {
        if (root.overviewOpen) {
            root.overviewOpen = false;
        } else {
            root.openClassicOverview(monitorName);
        }
    }

    function openClassicOverview(monitorName) {
        // A panel can be requested from a row after Search is already open.
        // Keep the opening snapshot in that case: the active surface is now
        // the Overview, not the application the action must operate on.
        if (!root.overviewOpen)
            root.captureSearchTargetWindow();
        root.activeSearchMonitor = monitorName || Hyprland.focusedMonitor?.name || "";
        root.overviewOpen = true;
    }

    // Compatibility names used by launcher-only callers. Under the replacement
    // they preserve an already prepared query instead of opening a blank drawer.
    function toggleSearch(monitorName) {
        root.toggleOverview(monitorName);
    }

    function openSearch(monitorName) {
        if (root.overviewUsesAppDrawer) {
            const query = root.activeSearchQuery || LauncherSearch.query || "";
            root.activeSearchQuery = "";
            root.openAppDrawerSearch(monitorName, query);
            return;
        }
        root.openClassicOverview(monitorName);
    }

    function toggleSearchOnly(monitorName) {
        if (root.overviewUsesAppDrawer) {
            root.toggleAppDrawer(monitorName);
            return;
        }
        const requestedMonitor = monitorName || "";
        const sameMonitor = requestedMonitor === ""
            || root.activeSearchMonitor === ""
            || root.activeSearchMonitor === requestedMonitor;

        if (root.overviewOpen && root.searchOnlyMode && sameMonitor) {
            root.overviewOpen = false;
            return;
        }

        root.searchOnlyMode = true;
        root.openSearch(monitorName);
    }

    function openSearchPanel(panelId, monitorName, initialQuery) {
        const requested = String(panelId ?? "").trim();
        if (requested.length === 0)
            return;
        if (requested === "fileBrowser")
            root.clearFileBrowserSearchResults();
        if (root.overviewUsesAppDrawer) {
            root.openAppDrawerTool(monitorName, requested, initialQuery);
            return;
        }
        root.searchPendingPanel = requested;
        root.searchPendingPanelQuery = String(initialQuery ?? "");
        root.searchPanelNavigationRequest++;
        root.panelOpenedDirectly = true;
        root.openSearch(monitorName);
    }

    function clearFileBrowserSearchResults() {
        root.fileBrowserSearchResults = [];
        root.fileBrowserSearchQuery = "";
        root.fileBrowserSearchRequest++;
    }

    function openFileBrowserResults(paths, query, monitorName) {
        const results = Array.from(paths ?? []).filter(path => String(path ?? "").length > 0);
        if (results.length === 0)
            return;
        root.fileBrowserSearchResults = results;
        root.fileBrowserSearchQuery = String(query ?? "");
        root.fileBrowserSearchRequest++;
        if (root.overviewUsesAppDrawer) {
            root.openAppDrawerTool(monitorName, "fileBrowser", "");
            return;
        }
        root.searchPendingPanel = "fileBrowser";
        root.searchPendingPanelQuery = "";
        root.searchPanelNavigationRequest++;
        root.panelOpenedDirectly = true;
        root.openSearch(monitorName);
    }

    function consumePendingSearchPanel() {
        const pending = root.searchPendingPanel;
        root.searchPendingPanel = "";
        return pending;
    }

    function consumePendingSearchPanelQuery() {
        const pending = root.searchPendingPanelQuery;
        root.searchPendingPanelQuery = "";
        return pending;
    }

    IpcHandler {
        target: "searchPanel"

        function open(panelId: string): void {
            root.openSearchPanel(panelId);
        }
    }

    Timer {
        id: resetSearchOnlyModeTimer
        interval: 300
        repeat: false
        onTriggered: {
            if (!root.overviewOpen) {
                root.searchOnlyMode = false;
            }
        }
    }

    onOverviewOpenChanged: {
        if (root.overviewUsesAppDrawer) {
            // overviewOpen remains the compatibility boundary for existing
            // callers. Mirror it into the selected implementation, while
            // avoiding a second request when the drawer initiated the change.
            if (root.overviewOpen) {
                root.captureSearchTargetWindow();
                resetSearchOnlyModeTimer.stop();
                if (root.activeSearchMonitor === "")
                    root.activeSearchMonitor = root.activeAppDrawerMonitor
                        || Hyprland.focusedMonitor?.name || "";
                if (!root.appDrawerOpen)
                    root.openAppDrawer(root.activeSearchMonitor);
            } else {
                root.appDrawerOpen = false;
                root.activeSearchMonitor = "";
                root.searchPanelActive = false;
                root.panelOpenedDirectly = false;
                resetSearchOnlyModeTimer.start();
            }
            return;
        }
        if (root.overviewOpen) {
            // Some shortcuts and IPC entry points assign overviewOpen
            // directly. Capture here as the common synchronous boundary,
            // before the layer-shell surface can become the active toplevel.
            root.captureSearchTargetWindow();
            resetSearchOnlyModeTimer.stop();
            if (root.activeSearchMonitor === "") {
                root.activeSearchMonitor = Hyprland.focusedMonitor?.name ?? "";
            }
            overviewMonitorReleaseTimer.stop();
            root.overviewMonitorLatch = root.activeSearchMonitor;
        } else {
            root.activeSearchMonitor = "";
            overviewMonitorReleaseTimer.restart();
            // A panel cannot outlive the surface that hosted it, and a flag
            // left set would make the next Super press try to leave a panel
            // that is not there instead of opening the launcher.
            root.searchPanelActive = false;
            root.panelOpenedDirectly = false;
            resetSearchOnlyModeTimer.start();
        }
    }

    onAppDrawerOpenChanged: {
        if (root.overviewUsesAppDrawer && root.overviewOpen !== root.appDrawerOpen)
            root.overviewOpen = root.appDrawerOpen;
    }

    onOverviewUsesAppDrawerChanged: {
        // A live implementation swap must not leave the old surface or its
        // exclusive keyboard focus behind. The next explicit action opens the
        // newly selected implementation.
        root.overviewOpen = false;
        root.appDrawerOpen = false;
        root.searchOnlyMode = false;
    }

    onAppDrawerAvailableChanged: {
        if (!root.appDrawerAvailable)
            root.appDrawerOpen = false;
    }

    onAnimatedLeftSidebarWidthChanged: {}

    onAnimatedRightSidebarWidthChanged: {}

    onPoliciesPanelOpenChanged: {
        // A family that presents policies as app windows has no sidebar for this flag
        // to open, so the flag is refused rather than left describing a surface that
        // does not exist.
        if (PanelFamily.nativeAppWindows && policiesPanelOpen) {
            policiesPanelOpen = false;
            return;
        }
        // Edit Mode refuses the sidebars for its whole length: its chrome is
        // Overlay and the sidebars are Top, so an open one is painted over by
        // the toolbar that shares its edge - and neither sidebar is something
        // the mode edits. Refused here, on the flag, because the corners, the
        // bar and the IPC handlers all open them through it.
        if (policiesPanelOpen && root.editMode) {
            policiesPanelOpen = false;
            return;
        }
        if (policiesPanelOpen && !root.policiesEnabled) {
            policiesPanelOpen = false;
            return;
        }
        if (policiesPanelOpen) {
            if (root.activeLeftSidebarMonitor === "") {
                root.activeLeftSidebarMonitor = Hyprland.focusedMonitor?.name ?? "";
            }
            if (Config.sidebarPosition == "right" || Config.sidebarPosition == "left") {
                root.dashboardPanelOpen = false;
            }
        }
    }

    onDashboardPanelOpenChanged: {
        // Before the notification sweep, not after: a refused open must not
        // count as the user having read what it would have shown them.
        if (dashboardPanelOpen && root.editMode) {
            dashboardPanelOpen = false;
            return;
        }
        if (dashboardPanelOpen && !root.dashboardEnabled) {
            dashboardPanelOpen = false;
            return;
        }
        if (dashboardPanelOpen) {
            if (root.activeRightSidebarMonitor === "") {
                root.activeRightSidebarMonitor = Hyprland.focusedMonitor?.name ?? "";
            }
            Notifications.timeoutAll();
            Notifications.markAllRead();
            if (Config.sidebarPosition == "right" || Config.sidebarPosition == "left") {
                root.policiesPanelOpen = false;
            }
        }
    }

    // Sidebar Right (Dashboard) IPC
    IpcHandler {
        target: "sidebarRight"

        function toggle(): void {
            root.toggleRightSidebar();
        }

        function close(): void {
            root.dashboardPanelOpen = false;
        }

        function open(): void {
            root.openRightSidebar();
        }
    }

    // Bindable from Hyprland as quickshell:appDrawerToggle / quickshell:recentsToggle.
    // The tablet family is touch-first, not touch-only: every surface reachable by a
    // gesture also has to be reachable without one.
    GlobalShortcut {
        name: "appDrawerToggle"
        description: "Toggles the tablet app drawer"
        onPressed: root.toggleAppDrawer("")
    }

    GlobalShortcut {
        name: "recentsToggle"
        description: "Toggles the tablet recents carousel"
        onPressed: root.toggleRecents("")
    }

    // App drawer IPC (tablet family)
    IpcHandler {
        target: "appDrawer"

        function toggle(): void {
            root.toggleAppDrawer("");
        }

        function close(): void {
            root.appDrawerOpen = false;
        }

        function open(): void {
            root.openAppDrawer("");
        }
    }

    // Tablet app windows IPC. Also the only way to open one from a script or a keybind,
    // which the drawer alone could not offer.
    IpcHandler {
        target: "tabletApp"

        function open(appId: string): void {
            root.openTabletApp(appId);
        }

        function close(): void {
            root.closeTabletApp();
        }
    }

    // Recents IPC (tablet family)
    IpcHandler {
        target: "recents"

        function toggle(): void {
            root.toggleRecents("");
        }

        function close(): void {
            root.recentsOpen = false;
        }

        function open(): void {
            root.openRecents("");
        }
    }

    // Sidebar Left (Policies) IPC
    IpcHandler {
        target: "sidebarLeft"
        function toggle(): void {
            root.toggleLeftSidebar();
        }
        function close(): void {
            root.sidebarLeftOpen = false;
        }
        function open(): void {
            root.openLeftSidebar();
        }
    }

    // Sidebar Right Global Shortcuts
    GlobalShortcut {
        name: "sidebarRightToggle"
        description: "Toggles right sidebar on press"
        onPressed: {
            root.toggleRightSidebar();
        }
    }
    GlobalShortcut {
        name: "sidebarRightOpen"
        description: "Opens right sidebar on press"
        onPressed: {
            root.openRightSidebar();
        }
    }
    GlobalShortcut {
        name: "sidebarRightClose"
        description: "Closes right sidebar on press"
        onPressed: {
            root.sidebarRightOpen = false;
        }
    }

    // Sidebar Left Global Shortcuts
    GlobalShortcut {
        name: "sidebarLeftToggle"
        description: "Toggles left sidebar on press"
        onPressed: {
            root.toggleLeftSidebar();
        }
    }
    GlobalShortcut {
        name: "sidebarLeftOpen"
        description: "Opens left sidebar on press"
        onPressed: {
            root.openLeftSidebar();
        }
    }
    GlobalShortcut {
        name: "sidebarLeftClose"
        description: "Closes left sidebar on press"
        onPressed: {
            root.sidebarLeftOpen = false;
        }
    }

    GlobalShortcut {
        name: "workspaceNumber"
        description: "Hold to show workspace numbers, release to show icons"
        onPressed: {
            // searchToggleRelease is a release bind and never sees this press, so
            // re-arm it here: Super+V and friends clear the flag, and Hyprland skips
            // the release that would have consumed it.
            root.superReleaseMightTrigger = true;
            if (!PanelFamily.touchFirst)
                root.superDown = true;
        }
        onReleased: {
            if (!PanelFamily.touchFirst)
                root.superDown = false;
        }
    }

    // Edit Mode entry points. `qs -c ii ipc call editMode toggle|open|close`;
    // the shortcut is what the Super+Shift+E bind reaches.
    IpcHandler {
        target: "editMode"

        function toggle(): void {
            root.toggleEditMode();
        }

        function open(): void {
            root.openEditMode();
        }

        function close(): void {
            root.closeEditMode();
        }
    }

    GlobalShortcut {
        name: "editModeToggle"
        description: "Toggles the desktop layout editor"
        onPressed: root.toggleEditMode()
    }

    // Media Mode entry points: `qs -c ii ipc call mediaMode toggle|open|close`
    IpcHandler {
        target: "mediaMode"

        function toggle(): void {
            root.requestMediaMode("toggle");
        }

        function open(): void {
            root.requestMediaMode("open");
        }

        function close(): void {
            root.requestMediaMode("close");
        }

        function chooseFiles(): void {
            LocalMediaSelection.chooseMusicFiles();
        }

        function chooseFolder(): void {
            LocalMediaSelection.chooseMusicFolder();
        }

        // Immersive frontend: "side" keeps the whole cover, "cover" fills the screen.
        function setImmersiveLayout(layout: string): void {
            Persistent.states.background.mediaMode.immersiveArtLayout = layout === "cover" ? "cover" : "side";
        }

        function setPanelsVisible(visible: bool): void {
            Persistent.states.background.mediaMode.coverExpanded = !visible;
        }

        function setImmersiveOptionsOpen(open: bool): void {
            root.mediaModeImmersiveOptionsOpen = open;
        }

        // Manual music video background for the open Media Mode session.
        function setMusicVideo(on: bool): void {
            if (on)
                MusicVideoService.start();
            else
                MusicVideoService.stop();
        }

        // Sync diagnostics: phase, measured drift, playback speed and seek lead.
        function musicVideoStatus(): string {
            return MusicVideoService.debugStatus();
        }
    }
    // ── Bar Popups IPC State ───────────────────────────────────────────────────
    property var openBarPopups: ({})
    property string activeBarPopupMonitor: ""
    readonly property bool anyBarPopupOpen: Object.keys(openBarPopups).length > 0

    readonly property var _barPopupAliases: ({
        "clock": "clock", "calendar": "clock", "date": "clock", "time": "clock",
        "weather": "weather",
        "battery": "battery",
        "bluetooth": "bluetooth",
        "resources": "resources", "systemmonitor": "resources", "usage": "resources",
        "keyboard": "keyboard", "keyboardlayout": "keyboard", "layout": "keyboard",
        "activewindow": "activeWindow", "window": "activeWindow",
        "sports": "sports",
        "portwatcher": "portWatcher", "ports": "portWatcher",
        "passwords": "passwords", "passwordmanager": "passwords", "bitwarden": "passwords",
        "privacy": "privacy",
        "aiplanusage": "aiPlanUsage", "aiplan": "aiPlanUsage",
        "media": "media", "mediacontrols": "media",
        "tray": "tray", "systray": "tray",
        "record": "record", "screenrecord": "record",
        "dictation": "dictation",
        "mode": "mode", "modes": "mode",
        "screenshare": "screenShare", "share": "screenShare",
        "shellupdate": "shellUpdate", "shellupdates": "shellUpdate", "update": "shellUpdate"
    })

    function normalizeBarPopupId(id) {
        if (!id)
            return "";
        return _barPopupAliases[String(id).toLowerCase()] ?? String(id);
    }

    function isBarPopupOpen(popupId, screenName) {
        const key = root.normalizeBarPopupId(popupId);
        if (!key || !root.openBarPopups[key])
            return false;
        return !root.activeBarPopupMonitor || root.activeBarPopupMonitor === screenName;
    }

    function setBarPopupOpen(popupId, open, monitorName) {
        const key = root.normalizeBarPopupId(popupId);
        if (!key)
            return;

        if (open && monitorName !== undefined && monitorName !== "")
            root.activeBarPopupMonitor = monitorName;

        let updated = Object.assign({}, root.openBarPopups);
        if (open) {
            updated[key] = true;
            if (key === "media")
                root.mediaControlsOpen = true;
        } else {
            delete updated[key];
            if (key === "media")
                root.mediaControlsOpen = false;
        }
        root.openBarPopups = updated;

        if (!open && !root.anyBarPopupOpen)
            root.activeBarPopupMonitor = "";
    }

    function openBarPopup(popupId, monitorName) {
        root.setBarPopupOpen(popupId, true, monitorName);
    }

    function closeBarPopup(popupId, monitorName) {
        root.setBarPopupOpen(popupId, false, monitorName);
    }

    function toggleBarPopup(popupId, monitorName) {
        if (root.isBarPopupOpen(popupId, monitorName))
            root.closeBarPopup(popupId, monitorName);
        else
            root.openBarPopup(popupId, monitorName);
    }

    function closeAllBarPopups() {
        root.openBarPopups = ({});
        root.mediaControlsOpen = false;
        root.activeBarPopupMonitor = "";
    }
}
