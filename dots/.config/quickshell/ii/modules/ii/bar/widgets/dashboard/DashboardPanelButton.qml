import QtQuick
import "."
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.bar.registry
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.dashboard.icons

RippleButton { // Right sidebar button
    id: rightSidebarButton

    readonly property string screenName: QsWindow.window?.screen?.name ?? ""

    Layout.alignment: Qt.AlignRight | Qt.AlignVCenter

    property real startRadius: Appearance.rounding.full
    property real endRadius: Appearance.rounding.full

    topLeftRadius: startRadius
    bottomLeftRadius: startRadius
    topRightRadius: endRadius
    bottomRightRadius: endRadius

    // Slim sides: the glyphs are trimmed to their ink (DashboardIconRevealer.trimInk),
    // so this is the gap the eye sees at either end.
    property real horizontalMargin: BarWidgetRegistry.widgetInset
    // The hover pill's sides are blank at rest: space the icons, not the pill.
    readonly property real barBearingLeft: horizontalMargin
    readonly property real barBearingRight: horizontalMargin

    implicitWidth: Math.max(0, indicatorsRowLayout.implicitWidth - indicatorsRowLayout.realSpacing) + horizontalMargin * 2
    // At least the group's plate (bar height less its 4px margins), so hover and
    // active fill the pill instead of floating inside it.
    implicitHeight: Math.max(Math.max(indicatorsRowLayout.implicitHeight, Appearance.font.pixelSize.larger) + 10, Appearance.sizes.baseBarHeight - 8)

    colBackgroundHover: Appearance.colors.colLayer1Hover
    colRipple: Appearance.colors.colLayer1Active
    colBackgroundToggled: Appearance.colors.colSecondaryContainer
    colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
    colRippleToggled: Appearance.colors.colSecondaryContainerActive
    toggled: GlobalStates.sidebarRightOpen
    property color colText: toggled ? Appearance.m3colors.m3onSecondaryContainer : Appearance.colors.colOnLayer0

    Behavior on colText {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
    }

    onPressed: {
        GlobalStates.toggleRightSidebar(screenName);
    }

    readonly property real iconPixelSize: {
        const size = Appearance.font.pixelSize.larger;
        return (typeof size === "number" && size > 0) ? size : 18;
    }

    readonly property var hostWindow: QsWindow.window ?? null
    readonly property bool barLive: (hostWindow && hostWindow.barLive !== undefined) ? Boolean(hostWindow.barLive) : true

    DashboardIconDriver {
        id: iconDriver
        live: rightSidebarButton.barLive
        wifiIcon: wifiIcon
        ethernetIcon: ethernetIcon
        hotspotIcon: hotspotIcon
        bluetoothIcon: bluetoothIcon
        volumeIcon: volumeIcon
        micIcon: micIcon
        caffeineIcon: caffeineIcon
        vpnIcon: vpnIcon
        tailscaleIcon: tailscaleIcon
        alarmIcon: alarmIcon
        countdownIcon: countdownIcon
    }

    RowLayout {
        id: indicatorsRowLayout
        anchors.centerIn: parent
        // One gap between every indicator, ink to ink; set in the bar's settings.
        property real realSpacing: Math.max(0, Config.options.bar.dashboardButton.iconSpacing ?? 8)
        spacing: 0

        DashboardIconRevealer {
            reveal: Config.options.bar.dashboardButton.showCaffeine && (Idle.inhibit ?? false)
            layoutSpacing: indicatorsRowLayout.realSpacing
            trimInk: true
            Layout.fillHeight: true
            CoffeeIcon {
                id: caffeineIcon
                iconSize: rightSidebarButton.iconPixelSize
                color: rightSidebarButton.colText
                active: Idle.inhibit ?? false
            }
        }
        DashboardIconRevealer {
            reveal: Config.options.bar.dashboardButton.showVolume
            layoutSpacing: indicatorsRowLayout.realSpacing
            trimInk: true
            Layout.fillHeight: true
            VolumeIcon {
                id: volumeIcon
                iconSize: rightSidebarButton.iconPixelSize
                color: rightSidebarButton.colText
            }
        }
        DashboardIconRevealer {
            reveal: Config.options.bar.dashboardButton.showMic && (Audio.source?.audio?.muted ?? false)
            layoutSpacing: indicatorsRowLayout.realSpacing
            trimInk: true
            Layout.fillHeight: true
            MicIcon {
                id: micIcon
                iconSize: rightSidebarButton.iconPixelSize
                color: rightSidebarButton.colText
                muted: Audio.source?.audio?.muted ?? false
            }
        }

        DashboardIconRevealer {
            reveal: Config.options.bar.dashboardButton.showCountdowns && iconDriver.countdownVisible
            layoutSpacing: indicatorsRowLayout.realSpacing
            trimInk: true
            Layout.fillHeight: true
            HourglassIcon {
                id: countdownIcon
                iconSize: rightSidebarButton.iconPixelSize
                color: rightSidebarButton.colText
                running: iconDriver.countdownRunning
                paused: iconDriver.countdownPaused
                finished: iconDriver.countdownFinished
                progress: iconDriver.countdownProgress
            }
        }

        DashboardIconRevealer {
            reveal: Config.options.bar.dashboardButton.showAlarms && iconDriver.alarmVisible
            layoutSpacing: indicatorsRowLayout.realSpacing
            trimInk: true
            Layout.fillHeight: true
            AlarmIcon {
                id: alarmIcon
                live: rightSidebarButton.barLive
                iconSize: rightSidebarButton.iconPixelSize
                color: rightSidebarButton.colText
                scheduled: iconDriver.alarmCount > 0
                ringing: iconDriver.alarmRinging
            }
        }

        DashboardIconRevealer {
            reveal: Config.options.bar.dashboardButton.showNotifications && (Notifications.silent || Notifications.unread > 0)
            layoutSpacing: indicatorsRowLayout.realSpacing
            trimInk: true
            Layout.fillHeight: true
            Loader {
                id: notificationUnreadCount
                readonly property real inkLeft: notificationUnreadCount.item?.inkLeft ?? 0
                readonly property real inkRight: notificationUnreadCount.item?.inkRight ?? 24
                sourceComponent: (Config.options.bar.styles.dashboard === "expressive") ? expressiveNotificationComp : defaultNotificationComp
            }
            Component {
                id: defaultNotificationComp
                NotificationUnreadCount {}
            }
            Component {
                id: expressiveNotificationComp
                ExpressiveNotificationUnreadCount {}
            }
        }
        DashboardIconRevealer {
            reveal: Config.options.bar.dashboardButton.showNetwork
            layoutSpacing: indicatorsRowLayout.realSpacing
            trimInk: true
            Layout.fillHeight: true

            Item {
                implicitWidth: rightSidebarButton.iconPixelSize
                implicitHeight: rightSidebarButton.iconPixelSize
                // The ink of whichever glyph the slot shows.
                readonly property Item shownIcon: iconDriver.shownNetworkKind === "ethernet" ? ethernetIcon
                    : iconDriver.shownNetworkKind === "hotspot" ? hotspotIcon : wifiIcon
                readonly property real inkLeft: shownIcon.inkLeft
                readonly property real inkRight: shownIcon.inkRight

                EthernetIcon {
                    id: ethernetIcon
                    live: rightSidebarButton.barLive
                    anchors.centerIn: parent
                    visible: iconDriver.shownNetworkKind === "ethernet"
                    iconSize: rightSidebarButton.iconPixelSize
                    color: rightSidebarButton.colText
                    linked: Network.ethernet
                }

                HotspotIcon {
                    id: hotspotIcon
                    anchors.centerIn: parent
                    visible: iconDriver.shownNetworkKind === "hotspot"
                    iconSize: rightSidebarButton.iconPixelSize
                    color: rightSidebarButton.colText
                    active: Hotspot.running
                }

                WifiIcon {
                    id: wifiIcon
                    live: rightSidebarButton.barLive
                    anchors.centerIn: parent
                    visible: iconDriver.shownNetworkKind === "wifi"
                    iconSize: rightSidebarButton.iconPixelSize
                    color: rightSidebarButton.colText
                    bars: {
                        if (!Network.ready || Network.wifiStatus !== "connected")
                            return 0;
                        const strength = Number(Network.networkStrength);
                        if (isNaN(strength))
                            return 1;
                        return strength > 67 ? 3 : strength > 33 ? 2 : 1;
                    }
                }
            }
        }
        DashboardIconRevealer {
            reveal: Config.options.bar.dashboardButton.showBluetooth && BluetoothStatus.available
            layoutSpacing: indicatorsRowLayout.realSpacing
            trimInk: true
            BluetoothIcon {
                id: bluetoothIcon
                live: rightSidebarButton.barLive
                iconSize: rightSidebarButton.iconPixelSize
                color: rightSidebarButton.colText
                connected: BluetoothStatus.connected
                poweredOff: !BluetoothStatus.enabled
            }
        }
        DashboardIconRevealer {
            reveal: Config.options.bar.dashboardButton.showVpn && VpnService.active
            layoutSpacing: indicatorsRowLayout.realSpacing
            trimInk: true
            VpnKeyIcon {
                id: vpnIcon
                iconSize: rightSidebarButton.iconPixelSize
                color: rightSidebarButton.colText
                connected: VpnService.active
            }
        }
        DashboardIconRevealer {
            reveal: Config.options.bar.dashboardButton.showTailscale && TailscaleService.active
            layoutSpacing: indicatorsRowLayout.realSpacing
            trimInk: true
            TailscaleIcon {
                id: tailscaleIcon
                iconSize: rightSidebarButton.iconPixelSize
                color: rightSidebarButton.colText
                connected: TailscaleService.active
            }
        }
    }
}
