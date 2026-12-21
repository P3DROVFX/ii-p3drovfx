import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.settings.configs.colors
import qs.modules.settings.configs.windows

WindowsSubPage {
    id: windowsRoot
    title: Translation.tr("Transparency & Blur")

    readonly property var appearance: Config.options.appearance
    readonly property var blur: appearance.blur
    readonly property var transparency: appearance.transparency
    readonly property string transparencyMode: !transparency.enable ? "off" : transparency.automatic ? "auto" : "custom"
    property string panel: "shell"

    // Search highlights visible text only. Reveal the matching group first.
    function revealSetting(label: string): void {
        if (!label)
            return;
        for (const group of [compositor, shell, advanced]) {
            const pending = [group];
            while (pending.length) {
                const item = pending.pop();
                if (item.text === label || item.title === label || item.label === label) {
                    panel = group === shell ? "shell" : group === advanced ? "advanced" : "blur";
                    return;
                }
                for (const child of item.children)
                    pending.push(child);
            }
        }
        if (label === Translation.tr("Advanced blur"))
            panel = "advanced";
        else if (label === Translation.tr("Shell panels"))
            panel = "shell";
        else if (label === Translation.tr("Compositor blur"))
            panel = "blur";
    }

    Component.onCompleted: revealSetting(SearchRegistry.currentSearch)
    Connections {
        target: SearchRegistry
        function onCurrentSearchChanged() { windowsRoot.revealSetting(SearchRegistry.currentSearch); }
    }

    function resetLook(): void {
        windowsRoot.blur.passes = 3;
        windowsRoot.blur.noise = 0.05;
        windowsRoot.blur.contrast = 0.89;
        windowsRoot.blur.brightness = 1.0;
        windowsRoot.blur.vibrancy = 0.2;
        windowsRoot.blur.vibrancyDarkness = 0.2;
    }

    WindowsLookPreview {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.round(Math.max(220, Math.min(340, width / 2.4)))
        showAnimation: false
        highlight: "glass"
    }

    // Opaque surfaces keep both states legible while panel transparency changes.
    component PanelTab: ColorsChip {
        property bool featured: false
        implicitHeight: 44
        colContent: featured ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurface
        colBackground: featured ? Appearance.colors.colPrimaryContainer : Appearance.m3colors.m3surfaceContainer
        colBackgroundHover: featured ? Appearance.colors.colPrimaryContainerHover : Appearance.m3colors.m3surfaceContainerHighest
        colBackgroundActive: ColorUtils.mix(colBackground, colContent, 0.86)
        colChosen: Appearance.colors.colPrimary
        colOnChosen: Appearance.colors.colOnPrimary
        colBackgroundToggledHover: ColorUtils.mix(colChosen, colOnChosen, 0.92)
        colBackgroundToggledActive: ColorUtils.mix(colChosen, colOnChosen, 0.88)
        colRippleToggled: colBackgroundToggledActive
        Accessible.name: label
    }

    Flow {
        Layout.fillWidth: true
        spacing: 6
        PanelTab {
            label: Translation.tr("Shell panels")
            symbol: "layers"
            featured: true
            chosen: windowsRoot.panel === "shell"
            onClicked: windowsRoot.panel = "shell"
        }
        PanelTab {
            label: Translation.tr("Compositor blur")
            symbol: "blur_on"
            chosen: windowsRoot.panel === "blur"
            onClicked: windowsRoot.panel = "blur"
        }
        PanelTab {
            label: Translation.tr("Advanced blur")
            symbol: "deblur"
            chosen: windowsRoot.panel === "advanced"
            onClicked: windowsRoot.panel = "advanced"
        }
    }

    ColumnLayout {
        id: compositor
        Layout.fillWidth: true
        spacing: 12
        visible: windowsRoot.panel === "blur"

        ConfigSelectionArray {
            currentValue: windowsRoot.appearance.blur.mode ?? "live"
            onSelected: newValue => windowsRoot.appearance.blur.mode = newValue
            options: [
                { displayName: Translation.tr("Live"), icon: "blur_on", value: "live",
                  tooltip: Translation.tr("Blur whatever is behind, windows included. The heaviest on the GPU: every animation behind a blurred surface blurs it again") },
                { displayName: Translation.tr("Wallpaper only"), icon: "wallpaper", value: "xray",
                  tooltip: Translation.tr("Blur only the wallpaper, computed once and reused. Glass stays, animations stay smooth") },
                { displayName: Translation.tr("Off"), icon: "blur_off", value: "off",
                  tooltip: Translation.tr("No compositor blur anywhere, for the lightest rendering") }
            ]
        }

        WindowsTuner {
            target: windowsRoot.appearance
            fields: [
                { key: "blurSize", label: Translation.tr("Blur Size"), max: 50, unit: " px", zero: Translation.tr("Off") },
                { key: "ignoreAlpha", label: Translation.tr("Blur threshold"), max: 1000, factor: 1000, divisor: 10, decimals: 1, unit: "%",
                  hint: Translation.tr("Blur is applied only behind parts of the shell that are more opaque than this. Lower it to blur more transparent surfaces; raise it to keep blur off soft shadows and edges. Above a surface's own opacity, that surface is not blurred at all.") }
            ]
        }
        NoticeBox {
            Layout.fillWidth: true
            visible: windowsRoot.appearance.blurSize >= 30
            materialIcon: "battery_alert"
            text: Translation.tr("Heavy blur effects can significantly impact battery life and performance on weaker GPUs.")
        }

        NoticeBox {
            Layout.fillWidth: true
            visible: Math.round(windowsRoot.appearance.ignoreAlpha * 100) <= 30
            materialIcon: "info"
            text: Translation.tr("A low threshold also blurs shadows and soft edges, which can show as a frosted halo around panels and widgets.")
        }

        AppSettingsSection {
            title: Translation.tr("App windows")
            symbol: "select_window"
            ConfigSelectionArray {
                currentValue: windowsRoot.appearance.blur.opaqueWindows ?? false
                onSelected: newValue => windowsRoot.appearance.blur.opaqueWindows = newValue
                options: [
                    { displayName: Translation.tr("Per app"), icon: "opacity", value: false,
                      tooltip: Translation.tr("Each app keeps the opacity your window rules give it") },
                    { displayName: Translation.tr("Opaque"), icon: "rectangle", value: true,
                      tooltip: Translation.tr("Every window fully opaque, over any opacity rule. Nothing behind them is drawn or blurred") }
                ]
            }

            AppToggleRow {
                title: Translation.tr("Blur behind app windows")
                symbol: "blur_on"
                enabled: windowsRoot.blur.mode !== "off" && !windowsRoot.blur.opaqueWindows
                checked: windowsRoot.blur.appWindows
                onToggled: value => windowsRoot.blur.appWindows = value
                help: Translation.tr("Translucent apps and the scratchpad backdrop blur what is behind them. Off keeps their transparency without the blur, which is redone every time something behind them moves")
            }
        }
    }

    ColumnLayout {
        id: shell
        Layout.fillWidth: true
        spacing: 12
        visible: windowsRoot.panel === "shell"

        ConfigSelectionArray {
            currentValue: windowsRoot.transparencyMode
            onSelected: newValue => {
                windowsRoot.transparency.enable = newValue !== "off";
                if (newValue !== "off")
                    windowsRoot.transparency.automatic = newValue === "auto";
            }
            options: [
                { displayName: Translation.tr("Solid"), icon: "rectangle", value: "off",
                  tooltip: Translation.tr("Opaque panels; blur has nothing to show through") },
                { displayName: Translation.tr("Automatic"), icon: "auto_awesome", value: "auto",
                  tooltip: Translation.tr("Calculate transparency automatically based on wallpaper colors") },
                { displayName: Translation.tr("Custom"), icon: "tune", value: "custom",
                  tooltip: Translation.tr("Your own levels") }
            ]
        }

        WindowsTuner {
            visible: windowsRoot.transparencyMode === "custom"
            target: windowsRoot.transparency
            fields: [
                { key: "backgroundTransparency", label: Translation.tr("Background transparency"), max: 100, factor: 100, unit: "%" },
                { key: "contentTransparency", label: Translation.tr("Content transparency"), max: 100, factor: 100, unit: "%" }
            ]
        }
        AppToggleRow {
            title: Translation.tr("Transparency in popups")
            symbol: "web_asset"
            enabled: windowsRoot.transparency.enable
            checked: windowsRoot.transparency.popups
            onToggled: value => windowsRoot.transparency.popups = value
            description: Translation.tr("Menus and tooltips of the shell follow the transparency too")
        }
    }

    ColumnLayout {
        id: advanced
        Layout.fillWidth: true
        spacing: 12
        visible: windowsRoot.panel === "advanced"

        NoticeBox {
            Layout.fillWidth: true
            materialIcon: "info"
            visible: !windowsRoot.transparency.enable
            text: Translation.tr("To preview blur on shell panels, choose Automatic or Custom under Shell panels.")
        }

        WindowsTuner {
            target: windowsRoot.blur
            fields: [
                { key: "passes", label: Translation.tr("Blur Passes"), min: 1, max: 10 },
                { key: "noise", label: Translation.tr("Blur noise"), max: 1000, factor: 1000, divisor: 10, decimals: 1, unit: "%" },
                { key: "contrast", label: Translation.tr("Blur contrast"), max: 2000, factor: 1000, divisor: 10, decimals: 1, unit: "%" },
                { key: "brightness", label: Translation.tr("Blur brightness"), max: 2000, factor: 1000, divisor: 10, decimals: 1, unit: "%" },
                { key: "vibrancy", label: Translation.tr("Blur vibrancy"), max: 1000, factor: 1000, divisor: 10, decimals: 1, unit: "%" },
                { key: "vibrancyDarkness", label: Translation.tr("Vibrancy in dark areas"), max: 1000, factor: 1000, divisor: 10, decimals: 1, unit: "%" }
            ]
        }
        ColorsChip {
            Layout.alignment: Qt.AlignRight
            symbol: "restart_alt"
            label: Translation.tr("Reset look")
            onClicked: windowsRoot.resetLook()
        }

        AppSettingsSection {
            title: Translation.tr("Blur behavior")
            symbol: "deblur"
            Flow {
                Layout.fillWidth: true
                spacing: 6
                ColorsChip {
                    label: Translation.tr("Keep blur strength when windows fade")
                    chosen: windowsRoot.blur.ignoreOpacity
                    onClicked: windowsRoot.blur.ignoreOpacity = !chosen
                    StyledToolTip { text: Translation.tr("Ignore window opacity when calculating blur intensity.") }
                }
                ColorsChip {
                    label: Translation.tr("Optimize blur rendering")
                    chosen: windowsRoot.blur.newOptimizations
                    onClicked: windowsRoot.blur.newOptimizations = !chosen
                    StyledToolTip { text: Translation.tr("Reuse the blurred background to reduce GPU work.") }
                }
                ColorsChip {
                    label: Translation.tr("X-ray blur for floating windows")
                    enabled: windowsRoot.blur.newOptimizations
                    chosen: windowsRoot.blur.xray
                    onClicked: windowsRoot.blur.xray = !chosen
                    StyledToolTip { text: Translation.tr("Ignore tiled windows behind floating windows. Requires optimized blur rendering.") }
                }
                ColorsChip {
                    label: Translation.tr("Blur behind special workspaces")
                    chosen: windowsRoot.blur.special
                    onClicked: windowsRoot.blur.special = !chosen
                    StyledToolTip { text: Translation.tr("Blur the desktop behind a special workspace. Uses more GPU resources.") }
                }
            }
        }

        AppSettingsSection {
            title: Translation.tr("Blur in application popups")
            symbol: "web_asset"
            Flow {
                Layout.fillWidth: true
                spacing: 6
                ColorsChip {
                    label: Translation.tr("Blur application menus")
                    chosen: windowsRoot.blur.popups
                    onClicked: windowsRoot.blur.popups = !chosen
                    StyledToolTip { text: Translation.tr("Apply blur to application popups, such as right-click menus.") }
                }
                ColorsChip {
                    label: Translation.tr("Blur input method popups")
                    chosen: windowsRoot.blur.inputMethods
                    onClicked: windowsRoot.blur.inputMethods = !chosen
                    StyledToolTip { text: Translation.tr("Apply blur to input method windows, such as Fcitx5 candidate lists.") }
                }
            }
            WindowsTuner {
                Layout.topMargin: 8
                visible: windowsRoot.blur.popups || windowsRoot.blur.inputMethods
                target: windowsRoot.blur
                fields: [
                    { key: "popupsIgnoreAlpha", label: Translation.tr("Application menu alpha threshold"), max: 1000, factor: 1000, divisor: 10, decimals: 1, unit: "%", active: windowsRoot.blur.popups },
                    { key: "inputMethodsIgnoreAlpha", label: Translation.tr("Input method alpha threshold"), max: 1000, factor: 1000, divisor: 10, decimals: 1, unit: "%", active: windowsRoot.blur.inputMethods }
                ].filter(f => f.active)
            }
        }
    }
}
