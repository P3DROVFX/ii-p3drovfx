import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Search proxy for the Network page: the radio switches (hero switches and tiles on the
// page). SearchRegistry only clones ConfigSwitches inside a ContentSection, so this file
// (see SettingsPageRegistry `searchSources`) keeps them toggleable from the results.
// Each switch reads only services, never page ids, so a clone works on its own.
ColumnLayout {
    ContentSection {
        icon: "wifi"
        title: Translation.tr("Wi-Fi")

        ConfigSwitch {
            buttonIcon: "wifi"
            text: Translation.tr("Enable Wi-Fi")
            enabled: NetworkState.hasWifiDevice && NetworkState.wifiHardwareEnabled
            checked: Network.wifiEnabled
            // The service owns this state, so the switch has to be handed its
            // binding back after the click that broke it.
            onCheckedChanged: {
                if (checked === Network.wifiEnabled)
                    return;
                Network.enableWifi(checked);
                checked = Qt.binding(() => Network.wifiEnabled);
            }
        }
    }

    ContentSection {
        icon: "bluetooth"
        title: Translation.tr("Bluetooth")

        ConfigSwitch {
            buttonIcon: "bluetooth"
            text: Translation.tr("Enable Bluetooth")
            enabled: BluetoothStatus.available && !BluetoothStatus.hardBlocked
            checked: BluetoothStatus.enabled
            onCheckedChanged: {
                if (checked === BluetoothStatus.enabled)
                    return;
                BluetoothStatus.setEnabled(checked);
                checked = Qt.binding(() => BluetoothStatus.enabled);
            }
        }

        ConfigSwitch {
            buttonIcon: "visibility"
            text: Translation.tr("Visible to other devices")
            enabled: BluetoothStatus.enabled
            checked: BluetoothStatus.adapter?.discoverable ?? false
            onCheckedChanged: {
                const adapter = BluetoothStatus.adapter;
                if (!adapter || checked === adapter.discoverable)
                    return;
                adapter.discoverable = checked;
                checked = Qt.binding(() => BluetoothStatus.adapter?.discoverable ?? false);
            }
        }

        ConfigSwitch {
            buttonIcon: "earbuds"
            text: Translation.tr("BudsLink earbud integration")
            description: Translation.tr("Enhanced Galaxy Buds battery and controls via the BudsLink companion. Off keeps generic Bluetooth controls.")
            checked: Config.options.bluetooth.budsLink.enabled
            onCheckedChanged: Config.options.bluetooth.budsLink.enabled = checked
        }
    }

    ContentSection {
        icon: "wifi_tethering"
        title: Translation.tr("Hotspot")

        ConfigSwitch {
            buttonIcon: "wifi_tethering"
            text: Translation.tr("Share this connection")
            enabled: Hotspot.profile !== null && Hotspot.probed && !Hotspot.busy && (Hotspot.active || Hotspot.canStart)
            checked: Hotspot.active
            onCheckedChanged: {
                if (checked === Hotspot.active)
                    return;
                if (checked)
                    Hotspot.start(Hotspot.profile?.uuid ?? "");
                else
                    Hotspot.stop();
                checked = Qt.binding(() => Hotspot.active);
            }
        }
    }
}
