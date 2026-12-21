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
                        anchorTop: true
                        anchorLeft: true
                        anchorRight: true
                        fallbackImplicitHeight: frameThickness
                        exclusiveZone: frameThickness
                    }
                }
                Loader {
                    active: hasBarOnThisMonitor && !(!barVertical && barBottom) // bottomFrame is visible
                    sourceComponent: FrameSpaceReserver {
                        screen: monitorScope.modelData
                        anchorBottom: true
                        anchorLeft: true
                        anchorRight: true
                        fallbackImplicitHeight: frameThickness
                        exclusiveZone: frameThickness
                    }
                }
                Loader {
                    active: hasBarOnThisMonitor && !(barVertical && !barBottom) // leftFrame is visible
                    sourceComponent: FrameSpaceReserver {
                        screen: monitorScope.modelData
                        anchorLeft: true
                        anchorTop: true
                        anchorBottom: true
                        fallbackImplicitWidth: frameThickness
                        exclusiveZone: frameThickness
                    }
                }
                Loader {
                    active: hasBarOnThisMonitor && !(barVertical && barBottom) // rightFrame is visible
                    sourceComponent: FrameSpaceReserver {
                        screen: monitorScope.modelData
                        anchorRight: true
                        anchorTop: true
                        anchorBottom: true
                        fallbackImplicitWidth: frameThickness
                        exclusiveZone: frameThickness
                    }
                }

                // VISUAL FRAME MOVED TO BAR AND VERTICALBAR TO FIX BLUR CLAMPING AND TRANSPARENCY
                // See Bar.qml and VerticalBar.qml
            }
        }
    }

    // INVISIBLE SPACE RESERVERS: Push windows by frameThickness.
    // Uses renderless WlrExclusiveZone on patched quickshell-ii-git, with automatic
    // PanelWindow fallback on stock Quickshell.
    component FrameSpaceReserver: ExclusiveZoneReserver {
        namespace: "quickshell:wrappedFrame"
    }
}
