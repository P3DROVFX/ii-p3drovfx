pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * Settings → Devices & Phone → ii tools → iPhone, iPad and other devices: ii tools as a web
 * app (/web/v1), over this PC's own certificate or Tailscale Serve.
 *
 * One button starts everything (web access, the name, the pairing window), then the card shows
 * one step at a time, following what the device does. What is rarely changed is in More options.
 */
AppSettingsSection {
    id: section

    readonly property bool webOn: Config.options?.iiTools?.web?.enable ?? false
    readonly property bool unlockOn: Config.options?.iiTools?.web?.unlock ?? false
    readonly property int peerCount: IiWebService.peers?.length ?? 0
    readonly property bool online: IiWebService.webConnected
    readonly property bool hasProblem: IiWebService.problem !== "" || IiWebService.lastError !== ""
    readonly property bool wide: width >= 600
    readonly property string operatorCmd: "sudo tailscale set --operator=$USER"
    readonly property string funnelCmd: `tailscale funnel --https=${IiWebService.funnelPort > 0 ? IiWebService.funnelPort : 443} off`
    readonly property bool local: IiWebService.local
    readonly property bool needsName: IiWebService.needsName

    // ── Pairing, one step at a time ─────────────────────────────────────
    /// Pressed here, not answered by the shell yet.
    property bool waiting: false
    readonly property bool pairingView: section.waiting || IiWebService.pairingRequested || IiWebService.pairing !== null
    property int secondsLeft: 0
    /// Back at the code after the device already opened it.
    property bool codeAgain: false
    property bool certOpen: false
    property bool optionsOpen: false
    /// 1 scan, 2 on the device, 3 approve here.
    readonly property int step: IiWebService.requests.length > 0 ? 3
        : IiWebService.deviceStep !== "" && !section.codeAgain ? 2 : 1
    /// The first time, the code opens the guide that installs this PC's certificate.
    readonly property string scanUrl: IiWebService.pairing === null ? ""
        : section.local && IiWebService.setupUrls.length > 0 ? IiWebService.setupUrls[0] : IiWebService.origin
    readonly property var pairs: IiWebService.fingerprint.toUpperCase().match(/../g) ?? []
    readonly property string firewallCmd: firewallCheck.zone !== ""
        ? `sudo firewall-cmd --permanent --zone=${firewallCheck.zone} --add-port=${IiWebService.port}/tcp --add-port=${IiWebService.setupPort}/tcp --add-service=mdns && sudo firewall-cmd --reload`
        : `sudo ufw allow ${IiWebService.port}/tcp && sudo ufw allow ${IiWebService.setupPort}/tcp && sudo ufw allow 5353/udp`

    symbol: "devices"
    title: Translation.tr("iPhone, iPad and other devices")
    description: Translation.tr("ii tools as a web app: it opens in the browser, with nothing to install from a store.")

    /// The only button of a first pairing: turns on what is off, then opens the window.
    function connectDevice(): void {
        if (!Config.ready)
            return;
        if (KdeConnectService.activePhoneService !== "iiTools")
            KdeConnectService.selectPhoneService("iiTools");
        if (section.needsName) {
            const name = IiWebService.slug(firstName.text);
            if (name === "")
                return;
            Config.options.iiTools.web.name = name;
        }
        Config.options.iiTools.web.enable = true;
        section.codeAgain = false;
        section.certOpen = false;
        section.waiting = true;
        IiWebService.startPairing();
    }

    function saveName(text): void {
        const name = IiWebService.slug(text);
        if (name !== "" && Config.ready)
            Config.options.iiTools.web.name = name;
    }

    Connections {
        target: IiWebService
        function onDeviceStepChanged() { section.codeAgain = false; }
        function onProblemChanged() {
            if (IiWebService.problem === "nameTaken")
                section.optionsOpen = true;
        }
    }
    /// Not `pairing` itself: that is a new object with every status the shell writes.
    readonly property double expires: IiWebService.pairing?.expires ?? 0
    onExpiresChanged: {
        section.waiting = false;
        section.codeAgain = false;
        section.certOpen = false;
    }
    Timer {
        interval: 10000
        running: section.waiting
        onTriggered: section.waiting = false
    }
    Timer {
        running: section.visible && IiWebService.pairing !== null
        interval: 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: section.secondsLeft = Math.max(0, Math.round(((IiWebService.pairing?.expires ?? 0) - Date.now()) / 1000))
    }

    // A firewall that drops these looks like a wrong address on the iPhone. Checked when
    // pairing starts, never in the background.
    Process {
        id: firewallCheck
        property string verdict: ""
        readonly property string zone: verdict.startsWith("firewalld ") ? verdict.slice(10) : ""
        running: section.pairingView && section.local
        command: ["sh", "-c", `
if systemctl is-active -q firewalld; then
  firewall-cmd --state >/dev/null 2>&1 || { echo unknown; exit; }
  for z in $(firewall-cmd --get-active-zones 2>/dev/null | grep -v '^ ' | sed 's/ (.*//'); do
    [ "$z" = trusted ] && continue
    for p in ${IiWebService.port}/tcp ${IiWebService.setupPort}/tcp; do
      firewall-cmd --zone="$z" --query-port=$p >/dev/null 2>&1 || { echo "firewalld $z"; exit; }
    done
    firewall-cmd --zone="$z" --query-port=5353/udp >/dev/null 2>&1 || firewall-cmd --zone="$z" --query-service=mdns >/dev/null 2>&1 || { echo "firewalld $z"; exit; }
  done
  echo ok
elif systemctl is-active -q ufw; then
  echo ufw
else
  echo ok
fi`]
        stdout: StdioCollector {
            onStreamFinished: firewallCheck.verdict = text.trim()
        }
    }

    AppSettingRow {
        Layout.fillWidth: true
        visible: section.pairingView && section.local && (firewallCheck.verdict === "ufw" || firewallCheck.zone !== "")
        symbol: "shield"
        title: firewallCheck.verdict === "ufw"
            ? Translation.tr("ufw may block the device")
            : Translation.tr("The firewall blocks the device")
        description: Translation.tr("These ports must be open on your home network. Tap to copy the command:") + "\n" + section.firewallCmd
        clickable: true
        onClicked: {
            Quickshell.clipboardText = section.firewallCmd;
            firewallCheck.running = true;
        }
    }

    // ── Tailscale / helper problem banner ───────────────────────────────
    Rectangle {
        id: problemCard
        Layout.fillWidth: true
        visible: section.webOn && section.hasProblem
        implicitHeight: problemCol.implicitHeight + 32
        radius: Appearance.rounding.verylarge
        color: Appearance.colors.colErrorContainer

        readonly property string problemTitle: {
            switch (IiWebService.problem) {
            case "noTailscale": return Translation.tr("Tailscale is not installed");
            case "stopped": return Translation.tr("Tailscale is stopped");
            case "needsLogin": return Translation.tr("Sign in to Tailscale");
            case "operator": return Translation.tr("Tailscale needs an operator");
            case "https": return Translation.tr("HTTPS certificates are off in Tailscale");
            case "portsTaken": return Translation.tr("Tailscale Serve ports are busy");
            case "funnel": return Translation.tr("Tailscale Funnel is enabled");
            case "nameTaken": return Translation.tr("Another device already uses this name");
            case "nameOff": return Translation.tr("This PC can't announce its name");
            case "certBroken": return Translation.tr("The certificate can't be read");
            case "portBusy": return Translation.tr("Another program uses the web app's port");
            case "setupPort": return Translation.tr("The certificate guide could not open");
            default: return Translation.tr("Web access error");
            }
        }

        readonly property string problemDescription: {
            switch (IiWebService.problem) {
            case "noTailscale":
                return Translation.tr("Install Tailscale on this PC and sign in to your tailnet to use the web app.");
            case "stopped":
                return Translation.tr("Start Tailscale so this PC is reachable on your tailnet.");
            case "needsLogin":
                return Translation.tr("Authenticate this PC with your Tailscale account first.");
            case "operator":
                return Translation.tr("Allow your user to configure Tailscale Serve without root. Run once in a terminal:");
            case "https":
                return Translation.tr("Enable HTTPS Certificates in your Tailscale DNS settings so Safari trusts this PC. Enabling this publishes your Tailscale host name in public certificate transparency logs.");
            case "portsTaken":
                return Translation.tr("Ports 443, 8443 and 10443 are already used in Tailscale Serve. Free one of them to host the web app.");
            case "funnel":
                return Translation.tr("This address is public through Tailscale Funnel. Turn Funnel off before using the web app:");
            case "nameTaken":
                return Translation.tr("%1 answers for %2.local on this network. Choose another one in More options.").arg(IiWebService.nameTakenBy).arg(IiWebService.name);
            case "nameOff":
                return Translation.tr("Connect this PC to your home network and try again.");
            case "certBroken":
                return Translation.tr("Its files in the ii link folder are damaged. A new one works right away, but every device has to install it again.");
            case "setupPort":
                return Translation.tr("Devices that already have the certificate can still pair.") + "\n" + IiWebService.lastError;
            default:
                return IiWebService.lastError;
            }
        }

        readonly property string problemCmd: {
            if (IiWebService.problem === "operator")
                return section.operatorCmd;
            if (IiWebService.problem === "funnel")
                return section.funnelCmd;
            return "";
        }

        readonly property string openUrl: {
            if (IiWebService.fixUrl !== "")
                return IiWebService.fixUrl;
            if (IiWebService.problem === "https")
                return "https://login.tailscale.com/admin/dns";
            return "";
        }

        ColumnLayout {
            id: problemCol
            anchors.fill: parent
            anchors.margins: 16
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                MaterialSymbol {
                    text: "error"
                    iconSize: 22
                    color: Appearance.colors.colOnErrorContainer
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: problemCard.problemTitle
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.variableAxes: Appearance.font.variableAxes.title
                        color: Appearance.colors.colOnErrorContainer
                    }

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: ColorUtils.applyAlpha(Appearance.colors.colOnErrorContainer, 0.88)
                        text: problemCard.problemDescription
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                visible: problemCard.problemCmd !== ""
                implicitHeight: opCmdText.implicitHeight + 16
                radius: Appearance.rounding.normal
                color: ColorUtils.applyAlpha(Appearance.colors.colOnErrorContainer, 0.1)

                StyledText {
                    id: opCmdText
                    anchors.fill: parent
                    anchors.margins: 8
                    wrapMode: Text.WrapAnywhere
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnErrorContainer
                    text: problemCard.problemCmd
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: 8

                RippleButtonWithIcon {
                    visible: problemCard.problemCmd !== ""
                    materialIcon: "content_copy"
                    mainText: Translation.tr("Copy command")
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colError
                    colText: Appearance.colors.colOnError
                    onClicked: Quickshell.clipboardText = problemCard.problemCmd
                }

                RippleButtonWithIcon {
                    visible: problemCard.openUrl !== ""
                    materialIcon: "open_in_new"
                    mainText: Translation.tr("Open")
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colError
                    colText: Appearance.colors.colOnError
                    onClicked: Qt.openUrlExternally(problemCard.openUrl)
                }

                RippleButtonWithIcon {
                    visible: IiWebService.problem === "stopped"
                    materialIcon: "power_settings_new"
                    mainText: Translation.tr("Start Tailscale")
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colError
                    colText: Appearance.colors.colOnError
                    onClicked: IiWebService.startTailscale()
                }

                RippleButtonWithIcon {
                    visible: IiWebService.problem === "certBroken"
                    materialIcon: "add_moderator"
                    mainText: Translation.tr("Create a new certificate")
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colError
                    colText: Appearance.colors.colOnError
                    onClicked: IiWebService.resetCertificate()
                }

                RippleButtonWithIcon {
                    materialIcon: "refresh"
                    mainText: Translation.tr("Retry")
                    buttonRadius: Appearance.rounding.full
                    colBackground: ColorUtils.applyAlpha(Appearance.colors.colOnErrorContainer, 0.14)
                    colBackgroundHover: ColorUtils.applyAlpha(Appearance.colors.colOnErrorContainer, 0.22)
                    colText: Appearance.colors.colOnErrorContainer
                    onClicked: IiWebService.retry()
                }
            }
        }
    }

    // ── The card: connect a device, or the steps to do it ───────────────
    Item {
        id: webBanner
        Layout.fillWidth: true
        implicitHeight: bannerCol.implicitHeight + 48
        readonly property color colOn: Appearance.colors.colOnSecondaryContainer

        Rectangle {
            id: webMask
            width: webSurface.width
            height: webSurface.height
            radius: Appearance.rounding.verylarge
            visible: false
            layer.enabled: true
        }

        Item {
            id: webSurface
            anchors.fill: parent
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: webMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }

            Rectangle {
                anchors.fill: parent
                color: Appearance.colors.colSecondaryContainer
            }

            MaterialShape {
                visible: !section.pairingView
                implicitSize: 260
                x: webBanner.width - implicitSize * 0.55
                y: -implicitSize * 0.4
                shape: section.online
                    ? MaterialShape.Shape.Sunny
                    : (section.peerCount > 0 ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Clover4Leaf)
                color: Appearance.colors.colPrimary
                opacity: 0.12
            }
        }

        ColumnLayout {
            id: bannerCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 24
            spacing: 18

            // ── Nothing going on ────────────────────────────────────────
            GridLayout {
                Layout.fillWidth: true
                visible: !section.pairingView
                columns: section.wide ? 3 : 2
                columnSpacing: 18
                rowSpacing: 16

                MaterialShapeWrappedMaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    shape: section.online
                        ? MaterialShape.Shape.Cookie7Sided
                        : (section.peerCount > 0 ? MaterialShape.Shape.Pentagon : MaterialShape.Shape.Gem)
                    implicitSize: 68
                    padding: 12
                    iconSize: 30
                    text: "devices"
                    fill: 1
                    color: Appearance.colors.colPrimary
                    colSymbol: Appearance.colors.colOnPrimary
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("WEB APP")
                        font.pixelSize: Appearance.font.pixelSize.smaller - 1
                        font.variableAxes: ({ "wght": 800, "wdth": 115, "ROND": 0 })
                        font.letterSpacing: 1.5
                        color: webBanner.colOn
                    }

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: {
                            if (section.online && IiWebService.connectedList.length > 0) {
                                const c = IiWebService.connectedList[0];
                                return Translation.tr("%1 is here").arg(c.name || c.model || Translation.tr("Web device"));
                            }
                            if (section.peerCount === 1)
                                return Translation.tr("1 device paired");
                            if (section.peerCount > 1)
                                return Translation.tr("%1 devices paired").arg(section.peerCount);
                            return Translation.tr("Use ii tools without an app");
                        }
                        font.pixelSize: 26
                        font.variableAxes: ({ "wght": 800, "wdth": 110, "ROND": 20 })
                        color: webBanner.colOn
                    }

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        lineHeight: 1.2
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: ColorUtils.applyAlpha(webBanner.colOn, 0.78)
                        text: {
                            if (section.peerCount === 0)
                                return Translation.tr("On an iPhone, an iPad or any device with a recent browser.");
                            if (!section.webOn)
                                return Translation.tr("Web access is off: paired devices can't reach this PC.");
                            if (section.online)
                                return Translation.tr("Connected through the web app.");
                            return Translation.tr("To reconnect, open ii tools on the device. There is nothing to do here.");
                        }
                    }
                }

                RippleButtonWithIcon {
                    id: connectButton
                    readonly property bool turnsOn: section.peerCount > 0 && !section.webOn && !section.needsName
                    Layout.columnSpan: section.wide ? 1 : 2
                    Layout.fillWidth: !section.wide
                    Layout.alignment: Qt.AlignVCenter
                    visible: !section.needsName
                    implicitHeight: 56
                    horizontalPadding: 26
                    centerContent: true
                    materialIcon: connectButton.turnsOn ? "power_settings_new" : "add"
                    iconPixelSize: 22
                    textPixelSize: Appearance.font.pixelSize.normal
                    mainText: connectButton.turnsOn ? Translation.tr("Turn on")
                        : section.peerCount > 0 ? Translation.tr("Connect another") : Translation.tr("Connect a device")
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colPrimary
                    colBackgroundHover: Appearance.colors.colPrimaryHover
                    colText: Appearance.colors.colOnPrimary
                    onClicked: {
                        if (!connectButton.turnsOn)
                            section.connectDevice();
                        else if (Config.ready)
                            Config.options.iiTools.web.enable = true;
                    }
                }
            }

            // The first time only: the name is the address the device keeps.
            GridLayout {
                Layout.fillWidth: true
                visible: !section.pairingView && section.needsName
                columns: section.wide ? 2 : 1
                columnSpacing: 12
                rowSpacing: 8

                MaterialTextField {
                    id: firstName
                    Layout.fillWidth: true
                    maximumLength: 48
                    placeholderText: Translation.tr("Name of this PC")
                    text: IiWebService.slug(`${Quickshell.env("USER") ?? ""}-pc`)
                    onAccepted: section.connectDevice()
                }

                RippleButtonWithIcon {
                    Layout.fillWidth: !section.wide
                    enabled: IiWebService.slug(firstName.text) !== ""
                    opacity: enabled ? 1 : 0.5
                    implicitHeight: 56
                    horizontalPadding: 26
                    centerContent: true
                    materialIcon: "add"
                    iconPixelSize: 22
                    textPixelSize: Appearance.font.pixelSize.normal
                    mainText: Translation.tr("Connect a device")
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colPrimary
                    colBackgroundHover: Appearance.colors.colPrimaryHover
                    colText: Appearance.colors.colOnPrimary
                    onClicked: section.connectDevice()
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.columnSpan: section.wide ? 2 : 1
                    wrapMode: Text.WordWrap
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: ColorUtils.applyAlpha(webBanner.colOn, 0.78)
                    text: IiWebService.slug(firstName.text) === ""
                        ? Translation.tr("Use letters and numbers.")
                        : Translation.tr("Devices will find it at %1.local. Changing it later means pairing again.").arg(IiWebService.slug(firstName.text))
                }
            }

            // ── Connecting a device ─────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                visible: section.pairingView
                spacing: 12

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: Translation.tr("Connect a device")
                    font.pixelSize: 26
                    font.variableAxes: ({ "wght": 800, "wdth": 110, "ROND": 20 })
                    color: webBanner.colOn
                }

                StyledText {
                    visible: IiWebService.pairing !== null
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.family: Appearance.font.family.monospace
                    color: ColorUtils.applyAlpha(webBanner.colOn, 0.78)
                    text: `${Math.floor(section.secondsLeft / 60)}:${String(section.secondsLeft % 60).padStart(2, "0")}`
                }

                RippleButtonWithIcon {
                    materialIcon: "close"
                    mainText: Translation.tr("Cancel")
                    buttonRadius: Appearance.rounding.full
                    colBackground: ColorUtils.applyAlpha(webBanner.colOn, 0.1)
                    colBackgroundHover: ColorUtils.applyAlpha(webBanner.colOn, 0.18)
                    colText: webBanner.colOn
                    onClicked: {
                        section.waiting = false;
                        IiWebService.cancelPairing();
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: section.pairingView
                spacing: 6

                PairStep {
                    number: 1
                    title: Translation.tr("Scan the code with the device's camera")

                    GridLayout {
                        Layout.fillWidth: true
                        columns: section.wide ? 2 : 1
                        columnSpacing: 20
                        rowSpacing: 14

                        StyledQrCode {
                            Layout.alignment: section.wide ? Qt.AlignTop : Qt.AlignHCenter
                            text: section.scanUrl
                            busy: section.scanUrl === ""
                            implicitSize: 196
                            radius: Appearance.rounding.large
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 12

                            StepText {
                                text: section.hasProblem && IiWebService.pairing === null
                                    ? Translation.tr("Fix the problem above to go on.")
                                    : section.local
                                        ? Translation.tr("It has to be on the same Wi-Fi as this PC. The page that opens shows what to do next.")
                                        : Translation.tr("It needs the Tailscale app, signed in to the same network as this PC.")
                            }

                            StepText {
                                visible: section.scanUrl !== ""
                                faded: true
                                text: Translation.tr("No camera? Open this address in its browser:") + "\n" + section.scanUrl
                            }

                            StepButton {
                                visible: section.scanUrl !== ""
                                materialIcon: "content_copy"
                                mainText: Translation.tr("Copy address")
                                onClicked: Quickshell.clipboardText = section.scanUrl
                            }
                        }
                    }
                }

                PairStep {
                    number: 2
                    title: Translation.tr("Follow the page on the device")

                    StepText {
                        text: {
                            switch (IiWebService.deviceStep) {
                            case "profile":
                                return Translation.tr("Certificate downloaded. Install it and turn on trust in the device's settings, as the page shows, then test the connection there.");
                            case "trusted":
                                return Translation.tr("The connection works. Add ii tools to the Home Screen, open it from the new icon and tap Pair.");
                            default:
                                return Translation.tr("It installs this PC's certificate, so the browser trusts the connection. This is only needed once per device.");
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: section.certOpen && certButton.visible
                        spacing: 4

                        StepText {
                            faded: true
                            text: Translation.tr("An iPhone calls it Not Signed, since this PC made it. In More Details, open the certificate: its SHA-256 must start and end like this.")
                        }
                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Appearance.font.pixelSize.large
                            font.weight: Font.Bold
                            color: Appearance.colors.colOnLayer1
                            text: section.pairs.length > 8 ? `${section.pairs.slice(0, 4).join(" ")} … ${section.pairs.slice(-4).join(" ")}` : ""
                        }
                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                            text: section.pairs.join(" ")
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 8

                        StepButton {
                            id: certButton
                            visible: section.local && IiWebService.deviceStep !== "trusted" && section.pairs.length > 8
                            materialIcon: "verified_user"
                            mainText: section.certOpen ? Translation.tr("Hide") : Translation.tr("Check the certificate")
                            onClicked: section.certOpen = !section.certOpen
                        }
                        StepButton {
                            materialIcon: "qr_code_2"
                            mainText: Translation.tr("Show the code again")
                            onClicked: section.codeAgain = true
                        }
                    }
                }

                PairStep {
                    number: 3
                    title: Translation.tr("Approve it here")

                    Repeater {
                        model: IiWebService.requests

                        delegate: GridLayout {
                            id: req
                            required property var modelData
                            Layout.fillWidth: true
                            columns: section.wide ? 2 : 1
                            columnSpacing: 16
                            rowSpacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                StepText {
                                    text: Translation.tr("Does %1 show this same code?").arg(req.modelData.name || req.modelData.model || Translation.tr("Web device"))
                                }
                                StyledText {
                                    text: req.modelData.code
                                    font.pixelSize: Appearance.font.pixelSize.huge * 1.7
                                    font.family: Appearance.font.family.monospace
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colOnLayer1
                                }
                            }

                            RowLayout {
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 8

                                RippleButtonWithIcon {
                                    implicitHeight: 48
                                    horizontalPadding: 22
                                    materialIcon: "check"
                                    mainText: Translation.tr("Yes, connect")
                                    buttonRadius: Appearance.rounding.full
                                    colBackground: Appearance.colors.colPrimary
                                    colBackgroundHover: Appearance.colors.colPrimaryHover
                                    colText: Appearance.colors.colOnPrimary
                                    onClicked: IiWebService.approve(req.modelData.req)
                                }
                                StepButton {
                                    implicitHeight: 48
                                    materialIcon: "close"
                                    mainText: Translation.tr("No")
                                    onClicked: IiWebService.refuse(req.modelData.req)
                                }
                            }
                        }
                    }
                }
            }

            // ── Paired devices, there with web access off too, to be revoked ──
            ColumnLayout {
                Layout.fillWidth: true
                visible: section.peerCount > 0 && !section.pairingView
                spacing: 6

                Repeater {
                    model: IiWebService.peers

                    delegate: WebDeviceRow {
                        required property var modelData
                        Layout.fillWidth: true
                        device: modelData
                    }
                }
            }
        }
    }

    // ── More options ────────────────────────────────────────────────────
    AppSettingRow {
        Layout.fillWidth: true
        symbol: "tune"
        title: Translation.tr("More options")
        description: Translation.tr("Use away from home, change the name, unlock from the device")
        clickable: true
        onClicked: section.optionsOpen = !section.optionsOpen
        control: MaterialSymbol {
            text: section.optionsOpen ? "expand_less" : "expand_more"
            iconSize: 22
            color: Appearance.colors.colSubtext
        }
    }

    AppToggleRow {
        Layout.fillWidth: true
        visible: section.optionsOpen
        symbol: "language"
        title: Translation.tr("Web access")
        description: Translation.tr("Lets paired devices reach this PC. Off, nothing listens for them.")
        checked: section.webOn
        onToggled: value => {
            if (Config.ready)
                Config.options.iiTools.web.enable = value;
        }
    }

    AppSettingRow {
        Layout.fillWidth: true
        visible: section.optionsOpen
        symbol: section.local ? "home" : "vpn_lock"
        title: Translation.tr("Where it works")
        description: section.local
            ? Translation.tr("On the same network as this PC, with a certificate this PC makes.")
            : Translation.tr("Anywhere, with Tailscale on both. Its HTTPS certificates make this PC's Tailscale name public.")
        below: ConfigSelectionArray {
            currentValue: section.local ? "local" : "tailscale"
            options: [
                { displayName: Translation.tr("Home network"), value: "local", icon: "home" },
                { displayName: Translation.tr("Tailscale"), value: "tailscale", icon: "vpn_lock" }
            ]
            onSelected: value => {
                if (Config.ready)
                    Config.options.iiTools.web.mode = value;
            }
        }
    }

    AppSettingRow {
        Layout.fillWidth: true
        visible: section.optionsOpen && section.local && !section.needsName
        symbol: "badge"
        title: Translation.tr("Name of this PC")
        description: {
            const typed = IiWebService.slug(nameField.text);
            return typed !== IiWebService.name && section.peerCount > 0
                ? Translation.tr("With another name, every paired device has to install the certificate and pair again.")
                : `https://${typed || IiWebService.name}.local:${IiWebService.port}`;
        }
        below: RowLayout {
            width: parent?.width ?? 0
            spacing: 8

            MaterialTextField {
                id: nameField
                Layout.fillWidth: true
                maximumLength: 48
                placeholderText: Translation.tr("Name of this PC")
                text: IiWebService.name
                onAccepted: section.saveName(text)
            }

            RippleButtonWithIcon {
                enabled: IiWebService.slug(nameField.text) !== "" && IiWebService.slug(nameField.text) !== IiWebService.name
                opacity: enabled ? 1 : 0.5
                materialIcon: "check"
                mainText: Translation.tr("Save")
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Appearance.colors.colPrimaryHover
                colText: Appearance.colors.colOnPrimary
                onClicked: section.saveName(nameField.text)
            }
        }
    }

    AppToggleRow {
        Layout.fillWidth: true
        visible: section.optionsOpen
        symbol: "lock_open"
        title: Translation.tr("Unlock from the web app")
        description: Translation.tr("Lets a paired device unlock this PC by typing its password.")
        checked: section.unlockOn
        onToggled: value => {
            if (Config.ready)
                Config.options.iiTools.web.unlock = value;
        }
    }

    // ── Parts ───────────────────────────────────────────────────────────
    /// One step: only the current one is open, so there is one thing to read.
    component PairStep: Rectangle {
        id: pairStep
        property int number: 1
        property string title: ""
        readonly property bool current: section.step === pairStep.number
        readonly property bool done: section.step > pairStep.number
        default property alias content: stepBody.data

        Layout.fillWidth: true
        implicitHeight: stepCol.implicitHeight + (pairStep.current ? 36 : 24)
        radius: Appearance.rounding.large
        color: pairStep.current ? Appearance.colors.colLayer1 : ColorUtils.applyAlpha(webBanner.colOn, 0.06)

        ColumnLayout {
            id: stepCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            spacing: 16

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    implicitWidth: 30
                    implicitHeight: 30
                    radius: 15
                    color: pairStep.current || pairStep.done
                        ? Appearance.colors.colPrimary : ColorUtils.applyAlpha(webBanner.colOn, 0.12)

                    StyledText {
                        anchors.centerIn: parent
                        visible: !pairStep.done
                        text: pairStep.number
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Bold
                        color: pairStep.current ? Appearance.colors.colOnPrimary : webBanner.colOn
                    }
                    MaterialSymbol {
                        anchors.centerIn: parent
                        visible: pairStep.done
                        text: "check"
                        iconSize: 18
                        color: Appearance.colors.colOnPrimary
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: pairStep.title
                    font.pixelSize: pairStep.current ? Appearance.font.pixelSize.larger : Appearance.font.pixelSize.normal
                    font.variableAxes: Appearance.font.variableAxes.title
                    color: pairStep.current ? Appearance.colors.colOnLayer1 : ColorUtils.applyAlpha(webBanner.colOn, 0.78)
                }
            }

            ColumnLayout {
                id: stepBody
                Layout.fillWidth: true
                visible: pairStep.current
                spacing: 14
            }
        }
    }

    component StepText: StyledText {
        property bool faded: false
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        lineHeight: 1.2
        font.pixelSize: faded ? Appearance.font.pixelSize.small : Appearance.font.pixelSize.normal
        color: faded ? Appearance.colors.colSubtext : Appearance.colors.colOnLayer1
    }

    component StepButton: RippleButtonWithIcon {
        buttonRadius: Appearance.rounding.full
        colBackground: Appearance.colors.colLayer2
        colBackgroundHover: Appearance.colors.colLayer2Hover
        colText: Appearance.colors.colOnLayer2
    }

    component WebDeviceRow: Rectangle {
        id: row
        property var device
        readonly property var conn: IiWebService.connections[row.device?.id ?? ""] ?? null
        readonly property bool isOnline: row.conn !== null
        readonly property string kind: `${row.device?.model ?? ""} ${row.device?.name ?? ""}`
        readonly property string symbol: /ipad|tablet/i.test(row.kind) ? "tablet_mac"
            : /iphone/i.test(row.kind) ? "phone_iphone"
            : /android/i.test(row.kind) ? "phone_android" : "computer"

        implicitHeight: rowLayout.implicitHeight + 28
        radius: Appearance.rounding.large
        color: Appearance.colors.colLayer1

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            visible: row.isOnline
            color: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.08)
        }

        RowLayout {
            id: rowLayout
            anchors.fill: parent
            anchors.margins: 14
            spacing: 14

            MaterialShapeWrappedMaterialSymbol {
                shape: row.isOnline ? MaterialShape.Shape.Cookie7Sided : MaterialShape.Shape.Circle
                implicitSize: 44
                padding: 7
                iconSize: 20
                text: row.symbol
                fill: row.isOnline ? 1 : 0
                color: row.isOnline ? Appearance.colors.colPrimary : Appearance.colors.colLayer2
                colSymbol: row.isOnline ? Appearance.colors.colOnPrimary : Appearance.colors.colSubtext
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: row.device?.name || row.device?.model || Translation.tr("Web device")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.variableAxes: Appearance.font.variableAxes.title
                    color: Appearance.colors.colOnLayer1
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    text: row.isOnline
                        ? Translation.tr("Connected")
                        : Translation.tr("Last seen %1").arg(row.device?.lastSeen ? new Date(row.device.lastSeen).toLocaleString(Qt.locale(), Locale.ShortFormat) : "—")
                }
            }

            RippleButtonWithIcon {
                materialIcon: "link_off"
                mainText: Translation.tr("Revoke")
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colText: Appearance.colors.colOnLayer2
                onClicked: IiWebService.revoke(row.device.id)
            }
        }
    }
}
