pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.quickToggles

// Keep URL-loaded dialog modules visible to the stock Quickshell scanner when
// running from gameMode.qml (the dialogs themselves still load lazily on demand).
import qs.modules.common.quickToggleDialogs.bluetoothDevices
import qs.modules.common.quickToggleDialogs.nightLight
import qs.modules.common.quickToggleDialogs.volumeMixer
import qs.modules.common.quickToggleDialogs.wifiNetworks
import qs.modules.common.quickToggleDialogs.darkMode
import qs.modules.common.quickToggleDialogs.localSend
import qs.modules.common.quickToggleDialogs.vpn
import qs.modules.common.quickToggleDialogs.tailscale
import qs.modules.common.quickToggleDialogs.kdeConnect
import qs.modules.common.quickToggleDialogs.dnsOverTls
import qs.modules.common.quickToggleDialogs.easyEffects
import qs.modules.common.quickToggleDialogs.idleInhibitor
import qs.modules.common.quickToggleDialogs.screenShader
import qs.modules.common.quickToggleDialogs.smartDevices
import qs.modules.ii.sidebarDashboard.modes
import qs.modules.tablet.sidebarDashboard

/**
 * Reuses the sidebar dashboard's quick toggles group (Android or Classic style)
 * inside the game overlay, showing only the toggles already added by the user.
 */
