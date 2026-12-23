import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * The Network page's tabs, as tiles that each say how their radio is doing,
 * so every connection reads at a glance without opening its tab.
 */
Grid {
    id: root

    property var tabs: []
    property int currentIndex: 0
    signal tabClicked(int index)

    readonly property real tileMinWidth: 150
    readonly property real tileWidth: (root.width - root.spacing * (root.columns - 1)) / root.columns

    // Four tiles that do not fit in a row fold to two rows of two, never three and one.
    columns: root.width >= root.tabs.length * (root.tileMinWidth + root.spacing) - root.spacing
        ? root.tabs.length : Math.ceil(root.tabs.length / 2)
    spacing: 8

    function devicesText(count: int): string {
        return count === 1 ? Translation.tr("1 device") : Translation.tr("%1 devices").arg(count);
    }

    function summary(key: string): string {
        switch (key) {
        case "wifi": {
            if (!NetworkState.managerAvailable)
                return Translation.tr("Unavailable");
            if (!NetworkState.hasWifiDevice)
                return Translation.tr("No adapter");
            if (!Network.wifiEnabled)
                return Translation.tr("Off");
            if (Network.wifiStatus === "connecting")
                return Translation.tr("Connecting…");
            const ssid = Network.active?.ssid ?? "";
            if (Network.wifiStatus === "limited")
                return Translation.tr("%1 · no internet").arg(ssid);
            if (Network.wifiStatus === "connected")
                return `${ssid} · ${Network.networkStrength}%`;
            return Translation.tr("Not connected");
        }
        case "bluetooth": {
            if (!BluetoothStatus.available)
                return Translation.tr("No adapter");
            if (!BluetoothStatus.enabled)
                return Translation.tr("Off");
            const devices = BluetoothStatus.connectedDevices;
            if (devices.length === 0)
                return Translation.tr("On");
            return devices.length === 1 ? devices[0].name : root.devicesText(devices.length);
        }
        case "hotspot": {
            // Nothing is known until the first profile read; guessing "Not set
            // up" there would flash a wrong state on every page open.
            if (!Hotspot.profileRead)
                return "";
            if (Hotspot.active)
                return Hotspot.stations.length === 0 ? Translation.tr("On") : root.devicesText(Hotspot.stations.length);
            return Hotspot.profile ? Translation.tr("Off") : Translation.tr("Not set up");
        }
        case "wired": {
            if (!NetworkState.managerAvailable)
                return Translation.tr("Unavailable");
            if (NetworkState.wiredConnected)
                return NetworkState.wiredNetworkName;
            return NetworkState.wiredHasLink ? Translation.tr("Not connected") : Translation.tr("Unplugged");
        }
        }
        return "";
    }

    // The model is the number of tabs, not the list itself. The list is a
    // binding, rebuilt whenever a translation or the wired device changes, and
    // a rebuilt list would destroy and recreate every tile. A count only
    // changes when a tab really appears or disappears; the labels stay live
    // through the index.
    Repeater {
        model: root.tabs.length

        delegate: RippleButton {
            id: tile

            required property int index
            readonly property var tab: root.tabs[index] ?? null
            readonly property color colContent: tile.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1

            width: root.tileWidth
            implicitHeight: 68
            toggled: tile.index === root.currentIndex
            buttonRadius: Appearance.rounding.large
            colBackground: Appearance.colors.colLayer1
            onClicked: root.tabClicked(tile.index)

            contentItem: RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 12
                spacing: 12

                MaterialSymbol {
                    text: tile.tab?.icon ?? ""
                    iconSize: 24
                    fill: tile.toggled ? 1 : 0
                    color: tile.colContent
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    StyledText {
                        Layout.fillWidth: true
                        text: tile.tab?.name ?? ""
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: tile.colContent
                    }

                    StyledText {
                        id: statusText
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: root.summary(tile.tab?.key ?? "")
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: tile.colContent
                        opacity: 0.8
                    }
                }
            }

            StyledToolTip {
                text: statusText.text
                extraVisibleCondition: statusText.truncated
            }
        }
    }
}
