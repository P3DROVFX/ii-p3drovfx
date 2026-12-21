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
// Map the actual settings window as soon as its controls exist. No image
// of the previous session covers the interactive window during startup.

import QtQuick
import Quickshell

ShellRoot {
    id: appRoot

    FloatingWindow {
        id: window
        visible: false
        property Item settingsController: null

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
    }

    Component.onCompleted: {
        // The runtime cache (scripts/apps/launch-settings.sh) keeps the session
        // in its own module tree; run from the source tree it sits beside this.
        const url = Quickshell.env("II_SETTINGS_SESSION_URL") || Qt.resolvedUrl("SettingsSession.qml");
        const session = Qt.createComponent(url, Component.Asynchronous);
        const connected = session.status === Component.Loading;
        const build = () => {
            if (session.status === Component.Loading)
                return;
            if (session.status !== Component.Ready) {
                console.error("[Settings] cannot load", url, session.errorString());
                Qt.callLater(() => Qt.exit(1));
                return;
            }
            if (connected)
                session.statusChanged.disconnect(build);
            const instance = session.createObject(appRoot, { hostWindow: window });
            if (!instance) {
                console.error("[Settings] cannot instantiate", url, session.errorString());
                Qt.callLater(() => Qt.exit(1));
                return;
            }
            window.visible = true;
        };
        if (connected)
            session.statusChanged.connect(build);
        else
            build();
    }
}
