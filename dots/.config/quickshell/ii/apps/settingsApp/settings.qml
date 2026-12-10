//@ pragma UseQApplication
//@ pragma Env II_SETTINGS_APP=1
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
//@ pragma Env QSG_NO_DEPTH_BUFFER=1
//@ pragma Env QSG_ATLAS_WIDTH=512
//@ pragma Env QSG_ATLAS_HEIGHT=512
//@ pragma Env QT_FFMPEG_DECODING_HW_DEVICE_TYPES=
//@ pragma Env QT_FFMPEG_ENCODING_HW_DEVICE_TYPES=

// Settings: standalone shell app running in its own qs -p process.
// Closing the window flushes pending Config/Persistent writes and exits the
// process so 100% of its RAM is reclaimed by the OS and qs -c ii retains 0 MB.
//
//   qs -p ~/.config/quickshell/ii/apps/settingsApp/settings.qml
//   qs -p ~/.config/quickshell/ii/apps/settingsApp/settings.qml ipc call settings openPage background
//   qs -p ~/.config/quickshell/ii/apps/settingsApp/settings.qml ipc call settings quit

import QtQuick
import Quickshell
import Quickshell.Io

import qs
import qs.modules.common

ShellRoot {
    id: appRoot

    property bool _quitting: false
    property bool _started: false

    function flushAndQuit(): void {
        if (appRoot._quitting)
            return;
        appRoot._quitting = true;
        GlobalStates.settingsOpen = false;
        if (settingsWindow)
            settingsWindow.visible = false;
        if (typeof Config.flushPendingWrites === "function")
            Config.flushPendingWrites();
        if (typeof Persistent.flushPendingWrites === "function")
            Persistent.flushPendingWrites();
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "settings", "notifyClosed"]);
        quitTimer.restart();
    }

    function bringToFront(): void {
        Quickshell.execDetached([
            "hyprctl", "dispatch", "focuswindow", "title:^(illogical-impulse Settings)$"
        ]);
    }

    Timer {
        id: quitTimer
        // Brief window for atomic FileView.writeAdapter() to commit on disk before exit.
        interval: 80
        repeat: false
        onTriggered: Qt.exit(0)
    }

    Connections {
        target: GlobalStates
        function onSettingsOpenChanged() {
            if (!appRoot._started)
                return;
            if (!GlobalStates.settingsOpen && !GlobalStates.settingsSuspendedForScreenshot) {
                appRoot.flushAndQuit();
            }
        }
    }

    Component.onCompleted: {
        const initPage = String(Quickshell.env("II_SETTINGS_INITIAL_PAGE") ?? "").trim();
        const initSubPage = String(Quickshell.env("II_SETTINGS_INITIAL_SUBPAGE") ?? "").trim();
        const initSection = String(Quickshell.env("II_SETTINGS_INITIAL_SECTION") ?? "").trim();
        if (initPage !== "" || initSubPage !== "" || initSection !== "") {
            GlobalStates.openSettingsPage(initPage, initSubPage, initSection);
        } else {
            GlobalStates.settingsOpen = true;
        }
        appRoot._started = true;
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "settings", "notifyOpen"]);
    }

    IpcHandler {
        target: "settings"

        function open(): void {
            GlobalStates.settingsOpen = true;
            appRoot.bringToFront();
        }

        function openPage(pageId: string): void {
            GlobalStates.openSettingsPage(pageId);
            appRoot.bringToFront();
        }

        function openSection(pageId: string, sectionTitle: string): void {
            GlobalStates.openSettingsPage(pageId, "", sectionTitle);
            appRoot.bringToFront();
        }

        function openSubPage(pageId: string, subPage: string): void {
            GlobalStates.openSettingsPage(pageId, subPage || "");
            appRoot.bringToFront();
        }

        function openTarget(pageId: string, subPage: string, sectionTitle: string): void {
            GlobalStates.openSettingsPage(pageId || "", subPage || "", sectionTitle || "");
            appRoot.bringToFront();
        }

        function toggle(): void {
            appRoot.flushAndQuit();
        }

        function quit(): void {
            appRoot.flushAndQuit();
        }
    }

    SettingsWindow {
        id: settingsWindow
    }
}
