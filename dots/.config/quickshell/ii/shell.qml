//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
// Qt allocates a depth-stencil renderbuffer per window (and per layer) for 2D opaque batching. The rendered
// output is identical without it; it only trades a little GPU time on heavy overdraw for ~20 MB per
// fullscreen window on HiDPI.
//@ pragma Env QSG_NO_DEPTH_BUFFER=1
// One coverage value per pixel for QtRendering on translucent surfaces and fractional scales.
//@ pragma Env QSG_DISTANCEFIELD_ANTIALIASING=gray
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
// NVIDIA's driver busy-waits in the render threads by default: a video wallpaper spent three times
// the CPU waiting for the GPU. Processes started by the shell keep the original environment.
//@ pragma DefaultEnv __GL_YIELD=USLEEP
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
// Keep the URL-loaded module visible to the classic Quickshell scanner.
import "modules/common/startup"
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

    // Each Process start blocks this thread until the child has exec'd. At login ~100
    // status probes waited on a cold disk and held the wallpaper's first frame back
    // ~0.8 s, so quickshell-ii-git (patch 0014) queues them until the bar has painted.
    // Stock Quickshell has no such property: the assignment throws and is ignored.
    readonly property bool holdProcesses: !PanelSchedule.afterFirstPaint
    onHoldProcessesChanged: root.applyProcessHold()
    function applyProcessHold() {
        try {
            Quickshell.holdProcesses = root.holdProcesses;
        } catch (e) {}
    }

    // Initialize the services the desktop needs before the bars and panels.
    // The delayed services start once per engine generation.
    Component.onCompleted: {
        root.applyProcessHold();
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

    Timer {
        id: deferredServicesTimer
        interval: 3000
        onTriggered: deferredServices.delayElapsed = true
    }

    // A timer alone defers instantiation. The URL also defers compiling the
    // services referenced by the startup routine.
    Loader {
        id: deferredServices
        property bool delayElapsed: false
        property bool started: false
        readonly property bool readyToStart: delayElapsed && Config.ready
            && (PanelSchedule.firstBarFinished || PanelSchedule.bootSettled)
        onReadyToStartChanged: {
            if (readyToStart && !started) {
                root.applyOpenRgbIfEnabled();
                started = true;
            }
        }
        active: started
        source: Qt.resolvedUrl("modules/common/startup/DeferredServices.qml")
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
        readonly property bool wanted: Config.ready && PanelFamily.current === identifier && extraCondition
        source: wanted ? familyUrl : ""
        active: wanted && source !== ""
        onItemChanged: if (wanted && active && PanelSchedule.traceStartup) console.info("II_BOOT family loaded", identifier)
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

    // Settings runs as a standalone process (apps/settingsApp/settings.qml)
    // launched by GlobalStates.openSettings / toggleSettings / openSettingsPage,
    // so closing it returns 100% of its RAM to the OS and qs -c ii retains 0 MB.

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

    // Every open right-click menu closes on a workspace switch (Super+number,
    // a touchpad swipe, a special workspace): ContextMenus.dismissAll.
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "activespecialv2") {
                ContextMenus.dismissAll();
                return;
            }
            if (event.name !== "workspacev2")
                return;
            // Focus moving to a monitor whose workspace is already on screen
            // (the click that opened a menu there) is not a switch. Read before
            // HyprlandData refreshes: its update is an async hyprctl call.
            const id = parseInt(String(event.data).split(",")[0]);
            const onScreen = (HyprlandData.monitors ?? []).some(m => m?.activeWorkspace?.id === id);
            if (!onScreen)
                ContextMenus.dismissAll();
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
