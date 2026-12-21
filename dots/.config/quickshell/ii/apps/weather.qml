//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// ii Weather: standalone shell app.
// Runs in its own qs -p process so closing it returns 100% of its RAM to the OS.
//   qs -p ~/.config/quickshell/ii/apps/weather.qml [ipc call weather open [page]]

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.clock.components
import qs.weather

ApplicationWindow {
    id: root

    readonly property real screenWidth: Screen.width || 1920
    readonly property real screenHeight: Screen.height || 1080
    readonly property real familyWidth: Math.min(1500, Math.max(900, root.screenWidth * 0.92)) + 40
    readonly property real familyHeight: Math.min(700, Math.max(460, root.screenHeight * 0.62)) + 100

    visible: true
    title: "ii Weather"
    width: Math.round(Math.min(root.familyWidth, root.screenWidth * 0.95))
    height: Math.round(Math.min(root.familyHeight, root.screenHeight * 0.85))
    minimumWidth: ClockStyle.windowMinWidth
    minimumHeight: ClockStyle.windowMinHeight
    color: Appearance.windowColor(ClockStyle.colBackground)

    onClosing: Qt.quit()

    readonly property var pageIds: ["overview", "forecast", "air", "map", "settings"]

    Component.onCompleted: {
        WeatherAppService.activate();
        const initPage = String(Quickshell.env("II_WEATHER_INITIAL_PAGE") ?? "").trim();
        if (initPage.length > 0 && root.pageIds.includes(initPage))
            GlobalStates.weatherAppPendingPage = initPage;
    }

    IpcHandler {
        target: "weather"

        function open(page: string): void {
            const requested = String(page ?? "").trim();
            if (requested.length > 0 && root.pageIds.includes(requested))
                GlobalStates.weatherAppPendingPage = requested;
            root.raise();
            root.requestActivate();
        }

        function openPlace(query: string): void {
            const q = String(query ?? "").trim();
            if (q.length >= 2)
                WeatherAppService.search(q);
            root.raise();
            root.requestActivate();
        }

        function refresh(): void {
            WeatherAppService.refresh(true);
        }

        function quit(): void {
            Qt.quit();
        }
    }

    ScreenFitScale {
        anchors.fill: parent
        focus: true
        screen: root.screen

        WeatherAppContent {
            anchors.fill: parent
            focus: true
            onCloseRequested: Qt.quit()
        }
    }
}
