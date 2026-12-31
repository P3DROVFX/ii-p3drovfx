import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.bar.widgets.dashboard.icons
import qs.modules.ii.clock.components

/**
 * Dashboard: the state of the machine as a row of icons, the corner of a
 * Windows taskbar. A click opens the dashboard sidebar; the arrow on the left
 * opens the system tray, which is this widget's panel. The icons are the ones
 * of the bar's dashboard button, driven by the same cues, and the battery is
 * the bar's own BatteryIndicator, in the style chosen for the bar. Wide: as
 * long as the icons it shows, with the time over the date at the end if asked
 * for. Square: two icons over the battery.
 */
UtilityTile {
    id: tile

    readonly property var cfg: Config.options.dock.utilities.dashboard
    readonly property var trayItems: TrayService.pinnedItems.concat(TrayService.unpinnedItems)

    readonly property bool showTray: tile.wide && tile.cfg.showTray && tile.trayItems.length > 0
    readonly property bool showNetwork: tile.cfg.showNetwork
    readonly property bool showBluetooth: tile.cfg.showBluetooth && BluetoothStatus.available
        && (tile.wide || !(tile.showNetwork && tile.showVolume))
    readonly property bool showVolume: tile.cfg.showVolume
    readonly property bool showBell: tile.wide && tile.cfg.showNotifications && (Notifications.silent || Notifications.unread > 0)
    readonly property bool showBattery: tile.cfg.showBattery && Battery.available

    // What the bar's button shows only while it is on, by the bar's own choices.
    readonly property var barCfg: Config.options.bar.dashboardButton
    readonly property bool showStatus: tile.wide && tile.cfg.showStatus
    readonly property bool micMuted: Audio.source?.audio?.muted ?? false
    readonly property bool showCaffeine: tile.showStatus && tile.barCfg.showCaffeine && (Idle.inhibit ?? false)
    readonly property bool showMic: tile.showStatus && tile.barCfg.showMic && tile.micMuted
    readonly property bool showCountdown: tile.showStatus && tile.barCfg.showCountdowns && driver.countdownVisible
    readonly property bool showAlarm: tile.showStatus && tile.barCfg.showAlarms && driver.alarmVisible
    readonly property bool showVpn: tile.showStatus && tile.barCfg.showVpn && VpnService.active
    readonly property bool showTailscale: tile.showStatus && tile.barCfg.showTailscale && TailscaleService.active

    readonly property int iconSize: Math.round(tile.wide ? tile.height * 0.4 : tile.side * 0.32)
    readonly property int gap: Math.round(tile.wide ? tile.height * 0.2 : tile.side * 0.1)
    readonly property int sideMargin: Math.round(tile.height * 0.32)
    // The bar draws its battery beside icons of this size; the two grow together.
    readonly property real batteryScale: tile.iconSize / Appearance.font.pixelSize.larger
    readonly property int batteryWidth: Math.ceil((batteryLoader.item?._contentWidth ?? 0) * tile.batteryScale)

    readonly property bool showClock: tile.wide && tile.cfg.showClock
    // Measured with every digit a 0, so the dock does not resize as the minutes pass.
    readonly property int clockWidth: Math.ceil(Math.max(timeRuler.implicitWidth, dateRuler.implicitWidth))
    component ClockLine: TileText {
        color: tile.contentColor
        font.pixelSize: Math.round(tile.height * 0.27)
        font.features: ({ "tnum": 1 })
    }
    // The time leads: heavy and wide. One family, since a fallback list ignores the axes.
    component TimeLine: ClockLine {
        font.family: Appearance.font.family.main
        font.variableAxes: ({ "wght": 800, "wdth": 130, "ROND": 100 })
    }
    TimeLine {
        id: timeRuler
        visible: false
        text: DateTime.time.replace(/[0-9]/g, "0")
    }
    ClockLine {
        id: dateRuler
        visible: false
        text: DateTime.date.replace(/[0-9]/g, "0")
    }

    // Added up instead of read from the row: a row not on screen yet has no size.
    preferredLength: {
        const icons = [tile.showTray, tile.showNetwork, tile.showBluetooth, tile.showVolume, tile.showBell,
            tile.showCaffeine, tile.showMic, tile.showCountdown, tile.showAlarm, tile.showVpn, tile.showTailscale].filter(shown => shown).length;
        const count = icons + (tile.showBattery ? 1 : 0) + (tile.showClock ? 1 : 0);
        return tile.sideMargin * 2 + icons * tile.iconSize + (tile.showBattery ? tile.batteryWidth : 0)
            + (tile.showClock ? tile.clockWidth : 0) + Math.max(0, count - 1) * tile.gap;
    }

    // Warm the tray popup whenever the tray button is shown, so clicking it
    // opens on an already-mapped surface instead of hitting Hyprland's fadePopups.
    warmsPanel: tile.showTray
    panelTitle: Translation.tr("System tray")
    panelSubtitle: tile.trayItems.length === 1 ? Translation.tr("1 app") : Translation.tr("%1 apps").arg(tile.trayItems.length)
    panelSymbol: "apps"
    panelAction: Translation.tr("Open the system tray")
    panelWidth: 304
    menuActions: [{ id: "dashboard", icon: "dashboard", text: Translation.tr("Open the dashboard") }]
    tooltipText: Translation.tr("Dashboard") + (Battery.available ? " · " + Translation.tr("Battery %1%").arg(Battery.percent) : "")

    function activate() {
        GlobalStates.toggleRightSidebar(tile.QsWindow.window?.screen?.name ?? "");
        return true;
    }
    function menuAction(actionId) {
        if (actionId === "dashboard")
            tile.activate();
    }

    DashboardIconDriver {
        live: tile.live
        wifiIcon: wifi
        ethernetIcon: ethernet
        hotspotIcon: hotspot
        bluetoothIcon: bluetooth
        volumeIcon: volume
        notificationIcon: bell
        micIcon: mic.item
        caffeineIcon: caffeine.item
        vpnIcon: vpn.item
        tailscaleIcon: tailscale.item
        alarmIcon: alarm.item
        countdownIcon: countdown.item
        id: driver
    }

    WidgetPlate {
        anchors.centerIn: parent
        visible: !tile.wide
        width: tile.plateSize(0.92)
        outlined: tile.outlined
        height: width
        shapeName: tile.widgetShape
        renderScale: tile.renderScale
        color: tile.softPlate
    }

    Grid {
        id: icons
        anchors.centerIn: parent
        columns: tile.wide ? 3 : 1
        spacing: tile.gap
        horizontalItemAlignment: Grid.AlignHCenter
        verticalItemAlignment: Grid.AlignVCenter

        Row {
            spacing: tile.gap
            Item {
                id: trayButton
                visible: tile.showTray
                width: tile.iconSize
                height: tile.iconSize
                // Turned away from the dock's edge, and back while the tray is open.
                readonly property string dockPos: tile.host?.dockContent?.dockPos ?? "bottom"

                Rectangle {
                    anchors.centerIn: parent
                    width: tile.iconSize + tile.gap
                    height: Math.round(tile.height * 0.7)
                    radius: Math.min(width, height) / 2
                    color: ColorUtils.applyAlpha(tile.contentColor, trayArea.pressed ? 0.22 : trayArea.containsMouse || (tile.host?.panelOpen ?? false) ? 0.14 : 0)
                    Behavior on color {
                        animation: ClockStyle.motionFast.colorAnimation.createObject(this)
                    }
                }
                TileSymbol {
                    anchors.centerIn: parent
                    text: "keyboard_arrow_up"
                    iconSize: Math.round(tile.iconSize * 1.15)
                    color: tile.contentColor
                    rotation: (trayButton.dockPos === "top" ? 180 : 0) + ((tile.host?.panelOpen ?? false) ? 180 : 0)
                    Behavior on rotation {
                        animation: ClockStyle.motionDefault.numberAnimation.createObject(this)
                    }
                }
                MouseArea {
                    id: trayArea
                    anchors.centerIn: parent
                    width: tile.iconSize + tile.gap
                    height: tile.height
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: tile.host?.togglePanel()
                }
            }

            Item {
                visible: tile.showNetwork
                width: tile.iconSize
                height: tile.iconSize
                EthernetIcon {
                    id: ethernet
                    live: tile.live
                    visible: driver.shownNetworkKind === "ethernet"
                    iconSize: tile.iconSize
                    color: tile.contentColor
                    linked: Network.ethernet
                }
                HotspotIcon {
                    id: hotspot
                    visible: driver.shownNetworkKind === "hotspot"
                    iconSize: tile.iconSize
                    color: tile.contentColor
                    active: Hotspot.running
                }
                WifiIcon {
                    id: wifi
                    live: tile.live
                    visible: driver.shownNetworkKind === "wifi"
                    iconSize: tile.iconSize
                    color: tile.contentColor
                    bars: {
                        if (!Network.ready || Network.wifiStatus !== "connected")
                            return 0;
                        const strength = Number(Network.networkStrength);
                        return isNaN(strength) ? 1 : strength > 67 ? 3 : strength > 33 ? 2 : 1;
                    }
                }
            }

            BluetoothIcon {
                id: bluetooth
                live: tile.live
                visible: tile.showBluetooth
                iconSize: tile.iconSize
                color: tile.contentColor
                connected: BluetoothStatus.connected
                poweredOff: !BluetoothStatus.enabled
            }

            VolumeIcon {
                id: volume
                visible: tile.showVolume
                iconSize: tile.iconSize
                color: tile.contentColor
            }

            BellWithBadge {
                id: bell
                visible: tile.showBell
                iconSize: tile.iconSize
                color: tile.contentColor
                silent: Notifications.silent
            }

            Loader {
                id: caffeine
                active: tile.showCaffeine
                visible: active
                sourceComponent: CoffeeIcon {
                    iconSize: tile.iconSize
                    color: tile.contentColor
                    active: Idle.inhibit ?? false
                }
            }

            Loader {
                id: mic
                active: tile.showMic
                visible: active
                sourceComponent: MicIcon {
                    iconSize: tile.iconSize
                    color: tile.contentColor
                    muted: tile.micMuted
                }
            }

            Loader {
                id: countdown
                active: tile.showCountdown
                visible: active
                sourceComponent: HourglassIcon {
                    iconSize: tile.iconSize
                    color: tile.contentColor
                    running: driver.countdownRunning
                    paused: driver.countdownPaused
                    finished: driver.countdownFinished
                    progress: driver.countdownProgress
                }
            }

            Loader {
                id: alarm
                active: tile.showAlarm
                visible: active
                sourceComponent: AlarmIcon {
                    live: tile.live
                    iconSize: tile.iconSize
                    color: tile.contentColor
                    scheduled: driver.alarmCount > 0
                    ringing: driver.alarmRinging
                }
            }

            Loader {
                id: vpn
                active: tile.showVpn
                visible: active
                sourceComponent: VpnKeyIcon {
                    iconSize: tile.iconSize
                    color: tile.contentColor
                    connected: VpnService.active
                }
            }

            Loader {
                id: tailscale
                active: tile.showTailscale
                visible: active
                sourceComponent: TailscaleIcon {
                    iconSize: tile.iconSize
                    color: tile.contentColor
                    connected: TailscaleService.active
                }
            }
        }

        Item {
            visible: tile.showBattery
            width: tile.batteryWidth
            height: tile.iconSize

            // By URL, as the island does: the same component and the same style as the bar.
            Loader {
                id: batteryLoader
                anchors.centerIn: parent
                active: tile.showBattery
                enabled: false
                scale: tile.batteryScale
                source: Qt.resolvedUrl("../../bar/widgets/battery/BatteryIndicator.qml")

                Binding {
                    target: batteryLoader.item
                    property: "disablePopup"
                    value: true
                }
                Binding {
                    target: batteryLoader.item
                    property: "vertical"
                    value: false
                }
                Binding {
                    target: batteryLoader.item
                    property: "colText"
                    value: tile.contentColor
                }
            }
        }

        Column {
            visible: tile.showClock
            width: tile.clockWidth
            TimeLine {
                anchors.right: parent.right
                text: DateTime.time
            }
            ClockLine {
                anchors.right: parent.right
                text: DateTime.date
            }
        }
    }
}
