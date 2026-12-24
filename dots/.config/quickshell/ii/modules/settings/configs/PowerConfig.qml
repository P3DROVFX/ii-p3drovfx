import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.settings.configs.colors
import qs.modules.settings.configs.power
import qs.modules.settings.configs.widgets

/**
 * Power & Battery, Material 3 Expressive: the pack as the hero (level slab + today's chart,
 * which opens the full battery history), the power mode as the main pane with the thermals
 * strip under it, the everyday features as tiles, and the fine print on sub-pages.
 */
Item {
    id: powerRoot
    anchors.fill: parent

    property alias contentY: root.contentY
    property alias activeSubPage: subPageOverlay.activeSubPage

    function open(page) {
        powerRoot.activeSubPage = Qt.resolvedUrl(page);
    }

    // Live temperature on the thermals strip and the charge limit tile, only while the page is on screen
    Component.onCompleted: {
        IdleTimeouts.run();
        FanControl.watchers += 1;
        ChargeLimit.watchers += 1;
    }
    Component.onDestruction: {
        FanControl.watchers -= 1;
        ChargeLimit.watchers -= 1;
    }

    ContentPage {
        id: root
        anchors.fill: parent
        forceWidth: false
        opacity: subPageOverlay.slideProgress

        // ── hero ──
        BatteryHero {
            Layout.fillWidth: true
            visible: Battery.available
            onDetailsRequested: powerRoot.open("power/BatteryUsageConfig.qml")
        }

        // A desktop has no pack: say so in one line instead of an empty hero
        Rectangle {
            Layout.fillWidth: true
            visible: !Battery.available
            implicitHeight: 96
            radius: Appearance.rounding.verylarge
            color: Appearance.colors.colLayer1

            RowLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 16
                MaterialShapeWrappedMaterialSymbol {
                    text: "power"
                    iconSize: 24
                    padding: 12
                    shape: MaterialShape.Shape.Cookie7Sided
                    color: Appearance.colors.colSecondaryContainer
                    colSymbol: Appearance.colors.colOnSecondaryContainer
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        text: Translation.tr("Mains power")
                        font.family: Appearance.font.family.title
                        font.variableAxes: Appearance.font.variableAxes.titleRounded
                        font.pixelSize: Appearance.font.pixelSize.huge
                        color: Appearance.colors.colOnLayer1
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("No battery detected. You can still adjust power mode and idle times.")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        wrapMode: Text.WordWrap
                    }
                }
            }
        }

        // ── main pane ──
        PowerModePane {
            Layout.fillWidth: true
            onThermalsRequested: powerRoot.open("power/FanControlConfig.qml")
            onFrameworkRequested: powerRoot.open("power/FrameworkConfig.qml")
        }

        // ── feature tiles ──
        AppSettingsSection {
            Layout.topMargin: 12
            title: Translation.tr("Everyday")
            symbol: "bolt"

            Grid {
                id: tiles
                Layout.fillWidth: true
                readonly property int tileHeight: 200
                readonly property int count: (Battery.available ? 2 : 0) + 2 + (KeyboardBacklight.available ? 1 : 0)
                readonly property int maxCols: Math.max(1, Math.floor((width + spacing) / (300 + spacing)))
                columns: Math.ceil(tiles.count / Math.ceil(tiles.count / tiles.maxCols))
                spacing: 12
                readonly property real tileWidth: (width - spacing * (columns - 1)) / columns

                ColorsFeatureTile {
                    width: tiles.tileWidth
                    height: tiles.tileHeight
                    symbol: "coffee"
                    shapeOn: MaterialShape.Shape.Cookie12Sided
                    title: Translation.tr("Keep awake")
                    checked: Idle.inhibit
                    configurable: true
                    summary: !Idle.inhibit ? Translation.tr("Off. The screen dims and the system sleeps as usual.")
                        : (Idle.timed ? Translation.tr("On for %1 more").arg(Idle.remainingText)
                                      : Translation.tr("On until you turn it off"))
                    onToggled: value => Idle.toggleInhibit(value)
                    onConfigureRequested: powerRoot.open("power/KeepAwakeConfig.qml")
                }

                ColorsFeatureTile {
                    width: tiles.tileWidth
                    height: tiles.tileHeight
                    symbol: "lock_clock"
                    title: Translation.tr("Lock & suspend timers")
                    checked: IdleTimeouts.ready && (IdleTimeouts.current.lock > 0 || IdleTimeouts.current.suspend > 0)
                    showSwitch: false
                    configurable: true
                    summary: IdleTimeouts.ready
                        ? Translation.tr("Lock: %1 · Suspend: %2").arg(IdleTimeouts.duration(IdleTimeouts.current.lock)).arg(IdleTimeouts.duration(IdleTimeouts.current.suspend))
                        : IdleTimeouts.message || Translation.tr("Loading…")
                    onConfigureRequested: powerRoot.open("power/IdleTimeoutsConfig.qml")
                }

                ColorsFeatureTile {
                    visible: Battery.available
                    width: tiles.tileWidth
                    height: tiles.tileHeight
                    symbol: "mode_standby"
                    shapeOn: MaterialShape.Shape.Flower
                    title: Translation.tr("Automatic suspend")
                    checked: Config.options.battery.automaticSuspend
                    configurable: true
                    summary: Config.options.battery.automaticSuspend
                        ? Translation.tr("Sleeps at %1 %. Warns at %2 % and %3 %.").arg(Config.options.battery.suspend).arg(Config.options.battery.low).arg(Config.options.battery.critical)
                        : Translation.tr("Off. Warns at %1 % and %2 %, never suspends.").arg(Config.options.battery.low).arg(Config.options.battery.critical)
                    onToggled: value => Config.options.battery.automaticSuspend = value
                    onConfigureRequested: powerRoot.open("power/BatteryAlertsConfig.qml")
                }

                ColorsFeatureTile {
                    visible: Battery.available
                    width: tiles.tileWidth
                    height: tiles.tileHeight
                    symbol: "eco"
                    shapeOn: MaterialShape.Shape.Clover4Leaf
                    title: Translation.tr("Charge limit")
                    // A Framework sets it through its EC (ii-fand), on its own page: the kernel driver
                    // stays out of the way there, so ii-charge usually finds nothing to write to
                    readonly property bool framework: FanControl.frameworkReady || (FanControl.isFramework && !ChargeLimit.supported)
                    readonly property int frameworkLimit: FanControl.frameworkStatus?.chargeLimit ?? (Battery.chargeLimitActive ? Battery.chargeLimit : 100)
                    checked: framework ? (ChargeLimit.wantedOn ?? frameworkLimit < 100) : ChargeLimit.limitOn
                    configurable: true
                    readonly property string page: framework ? "power/FrameworkConfig.qml" : "power/ChargeLimitConfig.qml"
                    summary: {
                        if (framework && !FanControl.frameworkReady)
                            return Translation.tr("Setup needed");
                        if (framework)
                            return frameworkLimit < 100 ? Translation.tr("Stops at %1 % to spare the battery.").arg(frameworkLimit)
                                                        : Translation.tr("Off. Charges to 100 %. A limit slows the battery's ageing.");
                        if (ChargeLimit.ready && !ChargeLimit.supported)
                            return Translation.tr("Not available: the kernel offers no control for this battery.");
                        if (ChargeLimit.fullOnce)
                            return Translation.tr("Charging to 100 % this time. The limit returns when you unplug.");
                        if (ChargeLimit.biosMode)
                            return Translation.tr("Off. The BIOS charging mode applies: %1.").arg(ChargeLimit.modeLabel(ChargeLimit.biosMode));
                        if (!ChargeLimit.limitOn)
                            return Translation.tr("Off. Charges to 100 %. A limit slows the battery's ageing.");
                        const end = ChargeLimit.adjustable ? ChargeLimit.chosenEnd : ChargeLimit.toggleLimit;
                        return end > 0 ? Translation.tr("Stops at %1 % to spare the battery.").arg(end)
                                       : Translation.tr("On. The firmware stops early to spare the battery.");
                    }
                    onToggled: value => {
                        if (framework && FanControl.frameworkReady && FanControl.daemonRunning && !FanControl.busy) {
                            FanControl.applyFramework({ "chargeLimit": value ? 80 : 100 });
                        } else if (!framework && ChargeLimit.canApply) {
                            ChargeLimit.setEnabled(value);
                        } else {
                            ChargeLimit.bounce(value);
                            powerRoot.open(page);
                        }
                    }
                    onConfigureRequested: powerRoot.open(page)
                }

                ColorsFeatureTile {
                    id: kbdTile
                    visible: KeyboardBacklight.available
                    width: tiles.tileWidth
                    height: tiles.tileHeight
                    symbol: "keyboard"
                    shapeOn: MaterialShape.Shape.SoftBurst
                    title: Translation.tr("Keyboard light")
                    checked: Config.options.light.keyboardBacklight.autoOff
                    summary: checked
                        ? Translation.tr("Turns off after %1 without input, back on the next key.").arg(kbdTile.timeoutText(Config.options.light.keyboardBacklight.timeout))
                        : Translation.tr("Off. The backlight stays at your level.")
                    onToggled: value => Config.options.light.keyboardBacklight.autoOff = value

                    readonly property color colContent: checked ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1
                    function timeoutText(secs) {
                        return secs < 60 ? Translation.tr("%1 s").arg(secs) : Translation.tr("%1 min").arg(Math.round(secs / 60));
                    }

                    Repeater {
                        model: [15, 60, 300]
                        delegate: ColorsChip {
                            required property int modelData
                            label: kbdTile.timeoutText(modelData)
                            enabled: kbdTile.checked
                            chosen: Config.options.light.keyboardBacklight.timeout === modelData
                            colContent: kbdTile.colContent
                            colChosen: Appearance.colors.colPrimary
                            colOnChosen: Appearance.colors.colOnPrimary
                            onClicked: Config.options.light.keyboardBacklight.timeout = modelData
                        }
                    }
                }
            }
        }

        // ── the bar's power button (plain options, original components) ──
        ContentSection {
            Layout.topMargin: 12
            icon: "power_settings_new"
            title: Translation.tr("Power button in the bar")

            ContentSubsection {
                title: Translation.tr("Visual style")
                icon: "palette"
                ConfigSelectionArray {
                    currentValue: Config.options.bar.styles.power
                    onSelected: newValue => Config.options.bar.styles.power = String(newValue)
                    options: [
                        { displayName: Translation.tr("Default"),    icon: "style",                 value: "default" },
                        { displayName: Translation.tr("Expressive"), icon: "fluid_med",             value: "expressive" },
                        { displayName: Translation.tr("Solid"),      icon: "radio_button_checked",  value: "solid" },
                        { displayName: Translation.tr("Dot"),        icon: "fiber_manual_record",   value: "dot" }
                    ]
                }
            }

            ExpressiveColorModeSubsection {
                visible: Config.options.bar.styles.power === "expressive"
                currentValue: Config.options.bar.power.colorMode
                onSelected: newValue => Config.options.bar.power.colorMode = String(newValue)
            }
        }

        // ── related ──
        Flow {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 8

            RelatedChip {
                pageId: "bar"
                label: Translation.tr("Battery bar widget")
                sectionHighlight: Translation.tr("Widgets")
            }
            RelatedChip {
                pageId: "usageStats"
                label: Translation.tr("App usage history")
            }
        }
    }

    ConfigSubPageHost {
        id: subPageOverlay
        anchors.fill: parent
        z: 10
    }
}
