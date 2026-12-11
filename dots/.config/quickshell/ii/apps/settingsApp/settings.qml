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
//
//   qs -p ~/.config/quickshell/ii/apps/settingsApp/settings.qml
//   qs -p ~/.config/quickshell/ii/apps/settingsApp/settings.qml ipc call settings openPage background
//   qs -p ~/.config/quickshell/ii/apps/settingsApp/settings.qml ipc call settings quit
//
// This file is only the window, and imports nothing from the shell: any file
// importing qs.services makes Qt load every service in it, ~380 files and
// ~250 ms on the type loader thread before anything can be shown. The window
// maps first, so Hyprland's open animation runs while they load, and
// SettingsSession.qml is built into it once they are in.

import QtCore
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: appRoot

    property bool _sessionBuilt: false
    property bool _windowShown: false

    FloatingWindow {
        id: window

        // Set by SettingsWindow once its sidebar and first page are built.
        property bool contentShown: false
        readonly property string generatedDir: `${String(StandardPaths.writableLocation(StandardPaths.StateLocation)).replace(/^file:\/\//, "")}/user/generated`
        readonly property string placeholderStylePath: `${window.generatedDir}/settings_window_style.json`
        readonly property string snapshotPath: `${window.generatedDir}/settings_window_snapshot.png`
        readonly property string colorsDigest: Qt.md5(colorsFile.text())
        readonly property bool deepLinked: ["II_SETTINGS_INITIAL_PAGE", "II_SETTINGS_INITIAL_SUBPAGE", "II_SETTINGS_INITIAL_SECTION"]
            .some(name => String(Quickshell.env(name) ?? "").trim() !== "")
        readonly property string placeholderStyle: placeholderStyleFile.loaded ? placeholderStyleFile.text() : ""
        readonly property var placeholder: {
            try {
                return JSON.parse(window.placeholderStyle);
            } catch (e) {
                return {};
            }
        }

        title: "illogical-impulse Settings"
        // Clamped to the screen: on a 1366x768 laptop the fixed 750 px height (and minimum)
        // ran past the bottom edge.
        readonly property real screenWidth: window.screen?.width ?? 1920
        readonly property real screenHeight: window.screen?.height ?? 1080
        implicitWidth: Math.min(1100, Math.round(window.screenWidth * 0.92))
        implicitHeight: Math.min(750, Math.round(window.screenHeight * 0.88))
        minimumSize: Qt.size(Math.min(750, Math.round(window.screenWidth * 0.9)),
            Math.min(500, Math.round(window.screenHeight * 0.75)))
        color: "transparent"

        // Closed before there is a session to notice: nothing else would quit.
        onVisibleChanged: {
            if (window.visible)
                appRoot._windowShown = true;
            else if (appRoot._windowShown && !appRoot._sessionBuilt)
                Qt.exit(0);
        }

        // SettingsWindow's background as it was last time. Empty on a first
        // run: the window then stays clear until its content arrives.
        Rectangle {
            anchors.fill: parent
            visible: !window.contentShown
            color: window.placeholder.color ?? "transparent"
            radius: window.placeholder.radius ?? 0
            border.width: window.placeholder.border ? 1 : 0
            border.color: window.placeholder.border ?? "transparent"
        }

        // The first page as SettingsWindow last saw it, shown until the real one
        // is built (~400 ms). Not when the window would open on something else
        // or look different: another page, another size, another palette.
        Image {
            id: snapshot
            readonly property var shot: window.placeholder.snapshot
            readonly property bool matches: !window.deepLinked && !!shot
                && shot.width === window.width && shot.height === window.height
                && shot.colors === window.colorsDigest
            anchors.fill: parent
            // Above the real page, and kept a moment after it is built: its wallpaper
            // preview and swatches load asynchronously and were blank for ~125 ms.
            z: 1
            visible: opacity > 0 && status === Image.Ready
            source: matches ? `file://${window.snapshotPath}` : ""
            asynchronous: true
            cache: false

            SequentialAnimation {
                running: window.contentShown
                PauseAnimation { duration: 200 }
                NumberAnimation { target: snapshot; property: "opacity"; to: 0; duration: 120 }
            }
        }
    }

    FileView {
        id: placeholderStyleFile
        path: window.placeholderStylePath
        blockLoading: true
        printErrors: false
    }

    FileView {
        id: colorsFile
        path: `${window.generatedDir}/colors.json`
        blockLoading: true
        printErrors: false
    }

    Component.onCompleted: {
        // The runtime cache (scripts/apps/launch-settings.sh) keeps the session
        // in its own module tree; run from the source tree it sits beside this.
        const url = Quickshell.env("II_SETTINGS_SESSION_URL") || Qt.resolvedUrl("SettingsSession.qml");
        const session = Qt.createComponent(url, Component.Asynchronous);
        const build = () => {
            if (session.status === Component.Loading)
                return;
            if (session.status !== Component.Ready) {
                console.error("[Settings] cannot load", url, session.errorString());
                Qt.exit(1);
                return;
            }
            appRoot._sessionBuilt = true;
            session.createObject(appRoot, { hostWindow: window });
        };
        if (session.status === Component.Loading)
            session.statusChanged.connect(build);
        else
            build();
    }
}
