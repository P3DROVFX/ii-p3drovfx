pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.quickToggleDialogs.network

NetworkBody {
    id: root

    signal showProfiles()
    required property bool profilesOnly
    readonly property bool profilesVisible: ready && (displayedSection === 1 || (profilesOnly && displayedSection === 0))
    readonly property string quickProvider: Config.options.vpn.recentProvider || Config.options.vpn.defaultProvider || "networkmanager"

    function providerName(provider: string): string {
        switch (provider) {
        case "networkmanager": return Translation.tr("NetworkManager")
        case "protonvpn": return Translation.tr("Proton VPN")
        case "nordvpn": return Translation.tr("NordVPN")
        default: return provider
        }
    }

    component Heading: StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: 6
        font.variableAxes: ({ "wght": 620 })
        color: Appearance.colors.colOnSurface
        wrapMode: Text.Wrap
    }

    component Note: StyledText {
        Layout.fillWidth: true
        font.pixelSize: Appearance.font.pixelSize.smallie
        color: Appearance.colors.colOnSurfaceVariant
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
    }

    component Title: StyledText {
        id: label
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        font.variableAxes: ({ "wght": 620 })
        textFormat: Text.PlainText
        elide: Text.ElideRight
        property bool showToolTip: true
        HoverHandler { id: hover }
        StyledToolTip {
            text: label.text
            extraVisibleCondition: label.showToolTip && hover.hovered && label.truncated
        }
    }

    component Option: ConfigSwitch {
        Layout.minimumWidth: 0
        Layout.preferredWidth: 0
        // ConfigSwitch already dims its own labels and switch.
        opacity: 1
        colBackgroundActive: Appearance.colors.colLayer2Active
    }

    component ConnectionRow: RippleButton {
        id: row
        required property string symbol
        required property string title
        required property string detail
        required property string actionIcon
        required property string actionLabel
        property bool current: false
        readonly property color ink: current ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurface

        Layout.fillWidth: true
        Layout.minimumWidth: 0
        enabled: !VpnService.loading
        opacity: VpnService.operationPending ? 0.6 : 1
        implicitHeight: Math.max(60, info.implicitHeight + 20)
        leftPadding: 16
        rightPadding: 14
        useDynamicRadius: true
        animationsEnabled: !Appearance.reducedMotion
        colBackground: current ? Appearance.colors.colPrimaryContainer : Appearance.colors.colSurfaceContainerHighest
        colBackgroundHover: current ? Appearance.colors.colPrimaryContainerHover : Appearance.colors.colSurfaceContainerHighestHover
        colBackgroundActive: current ? Appearance.colors.colPrimaryContainerActive : Appearance.colors.colSurfaceContainerHighestActive
        colRipple: colBackgroundActive
        Accessible.name: title + " · " + actionLabel
        contentItem: RowLayout {
            spacing: 12
            MaterialSymbol {
                text: row.symbol
                iconSize: 22
                color: row.ink
            }
            ColumnLayout {
                id: info
                Layout.fillWidth: true
                spacing: 2
                Title { text: row.title; color: row.ink; showToolTip: false }
                Note {
                    visible: !!text
                    text: row.detail
                    color: row.current ? row.ink : Appearance.colors.colOnSurfaceVariant
                }
            }
            MaterialSymbol {
                text: row.actionIcon
                iconSize: 22
                color: row.ink
            }
        }
        StyledToolTip { text: row.title + " · " + row.actionLabel }
    }

    // Background status polls also set loading. Keep the list stable during those.
    StyledIndeterminateProgressBar {
        visible: VpnService.operationPending || (!root.ready && VpnService.loading)
        Layout.fillWidth: true
    }

    NetworkEmptyState {
        visible: !root.ready
        symbol: VpnService.loading ? "sync" : "vpn_lock"
        title: VpnService.loading ? Translation.tr("Loading VPN status")
            : VpnService.enabled ? Translation.tr("VPN Unavailable") : Translation.tr("VPN Integration Disabled")
        description: VpnService.loading ? Translation.tr("Checking NetworkManager and available providers…")
            : VpnService.enabled ? Translation.tr("NetworkManager VPN daemon or supported CLI tools were not found on this system.")
            : Translation.tr("Enable VPN integration in Privacy & Security settings to manage connections.")
    }

    Rectangle {
        visible: !!VpnService.errorMessage
        Layout.fillWidth: true
        implicitHeight: errorText.implicitHeight + 24
        radius: Appearance.rounding.normal
        color: Appearance.colors.colErrorContainer
        Note {
            id: errorText
            anchors.fill: parent
            anchors.margins: 12
            text: VpnService.errorMessage
            color: Appearance.colors.colOnErrorContainer
        }
    }

    Rectangle {
        id: summary
        visible: root.ready && root.displayedSection === 0 && (!root.profilesOnly || connected)
        Layout.fillWidth: true
        implicitHeight: identity.implicitHeight + 32
        radius: Appearance.rounding.large
        readonly property bool connected: VpnService.active
        readonly property string provider: connected ? VpnService.activeProvider : root.quickProvider
        color: connected ? Appearance.colors.colPrimaryContainer : Appearance.colors.colSurfaceContainerHighest
        property color ink: connected ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurface
        Behavior on color {
            enabled: !Appearance.reducedMotion
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
        Behavior on ink {
            enabled: !Appearance.reducedMotion
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
        RowLayout {
            id: identity
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12
            MaterialShapeWrappedMaterialSymbol {
                shape: summary.connected ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Circle
                iconSize: 24
                padding: 12
                text: summary.connected ? "vpn_lock" : "vpn_key"
                color: summary.connected ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
                colSymbol: summary.connected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Note {
                    text: summary.connected ? Translation.tr("Connected VPN") : Translation.tr("Quick connect")
                    color: summary.ink
                }
                Title {
                    text: summary.connected ? (VpnService.activeProfile || root.providerName(summary.provider)) : root.providerName(summary.provider)
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                    font.pixelSize: Appearance.font.pixelSize.larger
                    color: summary.ink
                }
                Note {
                    visible: !!text
                    text: summary.connected ? (VpnService.activeProfile && VpnService.activeProfile !== root.providerName(summary.provider) ? root.providerName(summary.provider) : "")
                        : summary.provider === "networkmanager" ? Config.options.vpn.defaultProfile : Config.options.vpn.defaultLocation
                    color: summary.ink
                }
            }
        }
    }

    Heading {
        visible: root.ready && root.displayedSection === 0 && !root.profilesOnly
        text: Translation.tr("Providers")
    }
    ColumnLayout {
        visible: root.ready && root.displayedSection === 0 && !root.profilesOnly
        Layout.fillWidth: true
        spacing: 3
        Repeater {
            model: VpnService.availableProviders
            delegate: ConnectionRow {
                required property string modelData
                readonly property bool local: modelData === "networkmanager"
                current: VpnService.active && VpnService.activeProvider === modelData
                symbol: local ? "lan" : modelData === "protonvpn" ? "shield" : "landscape"
                title: root.providerName(modelData)
                detail: local ? Translation.tr("Profiles (%1)").arg(VpnService.profiles.length)
                    : current ? Translation.tr("Disconnect") : Translation.tr("Connect")
                actionIcon: local ? "chevron_right" : current ? "power_settings_new" : "play_arrow"
                actionLabel: local ? Translation.tr("Profiles") : current ? Translation.tr("Disconnect VPN") : Translation.tr("Connect")
                onClicked: {
                    if (current && !local) {
                        VpnService.disconnectVpn()
                        return
                    }
                    Config.options.vpn.defaultProvider = modelData
                    if (local)
                        root.showProfiles()
                    else
                        VpnService.connectProvider(modelData, Config.options.vpn.defaultLocation)
                }
            }
        }
    }

    RowLayout {
        visible: root.profilesVisible
        Layout.fillWidth: true
        spacing: 8
        Heading { text: Translation.tr("Profiles (%1)").arg(VpnService.profiles.length) }
        NetworkAction {
            text: Translation.tr("Import profile")
            enabled: !VpnService.loading && !VpnService.filePickerLoading
            onClicked: VpnService.openFilePicker()
        }
    }
    NetworkEmptyState {
        visible: root.profilesVisible && !VpnService.profiles.length
        symbol: "vpn_key"
        title: Translation.tr("No VPN profile configured")
        description: Translation.tr("Import an OpenVPN or WireGuard profile to connect with NetworkManager.")
    }
    ColumnLayout {
        visible: root.profilesVisible && VpnService.profiles.length > 0
        Layout.fillWidth: true
        spacing: 3
        Repeater {
            model: root.profilesVisible ? VpnService.profiles : []
            delegate: ConnectionRow {
                required property var modelData
                current: VpnService.activeProvider === "networkmanager" && VpnService.activeProfile === modelData.name
                symbol: current ? "vpn_lock" : "vpn_key"
                title: modelData.name
                detail: modelData.type === "wireguard" ? "WireGuard" : modelData.type.toUpperCase()
                actionIcon: current ? "power_settings_new" : "play_arrow"
                actionLabel: current ? Translation.tr("Stop Profile") : Translation.tr("Connect Profile")
                onClicked: {
                    if (current) VpnService.disconnectVpn()
                    else VpnService.connectProfile(modelData.name)
                }
            }
        }
    }

    Heading {
        visible: root.ready && root.displayedSection === 2
        text: Translation.tr("Safety & diagnostics")
    }
    ColumnLayout {
        visible: root.ready && root.displayedSection === 2
        Layout.fillWidth: true
        spacing: 3
        Option {
            buttonIcon: "security"
            text: Translation.tr("Kill switch")
            description: VpnService.killSwitchSupported ? "" : Translation.tr("Unsupported")
            enabled: VpnService.killSwitchSupported && !VpnService.protonConnected && !VpnService.killSwitchPending
            checked: VpnService.killSwitchEnabled
            onCheckedChanged: {
                if (checked === VpnService.killSwitchEnabled)
                    return
                VpnService.setKillSwitch(checked)
                checked = Qt.binding(() => VpnService.killSwitchEnabled)
            }
        }
        Option {
            visible: VpnService.protonvpnAvailable
            buttonIcon: "shield_lock"
            text: Translation.tr("Secure Core")
            checked: Config.options.vpn.protonSecureCore
            onCheckedChanged: Config.options.vpn.protonSecureCore = checked
        }
        Option {
            buttonIcon: "lan"
            text: Translation.tr("Block local network")
            description: VpnService.blockLanSupported ? "" : Translation.tr("Unsupported")
            enabled: VpnService.blockLanSupported
            checked: Config.options.vpn.blockLan
            onCheckedChanged: Config.options.vpn.blockLan = checked
        }
    }
    Note {
        Layout.leftMargin: 6
        visible: root.ready && root.displayedSection === 2 && (!VpnService.killSwitchSupported || VpnService.protonConnected)
        text: VpnService.killSwitchSupported ? Translation.tr("Disconnect Proton VPN to change the kill switch.")
            : Translation.tr("Safety firewall controls are not supported by this backend.")
    }
    NetworkAction {
        visible: root.ready && root.displayedSection === 2
        symbol: "network_check"
        text: Translation.tr("Refresh diagnostics")
        enabled: !VpnService.loading
        onClicked: VpnService.runDiagnostics()
    }
    Note {
        visible: root.ready && root.displayedSection === 2 && Config.options.vpn.enableDiagnostics && !!text && text !== VpnService.errorMessage
        text: VpnService.lastErrorOutput
        color: Appearance.colors.colError
    }
}
