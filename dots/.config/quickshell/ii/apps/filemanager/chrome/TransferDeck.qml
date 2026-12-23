pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Stacked Material 3 Expressive TransferDeck matching Sidebar.tsx:TransferDeck.
 *
 * - Collapsed rail: 60x60 M3EWavyProgressRing with centered t-digits % or check.
 * - Expanded rail: stacked peeking deck when >1 job, main card with source->dest
 *   ShapeIcons, 48px t-digits %, speed + ETA, M3EWavyProgressBar, morphing
 *   Pause/Resume pill + Cancel button, and expandable remaining queue list.
 */
Item {
    id: root

    property bool collapsed: false
    property bool expanded: false

    readonly property var list: TransferService.transfers ?? []
    readonly property bool hasTransfers: root.list.length > 0

    readonly property var mainJob: {
        const l = root.list;
        if (l.length === 0) return root._lastMainJob;
        for (let i = 0; i < l.length; i++) {
            if (l[i].status === "running")
                return l[i];
        }
        return l[0];
    }

    property var _lastMainJob: null
    onListChanged: {
        if (root.list.length > 0) {
            let m = root.list[0];
            for (let i = 0; i < root.list.length; i++) {
                if (root.list[i].status === "running") { m = root.list[i]; break; }
            }
            root._lastMainJob = m;
        }
    }

    readonly property var restJobs: {
        const l = root.list;
        const m = root.mainJob;
        if (!m || l.length <= 1) return [];
        const out = [];
        for (let i = 0; i < l.length; i++) {
            if (l[i].id !== m.id)
                out.push(l[i]);
        }
        return out;
    }

    readonly property real mainRatio: root.mainJob ? Math.max(0, Math.min(1, Number(root.mainJob.done ?? 0) / Math.max(1, Number(root.mainJob.total ?? 1)))) : 0
    readonly property int mainPct: root.mainJob ? (root.mainJob.status === "done" ? 100 : Math.floor(root.mainRatio * 100)) : 0
    readonly property bool mainDone: root.mainJob?.status === "done"
    readonly property bool mainRunning: root.mainJob?.status === "running"
    readonly property bool mainPaused: root.mainJob?.status === "paused"

    function fmtEta(sec: real): string {
        const s = Number(sec || 0);
        if (s <= 0) return "";
        if (s < 60) return `${Math.max(1, Math.round(s))} s`;
        return `${Math.round(s / 60)} min`;
    }

    readonly property real targetHeight: !root.hasTransfers
        ? 0
        : (root.collapsed ? 68 : (deckWrapper.implicitHeight + (root.restJobs.length > 0 && !root.expanded ? 12 : 0) + 8))

    visible: root.hasTransfers || root.implicitHeight > 0.5 || root.opacity > 0.01
    clip: true
    implicitHeight: root.targetHeight
    opacity: root.hasTransfers ? 1.0 : 0.0

    Behavior on implicitHeight {
        enabled: !FileManagerStyle.reducedMotion
        animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
    }

    Behavior on opacity {
        enabled: !FileManagerStyle.reducedMotion
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }

    // ── COLLAPSED MODE: 60x60 M3EWavyProgressRing ───────────────────────
    Item {
        visible: root.hasTransfers && root.collapsed
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 8
        width: 60
        height: 60

        M3EWavyProgressRing {
            anchors.fill: parent
            value: root.mainRatio
            strokeWidth: 5
            amplitude: 2
            waves: 9
            indicatorColor: root.mainDone ? FileManagerStyle.colTertiary : FileManagerStyle.colPrimary
            trackColor: FileManagerStyle.colSurfaceHighest
        }

        MaterialSymbol {
            visible: root.mainDone
            anchors.centerIn: parent
            text: "check"
            iconSize: 22
            color: FileManagerStyle.colTertiary
        }

        StyledText {
            visible: !root.mainDone
            anchors.centerIn: parent
            text: String(root.mainPct)
            font.family: FileManagerStyle.fontDigits
            font.pixelSize: 16
            font.weight: Font.Bold
            font.variableAxes: FileManagerStyle.axesDigits
            color: FileManagerStyle.colOnSurface
        }

        HoverHandler { id: collapsedHover }
        StyledToolTip {
            extraVisibleCondition: collapsedHover.hovered
            text: root.mainJob ? `${root.mainJob.label} · ${root.mainPct}%` : ""
        }
    }

    // ── EXPANDED MODE: Stacked Deck + Main Card ─────────────────────────
    Item {
        id: deckWrapper
        visible: (root.hasTransfers || root.opacity > 0.01) && !root.collapsed
        anchors.left: parent.left
        anchors.right: parent.right
        y: root.hasTransfers ? 8 : 20
        scale: root.hasTransfers ? 1.0 : 0.96
        implicitHeight: mainCard.implicitHeight

        Behavior on y {
            enabled: !FileManagerStyle.reducedMotion
            animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
        }
        Behavior on scale {
            enabled: !FileManagerStyle.reducedMotion
            animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
        }

        // Peeking stacked deck layers when queued items exist and collapsed
        Rectangle {
            visible: root.restJobs.length > 0 && !root.expanded
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            y: mainCard.height - 28
            height: 40
            bottomLeftRadius: 22
            bottomRightRadius: 22
            color: FileManagerStyle.colSurfaceContainer
        }

        Rectangle {
            visible: root.restJobs.length > 0 && !root.expanded
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            y: mainCard.height - 34
            height: 40
            bottomLeftRadius: 24
            bottomRightRadius: 24
            color: Qt.alpha(FileManagerStyle.colSurfaceHighest, 0.72)
        }

        // Main Transfer Card
        Rectangle {
            id: mainCard
            anchors.left: parent.left
            anchors.right: parent.right
            implicitHeight: cardCol.implicitHeight + 32
            radius: 26
            color: root.mainDone ? FileManagerStyle.colTertiaryContainer : FileManagerStyle.colSurfaceHigh

            Behavior on color {
                enabled: !FileManagerStyle.reducedMotion
                ColorAnimation { duration: 260; easing.type: Easing.OutCubic }
            }

            readonly property color fgMain: root.mainDone ? FileManagerStyle.colOnTertiaryContainer : FileManagerStyle.colOnSurface
            readonly property color fgSub: root.mainDone ? Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.78) : FileManagerStyle.colSubtext

            ColumnLayout {
                id: cardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16
                spacing: 0

                // Top row: source -> dest ShapeIcons + "+N" expand pill
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    MaterialShapeWrappedMaterialSymbol {
                        shape: MaterialShape.Shape.Cookie6Sided
                        text: "folder"
                        iconSize: 15
                        padding: 6
                        color: FileManagerStyle.colSecondaryContainer
                        colSymbol: FileManagerStyle.colOnSecondaryContainer
                    }

                    MaterialSymbol {
                        text: "arrow_forward"
                        iconSize: 16
                        opacity: 0.65
                        color: mainCard.fgMain
                    }

                    MaterialShapeWrappedMaterialSymbol {
                        shape: MaterialShape.Shape.Clover4Leaf
                        text: "folder"
                        iconSize: 15
                        padding: 6
                        color: FileManagerStyle.colPrimaryContainer
                        colSymbol: FileManagerStyle.colOnPrimaryContainer
                    }

                    Item { Layout.fillWidth: true }

                    RippleButton {
                        visible: root.restJobs.length > 0
                        implicitHeight: 28
                        implicitWidth: expRow.implicitWidth + 18
                        buttonRadius: 14
                        padding: 0
                        colBackground: Qt.alpha(mainCard.fgMain, 0.08)
                        colBackgroundHover: Qt.alpha(mainCard.fgMain, 0.14)
                        onClicked: root.expanded = !root.expanded

                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                id: expRow
                                anchors.centerIn: parent
                                spacing: 2
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: `+${root.restJobs.length}`
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: mainCard.fgMain
                                }
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "expand_more"
                                    iconSize: 16
                                    color: mainCard.fgMain
                                    rotation: root.expanded ? 180 : 0
                                    Behavior on rotation {
                                        enabled: !FileManagerStyle.reducedMotion
                                        animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
                                    }
                                }
                            }
                        }
                    }
                    RippleButton {
                        visible: root.mainDone
                        implicitWidth: 28
                        implicitHeight: 28
                        buttonRadius: 14
                        padding: 0
                        colBackground: Qt.alpha(mainCard.fgMain, 0.10)
                        colBackgroundHover: Qt.alpha(mainCard.fgMain, 0.18)
                        onClicked: if (root.mainJob) TransferService.dismiss(root.mainJob.id)

                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 16
                            color: mainCard.fgMain
                        }
                        StyledToolTip { text: Translation.tr("Dismiss") }
                    }
                }

                // Title
                StyledText {
                    Layout.fillWidth: true
                    Layout.topMargin: 10
                    elide: Text.ElideRight
                    text: root.mainJob
                        ? `${root.mainDone ? Translation.tr("Finished") : (root.mainJob.op === "move" ? Translation.tr("Moving")
                                : root.mainJob.op === "extract" ? Translation.tr("Extracting")
                                : root.mainJob.op === "compress" ? Translation.tr("Compressing") : Translation.tr("Copying"))} ${root.mainJob.label}`
                        : ""
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    font.variableAxes: FileManagerStyle.axesRound
                    color: mainCard.fgMain
                }

                // Subtitle
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: root.mainJob
                        ? `${root.mainJob.count} ${root.mainJob.count === 1 ? Translation.tr("item") : Translation.tr("items")} · ${root.mainJob.fromName} → ${root.mainJob.toName}`
                        : ""
                    font.pixelSize: 12
                    color: mainCard.fgSub
                }

                // Big percentage + Speed / ETA
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    spacing: 8

                    Row {
                        spacing: 1
                        StyledText {
                            text: String(root.mainPct)
                            font.family: FileManagerStyle.fontDigits
                            font.pixelSize: 48
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDigits
                            color: mainCard.fgMain
                        }
                        StyledText {
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 5
                            text: "%"
                            font.family: FileManagerStyle.fontDigits
                            font.pixelSize: 22
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDigits
                            opacity: 0.65
                            color: mainCard.fgMain
                        }
                    }

                    Item { Layout.fillWidth: true }

                    ColumnLayout {
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 2
                        spacing: 1

                        StyledText {
                            Layout.alignment: Qt.AlignRight
                            text: {
                                if (!root.mainJob) return "";
                                if (root.mainRunning) return root.mainJob.speed > 0 ? `${Fmt.fmtSize(root.mainJob.speed, 0)}/s` : Translation.tr("Working…");
                                if (root.mainPaused) return Translation.tr("Paused");
                                return Fmt.fmtSize(root.mainJob.total, 0);
                            }
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesCondensed
                            color: mainCard.fgMain
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignRight
                            text: {
                                if (!root.mainJob) return "";
                                if (root.mainRunning) {
                                    const e = root.fmtEta(root.mainJob.eta);
                                    return e ? Translation.tr("%1 left").arg(e) : Translation.tr("Transferring…");
                                }
                                if (root.mainPaused) {
                                    const rem = Math.max(0, Number(root.mainJob.total ?? 0) - Number(root.mainJob.done ?? 0));
                                    return Translation.tr("%1 left").arg(Fmt.fmtSize(rem, 0));
                                }
                                return Translation.tr("transferred");
                            }
                            font.pixelSize: 11
                            font.weight: Font.Medium
                            color: mainCard.fgSub
                        }
                    }
                }

                // M3E Wavy Progress Bar
                M3EWavyProgressBar {
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    value: root.mainRatio
                    running: root.mainRunning
                    indicatorColor: root.mainDone ? FileManagerStyle.colOnTertiaryContainer : FileManagerStyle.colPrimary
                    trackColor: root.mainDone ? Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.25) : FileManagerStyle.colSurfaceHighest
                }

                // Pause / Resume + Cancel controls
                RowLayout {
                    visible: !root.mainDone && root.mainJob !== null
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    spacing: 8

                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 36
                        buttonRadius: root.mainRunning ? 18 : 12
                        padding: 0
                        colBackground: FileManagerStyle.colSecondaryContainer
                        colBackgroundHover: Qt.lighter(FileManagerStyle.colSecondaryContainer, 1.08)
                        onClicked: if (root.mainJob) TransferService.togglePause(root.mainJob.id)

                        Behavior on buttonRadius {
                            enabled: !FileManagerStyle.reducedMotion
                            animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                        }

                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                anchors.centerIn: parent
                                spacing: 6
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.mainRunning ? "pause" : "play_arrow"
                                    iconSize: 18
                                    color: FileManagerStyle.colOnSecondaryContainer
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.mainRunning ? Translation.tr("Pause") : Translation.tr("Resume")
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: FileManagerStyle.colOnSecondaryContainer
                                }
                            }
                        }
                    }

                    RippleButton {
                        implicitWidth: 36
                        implicitHeight: 36
                        buttonRadius: 18
                        padding: 0
                        colBackground: "transparent"
                        colBackgroundHover: Qt.alpha(mainCard.fgMain, 0.10)
                        onClicked: if (root.mainJob) TransferService.cancel(root.mainJob.id)

                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 18
                            color: mainCard.fgMain
                        }
                        StyledToolTip { text: Translation.tr("Cancel") }
                    }
                }

                // Expandable Queue List
                ColumnLayout {
                    visible: root.expanded && root.restJobs.length > 0
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    spacing: 4

                    Repeater {
                        model: root.restJobs

                        delegate: Rectangle {
                            id: qItem
                            required property var modelData
                            readonly property real ratio: Math.max(0, Math.min(1, Number(modelData.done ?? 0) / Math.max(1, Number(modelData.total ?? 1))))
                            readonly property int pct: modelData.status === "done" ? 100 : Math.floor(ratio * 100)

                            Layout.fillWidth: true
                            implicitHeight: 52
                            radius: 16
                            color: FileManagerStyle.colSurfaceHighest

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 6
                                spacing: 10

                                Item {
                                    implicitWidth: 36
                                    implicitHeight: 36

                                    M3EWavyProgressRing {
                                        anchors.fill: parent
                                        value: qItem.ratio
                                        strokeWidth: 3.5
                                        amplitude: 1.4
                                        waves: 7
                                    }

                                    StyledText {
                                        anchors.centerIn: parent
                                        text: String(qItem.pct)
                                        font.family: FileManagerStyle.fontDigits
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        font.variableAxes: FileManagerStyle.axesDigits
                                        color: FileManagerStyle.colOnSurface
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    StyledText {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: String(qItem.modelData.label ?? "")
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: FileManagerStyle.colOnSurface
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: {
                                            const st = qItem.modelData.status;
                                            const prefix = st === "paused" ? Translation.tr("Paused")
                                                : (st === "done" ? Translation.tr("Finished")
                                                : (st === "queued" ? Translation.tr("Queued")
                                                : `${Fmt.fmtSize(qItem.modelData.speed, 0)}/s`));
                                            return `${prefix} · ${qItem.modelData.toName}`;
                                        }
                                        font.pixelSize: 11
                                        color: FileManagerStyle.colSubtext
                                    }
                                }

                                RippleButton {
                                    visible: qItem.modelData.status !== "done"
                                    implicitWidth: 30
                                    implicitHeight: 30
                                    buttonRadius: 15
                                    padding: 0
                                    colBackground: "transparent"
                                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                                    onClicked: TransferService.togglePause(qItem.modelData.id)

                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: qItem.modelData.status === "running" ? "pause" : "play_arrow"
                                        iconSize: 16
                                        color: FileManagerStyle.colOnSurfaceVariant
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
