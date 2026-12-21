import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.modules.common

Scope {
    id: root

    Variants {
        id: screensVariant
        model: Quickshell.screens
        delegate: Scope {
            id: monitorScope
            required property var modelData

            TopLayerPanel {
                id: visualPanel
                screen: monitorScope.modelData
            }

            // Horizontal Bar Space Reserver Loader (renderless on patched qs, PanelWindow fallback on stock)
            Loader {
                // Keep the reserver mapped while the shared lock transition
                // runs so the compositor does not rebuild layer geometry.
                active: !BarPlacement.vertical && GlobalStates.barOpen && GlobalStates.isScreenAllowedForBar(monitorScope.modelData)
                sourceComponent: ExclusiveZoneReserver {
                    id: hBarSpaceReserver
                    screen: monitorScope.modelData
                    namespace: "quickshell:topLayerHBarReserver"
                    anchorTop: !BarPlacement.bottom
                    anchorBottom: BarPlacement.bottom
                    anchorLeft: true
                    anchorRight: true
                    fallbackImplicitHeight: Appearance.sizes.barHeight + Appearance.rounding.screenRounding

                    // We read the hiddenAmount from the visual panel to smoothly animate the exclusive zone
                    property real hiddenAmount: visualPanel.hBarHiddenAmount
                    property real targetZone: Appearance.sizes.baseBarHeight + (BarInteraction.cornerStyle === 1 ? Appearance.sizes.hyprlandGapsOut : 0)
                    property real minZone: visualPanel.usingWrappedFrame ? Config.options.appearance.wrappedFrameThickness : 0

                    exclusiveZone: Math.round((Config?.options.bar.autoHide.enable && !Config?.options.bar.autoHide.pushWindows)
                        ? minZone
                        : Math.max(minZone, targetZone - hiddenAmount))
                }
            }

            // Vertical Bar Space Reserver Loader (renderless on patched qs, PanelWindow fallback on stock)
            Loader {
                active: BarPlacement.vertical && GlobalStates.barOpen && GlobalStates.isScreenAllowedForBar(monitorScope.modelData)
                sourceComponent: ExclusiveZoneReserver {
                    id: vBarSpaceReserver
                    screen: monitorScope.modelData
                    namespace: "quickshell:topLayerVBarReserver"
                    anchorLeft: !BarPlacement.bottom
                    anchorRight: BarPlacement.bottom
                    anchorTop: true
                    anchorBottom: true
                    fallbackImplicitWidth: Appearance.sizes.verticalBarWidth + Appearance.rounding.screenRounding

                    property real hiddenAmount: visualPanel.vBarHiddenAmount
                    property real targetZone: Appearance.sizes.baseVerticalBarWidth + (BarInteraction.cornerStyle === 1 ? Appearance.sizes.hyprlandGapsOut : 0)
                    property real minZone: visualPanel.usingWrappedFrame ? Config.options.appearance.wrappedFrameThickness : 0

                    exclusiveZone: Math.round((Config?.options.bar.autoHide.enable && !Config?.options.bar.autoHide.pushWindows)
                        ? minZone
                        : Math.max(minZone, targetZone - hiddenAmount))
                }
            }
        }
    }
}
