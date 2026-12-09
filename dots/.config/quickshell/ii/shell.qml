//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
// Qt allocates a depth-stencil renderbuffer per window (and per layer) for 2D opaque batching. The rendered
// output is identical without it; it only trades a little GPU time on heavy overdraw for ~20 MB per
// fullscreen window on HiDPI.
//@ pragma Env QSG_NO_DEPTH_BUFFER=1
// Qt sizes each window's texture atlas to the next power of two over the window, so every
// full-screen layer (background, desktop widgets, island, overview transition) got a
// 2048x2048 RGBA atlas (16 MB of VRAM) the moment it showed its first small image. The atlas
// only batches small icons/shapes; 512x512 holds everything up to 256 px and costs 1 MB
// instead of 4-16 MB per GL window across the shell.
//@ pragma Env QSG_ATLAS_WIDTH=512
//@ pragma Env QSG_ATLAS_HEIGHT=512
// No MALLOC_CONF pragma: jemalloc reads its options at the first allocation, before any pragma is
// applied, so it never reached the shell's own allocator; it only replaced the launcher's narenas:1
// for a crash-relaunched shell. The patched Quickshell compiles narenas:1 in (quickshell-build 0006).
// FFmpeg's hardware decoders on NVIDIA create a CUDA context on the first sound of a session
// (~40 MB that is never released). The shell only plays short sounds and two optional videos
// (lock screen wallpaper, video editor preview), so software decoding is enough.
//@ pragma Env QT_FFMPEG_DECODING_HW_DEVICE_TYPES=
//@ pragma Env QT_FFMPEG_ENCODING_HW_DEVICE_TYPES=
// Qt falls back to the basic render loop on NVIDIA's Wayland EGL, which renders every window in
// turn on the GUI thread. When the GPU has clocked down after a while idle, the driver spin-waits
// there for 50-200 ms and every GUI-driven animation (the overview's opening zoom first) jumps.
// This is applied conditionally in hyprland/env.lua when the active compositor GPU is NVIDIA and
// QSG_RENDER_LOOP is unset — `//@ pragma Env` calls qputenv() unconditionally and would force it on
// non-NVIDIA / hybrid-iGPU sessions and override `QSG_RENDER_LOOP=basic` from custom/env.lua.

// Remove two slashes below and adjust the value to change the UI scale
////@ pragma Env QT_SCALE_FACTOR=1

import "modules/common"
import "modules/common/idleDim"
import "services"
import "panelFamilies"

import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

