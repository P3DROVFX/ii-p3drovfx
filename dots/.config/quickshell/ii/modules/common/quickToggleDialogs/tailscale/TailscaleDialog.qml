pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common.quickToggleDialogs.network
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

WindowDialog {
    id: root

    preferredDialogWidth: Math.min(380, width > 16 ? width - 16 : 380)
    // Keep the tabs stationary when moving between short and long lists.
    backgroundHeight: pageMode ? 620 : Math.min(height > 16 ? height - 16 : 620,
        ready ? 620 : Math.min(620, contentHeight + pageBodyHeight))
    readonly property bool ready: TailscaleService.enabled && TailscaleService.available
    readonly property bool showPeers: Config.options.tailscale.showPeers
    property int section: 0
    onShowPeersChanged: if (!showPeers && section === 1) section = 0

    Component.onCompleted: {
        TailscaleService.refresh()
        if (Config.options.tailscale.enableDiagnostics)
            TailscaleService.refreshDiagnostics()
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
                text: Translation.tr("Tailscale")
                font.family: Appearance.font.family.title
                font.variableAxes: Appearance.font.variableAxes.titleRounded
                font.pixelSize: Appearance.font.pixelSize.huge
                color: Appearance.colors.colOnSurface
            }
            StyledText {
                Layout.fillWidth: true
                text: TailscaleService.active && TailscaleService.statusText === TailscaleService.nodeName
                    ? Translation.tr("Connected") : TailscaleService.statusText
                font.pixelSize: Appearance.font.pixelSize.smallie
                color: TailscaleService.active ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant
                elide: Text.ElideRight
            }
        }

        NetworkAction {
            id: webSettings
            symbol: "open_in_new"
            Accessible.name: Translation.tr("Open Tailscale settings in browser")
            onClicked: Qt.openUrlExternally("https://console.tailscale.com/admin/settings/general")
            StyledToolTip { text: webSettings.Accessible.name }
        }
        NetworkAction {
            visible: TailscaleService.enabled
            symbol: "refresh"
            enabled: !TailscaleService.loading
            Accessible.name: Translation.tr("Refresh")
            onClicked: TailscaleService.refresh()
            StyledToolTip { text: Translation.tr("Refresh") }
        }
        StyledSwitch {
            enabled: root.ready && !TailscaleService.loading
            opacity: enabled ? 1 : 0.4
            checked: TailscaleService.active
            Accessible.name: TailscaleService.active ? Translation.tr("Disconnect") : Translation.tr("Connect")
            onToggled: TailscaleService.toggleTailscale()
        }
    }

    NetworkTabs {
        visible: root.ready
        labels: [Translation.tr("Network"), Translation.tr("Devices"), Translation.tr("Routes")]
        section: root.section
        showMiddle: root.showPeers
        onSelected: index => root.section = index
    }

    TailscaleDialogContent {
        Layout.fillWidth: true
        Layout.fillHeight: true
        section: root.section
        ready: root.ready
    }

    NetworkFooter { onDismiss: root.dismiss() }
}
