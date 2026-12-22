import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.colors
import qs.modules.settings.configs.windows

Item {
    id: windowsRoot
    anchors.fill: parent

    property alias contentY: pageRoot.contentY
    property alias activeSubPage: subPageOverlay.activeSubPage
    readonly property var appearance: Config.options.appearance
    readonly property var anim: appearance.appLaunchAnimation
    readonly property var transparency: appearance.transparency
    readonly property var switcher: Config.options.windowSwitcher
    readonly property var glass: appearance.liquidGlass
    readonly property var hyprimate: appearance.hyprimate

    function hyprimateStyleLabel(style) {
        switch (style) {
            case "liquid": return Translation.tr("Liquid");
            case "cloth": return Translation.tr("Cloth");
            case "paper": return Translation.tr("Paper");
            case "swarm": return Translation.tr("Swarm");
            case "bubble": return Translation.tr("Bubble");
            case "smoke": return Translation.tr("Smoke");
            case "construction": return Translation.tr("Construction");
            case "burn": return Translation.tr("Burn");
            case "rotation": return Translation.tr("Rotation");
            case "cube": return Translation.tr("Cube");
            case "planet_hop": return Translation.tr("Planet Hop");
            case "lava": return Translation.tr("Lava");
            default: return String(style || "");
        }
    }

    ContentPage {
        id: pageRoot
        opacity: subPageOverlay.slideProgress
        enabled: !subPageOverlay.isOpen

        WindowsLookPreview {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.round(Math.max(220, Math.min(340, width / 2.4)))
            spacingPreview: frame.preview
            highlight: frame.highlight
            showAnimation: false
        }
        WindowsFrame { id: frame }

        AppSettingsSection {
            Layout.topMargin: 12
            title: Translation.tr("Window effects")
            symbol: "auto_awesome"

            AppSettingRow {
                title: Translation.tr("Transparency & Blur")
                symbol: "blur_on"
                description: (!windowsRoot.transparency.enable ? Translation.tr("Solid")
                    : windowsRoot.transparency.automatic ? Translation.tr("Automatic") : Translation.tr("Custom"))
                    + " · " + (windowsRoot.appearance.blur.mode === "off" || !windowsRoot.appearance.blurSize
                        ? Translation.tr("Off") : (windowsRoot.appearance.blur.mode === "xray"
                            ? Translation.tr("Wallpaper only") : Translation.tr("Live")) + " · " + windowsRoot.appearance.blurSize + " px")
                navigation: true
                onClicked: windowsRoot.activeSubPage = Qt.resolvedUrl("widgets/WindowsBlurConfig.qml")
            }
            AppSettingRow {
                title: Translation.tr("Window Animations")
                symbol: "animation"
                description: !windowsRoot.anim.enable ? Translation.tr("Off")
                    : (windowsRoot.anim.style === "slide" ? Translation.tr("Slide") : Translation.tr("Scale"))
                        + " · " + Math.round(windowsRoot.anim.speed * 100) + " ms"
                navigation: true
                onClicked: windowsRoot.activeSubPage = Qt.resolvedUrl("widgets/WindowsMotionConfig.qml")
            }
            AppSettingRow {
                title: Translation.tr("Hyprimate Physics")
                symbol: "fluid"
                description: {
                    const winOn = windowsRoot.hyprimate?.enable ?? false;
                    const wsOn = windowsRoot.hyprimate?.workspaceEnabled ?? false;
                    if (!winOn && !wsOn)
                        return Translation.tr("Off");
                    const expOn = windowsRoot.hyprimate?.showExperimental ?? false;
                    const rawWin = windowsRoot.hyprimate?.windowStyle ?? "swarm";
                    const rawWs = windowsRoot.hyprimate?.workspaceStyle ?? "rotation";
                    const parts = [];
                    if (winOn)
                        parts.push(windowsRoot.hyprimateStyleLabel(!expOn && rawWin === "burn" ? "swarm" : rawWin));
                    if (wsOn)
                        parts.push(windowsRoot.hyprimateStyleLabel(!expOn && (rawWs === "planet_hop" || rawWs === "lava") ? "rotation" : rawWs));
                    return parts.join(" · ");
                }
                navigation: true
                onClicked: windowsRoot.activeSubPage = Qt.resolvedUrl("widgets/WindowsHyprimateConfig.qml")
            }
        }

        Grid {
            id: features
            Layout.fillWidth: true
            spacing: 12
            columns: width >= 612 ? 2 : 1
            readonly property int tileWidth: Math.floor((width - (columns - 1) * spacing) / columns)
            readonly property int tileHeight: 204

            ColorsFeatureTile {
                width: features.tileWidth
                height: features.tileHeight
                symbol: "water_drop"
                shapeOn: MaterialShape.Shape.Flower
                title: Translation.tr("Liquid Glass")
                summary: checked ? Translation.tr("Frost %1 · Refraction %2").arg(windowsRoot.glass.frost.toFixed(2)).arg(windowsRoot.glass.refraction.toFixed(2))
                    : Translation.tr("Set up the Hyprglass plugin and choose which apps use it")
                checked: windowsRoot.glass.enable
                onToggled: value => windowsRoot.glass.enable = value
                configurable: true
                onConfigureRequested: windowsRoot.activeSubPage = Qt.resolvedUrl("widgets/WindowsLiquidGlassConfig.qml")
            }
            ColorsFeatureTile {
                width: features.tileWidth
                height: features.tileHeight
                symbol: "tab"
                shapeOn: MaterialShape.Shape.Cookie12Sided
                title: Translation.tr("Window switcher")
                summary: !checked ? "Alt+Tab · " + Translation.tr("Off")
                    : WindowSwitcher.conflict ? Translation.tr("Alt+Tab is already bound in Hyprland")
                    : "Alt+Tab · " + (windowsRoot.switcher.includeOtherWorkspaces ? Translation.tr("Every workspace") : Translation.tr("Current workspace"))
                checked: windowsRoot.switcher.enable
                onToggled: value => windowsRoot.switcher.enable = value
                configurable: true
                onConfigureRequested: windowsRoot.activeSubPage = Qt.resolvedUrl("widgets/WindowsSwitcherConfig.qml")
            }
        }

        AppSettingsSection {
            Layout.topMargin: 12
            title: Translation.tr("Reopen closed windows")
            symbol: "history"

            AppToggleRow {
                symbol: "history"
                title: Translation.tr("Remember closed windows")
                description: Translation.tr("Kept in memory only and forgotten when the shell restarts: a command line can hold private paths or tokens")
                checked: Config.options.reopenClosedWindow.enable
                onToggled: value => Config.options.reopenClosedWindow.enable = value
            }
            AppStepperRow {
                symbol: "stacks"
                title: Translation.tr("Windows remembered")
                visible: Config.options.reopenClosedWindow.enable
                value: Config.options.reopenClosedWindow.depth
                from: 1
                to: 50
                onMoved: n => Config.options.reopenClosedWindow.depth = n
            }
        }

        KeyboardShortcutBox {
            Layout.fillWidth: true
            text: Translation.tr("Starts the app of the last closed window again, on the workspace it was on and, if it floated, at its size and place. Press again for the one before")
            keys: ["Super", "Shift", "Ctrl", "Q"]
        }

        AppSettingsSection {
            Layout.topMargin: 12
            symbol: "link"
            title: Translation.tr("Related settings")

            Flow {
                Layout.fillWidth: true
                spacing: 8

                // The tiling engine (dwindle, master, scrolling…) is Hyprland's general:layout.
                RelatedChip {
                    pageId: "hyprland"
                    label: Translation.tr("Tiling engine")
                    sectionHighlight: Translation.tr("Tiling engine")
                }
                RelatedChip {
                    pageId: "wallpaper"
                    label: Translation.tr("Wallpaper blur")
                }
                RelatedChip {
                    pageId: "lockScreen"
                    label: Translation.tr("Lock screen blur")
                    sectionHighlight: Translation.tr("Blur style")
                }
            }
        }
    }

    ConfigSubPageHost {
        id: subPageOverlay
        anchors.fill: parent
        z: 10
    }
}
