pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.modules.common

/**
 * Slim GlobalStates for the standalone Settings app (apps/settingsApp/settings.qml).
 *
 * Replaces the shell's 4300-line GlobalStates.qml inside the Settings process so
 * Settings never registers duplicate GlobalShortcuts or wakes up shell-only
 * daemons (Notifications D-Bus server, IiLinkService, KdeConnect, DiscordVoice, etc.).
 * Shell-side actions triggered from Settings pages are forwarded via `qs -c ii ipc call`.
 */
Singleton {
    id: root

    // ── Settings lifecycle & navigation ──────────────────────────────────────
    // IslandPolicy checks the bar in both centered and floating modes.
    readonly property bool barEnabled: ShellModePolicy.barEnabled
    property bool settingsOpen: false
    property bool settingsSuspendedForScreenshot: false
    property string settingsPendingPageName: ""
    property string settingsPendingSubPage: ""
    property string settingsPendingSection: ""
    property int settingsNavigationRequest: 0
    property string settingsNetworkTab: ""

    function _shellIpc(args): void {
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call"].concat(args));
    }

    function openSettings(): void {
        root.settingsOpen = true;
    }

    function toggleSettings(): void {
        root.settingsOpen = !root.settingsOpen;
    }

    function openSettingsPage(pageId, subPageId, sectionId): void {
        const targetSubPage = subPageId || "";
        const targetSection = sectionId || "";
        // SettingsWindow resolves legacy component names and falls back to
        // the default page for obsolete links. Always finish opening.
        root.settingsPendingPageName = pageId || "";
        root.settingsPendingSubPage = targetSubPage;
        root.settingsPendingSection = targetSection;
        root.settingsNavigationRequest += 1;
        root.settingsOpen = true;
    }

    function consumePendingSettingsPage(): string {
        const pending = root.settingsPendingPageName;
        root.settingsPendingPageName = "";
        return pending;
    }

    // ── Shared widget & service state (inert in standalone Settings) ─────────
    property bool lockLookActive: false
    property bool screenLocked: false
    // The shared LockSurface also reads these when previewing the built-in lock.
    // The standalone window never edits islands or authenticates a session.
    readonly property bool editLockPreview: false
    readonly property bool aodUsesClockFace: false
    readonly property bool screenUnlockFailed: false
    readonly property bool lockFailureShown: false
    property string lockFaceTrial: ""
    readonly property bool capsLockActive: false
    property bool presetBarHidden: false
    property bool presetRecoloring: false
    property bool presetHoldMotion: false
    property bool presetWorkDeferred: false
    // Standalone app windows are always an active interactive surface, so StyledToolTip works.
    property bool overlayOpen: true
    property bool barOpen: true
    property bool anyBarPopupOpen: false
    property bool policiesPanelOpen: false
    property bool dashboardPanelOpen: false
    property alias sidebarLeftOpen: root.policiesPanelOpen
    property alias sidebarRightOpen: root.dashboardPanelOpen
    property bool cheatsheetOpen: false
    property bool overviewOpen: false
    property bool searchOnlyMode: false
    property bool wallpaperSelectorOpen: false
    property bool sessionOpen: false
    property bool desktopMenuOpen: false
    property bool islandDashboardOpen: false
    property bool notesAppOpen: false
    property bool notesOpen: false
    property bool clockAppOpen: false
    property bool healthAppOpen: false
    property bool vitalsAppOpen: false
    property bool usageOpen: false
    property bool modesOpen: false
    property bool mediaModeActive: false
    property int mediaModeCount: 0
    property bool phoneCameraRunning: false
    property bool phoneMicRunning: false
    property bool alarmRinging: false
    property bool crosshairOpen: false
    property bool welcomeOpen: false
    property bool welcomeCollapsed: false
    property bool displayIdentifyActive: false
    property bool scrollingLayoutActive: false
    property var dockContents: []

    readonly property bool islandOwnsOverview:
        (Config.options?.dynamicIsland?.enable ?? false)
        && (Config.options?.dynamicIsland?.search?.enable ?? false)

    // ── Forwarded shell actions ──────────────────────────────────────────────
    property bool editMode: false
    property string editTab: ""
    onEditTabChanged: {
        if (editTab !== "")
            root._shellIpc(["settings", "setEditTab", editTab]);
    }
    property bool editBarDragActive: false
    property bool editBarMenuOpen: false
    property bool editDrawerOpen: false
    property string editDrawerSection: "widgets"
    property bool editSearchFocused: false
    property var editWidgetMenuCanvas: null
    property bool editWidgetMenuOpen: false
    signal editBarDragCancel()
    signal editSearchFocusRequested()
    signal editSearchReleaseRequested()
    function closeDesktopMenu() {}
    function closeEditBarMenu() {}
    function closeEditWidgetMenu() {}
    function editHistoryBeginBatch() {}
    function editHistoryEndBatch() {}
    function editUndo() {}
    function editRedo() {}

    function requestBarPlacement(bottom: bool, vertical: bool): bool {
        // The live bar is in the shell process. Let ShellModePolicy save the
        // placement through Config, which the shell watches for changes.
        return false;
    }

    function openEditMode(): void {
        root._shellIpc(["editMode", "open"]);
    }

    property bool hubModePreview: false
    onHubModePreviewChanged: {
        if (hubModePreview) {
            root._shellIpc(["settings", "setHubModePreview", "true"]);
            hubModePreview = false;
        }
    }

    property var oledSaverMonitors: []
    function toggleOledSaver(monitor = ""): void {
        root._shellIpc(["settings", "toggleOledSaver", String(monitor ?? "")]);
    }

    property bool oskOpen: false
    onOskOpenChanged: {
        root._shellIpc(["settings", "setOskOpen", oskOpen ? "true" : "false"]);
    }

    property bool osdVolumeOpen: false
    property string osdCurrentIndicator: "volume"
    function osdInteraction(): void {
        root._shellIpc(["osd", "trigger"]);
    }

    function toggleLeftSidebar(): void {
        root._shellIpc(["sidebarLeft", "toggle"]);
    }

    function toggleCheatsheet(): void {
        root._shellIpc(["cheatsheet", "toggle"]);
    }

    function toggleSearchOnly(): void {
        root._shellIpc(["settings", "toggleSearchOnly"]);
    }

    function openNotes(noteId = ""): void {
        const id = String(noteId ?? "");
        root._shellIpc(id ? ["notes", "openNote", id] : ["notes", "open"]);
    }

    function openClockApp(tab = ""): void {
        const t = String(tab ?? "");
        root._shellIpc(t ? ["clock", "openTab", t] : ["clock", "open"]);
    }

    function openCalendarApp(dateStr = "", mode = ""): void {
        const date = String(dateStr ?? "");
        const view = String(mode ?? "");
        root._shellIpc(date ? ["calendar", "openDate", date]
            : view ? ["calendar", "openMode", view] : ["calendar", "open"]);
    }

    function openEmailApp(account = ""): void {
        root._shellIpc(["email", "open"]);
    }

    function openFileManagerApp(path = ""): void {
        const target = String(path ?? "");
        root._shellIpc(target ? ["filemanager", "openPath", target] : ["filemanager", "open"]);
    }

    function openGalleryApp(path = ""): void {
        const target = String(path ?? "");
        root._shellIpc(target ? ["gallery", "openPath", target] : ["gallery", "open"]);
    }

    function openVideoApp(path = ""): void {
        const target = String(path ?? "");
        root._shellIpc(target ? ["video", "openPath", target] : ["video", "open"]);
    }

    function openTextEditorApp(path = ""): void {
        const target = String(path ?? "");
        root._shellIpc(["texteditor", "open", target]);
    }

    function openMusicApp(): void {
        if (!(Config.options?.musicApp?.enable ?? true))
            return;
        const floating = Config.options?.musicApp?.openFloating ?? true;
        Quickshell.execDetached([Directories.scriptPath + "/ytmusic/launch.sh", floating ? "--floating" : "--tiling"]);
    }

    function openCameraApp(): void {
        root._shellIpc(["camera", "open"]);
    }

    function openCalculatorApp(page = ""): void {
        const p = String(page ?? "");
        root._shellIpc(p ? ["calculatorApp", "openPage", p] : ["calculatorApp", "open"]);
    }

    function openProgramsApp(desktopId = ""): void {
        const id = String(desktopId ?? "");
        root._shellIpc(id ? ["programsApp", "uninstall", id] : ["programsApp", "open"]);
    }

    function openMonitorApp(page = ""): void {
        const p = String(page ?? "");
        root._shellIpc(p ? ["monitorApp", "openPage", p] : ["monitorApp", "open"]);
    }

    function openIiToolsApp(page = ""): void {
        const p = String(page ?? "");
        root._shellIpc(p ? ["iiToolsApp", "openPage", p] : ["iiToolsApp", "open"]);
    }

    function openWeatherApp(page = ""): void {
        const p = String(page ?? "");
        root._shellIpc(p ? ["weatherApp", "openPage", p] : ["weatherApp", "open"]);
    }

    function openEasyEffectsApp(tab = ""): void {
        root._shellIpc(["settings", "openEasyEffects", String(tab ?? "")]);
    }

    function openUsageApp(tab = ""): void {
        root._shellIpc(["settings", "openUsage", String(tab ?? "")]);
    }

    function openModesApp(tab = ""): void {
        root._shellIpc(["settings", "openModes", String(tab ?? "")]);
    }

    function openHealthApp(tab = "", findingId = ""): void {
        root._shellIpc(["settings", "openHealth", String(tab ?? "")]);
    }

    function openVitalsApp(page = ""): void {
        root._shellIpc(["settings", "openVitals", String(page ?? "")]);
    }
}
