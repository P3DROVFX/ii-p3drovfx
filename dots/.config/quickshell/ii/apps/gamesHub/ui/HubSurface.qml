pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.modules.common
import qs.services

/**
 * The hub in place of the desktop, on the workspaces with nothing in them. Behind windows there
 * is only the wallpaper: some are transparent, and others float and leave the rest in sight.
 *
 * What it draws is only in memory while somebody can see it: it goes as soon as a game covers
 * it, and half a minute after any other window does.
 */
PanelWindow {
    id: root

    readonly property var monitor: Hyprland.monitorFor(root.screen)
    readonly property bool covered: (root.monitor?.activeWorkspace?.toplevels?.values?.length ?? 0) > 0
    /// A game over the whole screen, and not even the wallpaper is needed.
    readonly property bool buried: GameSession.current !== null && (root.monitor?.activeWorkspace?.hasFullscreen ?? false)
    property bool needed: true
    /// Exclusive takes the keyboard without a click, and is given back right after because it
    /// also holds the pointer: see modules/ii/background/BackgroundWidgetsWindow.qml.
    property bool seed: true

    function takeKeyboard(): void {
        root.seed = true;
        unseed.restart();
    }

    function weigh(): void {
        if (!root.covered) {
            unload.stop();
            root.needed = true;
            root.takeKeyboard();
        } else if (GameSession.current) {
            unload.stop();
            root.needed = false;
        } else {
            unload.restart();
        }
    }

    onCoveredChanged: root.weigh()
    onNeededChanged: if (!root.needed)
        Qt.callLater(gc)
    onHeightChanged: root.measure()
    onWidthChanged: root.measure()

    function measure(): void {
        if (root.width > 0 && root.height > 0)
            HubTheme.u = Math.min(root.width / 1920, root.height / 1000);
    }

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    color: HubTheme.m3background
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: root.covered ? WlrKeyboardFocus.None : root.seed ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
    WlrLayershell.namespace: "quickshell:gamesHub"

    Connections {
        target: GameSession
        function onCurrentChanged(): void {
            if (root.covered)
                root.weigh();
        }
    }

    Timer {
        id: unseed
        interval: 120
        running: true
        onTriggered: root.seed = false
    }
    Timer {
        id: unload
        interval: 30000
        onTriggered: root.needed = false
    }

    /// The game goes on in another screen, and the controller is its.
    readonly property bool inFront: !root.covered && !(GameSession.playing && Hyprland.focusedMonitor !== root.monitor)

    Binding {
        target: HubPad
        property: "mode"
        value: root.locked || !(root.inFront || HubState.menu || HubTray.chosen) ? "game" : GameSession.current ? "alone" : "hub"
    }

    Binding {
        target: HubDownloads
        property: "front"
        value: root.inFront && !root.locked && GameSession.current === null
    }

    Binding {
        target: HubVideo
        property: "front"
        value: root.inFront && root.needed && !root.locked && GameSession.current === null
    }

    property bool locked: false

    function command(name: string): void {
        hub.item?.command(name);
    }

    Loader {
        id: hub
        anchors.fill: parent
        active: root.needed
        // Until the wallpaper is there, and not before: nothing would be a flash of one colour.
        visible: wall.shown < 1
        focus: true
        onLoaded: item.forceActiveFocus()
        sourceComponent: Hub {
            reserved: GamesConfig.options.showBar ? Math.round(44 * HubTheme.u) : 0
        }
    }

    Loader {
        id: wall
        readonly property bool wanted: root.covered && !root.buried
        property real shown: wall.wanted && (wall.item?.ready ?? false) ? 1 : 0
        // To the hub there is nothing to wait for: it is what was asked for.
        Behavior on shown {
            enabled: wall.wanted
            HubMove {}
        }
        anchors.fill: parent
        active: wall.wanted
        opacity: wall.shown

        sourceComponent: Rectangle {
            readonly property bool ready: picture.status !== Image.Loading
            color: HubTheme.m3background

            Image {
                id: picture
                readonly property string path: HubWallpaper.of(root.screen)
                anchors.fill: parent
                source: path ? `file://${path}` : ""
                sourceSize: Qt.size(root.width, root.height)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
            }
        }
    }
}
