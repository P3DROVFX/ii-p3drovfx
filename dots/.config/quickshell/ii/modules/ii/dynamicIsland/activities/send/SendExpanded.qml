pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.core
import qs.modules.ii.dynamicIsland.activities.parts
import "../../../dock/utilities/UtilityFiles.js" as UtilityFiles

/**
 * Files on their way out: who gets them, which ones, and the button. Then how far they are
 * and how it ended, in the same place. The way they go (the phone, LocalSend) changes what
 * there is to pick, not the card. A transfer asking to come in is asked about here as well.
 *
 * It reads one state, LocalSendSource.phase, and keeps the last one through the fold.
 */
Item {
    id: root
    anchors.fill: parent

    readonly property var source: IslandPolicy.sourceFor(root.parent, "localSend")

    // ── Held through the fold, when the files are already gone ───────────────
    property string phase: ""
    property string route: ""
    property var paths: []
    readonly property string livePhase: root.source?.phase ?? ""
    readonly property var livePaths: root.source?.paths ?? []
    onLivePhaseChanged: root.settle()
    onLivePathsChanged: root.settle()
    Component.onCompleted: root.settle()
    function settle() {
        if (root.livePhase === "")
            return;
        root.phase = root.livePhase;
        root.route = root.source.route || root.route;
        if (root.phase === "ready")
            root.paths = root.livePaths;
    }
    onPhaseChanged: {
        portrait.nudge();
        if (root.phase === "sent")
            rim.flash();
    }

    readonly property bool ready: root.phase === "ready"
    readonly property bool sending: root.phase === "sending"
    readonly property bool failed: root.phase === "failed"
    readonly property bool over: root.phase === "sent" || root.phase === "handed"
    readonly property bool incoming: root.phase === "incoming"

    readonly property bool byPhone: root.route === "phone"
    readonly property var phone: SendModes.phone
    readonly property var peers: root.byPhone ? [] : LocalSend.discoveredDevices
    readonly property var peer: root.source?.peer ?? null
    /** Somebody is there to take them. */
    readonly property bool reachable: root.byPhone ? root.phone !== null : root.peer !== null
    readonly property bool scanning: !root.byPhone && LocalSend.scanning
    /** Only ii link reports how far it is; the others are just at it. */
    readonly property bool measured: root.sending && (root.source?.progress ?? -1) >= 0
    /** Kept while it folds, like the rest. */
    property var transfer: LocalSend.currentTransfer
    Connections {
        target: LocalSend
        function onCurrentTransferChanged() {
            if (LocalSend.currentTransfer)
                root.transfer = LocalSend.currentTransfer;
        }
    }
    readonly property var incomingFiles: Array.from(root.transfer?.files ?? [])

    function filesLabel(names) {
        return names.length === 1 ? names[0] : Translation.tr("%1 files").arg(names.length);
    }

    // ── Words ────────────────────────────────────────────────────────────────
    readonly property string caption: {
        if (root.incoming)
            return root.transfer?.sender ?? Translation.tr("Unknown Device");
        if (root.measured)
            return Translation.tr("Sending to %1").arg(root.source.destination);
        if (root.sending || root.over || root.failed)
            return root.source?.destination || root.source?.nameOf(root.route) || "";
        const charge = root.byPhone ? root.phone?.charge ?? -1 : -1;
        return (root.source?.nameOf(root.route) ?? "") + (charge >= 0 ? " · " + charge + "%" : "");
    }
    readonly property string headline: {
        if (root.incoming)
            return root.filesLabel(root.incomingFiles.map(file => String(file.name)));
        if (root.sending)
            return Translation.tr("Sending…");
        if (root.phase === "handed")
            return Translation.tr("On its way");
        if (root.over)
            return root.source?.count === 1 ? Translation.tr("File sent!") : Translation.tr("%1 files sent!").arg(root.source?.count ?? 0);
        if (root.failed)
            return Translation.tr("Not sent");
        if (root.byPhone)
            return root.phone?.name ?? KdeConnectService.activeDevice?.name ?? Translation.tr("Phone");
        return root.peer ? root.peer.name : root.scanning ? Translation.tr("Looking for devices…") : Translation.tr("No devices found");
    }
    readonly property string note: {
        if (root.incoming) {
            const size = root.incomingFiles.reduce((sum, file) => sum + (file.size || 0), 0);
            return size > 0 ? LocalSend.formatFileSize(size) : "";
        }
        if (root.failed)
            return root.byPhone ? (root.phone ? "" : Translation.tr("Phone offline"))
                : /not found|offline/i.test(root.source?.trouble ?? "") ? Translation.tr("The device did not answer") : "";
        if (root.ready && root.byPhone && !root.phone)
            return Translation.tr("Phone offline");
        return "";
    }

    // ── Geometry: declared, so the box answers to the content and not to the card ──
    readonly property real margin: 22
    readonly property real gap: 16
    readonly property real preferredExpandedWidth: 400
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property real rowHeight: 32
    /** Three files and a bit of the fourth, to say that there are more. */
    readonly property real listHeight: Math.min(root.paths.length, 3.5) * root.rowHeight
    readonly property bool picks: root.ready && root.peers.length > 1
    readonly property real peersY: root.margin + portrait.size + root.gap
    readonly property real listY: root.peersY + (root.picks ? 36 + 12 : 0)
    readonly property real buttonsY: root.ready ? root.listY + root.listHeight + root.gap : root.peersY
    implicitHeight: (root.over ? root.margin + portrait.size : root.buttonsY + 52) + root.margin

    LiveRim {
        id: rim
        visible: opacity > 0
        opacity: root.measured || root.phase === "sent" ? 1 : 0
        width: root.width
        height: root.height
        radius: Math.min(Appearance.rounding.large, root.height / 2)
        progress: root.phase === "sent" ? 1 : Math.max(0, root.source?.progress ?? 0)
        rimColor: root.phase === "sent" ? Appearance.m3colors.m3success : Appearance.colors.colPrimary
        glow: root.measured ? 1 : 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(rim)
        }
    }

    // ── Who, and how it goes ─────────────────────────────────────────────────
    DevicePortrait {
        id: portrait
        x: root.margin
        y: root.margin
        size: 88
        source: root.byPhone && (root.ready || root.sending)
            ? BluetoothDeviceImages.sourceForPhone(KdeConnectService.activeDeviceDisplayName) : ""
        connected: root.incoming || root.over || root.failed || root.sending || root.reachable
        symbol: root.phase === "sent" ? "check" : root.phase === "handed" ? "send" : root.failed ? "priority_high"
            : root.incoming ? (root.incomingFiles.length === 1 ? UtilityFiles.symbolFor(root.incomingFiles[0].name) : "file_copy")
            : root.source?.symbolOf(root.route) ?? "share"
        shape: root.phase === "sent" ? MaterialShape.Shape.Circle : root.failed ? MaterialShape.Shape.Cookie4Sided
            : root.sending ? MaterialShape.Shape.Cookie7Sided : MaterialShape.Shape.Cookie9Sided
        fill: root.failed ? Appearance.colors.colErrorContainer : root.phase === "sent" ? Appearance.m3colors.m3successContainer
            : Appearance.colors.colSecondaryContainer
        ink: root.failed ? Appearance.colors.colOnErrorContainer : root.phase === "sent" ? Appearance.m3colors.m3onSuccessContainer
            : Appearance.colors.colOnSecondaryContainer
    }
    Column {
        anchors.verticalCenter: portrait.verticalCenter
        x: portrait.x + portrait.size + 18
        width: root.margin + root.inner - x
        spacing: root.measured ? -2 : 0
        CardTitle {
            width: parent.width
            text: root.caption
        }
        BatteryNumber {
            visible: root.measured
            level: Math.round(100 * Math.max(0, root.source?.progress ?? 0))
            warns: false
            size: 40
        }
        StyledText {
            id: headline
            visible: !root.measured
            width: parent.width
            text: root.headline
            textFormat: Text.PlainText
            elide: root.incoming ? Text.ElideMiddle : Text.ElideRight
            // A name keeps to one line; what the shell says of itself is read whole.
            readonly property bool says: root.ready && !root.byPhone && !root.reachable
            wrapMode: headline.says ? Text.WordWrap : Text.NoWrap
            maximumLineCount: headline.says ? 2 : 1
            fontSizeMode: headline.says ? Text.FixedSize : Text.HorizontalFit
            minimumPixelSize: 20
            font.family: Appearance.font.family.title
            font.pixelSize: headline.says ? 22 : 28
            font.variableAxes: ({ "wght": 740, "wdth": 104, "ROND": 100 })
            color: Appearance.colors.colOnLayer0
        }
        StyledText {
            visible: text !== ""
            width: parent.width
            text: root.note
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.normal
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 560 })
            color: Appearance.colors.colSubtext
        }
    }

    // ── Which of the devices around ──────────────────────────────────────────
    Flickable {
        id: peerRow
        visible: root.picks
        x: root.margin
        y: root.peersY
        width: root.inner
        height: 36
        clip: true
        contentWidth: chips.width
        boundsBehavior: Flickable.StopAtBounds
        TouchpadScrollHandler {
            flickable: peerRow
            orientation: Qt.Horizontal
        }
        Row {
            id: chips
            spacing: 6
            Repeater {
                model: root.picks ? root.peers : []
                delegate: TrayChip {
                    required property var modelData
                    toggled: root.peer?.ip === modelData.ip
                    symbol: "devices"
                    label: modelData.name.length > 20 ? modelData.name.slice(0, 19) + "…" : modelData.name
                    onClicked: root.source.pickedIp = modelData.ip
                }
            }
        }
    }

    // ── The files ────────────────────────────────────────────────────────────
    ListView {
        id: list
        visible: root.ready
        x: root.margin + 4
        y: root.listY
        width: root.inner - 4
        height: root.listHeight
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        model: root.paths
        TouchpadScrollHandler {
            flickable: list
        }
        delegate: Item {
            id: file
            required property string modelData
            required property int index
            readonly property bool hovered: fileHover.hovered
            width: list.width
            height: root.rowHeight
            HoverHandler {
                id: fileHover
            }
            StyledToolTip {
                text: fileName.text
                extraVisibleCondition: fileName.truncated
            }
            MaterialSymbol {
                id: glyph
                anchors.verticalCenter: parent.verticalCenter
                text: UtilityFiles.symbolFor(file.modelData)
                fill: 1
                iconSize: 20
                color: Appearance.colors.colPrimary
            }
            StyledText {
                id: fileName
                anchors.verticalCenter: parent.verticalCenter
                x: glyph.width + 12
                width: remove.x - x - 8
                text: UtilityFiles.baseName(file.modelData)
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                font.pixelSize: Appearance.font.pixelSize.normal
                font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 560 })
                color: Appearance.colors.colOnLayer0
            }
            RippleButton {
                id: remove
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                implicitWidth: 28
                implicitHeight: 28
                buttonRadius: Appearance.rounding.full
                colBackground: "transparent"
                opacity: file.hovered || remove.visualFocus ? 1 : 0.55
                Accessible.name: Translation.tr("Remove")
                onClicked: root.source.removeFile(file.index)
                contentItem: MaterialSymbol {
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: "close"
                    iconSize: 18
                    color: Appearance.colors.colSubtext
                }
            }
        }
    }

    // ── The buttons ──────────────────────────────────────────────────────────
    NeuralGroup {
        visible: !root.over
        x: root.margin
        y: root.buttonsY
        width: root.inner
        height: 52

        IconAction {
            id: away
            visible: root.ready || root.failed || root.sending && !root.measured
            materialIcon: "close"
            hint: root.sending ? Translation.tr("Cancel") : Translation.tr("Discard")
            onClicked: {
                if (root.sending)
                    root.source.cancel();
                else
                    root.source.discard();
            }
        }
        IconAction {
            id: rescan
            // With nobody there, looking again is the one thing to do: the big button's.
            visible: root.ready && !root.byPhone && (root.reachable || root.scanning)
            x: 60
            lightIndex: 1
            materialIcon: "refresh"
            iconMotion: NeuralButton.IconMotion.Turn
            busy: root.scanning
            hint: Translation.tr("Scan again")
            onClicked: LocalSend.startScanning()
        }
        NeuralButton {
            id: main
            readonly property bool looks: root.ready && !root.byPhone && !root.reachable && !root.scanning
            visible: !root.measured && !root.incoming
            x: rescan.visible ? 120 : 60
            width: root.inner - x
            height: 52
            minimumWidth: 0
            horizontalPadding: 10
            lightIndex: 2
            tone: NeuralButton.Tone.Primary
            busy: root.sending
            enabled: !busy && (looks || root.reachable && (root.byPhone || !LocalSend.sending))
            materialIcon: looks || root.failed ? "refresh" : "send"
            iconSize: 24
            mainText: root.sending ? Translation.tr("Sending…") : looks ? Translation.tr("Scan again")
                : root.failed ? Translation.tr("Try again")
                : root.paths.length === 1 ? Translation.tr("Send file") : Translation.tr("Send %1 files").arg(root.paths.length)
            textWidth: 112
            textSize: Appearance.font.pixelSize.large
            onClicked: {
                if (looks)
                    LocalSend.startScanning();
                else if (root.failed)
                    root.source.retry();
                else
                    root.source.send();
            }
        }

        // Measured, the way out is the only button, as on any other job's card.
        NeuralButton {
            visible: root.measured
            width: parent.width
            height: 52
            tone: NeuralButton.Tone.Danger
            materialIcon: "close"
            iconSize: 24
            mainText: Translation.tr("Cancel")
            textSize: Appearance.font.pixelSize.large
            onClicked: root.source.cancel()
        }

        NeuralButton {
            id: decline
            visible: root.incoming
            width: (parent.width - 8) / 2
            height: 52
            minimumWidth: 0
            tone: NeuralButton.Tone.Danger
            materialIcon: "close"
            iconSize: 24
            mainText: Translation.tr("Decline")
            textSize: Appearance.font.pixelSize.large
            onClicked: LocalSend.denyTransfer()
        }
        NeuralButton {
            visible: root.incoming
            x: decline.width + 8
            width: decline.width
            height: 52
            minimumWidth: 0
            horizontalPadding: 10
            lightIndex: 2
            tone: NeuralButton.Tone.Primary
            materialIcon: "download"
            iconSize: 24
            mainText: Translation.tr("Accept")
            textWidth: 112
            textSize: Appearance.font.pixelSize.large
            onClicked: LocalSend.acceptTransfer()
        }
    }
}
