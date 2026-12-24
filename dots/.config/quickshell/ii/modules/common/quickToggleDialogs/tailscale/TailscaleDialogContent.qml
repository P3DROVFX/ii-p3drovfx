pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common.quickToggleDialogs.network
import qs.modules.common
import qs.modules.common.widgets

NetworkBody {
    id: root

    component Heading: StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: 6
        font.variableAxes: ({ "wght": 620 })
        color: Appearance.colors.colOnSurface
        wrapMode: Text.Wrap
    }

    component Name: StyledText {
        id: name
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.variableAxes: ({ "wght": 620 })
        color: Appearance.colors.colOnSurface
        HoverHandler { id: hover }
        StyledToolTip {
            text: name.text
            extraVisibleCondition: hover.hovered && name.truncated
        }
    }

    component Note: StyledText {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.pixelSize: Appearance.font.pixelSize.smallie
        color: Appearance.colors.colOnSurfaceVariant
    }

    component Option: ConfigSwitch {
        Layout.minimumWidth: 0
        Layout.preferredWidth: 0
        colBackgroundActive: Appearance.colors.colLayer2Active
    }

    StyledIndeterminateProgressBar {
        visible: TailscaleService.loading || TailscaleService.netcheckLoading
        Layout.fillWidth: true
    }

    NetworkEmptyState {
        visible: !root.ready
        symbol: TailscaleService.loading ? "sync" : "hub"
        title: TailscaleService.loading ? Translation.tr("Loading Tailscale status")
            : TailscaleService.enabled ? Translation.tr("Tailscale Unavailable") : Translation.tr("Tailscale Mesh Disabled")
        description: TailscaleService.loading ? Translation.tr("Checking the local daemon and tailnet connection…")
            : TailscaleService.enabled ? Translation.tr("Tailscale CLI binary was not found. Install tailscale package to connect.")
            : Translation.tr("Enable Tailscale mesh integration in Privacy & Security settings.")
    }

    Rectangle {
        visible: TailscaleService.enabled && !!TailscaleService.errorMessage
        Layout.fillWidth: true
        implicitHeight: errorText.implicitHeight + 24
        radius: Appearance.rounding.normal
        color: Appearance.colors.colErrorContainer
        Note {
            id: errorText
            anchors.fill: parent
            anchors.margins: 12
            text: TailscaleService.errorMessage
            color: Appearance.colors.colOnErrorContainer
        }
    }

    ColumnLayout {
        visible: root.ready && (TailscaleService.backendState === "NeedsLogin" || !!TailscaleService.loginUrl)
        Layout.fillWidth: true
        spacing: 6
        Heading { text: Translation.tr("Authentication required") }
        Note {
            Layout.leftMargin: 6
            visible: !!text
            text: TailscaleService.loginUrl
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        NetworkAction {
            visible: !!TailscaleService.loginUrl
            enabled: !TailscaleService.loading
            symbol: "open_in_new"
            text: Translation.tr("Open login link")
            onClicked: TailscaleService.openLoginUrl()
        }
    }

    ColumnLayout {
        visible: root.ready && root.displayedSection === 0
        Layout.fillWidth: true
        spacing: 12

        Rectangle {
            id: local
            Layout.fillWidth: true
            implicitHeight: identity.implicitHeight + 28
            radius: Appearance.rounding.large
            color: TailscaleService.active ? Appearance.colors.colPrimaryContainer : Appearance.colors.colSurfaceContainerHighest
            Behavior on color {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
            property color ink: TailscaleService.active ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurface

            Behavior on ink {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
            ColumnLayout {
                id: identity
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    MaterialShapeWrappedMaterialSymbol {
                        shape: TailscaleService.active ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Circle
                        iconSize: 22
                        padding: 9
                        text: "computer"
                        color: TailscaleService.active ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
                        colSymbol: TailscaleService.active ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Name {
                            text: TailscaleService.nodeName || Translation.tr("Local node")
                            font.family: Appearance.font.family.title
                            font.variableAxes: Appearance.font.variableAxes.titleRounded
                            font.pixelSize: Appearance.font.pixelSize.larger
                            color: local.ink
                        }
                        Name {
                            visible: !!text
                            text: TailscaleService.tailnetName
                            font.pixelSize: Appearance.font.pixelSize.smallie
                            font.variableAxes: Appearance.font.variableAxes.main
                            color: local.ink
                        }
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 12
                    rowSpacing: 2
                    StyledText { text: Translation.tr("IPv4"); color: local.ink; font.pixelSize: Appearance.font.pixelSize.smaller; font.bold: true }
                    Note { text: TailscaleService.tailscaleIp4 || Translation.tr("Unavailable"); color: local.ink }
                    StyledText { text: Translation.tr("IPv6"); color: local.ink; font.pixelSize: Appearance.font.pixelSize.smaller; font.bold: true }
                    Note { text: TailscaleService.tailscaleIp6 || Translation.tr("Unavailable"); color: local.ink }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3
            Option {
                buttonIcon: "dns"
                text: Translation.tr("MagicDNS")
                checked: TailscaleService.acceptDns
                onCheckedChanged: if (checked !== TailscaleService.acceptDns) TailscaleService.setAcceptDns(checked)
            }
            Option {
                buttonIcon: "terminal"
                text: Translation.tr("Tailscale SSH")
                checked: TailscaleService.sshEnabled
                onCheckedChanged: if (checked !== TailscaleService.sshEnabled) TailscaleService.setSshEnabled(checked)
            }
            Option {
                buttonIcon: "security"
                text: Translation.tr("Shields-up")
                checked: TailscaleService.shieldsUp
                onCheckedChanged: if (checked !== TailscaleService.shieldsUp) TailscaleService.setShieldsUp(checked)
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Heading { text: Translation.tr("Diagnostics") }
                Note {
                    Layout.leftMargin: 6
                    text: {
                        switch (TailscaleService.permissionState) {
                        case "ok": return Translation.tr("Permissions") + " · " + Translation.tr("OK")
                        case "needs-login": return Translation.tr("Needs Login")
                        case "permission-denied": return Translation.tr("Permission denied")
                        default: return Translation.tr("Unknown")
                        }
                    }
                }
            }
            NetworkAction {
                symbol: "network_check"
                text: Translation.tr("Netcheck")
                enabled: !TailscaleService.netcheckLoading
                onClicked: TailscaleService.netcheck()
            }
        }
        Note {
            visible: !!text
            Layout.leftMargin: 6
            text: TailscaleService.diagnosticsText
        }
        NetworkAction {
            destructive: true
            symbol: "logout"
            text: Translation.tr("Log out")
            enabled: !TailscaleService.loading
            onClicked: TailscaleService.logout()
        }
    }

    ColumnLayout {
        visible: root.ready && root.displayedSection === 1
        Layout.fillWidth: true
        spacing: 3

        Heading {
            Layout.bottomMargin: 6
            text: Translation.tr("Tailnet peers (%1)").arg(TailscaleService.peers.length)
        }
        Repeater {
            model: root.displayedSection === 1 ? TailscaleService.peers : []
            delegate: Rectangle {
                id: peer
                required property var modelData
                required property int index
                Layout.fillWidth: true
                implicitHeight: peerInfo.implicitHeight + 20
                color: Appearance.colors.colSurfaceContainerHighest
                topLeftRadius: index === 0 ? Appearance.rounding.large : Appearance.rounding.verysmall
                topRightRadius: topLeftRadius
                bottomLeftRadius: index === TailscaleService.peers.length - 1 ? Appearance.rounding.large : Appearance.rounding.verysmall
                bottomRightRadius: bottomLeftRadius
                RowLayout {
                    id: peerInfo
                    anchors.fill: parent
                    anchors.margins: 10
                    anchors.leftMargin: 16
                    spacing: 12
                    MaterialSymbol {
                        text: peer.modelData.online ? "devices" : "cloud_off"
                        iconSize: 22
                        color: peer.modelData.online ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Name { text: peer.modelData.hostname }
                        Note { text: [peer.modelData.ip, peer.modelData.os, peer.modelData.online ? "" : Translation.tr("Offline")].filter(Boolean).join(" · ") }
                        Note {
                            visible: TailscaleService.lastPingPeer === peer.modelData.ip && !!text
                            text: TailscaleService.lastPingResult
                            color: TailscaleService.lastPingSuccess ? Appearance.colors.colPrimary : Appearance.colors.colError
                        }
                    }
                    NetworkAction {
                        symbol: "network_ping"
                        enabled: peer.modelData.online && !TailscaleService.loading
                        Accessible.name: Translation.tr("Ping peer")
                        onClicked: TailscaleService.pingPeer(peer.modelData.ip, function() {})
                        StyledToolTip { text: Translation.tr("Ping peer") }
                    }
                }
            }
        }
        NetworkEmptyState {
            visible: TailscaleService.peers.length === 0
            symbol: "devices"
            title: Translation.tr("No peers detected or Tailscale is offline")
        }
    }

    ColumnLayout {
        visible: root.ready && root.displayedSection === 2
        Layout.fillWidth: true
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            Heading { text: Translation.tr("Exit node") }
            NetworkAction {
                visible: !!TailscaleService.currentExitNode
                text: Translation.tr("Clear")
                enabled: !TailscaleService.loading
                onClicked: TailscaleService.clearExitNode()
            }
        }
        Name {
            Layout.leftMargin: 6
            text: TailscaleService.currentExitNode
            visible: !!text && !TailscaleService.exitNodes.some(node => node.hostname === text)
        }
        Note {
            Layout.leftMargin: 6
            visible: TailscaleService.exitNodes.length === 0
            text: Translation.tr("No exit nodes available")
        }
        ColumnLayout {
            visible: TailscaleService.exitNodes.length > 0
            Layout.fillWidth: true
            spacing: 3
            Repeater {
                model: root.displayedSection === 2 ? TailscaleService.exitNodes : []
                delegate: RippleButton {
                    id: exitNode
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 48
                    useDynamicRadius: true
                    topLeftRadius: toggled || isFirst || down ? rFull : Appearance.rounding.verysmall
                    topRightRadius: topLeftRadius
                    bottomLeftRadius: toggled || isLast || down ? rFull : Appearance.rounding.verysmall
                    bottomRightRadius: bottomLeftRadius
                    leftPadding: 14
                    rightPadding: 14
                    toggled: TailscaleService.currentExitNode === modelData.hostname
                    enabled: modelData.online && !TailscaleService.loading
                    colBackground: Appearance.colors.colSurfaceContainerHighest
                    colBackgroundHover: Appearance.colors.colSurfaceContainerHighestHover
                    colBackgroundActive: Appearance.colors.colSurfaceContainerHighestActive
                    colRipple: colBackgroundActive
                    contentItem: RowLayout {
                        spacing: 10
                        MaterialSymbol {
                            text: exitNode.toggled ? "check" : "router"
                            iconSize: 20
                            color: exitNode.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
                        }
                        Name {
                            text: exitNode.modelData.hostname
                            color: exitNode.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
                        }
                        StyledText {
                            visible: !exitNode.modelData.online
                            text: Translation.tr("Offline")
                            color: exitNode.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
                        }
                    }
                    onClicked: TailscaleService.setExitNode(modelData.hostname)
                }
            }
        }
        Option {
            forceUniformRadius: true
            buttonIcon: "output"
            text: Translation.tr("Advertise exit node")
            checked: TailscaleService.advertiseExitNode
            onCheckedChanged: if (checked !== TailscaleService.advertiseExitNode) TailscaleService.setAdvertiseExitNode(checked)
        }

        Heading {
            Layout.topMargin: 6
            text: Translation.tr("Advertised routes")
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            TextField {
                id: route
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: 0
                implicitHeight: 48
                leftPadding: 14
                rightPadding: 14
                font.family: Appearance.font.family.main
                font.pixelSize: Appearance.font.pixelSize.smallie
                Accessible.name: Translation.tr("Subnet route")
                placeholderText: Translation.tr("CIDR, e.g. 192.168.1.0/24")
                placeholderTextColor: Appearance.colors.colOnSurfaceVariant
                color: Appearance.colors.colOnSurface
                background: Rectangle {
                    radius: route.activeFocus ? Appearance.rounding.small : Appearance.rounding.large
                    Behavior on radius {
                        enabled: !Appearance.reducedMotion
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                    }
                    color: route.activeFocus ? Appearance.colors.colSurfaceContainerHighestHover : Appearance.colors.colSurfaceContainerHighest
                }
                onAccepted: if (add.enabled) add.click()
            }
            NetworkAction {
                id: add
                primary: true
                symbol: "add"
                Accessible.name: Translation.tr("Add")
                enabled: /^([0-9]{1,3}\.){3}[0-9]{1,3}\/[0-9]{1,2}$/.test(route.text.trim()) && !TailscaleService.loading
                onClicked: {
                    const value = route.text.trim()
                    const routes = TailscaleService.advertiseRoutes.slice()
                    if (!routes.includes(value)) routes.push(value)
                    TailscaleService.setAdvertiseRoutes(routes)
                    route.clear()
                }
                StyledToolTip { text: Translation.tr("Add") }
            }
        }
        Flow {
            visible: TailscaleService.advertiseRoutes.length > 0
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            spacing: 6
            Repeater {
                model: TailscaleService.advertiseRoutes
                delegate: NetworkAction {
                    required property string modelData
                    symbol: "close"
                    text: modelData
                    onClicked: TailscaleService.setAdvertiseRoutes(TailscaleService.advertiseRoutes.filter(value => value !== modelData))
                }
            }
        }
    }
}
