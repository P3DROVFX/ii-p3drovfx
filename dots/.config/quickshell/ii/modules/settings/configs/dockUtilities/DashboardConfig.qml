import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

UtilityConfigPage {
    id: page
    title: Translation.tr("Dashboard")

    readonly property var cfg: Config.options.dock.utilities.dashboard

    utilityKind: "dashboard"

    ContentSection {
        title: Translation.tr("Icons")
        icon: "visibility"

        ConfigSwitch {
            buttonIcon: "keyboard_arrow_up"
            text: Translation.tr("System tray")
            checked: page.cfg.showTray
            onCheckedChanged: page.cfg.showTray = checked
            StyledToolTip {
                text: Translation.tr("An arrow that opens the tray's apps. Wide widget only.")
            }
        }
        ConfigSwitch {
            buttonIcon: "wifi"
            text: Translation.tr("Network")
            checked: page.cfg.showNetwork
            onCheckedChanged: page.cfg.showNetwork = checked
        }
        ConfigSwitch {
            buttonIcon: "bluetooth"
            text: Translation.tr("Bluetooth")
            checked: page.cfg.showBluetooth
            onCheckedChanged: page.cfg.showBluetooth = checked
        }
        ConfigSwitch {
            buttonIcon: "volume_up"
            text: Translation.tr("Volume")
            checked: page.cfg.showVolume
            onCheckedChanged: page.cfg.showVolume = checked
        }
        ConfigSwitch {
            buttonIcon: "notifications"
            text: Translation.tr("Notifications")
            checked: page.cfg.showNotifications
            onCheckedChanged: page.cfg.showNotifications = checked
            StyledToolTip {
                text: Translation.tr("Shown while there are unread notifications or Do Not Disturb is on.")
            }
        }
        ConfigSwitch {
            buttonIcon: "battery_5_bar"
            text: Translation.tr("Battery")
            checked: page.cfg.showBattery
            onCheckedChanged: page.cfg.showBattery = checked
            StyledToolTip {
                text: Translation.tr("Drawn as in the bar, in the style chosen for it.")
            }
        }
        ConfigSwitch {
            buttonIcon: "mic_off"
            text: Translation.tr("Status icons")
            checked: page.cfg.showStatus
            onCheckedChanged: page.cfg.showStatus = checked
            StyledToolTip {
                text: Translation.tr("Muted microphone, alarms, timers, VPN and others, while they are on, as chosen for the bar's dashboard button. Wide widget only.")
            }
        }
        ConfigSwitch {
            buttonIcon: "schedule"
            text: Translation.tr("Clock and date")
            checked: page.cfg.showClock
            onCheckedChanged: page.cfg.showClock = checked
            StyledToolTip {
                text: Translation.tr("The time over the date, on the right. Wide widget only.")
            }
        }
    }
}