Item {
    id: root

    property string openPage: ""
    property string shownPage: ""
    property bool wifiDialogStatePublished: false
    property bool bluetoothDialogStatePublished: false

    readonly property var pageSources: ({
        wifi: { path: "modules/common/quickToggleDialogs/wifiNetworks/WifiDialog.qml", props: { pageMode: true } },
        bluetooth: { path: "modules/common/quickToggleDialogs/bluetoothDevices/BluetoothDialog.qml", props: { pageMode: true } },
        audioOutput: { path: "modules/common/quickToggleDialogs/volumeMixer/VolumeDialog.qml", props: { pageMode: true, isSink: true } },
        audioInput: { path: "modules/common/quickToggleDialogs/volumeMixer/VolumeDialog.qml", props: { pageMode: true, isSink: false } },
        nightLight: { path: "modules/common/quickToggleDialogs/nightLight/NightLightDialog.qml", props: { pageMode: true } },
        darkMode: { path: "modules/common/quickToggleDialogs/darkMode/DarkModeDialog.qml", props: { pageMode: true } },
        localSend: { path: "modules/common/quickToggleDialogs/localSend/LocalSendDialog.qml", props: { pageMode: true } },
        vpn: { path: "modules/common/quickToggleDialogs/vpn/VpnDialog.qml", props: { pageMode: true } },
        tailscale: { path: "modules/common/quickToggleDialogs/tailscale/TailscaleDialog.qml", props: { pageMode: true } },
        kdeConnect: { path: "modules/common/quickToggleDialogs/kdeConnect/KdeConnectDialog.qml", props: { pageMode: true } },
        dnsOverTls: { path: "modules/common/quickToggleDialogs/dnsOverTls/DnsOverTlsDialog.qml", props: { pageMode: true } },
        idleInhibitor: { path: "modules/common/quickToggleDialogs/idleInhibitor/IdleInhibitorDialog.qml", props: { pageMode: true } },
        screenShader: { path: "modules/common/quickToggleDialogs/screenShader/ScreenShaderDialog.qml", props: { pageMode: true } },
        modes: { path: "modules/ii/sidebarDashboard/modes/ModesDialog.qml", props: { pageMode: true } },
        easyEffects: { path: "modules/common/quickToggleDialogs/easyEffects/EasyEffectsDialog.qml", props: { pageMode: true } },
        smartDevices: { path: "modules/common/quickToggleDialogs/smartDevices/SmartDevicesDialog.qml", props: { pageMode: true } },
        tray: { path: "modules/tablet/sidebarDashboard/TabletTrayDialog.qml", props: { pageMode: true } }
    })

    readonly property var pageTitles: ({
        audioOutput: Translation.tr("Audio output"),
        audioInput: Translation.tr("Audio input")
    })

    function publishWifiDialogState(open: bool): void {
        if (root.wifiDialogStatePublished === open)
            return;
        root.wifiDialogStatePublished = open;
        GlobalStates.adjustDashboardWifiDialogOpenCount(open ? 1 : -1);
    }

    function publishBluetoothDialogState(open: bool): void {
        if (root.bluetoothDialogStatePublished === open)
            return;
        root.bluetoothDialogStatePublished = open;
        GlobalStates.adjustDashboardBluetoothDialogOpenCount(open ? 1 : -1);
    }

    function showPage(pageId) {
        if (!root.pageSources[pageId])
            return;
        root.shownPage = pageId;
        root.openPage = pageId;
    }

    function closePage() {
        root.openPage = "";
    }

    onOpenPageChanged: {
        root.publishWifiDialogState(root.openPage === "wifi");
        root.publishBluetoothDialogState(root.openPage === "bluetooth");
    }

    onVisibleChanged: {
        if (!visible)
            root.closePage();
    }

    Component.onDestruction: {
        root.publishWifiDialogState(false);
        root.publishBluetoothDialogState(false);
    }

    property real pageProgress: root.openPage !== "" ? 1 : 0
    Behavior on pageProgress {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }
    onPageProgressChanged: {
        if (root.pageProgress === 0 && root.openPage === "")
            root.shownPage = "";
    }

    readonly property Item activePanelItem: Config.options.sidebar.quickToggles.style === "classic"
        ? classicQuickPanelLoader.item
        : androidQuickPanelLoader.item

    StyledFlickable {
        id: quickPanelScroll
        anchors {
            fill: parent
            margins: 8
        }
        clip: true
        contentWidth: width
        contentHeight: root.activePanelItem ? root.activePanelItem.implicitHeight : 0
        interactive: contentHeight > height
        opacity: 1 - root.pageProgress
        visible: opacity > 0
        enabled: root.openPage === ""

        Loader {
            id: classicQuickPanelLoader
            width: quickPanelScroll.width
            active: Config.options.sidebar.quickToggles.style === "classic"
            visible: active
            sourceComponent: ClassicQuickPanel {
                width: quickPanelScroll.width
                editMode: false
            }
        }

        Loader {
            id: androidQuickPanelLoader
            width: quickPanelScroll.width
            active: Config.options.sidebar.quickToggles.style === "android"
            visible: active
            sourceComponent: AndroidQuickPanel {
                width: quickPanelScroll.width
                color: "transparent"
                padding: 0
                editMode: false
                externalVerticalScroll: quickPanelScroll.contentHeight > quickPanelScroll.height
            }
        }

        Connections {
            target: root.activePanelItem
            ignoreUnknownSignals: true
            function onOpenAudioOutputDialog() { root.showPage("audioOutput"); }
            function onOpenAudioInputDialog() { root.showPage("audioInput"); }
            function onOpenBluetoothDialog() { root.showPage("bluetooth"); }
            function onOpenNightLightDialog() { root.showPage("nightLight"); }
            function onOpenWifiDialog() { root.showPage("wifi"); }
            function onOpenDarkModeDialog() { root.showPage("darkMode"); }
            function onOpenLocalSendDialog() { root.showPage("localSend"); }
            function onOpenVpnDialog() { root.showPage("vpn"); }
            function onOpenTailscaleDialog() { root.showPage("tailscale"); }
            function onOpenKdeConnectDialog() { root.showPage("kdeConnect"); }
            function onOpenDnsOverTlsDialog() { root.showPage("dnsOverTls"); }
            function onOpenIdleInhibitorDialog() { root.showPage("idleInhibitor"); }
            function onOpenScreenShaderDialog() { root.showPage("screenShader"); }
            function onOpenModesDialog() { root.showPage("modes"); }
            function onOpenEasyEffectsDialog() { root.showPage("easyEffects"); }
            function onOpenSmartDevicesDialog() { root.showPage("smartDevices"); }
            function onOpenTrayDialog() { root.showPage("tray"); }
        }
    }

    Loader {
        id: pageLoader
        anchors.fill: parent
        active: root.shownPage !== ""
        opacity: root.pageProgress
        visible: active && opacity > 0

        function syncSource() {
            const spec = root.pageSources[root.shownPage];
            if (!spec) {
                pageLoader.setSource("");
                return;
            }
            pageLoader.setSource(Quickshell.shellPath(spec.path), spec.props);
        }

        Connections {
            target: root
            function onShownPageChanged() {
                pageLoader.syncSource();
            }
        }
        onActiveChanged: {
            if (active && !item)
                pageLoader.syncSource();
        }
        Component.onCompleted: pageLoader.syncSource()

        onLoaded: {
            const page = pageLoader.item;
            if (!page)
                return;
            if (page.hasOwnProperty("pageTitle"))
                page.pageTitle = root.pageTitles[root.shownPage] ?? "";
            if (page.hasOwnProperty("closeOwningSidebarOnDetails"))
                page.closeOwningSidebarOnDetails = false;
            page.show = true;
            page.forceActiveFocus();
        }

        Connections {
            target: pageLoader.item
            ignoreUnknownSignals: true
            function onDismiss() {
                root.closePage();
            }
            function onDetailsRequested() {
                root.closePage();
            }
            function onItemActivated() {
                root.closePage();
            }
        }
    }
}