ShellRoot {
    id: root
    property string openRgbApplyScript: Quickshell.shellPath("scripts/colors/openRGB/apply_openrgb.py")
    property bool openRgbStartupApplied: false

    // Stuff for every panel family
    ReloadPopup {}
    IdleDim {} // hypridle's 120 s dim, see hypr/hypridle.conf
    BarPopupService {}

    // Boot split: only what the FIRST PAINT needs runs during engine load.
    // Everything else starts from a 3 s timer — panel incubation is main-thread
    // work, and ~40 singleton initializations (each spawning one-shot probes,
    // FileView reads or daemons) compete with it and delay the bar's first
    // mapped frame. Services still start exactly once per engine generation:
    // the timer re-arms on every hot reload just like Component.onCompleted did.
    Component.onCompleted: {
        if (Qt.application) {
            Qt.application.applicationName = "quickshell";
            Qt.application.organizationName = "Unknown Organization";
            Qt.application.organizationDomain = "unknown.organization";
        }
        MaterialThemeLoader.reapplyTheme();
        Wallpapers.load(); // The background layer renders the wallpaper — needed for first paint
        ConflictKiller.load(); // Startup hygiene: conflicting notification daemons must die early
        FullGameMode.recover(); // Undo a full game mode session this shell replaces (Hyprland overrides, wallpaper)
        deferredServicesTimer.restart();
    }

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

    Timer {
        id: deferredServicesTimer
        interval: 3000
        onTriggered: root.loadDeferredServices()
    }

    function loadDeferredServices() {
        if (!Config.options.overlay.perfMonitor.gamesAutoWired)
            perfAutoWire.running = true;
        Hyprsunset.load();
        DisplayColorFilter.load();
        Cliphist.refresh();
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
        if (Config.options?.iiTools?.enable ?? true)
            IiLinkService.enabled; // ii tools phone link: reads peers.json, runs ii_link only with a paired phone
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
        // IconThemes is loaded by the settings page when its data is actually needed.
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
        root.applyOpenRgbIfEnabled();
    }

    // Panel families. The list and the switch itself live on PanelFamily now — this file
    // owning a second copy of the family names is how the two drift apart.
    function cyclePanelFamily() {
        PanelFamily.cycle();
    }

    function applyOpenRgbIfEnabled() {
        if (openRgbStartupApplied)
            return;
        if (!Config.ready)
            return;
        if (!(Config.options && Config.options.appearance && Config.options.appearance.openrgb && Config.options.appearance.openrgb.enable))
            return;
        if (!(Config.options && Config.options.appearance && Config.options.appearance.openrgb && Config.options.appearance.openrgb.applyOnStartup))
            return;
        openRgbStartupApplied = true;
        openRgbApplyProc.command = ["python3", openRgbApplyScript];
        openRgbApplyProc.running = false;
        openRgbApplyProc.running = true;
    }

    Connections {
        target: Config
        function onReadyChanged() {
            if (Config.ready)
                root.applyOpenRgbIfEnabled();
        }
    }

    Process {
        id: openRgbApplyProc
    }

    // Families are loaded by URL rather than as inline components: an inline `component: X {}`
    // compiles X and its whole import closure (for Waffle: 144 files plus the FluentWinUI3/Fusion
    // style and Kirigami plugins) at startup even when that family is never active. With a URL,
    // nothing is compiled until the family is wanted.
    //
    // LazyLoader.setSource() compiles the component but never incubates it, and setActive(true)
    // before a component exists is a silent no-op, so `active` must depend on `source` to avoid
    // the family never loading when the two bindings settle in the wrong order.
    component PanelFamilyLoader: LazyLoader {
        required property string identifier
        required property string familyUrl
        property bool extraCondition: true
        readonly property bool wanted: Config.ready && Config.options.panelFamily === identifier && extraCondition
        source: wanted ? familyUrl : ""
        active: wanted && source !== ""
    }

    PanelFamilyLoader {
        identifier: "ii"
        familyUrl: Qt.resolvedUrl("panelFamilies/IllogicalImpulseFamily.qml")
    }

    PanelFamilyLoader {
        identifier: "tablet"
        familyUrl: Qt.resolvedUrl("panelFamilies/TabletFamily.qml")
    }

    PanelFamilyLoader {
        identifier: "waffle"
        familyUrl: Qt.resolvedUrl("panelFamilies/WaffleFamily.qml")
    }

    // Closing destroys the window and its page tree, at once or after
    // `appearance.settingsUnloadDelay` seconds, or never when that is negative;
    // a reopen before then only shows the hidden window again. Screenshot
    // capture only hides it temporarily; its Process belongs to the current
    // page and must survive until capture finishes.

    Loader {
        id: settingsLoader
        // Seconds; 0 frees Settings shortly after it closes (after a brief
        // Wayland teardown grace period so rapid Super+I toggles do not destroy
        // the xdg_toplevel in the same tick as unmap), a negative value never does.
        readonly property int unloadDelay: Config.options?.appearance?.settingsUnloadDelay ?? 0
        readonly property int teardownGraceMs: 400
        readonly property int effectiveUnloadMs: unloadDelay > 0 ? unloadDelay * 1000 : teardownGraceMs
        // Raised when Settings opens, not when it closes: the close would
        // otherwise race `active` below and tear the window down synchronously
        // while the Wayland surface / render thread is still unmapping.
        property bool keptAlive: false

        active: GlobalStates.settingsOpen || GlobalStates.settingsSuspendedForScreenshot || keptAlive
        // Synchronous: the window itself builds in a few tens of ms once
        // compiled (see settingsWarmup), while an asynchronous build held the
        // window back for most of a second. Pages still load asynchronously.
        asynchronous: false
        source: "SettingsWindow.qml"
        onActiveChanged: {
            if (!active && settingsGarbageCollect)
                settingsGarbageCollect.restart();
        }
        onUnloadDelayChanged: {
            settingsUnloadTimer.stop();
            if (GlobalStates.settingsOpen) {
                keptAlive = true;
            } else if (keptAlive && unloadDelay >= 0) {
                settingsUnloadTimer.restart();
            }
        }
    }

    Timer {
        id: settingsUnloadTimer
        interval: settingsLoader.effectiveUnloadMs
        onTriggered: {
            if (!GlobalStates.settingsOpen && !GlobalStates.settingsSuspendedForScreenshot)
                settingsLoader.keptAlive = false;
        }
    }

    Connections {
        target: GlobalStates
        function onSettingsOpenChanged() {
            if (GlobalStates.settingsOpen) {
                settingsUnloadTimer.stop();
                settingsLoader.keptAlive = true;
            } else if (settingsLoader.keptAlive && settingsLoader.unloadDelay >= 0) {
                settingsUnloadTimer.restart();
            }
        }
    }

    // Compiles Settings and the page it opens on ahead of the first open.
    // Compiling is what made the first open of a session slow; an asynchronous
    // component compiles off the GUI thread, and holding it here keeps the
    // compiled code. No objects are created. The other pages (~150 files)
    // compile on their first visit instead of staying resident all session.
    // A fresh window always opens on the first registry page (currentPage 0);
    // deep links name their own page.
    Timer {
        id: settingsWarmup
        property var components: []
        interval: 15000
        running: Config.ready && components.length === 0
        onTriggered: {
            const first = SettingsPageRegistry.pages.length > 0 ? SettingsPageRegistry.pages[0].component : "";
            const urls = first !== "" ? ["SettingsWindow.qml", first] : ["SettingsWindow.qml"];
            settingsWarmup.components = urls.map(url => Qt.createComponent(url, Component.Asynchronous));
        }
    }

    // Loader deletion is deferred. Collect only after its tree and the
    // window-owned search data have been released, never inside destruction.
    Timer {
        id: settingsGarbageCollect
        interval: 1000
        onTriggered: {
            if (!settingsLoader.active)
                gc();
        }
    }

    // Welcome runs in-process so it shares Config, GlobalStates and the same
    // Quickshell lifecycle as Settings and is also destroyed on close after a
    // short Wayland teardown grace period.
    Loader {
        id: welcomeLoader
        property bool keptAlive: false
        active: Config.ready && (GlobalStates.welcomeOpen || keptAlive)
        asynchronous: true
        source: "modules/welcome/WelcomeWindow.qml"
    }

    Timer {
        id: welcomeUnloadTimer
        interval: 400
        onTriggered: {
            if (!GlobalStates.welcomeOpen)
                welcomeLoader.keptAlive = false;
        }
    }

    Connections {
        target: GlobalStates
        function onWelcomeOpenChanged() {
            if (GlobalStates.welcomeOpen) {
                welcomeUnloadTimer.stop();
                welcomeLoader.keptAlive = true;
            } else if (welcomeLoader.keptAlive) {
                welcomeUnloadTimer.restart();
            }
        }
    }

    // The Welcome's stand-in while it is stepped aside for Edit Mode. A layer
    // surface rather than a smaller window: a Wayland toplevel cannot place
    // itself beside the toolbar, and this has to.
    // A number on each physical panel while the displays step asks which is
    // which. One surface per screen, so the answer is on the screen itself.
    LazyLoader {
        id: displayIdentifyLoader
        readonly property bool wanted: Config.ready && GlobalStates.displayIdentifyActive
        source: wanted ? "modules/welcome/WelcomeDisplayIdentifier.qml" : ""
        active: wanted && source !== ""
    }

    LazyLoader {
        id: welcomeCollapsedLoader
        readonly property bool wanted: Config.ready && GlobalStates.welcomeOpen && GlobalStates.welcomeCollapsed
        source: wanted ? "modules/welcome/WelcomeCollapsedPill.qml" : ""
        active: wanted && source !== ""
    }

    // ── The Welcome, when the setup script asked for one ─────────────────────
    //
    // A marker written by the SHELL would mean "I have greeted this user", and
    // that is a one-way door: after the first install it would never open
    // again - not on a reinstall, not after `./setup resetfirstrun`. Deciding
    // is the setup's job, and it already knows the difference between a first
    // install and an update (`INSTALL_FIRSTRUN`).
    //
    // So the setup asks in whichever way can work. If a shell is already
    // running it calls `qs -c ii ipc call welcome open` and this is not
    // involved at all. A real first install is run from a TTY with no shell to
    // answer - and `hyprctl reload` does not re-run exec-once, so it will not
    // start one - and there the setup leaves this file behind instead. Read
    // once, opened once, deleted.
    property bool welcomeRequested: false

    FileView {
        id: welcomeRequest
        path: Directories.welcomeRequestPath
        // No file is the normal state - every start without a pending request
        // would otherwise log a read failure - so the miss is silent and
        // onLoadFailed needs no handler.
        printErrors: false
        onLoaded: root.welcomeRequested = true
        Component.onCompleted: welcomeRequest.reload()
    }

    // Let the session draw itself before a window lands on top of it: on a
    // first login this runs while the bar and the wallpaper are still arriving.
    Timer {
        interval: 2500
        repeat: false
        running: root.welcomeRequested && Config.ready
        onTriggered: {
            root.welcomeRequested = false;
            Quickshell.execDetached(["rm", "-f", welcomeRequest.path]);
            // The clean workspace is `openWelcome`'s own business now — the
            // install's terminal is only the loudest case of the clutter every
            // way in has to get out from under.
            GlobalStates.openWelcome();
        }
    }

    // Shortcuts
    IpcHandler {
        target: "panelFamily"

        function cycle() {
            root.cyclePanelFamily();
        }

        /// Opens the chooser rather than switching. The cycle above stays for anyone who
        /// scripted it, but it is the wrong default: it walks through the family in between.
        function pick(): void {
            GlobalStates.shellSwitcherOpen = true;
        }

        function set(familyId: string): void {
            PanelFamily.select(familyId);
        }

        function list(): string {
            return PanelFamily.available.map(family => family.id).join("\n");
        }
    }

    GlobalShortcut {
        name: "panelFamilyCycle"
        description: "Cycles panel family"

        onPressed: root.cyclePanelFamily()
    }

    GlobalShortcut {
        name: "panelFamilyPicker"
        description: "Opens the shell chooser"

        onPressed: GlobalStates.shellSwitcherOpen = !GlobalStates.shellSwitcherOpen
    }
}
