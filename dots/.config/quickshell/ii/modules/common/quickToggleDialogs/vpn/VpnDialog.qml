pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.quickToggleDialogs.network

WindowDialog {
    id: root

    readonly property bool ready: VpnService.enabled && (VpnService.available || VpnService.availableProviders.length > 0)
    // Discovery rebuilds the provider list in stages. Keep tabs stable until it finishes.
    property bool profilesOnly: false
    Connections {
        target: VpnService
        function onLoadingChanged() {
            if (!VpnService.loading)
                root.profilesOnly = VpnService.available && VpnService.availableProviders.length === 1
        }
    }
    property int section: 0

    preferredDialogWidth: Math.min(380, width > 16 ? width - 16 : 380)
    backgroundHeight: pageMode ? 620 : Math.min(height > 16 ? height - 16 : 620,
        ready ? 560 : Math.min(560, contentHeight + pageBodyHeight))

    Component.onCompleted: {
        profilesOnly = VpnService.available && VpnService.availableProviders.length === 1
        VpnService.refresh()
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 4
        Layout.rightMargin: 4
        spacing: 8

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            StyledText {
                text: Translation.tr("VPN")
                font.family: Appearance.font.family.title
                font.variableAxes: Appearance.font.variableAxes.titleRounded
                font.pixelSize: Appearance.font.pixelSize.huge
                color: Appearance.colors.colOnSurface
            }
            StyledText {
                Layout.fillWidth: true
                text: !VpnService.enabled ? Translation.tr("Disabled")
                    : VpnService.operationPending ? (VpnService.pendingTargetActive ? Translation.tr("Connecting…") : Translation.tr("Disconnecting…"))
                    : VpnService.active ? Translation.tr("Connected")
                    : root.ready ? Translation.tr("Disconnected")
                    : VpnService.loading ? Translation.tr("Loading…") : Translation.tr("Unavailable")
                font.pixelSize: Appearance.font.pixelSize.smallie
                color: VpnService.active ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant
                elide: Text.ElideRight
            }
        }

        NetworkAction {
            visible: VpnService.enabled
            symbol: "refresh"
            enabled: !VpnService.loading
            Accessible.name: Translation.tr("Refresh")
            onClicked: VpnService.refresh()
            StyledToolTip { text: Translation.tr("Refresh") }
        }
        StyledSwitch {
            checked: VpnService.displayActive
            enabled: root.ready && !VpnService.loading
            opacity: root.ready ? 1 : 0.4
            Accessible.name: checked ? Translation.tr("Disconnect VPN") : Translation.tr("Connect")
            onToggled: VpnService.toggleVpn()
        }
    }

    NetworkTabs {
        visible: root.ready
        labels: [Translation.tr("Connection"), Translation.tr("Profiles"), Translation.tr("Security")]
        section: root.section
        widerTab: showMiddle ? 2 : -1
        showMiddle: VpnService.available && !root.profilesOnly
        onSelected: index => root.section = index
        onShowMiddleChanged: if (!showMiddle && root.section === 1) root.section = 0
    }

    VpnDialogContent {
        Layout.fillWidth: true
        Layout.fillHeight: true
        section: root.section
        ready: root.ready
        profilesOnly: root.profilesOnly
        onShowProfiles: root.section = 1
    }

    NetworkFooter { onDismiss: root.dismiss() }
}
