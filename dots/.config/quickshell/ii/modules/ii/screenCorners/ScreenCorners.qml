import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQml.Models
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: screenCorners
    readonly property Toplevel activeWindow: ToplevelManager.activeToplevel
    property var actionForCorner: ({
            [RoundCorner.CornerEnum.TopLeft]: () => GlobalStates.sidebarLeftOpen = !GlobalStates.sidebarLeftOpen,
            [RoundCorner.CornerEnum.BottomLeft]: () => GlobalStates.sidebarLeftOpen = !GlobalStates.sidebarLeftOpen,
            [RoundCorner.CornerEnum.TopRight]: () => GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen,
            [RoundCorner.CornerEnum.BottomRight]: () => GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen
        })
    property var openActionForCorner: ({
            [RoundCorner.CornerEnum.TopLeft]: () => GlobalStates.sidebarLeftOpen = true,
            [RoundCorner.CornerEnum.BottomLeft]: () => GlobalStates.sidebarLeftOpen = true,
            [RoundCorner.CornerEnum.TopRight]: () => GlobalStates.sidebarRightOpen = true,
            [RoundCorner.CornerEnum.BottomRight]: () => GlobalStates.sidebarRightOpen = true
        })

    // One strip window per screen edge (top, bottom) draws both of that edge's corners.
    // Four 22 px windows per screen cost four GL contexts and render threads (~6 MB of RAM
    // each on NVIDIA); a full-width strip of the same height adds only a few hundred KB of
    // buffer and halves the window count. Input stays limited to the corner-open regions.
    component CornerStripWindow: PanelWindow {
        id: stripWindow
        property bool fullscreen
        property bool isBottom
        visible: Config.ready && ((Config.options.appearance.fakeScreenRounding === 1 || Config.options.appearance.fakeScreenRounding === 2) || Config.options.sidebar.cornerOpen.enable)

        readonly property bool isCornerOpenActive: Config.ready && Config.options.sidebar.cornerOpen.enable && (Config.options.sidebar.cornerOpen.bottom == stripWindow.isBottom)
        readonly property bool deadPixelWorkaround: Config.options.interactions.deadPixelWorkaround.enable

        exclusionMode: ExclusionMode.Ignore
        mask: Region {
            Region { item: stripWindow.isCornerOpenActive ? leftPiece.interactionItem : null }
            Region { item: stripWindow.isCornerOpenActive ? rightPiece.interactionItem : null }
        }
        WlrLayershell.namespace: "quickshell:screenCorners"
        WlrLayershell.layer: WlrLayer.Overlay
        color: "transparent"

        anchors {
            top: !stripWindow.isBottom
            bottom: stripWindow.isBottom
            left: true
            right: true
        }
        margins {
            right: stripWindow.deadPixelWorkaround ? -1 : 0
            bottom: (stripWindow.deadPixelWorkaround && stripWindow.isBottom) ? -1 : 0
        }

        implicitHeight: isCornerOpenActive ? Math.max(Appearance.rounding.screenRounding, Config.options.sidebar.cornerOpen.cornerRegionHeight) : Appearance.rounding.screenRounding

        CornerPiece {
            id: leftPiece
            window: stripWindow
            corner: stripWindow.isBottom ? RoundCorner.CornerEnum.BottomLeft : RoundCorner.CornerEnum.TopLeft
            anchors.left: parent.left
        }
        CornerPiece {
            id: rightPiece
            window: stripWindow
            corner: stripWindow.isBottom ? RoundCorner.CornerEnum.BottomRight : RoundCorner.CornerEnum.TopRight
            anchors.right: parent.right
        }
    }

    component NativeCorner: QtObject {
        id: nativeCorner
        property var screen: null
        property bool top: true
        property bool left: true
        property bool shown: true
        property QtObject surface: null

        Component.onCompleted: {
            try {
                nativeCorner.surface = Qt.createQmlObject(
                    'import QtQuick\n' +
                    'import Quickshell.Wayland\n' +
                    'import qs.modules.common\n' +
                    'WlrExclusiveZone {\n' +
                    '    property QtObject host: null\n' +
                    '    screen: host ? host.screen : null\n' +
                    '    visible: host ? host.shown : false\n' +
                    '    namespace: "quickshell:screenCorners"\n' +
                    '    layer: WlrLayer.Overlay\n' +
                    '    exclusiveZone: -1\n' +
                    '    cornerRadius: Appearance.rounding.screenRounding\n' +
                    '    cornerColor: "#000000"\n' +
                    '    anchors {\n' +
                    '        top: host ? host.top : false\n' +
                    '        bottom: host ? !host.top : false\n' +
                    '        left: host ? host.left : false\n' +
                    '        right: host ? !host.left : false\n' +
                    '    }\n' +
                    '}\n',
                    nativeCorner,
                    'ScreenCornerNative'
                );
                if (nativeCorner.surface)
                    nativeCorner.surface.host = nativeCorner;
            } catch (e) {
                console.warn("[ScreenCorners] native corner surface failed:", e);
            }
        }
        Component.onDestruction: {
            if (nativeCorner.surface) {
                nativeCorner.surface.destroy();
                nativeCorner.surface = null;
            }
        }
    }

    component CornerPiece: Item {
        id: piece
        required property var window
        property var corner
        readonly property Item interactionItem: sidebarCornerOpenInteractionLoader

        readonly property bool isTop: corner === RoundCorner.CornerEnum.TopLeft || corner === RoundCorner.CornerEnum.TopRight
        readonly property bool isBottom: !isTop
        readonly property bool isLeft: corner === RoundCorner.CornerEnum.TopLeft || corner === RoundCorner.CornerEnum.BottomLeft
        readonly property bool isRight: !isLeft

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Math.max(cornerWidget.width, sidebarCornerOpenInteractionLoader.width)

        RoundCorner {
            id: cornerWidget
            visible: true
            opacity: (Config.options.appearance.fakeScreenRounding === 1 || (Config.options.appearance.fakeScreenRounding === 2 && !piece.window.fullscreen)) ? 1.0 : 0.0
            corner: piece.corner
            rightVisualMargin: (piece.window.deadPixelWorkaround && piece.isRight) * 1
            bottomVisualMargin: (piece.window.deadPixelWorkaround && piece.isBottom) * 1

            implicitSize: Appearance.rounding.screenRounding
            anchors {
                top: piece.isTop ? parent.top : undefined
                bottom: piece.isBottom ? parent.bottom : undefined
                left: piece.isLeft ? parent.left : undefined
                right: piece.isRight ? parent.right : undefined
            }
        }

        Loader {
            id: sidebarCornerOpenInteractionLoader
            active: piece.window.isCornerOpenActive
            visible: !piece.window.fullscreen
            width: active ? Config.options.sidebar.cornerOpen.cornerRegionWidth : 0
            height: active ? Config.options.sidebar.cornerOpen.cornerRegionHeight : 0
            anchors {
                top: piece.isTop ? parent.top : undefined
                bottom: piece.isBottom ? parent.bottom : undefined
                left: piece.isLeft ? parent.left : undefined
                right: piece.isRight ? parent.right : undefined
            }

            sourceComponent: FocusedScrollMouseArea {
                id: mouseArea
                enabled: !piece.window.fullscreen
                anchors.fill: parent
                hoverEnabled: true
                onPositionChanged: {
                    if (Config.options.sidebar.cornerOpen.clickless || !Config.options.sidebar.cornerOpen.clicklessCornerEnd)
                        return;
                    const verticalOffset = Config.options.sidebar.cornerOpen.clicklessCornerVerticalOffset;
                    const correctX = (piece.isRight && mouseArea.mouseX >= mouseArea.width - 2) || (piece.isLeft && mouseArea.mouseX <= 2);
                    const correctY = (piece.isTop && mouseArea.mouseY > verticalOffset || piece.isBottom && mouseArea.mouseY < mouseArea.height - verticalOffset);
                    if (correctX && correctY)
                        screenCorners.openActionForCorner[piece.corner]();
                }
                onEntered: {
                    if (Config.options.sidebar.cornerOpen.clickless)
                        screenCorners.openActionForCorner[piece.corner]();
                }
                onPressed: screenCorners.actionForCorner[piece.corner]()
                onScrollDown: {
                    if (!Config.options.sidebar.cornerOpen.valueScroll)
                        return;
                    if (piece.isLeft)
                        Brightness.decreaseBrightness();
                    else {
                        const currentVolume = Audio.value;
                        const step = currentVolume < 0.1 ? 0.01 : 0.02 || 0.2;
                        Audio.sink.audio.volume -= step;
                    }
                }
                onScrollUp: {
                    if (!Config.options.sidebar.cornerOpen.valueScroll)
                        return;
                    if (piece.isLeft)
                        Brightness.increaseBrightness();
                    else {
                        const currentVolume = Audio.value;
                        const step = currentVolume < 0.1 ? 0.01 : 0.02 || 0.2;
                        Audio.sink.audio.volume = Math.min(1, Audio.sink.audio.volume + step);
                    }
                }
                onMovedAway: {
                    if (!Config.options.sidebar.cornerOpen.valueScroll)
                        return;
                    if (piece.isLeft)
                        GlobalStates.osdBrightnessOpen = false;
                    else if (!GlobalStates.osdInteractiveActive)
                        GlobalStates.osdVolumeOpen = false;
                }

                Loader {
                    active: Config.options.sidebar.cornerOpen.visualize
                    anchors.fill: parent
                    sourceComponent: Rectangle {
                        color: Appearance.colors.colPrimary
                    }
                }
            }
        }
    }

    Variants {
        model: Quickshell.screens

        Scope {
            id: monitorScope
            required property var modelData
            property HyprlandMonitor monitor: Hyprland.monitorFor(modelData)

            // Hide when fullscreen
            property bool fullscreen: HyprlandData.monitorHasFullscreenWindow(monitorScope.monitor?.name ?? "")
            // Deferred to avoid Wayland dispatch reentrancy crash in PanelWindow visibility
            property bool deferredFullscreen: false
            Timer {
                id: fullscreenDeferTimer
                interval: 50
                repeat: false
                onTriggered: monitorScope.deferredFullscreen = monitorScope.fullscreen
            }
            onFullscreenChanged: fullscreenDeferTimer.restart()

            // Without corner-open regions the corners are static pixels: on quickshell-ii-git
            // with patch 0017 each is a bare layer surface with a small shm buffer (no
            // QQuickWindow, GL context or render thread). Otherwise, two strip windows.
            readonly property bool useNative: PanelSchedule.hasWlrCornerSurface
                && !(Config.ready && Config.options.sidebar.cornerOpen.enable)
            readonly property bool cornersShown: Config.ready
                && (Config.options.appearance.fakeScreenRounding === 1
                    || (Config.options.appearance.fakeScreenRounding === 2 && !monitorScope.deferredFullscreen))

            Instantiator {
                model: monitorScope.useNative ? 4 : 0
                delegate: NativeCorner {
                    required property int index
                    screen: monitorScope.modelData
                    top: index < 2
                    left: index % 2 === 0
                    shown: monitorScope.cornersShown
                }
            }

            LazyLoader {
                active: !monitorScope.useNative
                component: Scope {
                    CornerStripWindow {
                        screen: monitorScope.modelData
                        isBottom: false
                        fullscreen: monitorScope.deferredFullscreen
                    }
                    CornerStripWindow {
                        screen: monitorScope.modelData
                        isBottom: true
                        fullscreen: monitorScope.deferredFullscreen
                    }
                }
            }
        }
    }
}
