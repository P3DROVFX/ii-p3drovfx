import qs
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Wayland

Item {
    id: wrappedFrame

    property int frameThickness: Config.options.appearance.wrappedFrameThickness
    property bool barVertical: BarPlacement.vertical
    property bool barBottom: BarPlacement.bottom

    Loader {
        // Keep the frame reservers mapped through lock entry. Removing their
        // exclusive zones by destroying the PanelWindows at the same time as
        // the bar causes a visible compositor reflow under the lock animation.
        active: GlobalStates.barEnabled && Config.options.appearance.fakeScreenRounding == 3
        sourceComponent: Variants {
            id: wrappedFrameVariant
            property var variantModel: Quickshell.screens
            model: variantModel

            Scope {
                id: monitorScope
                required property var modelData

                readonly property bool hasBarOnThisMonitor: GlobalStates.isScreenAllowedForBar(monitorScope.modelData)

                Loader {
                    active: hasBarOnThisMonitor && !(!barVertical && !barBottom) // topFrame is visible
                    sourceComponent: FrameSpaceReserver {
                        screen: monitorScope.modelData
                        anchors {
                            top: true
                            left: true
                            right: true
                        }
                        implicitHeight: frameThickness
                        exclusiveZone: frameThickness
                    }
                }
                Loader {
                    active: hasBarOnThisMonitor && !(!barVertical && barBottom) // bottomFrame is visible
                    sourceComponent: FrameSpaceReserver {
                        screen: monitorScope.modelData
                        anchors {
                            bottom: true
                            left: true
                            right: true
                        }
                        implicitHeight: frameThickness
                        exclusiveZone: frameThickness
                    }
                }
                Loader {
                    active: hasBarOnThisMonitor && !(barVertical && !barBottom) // leftFrame is visible
                    sourceComponent: FrameSpaceReserver {
                        screen: monitorScope.modelData
                        anchors {
                            left: true
                            top: true
                            bottom: true
                        }
                        implicitWidth: frameThickness
                        exclusiveZone: frameThickness
                    }
                }
                Loader {
                    active: hasBarOnThisMonitor && !(barVertical && barBottom) // rightFrame is visible
                    sourceComponent: FrameSpaceReserver {
                        screen: monitorScope.modelData
                        anchors {
                            right: true
                            top: true
                            bottom: true
                        }
                        implicitWidth: frameThickness
                        exclusiveZone: frameThickness
                    }
                }

                // VISUAL FRAME MOVED TO BAR AND VERTICALBAR TO FIX BLUR CLAMPING AND TRANSPARENCY
                // See Bar.qml and VerticalBar.qml
            }
        }
    }

    // INVISIBLE SPACE RESERVERS: Push windows by frameThickness
    // Hyprland overrides exclusive zones for fullscreen windows automatically,
    // so no visibility toggling is needed here.
    component FrameSpaceReserver: PanelWindow {
        color: "transparent"
        mask: Region {}
        exclusionMode: ExclusionMode.Normal
    }
}
