pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Drives & Devices Bento Block matching Home.tsx:Disks.
 *
 * Displays real connected internal/external drives from FileManagerService.roots
 * with 84x84 M3EWavyProgressRings (amber >65%, primary otherwise) and free space.
 */
Rectangle {
    id: root

    required property var store
    property int paneIndex: 0

    readonly property var driveGroups: Fmt.groupStorageDrives(FileManagerService.roots, true)

    readonly property int cols: {
        const count = Math.max(1, root.driveGroups.length);
        if (root.width > 740)
            return Math.min(3, count);
        if (root.width > 420)
            return Math.min(2, count);
        return 1;
    }
    readonly property bool singleRow: root.driveGroups.length <= root.cols

    function openOrMountRoot(entry): void {
        if (!entry)
            return;
        const isMounted = entry.mounted !== false && String(entry.mount ?? "").length > 0;
        if (isMounted) {
            root.store.navigate(String(entry.mount ?? "/"), root.paneIndex);
        } else if (entry.iiLinkDev) {
            const dev = String(entry.iiLinkDev);
            const lbl = String(entry.label ?? dev);
            root.store.showToast(Translation.tr("Connecting to %1…").arg(lbl), "smartphone", "", null);
            FileManagerService.mountIiLinkPhone(dev, res => {
                if (res && res.ok && res.mount) {
                    root.store.navigate(String(res.mount), root.paneIndex);
                    root.store.showToast(Translation.tr("Connected to %1").arg(lbl), "smartphone", "", null);
                } else {
                    root.store.showToast(String(res?.error ?? Translation.tr("Could not connect to %1").arg(lbl)), "error", "", null);
                }
            });
        } else if (entry.device) {
            const dev = String(entry.device);
            const lbl = String(entry.label ?? dev);
            root.store.showToast(Translation.tr("Mounting %1…").arg(lbl), "hard_drive", "", null);
            FileManagerService.mountDevice(dev, res => {
                if (res && res.ok && res.mount) {
                    root.store.navigate(String(res.mount), root.paneIndex);
                    root.store.showToast(Translation.tr("Mounted %1").arg(lbl), "check_circle", "", null);
                } else {
                    root.store.showToast(String(res?.error ?? Translation.tr("Failed to mount %1").arg(lbl)), "error", "", null);
                }
            });
        }
    }

    radius: 28
    color: FileManagerStyle.colSurfaceContainer
    clip: true

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 10

        RowLayout {
            Layout.fillWidth: true

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Drives & devices")
                elide: Text.ElideRight
                font.pixelSize: 15
                font.weight: Font.Bold
                font.variableAxes: FileManagerStyle.axesRound
                color: FileManagerStyle.colOnSurface
            }

            StyledText {
                text: Translation.tr("%1 connected").arg(root.driveGroups.length)
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: FileManagerStyle.colSubtext
            }
        }

        Flickable {
            id: cardsFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: cardsGrid.implicitHeight
            boundsBehavior: Flickable.StopAtBounds

            GridLayout {
                id: cardsGrid
                width: cardsFlick.width
                height: root.singleRow ? Math.max(cardsGrid.implicitHeight, cardsFlick.height) : cardsGrid.implicitHeight
                columns: root.cols
                columnSpacing: 10
                rowSpacing: 10

                Repeater {
                    model: root.driveGroups

                    delegate: Rectangle {
                        id: drvCard
                        required property var modelData
                        readonly property bool hasMounted: Number(modelData.mountedCount ?? 0) > 0 && Number(modelData.mountedTotal ?? 0) > 0
                        readonly property real totalB: Math.max(1, Number(modelData.mountedTotal ?? 0))
                        readonly property real usedB: drvCard.hasMounted ? Math.max(0, Number(modelData.mountedUsed ?? 0)) : 0
                        readonly property real pct: drvCard.hasMounted ? Math.max(0, Math.min(1, usedB / totalB)) : 0
                        readonly property real capB: Number(modelData.diskSize ?? 0) > 0
                            ? Number(modelData.diskSize)
                            : (Number(modelData.mountedTotal ?? 0) + Number(modelData.unmountedTotal ?? 0))
                        readonly property string devShort: String(modelData.device ?? "").replace(/^\/dev\//, "")
                        readonly property bool narrowCard: width < 230
                        readonly property int cardRing: drvCard.narrowCard ? 46 : 56
                        readonly property int partCount: (drvCard.modelData.partitions ?? []).length
                        readonly property int idealH: 22 + (drvCard.narrowCard ? 52 : 60) + 16 + Math.max(1, drvCard.partCount) * 28 + Math.max(0, drvCard.partCount - 1) * 4

                        Layout.fillWidth: true
                        Layout.fillHeight: root.singleRow
                        Layout.preferredHeight: root.singleRow ? -1 : drvCard.idealH
                        radius: 20
                        color: FileManagerStyle.colSurfaceHighest
                        clip: true

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 11
                            spacing: 7

                            // Physical drive header + aggregate mounted usage ring
                            RippleButton {
                                Layout.fillWidth: true
                                implicitHeight: drvCard.narrowCard ? 52 : 60
                                buttonRadius: 14
                                padding: 2
                                colBackground: "transparent"
                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                                onClicked: {
                                    if (drvCard.modelData.primaryMount) {
                                        root.store.navigate(String(drvCard.modelData.primaryMount), root.paneIndex);
                                    } else if (Array.isArray(drvCard.modelData.partitions) && drvCard.modelData.partitions.length > 0) {
                                        root.openOrMountRoot(drvCard.modelData.partitions[0]);
                                    }
                                }

                                contentItem: RowLayout {
                                    spacing: drvCard.narrowCard ? 8 : 10

                                    Item {
                                        implicitWidth: drvCard.cardRing
                                        implicitHeight: drvCard.cardRing

                                        M3EWavyProgressRing {
                                            anchors.fill: parent
                                            value: drvCard.pct
                                            strokeWidth: drvCard.narrowCard ? 5 : 5.5
                                            amplitude: drvCard.narrowCard ? 1.4 : 1.7
                                            waves: 9
                                            indicatorColor: drvCard.pct > 0.65
                                                ? FileManagerStyle.colAmber
                                                : (drvCard.modelData.type === "phone" ? FileManagerStyle.colTertiary : FileManagerStyle.colPrimary)
                                            trackColor: FileManagerStyle.colSurfaceContainer
                                        }

                                        Row {
                                            anchors.centerIn: parent
                                            spacing: 1
                                            StyledText {
                                                text: drvCard.hasMounted ? String(Math.round(drvCard.pct * 100)) : "—"
                                                font.family: FileManagerStyle.fontDigits
                                                font.pixelSize: drvCard.narrowCard ? 14 : 17
                                                font.weight: Font.Bold
                                                font.variableAxes: FileManagerStyle.axesDigits
                                                color: FileManagerStyle.colOnSurface
                                            }
                                            StyledText {
                                                visible: drvCard.hasMounted
                                                anchors.bottom: parent.bottom
                                                anchors.bottomMargin: 2
                                                text: "%"
                                                font.family: FileManagerStyle.fontDigits
                                                font.pixelSize: drvCard.narrowCard ? 9 : 10
                                                font.weight: Font.Bold
                                                opacity: 0.65
                                                color: FileManagerStyle.colOnSurface
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1

                                        StyledText {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: String(drvCard.modelData.model ?? "")
                                            font.pixelSize: drvCard.narrowCard ? 12 : 13
                                            font.weight: Font.Bold
                                            font.variableAxes: FileManagerStyle.axesRound
                                            color: FileManagerStyle.colOnSurface
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: drvCard.devShort.length > 0 && drvCard.capB > 0
                                                ? `${drvCard.devShort} · ${Fmt.fmtSize(drvCard.capB, 0)}`
                                                : (drvCard.capB > 0 ? Fmt.fmtSize(drvCard.capB, 0) : drvCard.devShort)
                                            font.pixelSize: 10
                                            font.variableAxes: FileManagerStyle.axesCondensed
                                            color: FileManagerStyle.colSubtext
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: drvCard.hasMounted
                                                ? Translation.tr("%1 free").arg(Fmt.fmtSize(drvCard.modelData.mountedFree, 0))
                                                : Translation.tr("Unmounted · %1").arg(Fmt.fmtSize(drvCard.modelData.unmountedTotal || drvCard.capB, 0))
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            font.variableAxes: FileManagerStyle.axesCondensed
                                            color: drvCard.hasMounted ? FileManagerStyle.colPrimary : FileManagerStyle.colSubtext
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 1
                                color: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                            }

                            // Partitions list underneath the physical drive
                            Flickable {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                contentWidth: width
                                contentHeight: partCol.implicitHeight
                                boundsBehavior: Flickable.StopAtBounds

                                ColumnLayout {
                                    id: partCol
                                    width: parent.width
                                    spacing: 4

                                    Repeater {
                                        model: drvCard.modelData.partitions ?? []

                                        delegate: RippleButton {
                                            id: partBtn
                                            required property var modelData
                                            readonly property bool pMounted: modelData.mounted !== false && String(modelData.mount ?? "").length > 0
                                            readonly property real pTotal: Number(modelData.total ?? 0)
                                            readonly property real pUsed: partBtn.pMounted ? Math.max(0, Number(modelData.used ?? 0)) : 0
                                            readonly property real pRatio: (partBtn.pMounted && partBtn.pTotal > 0) ? Math.max(0, Math.min(1, partBtn.pUsed / partBtn.pTotal)) : 0

                                            Layout.fillWidth: true
                                            implicitHeight: 28
                                            buttonRadius: 9
                                            padding: 0
                                            colBackground: Qt.alpha(FileManagerStyle.colSurfaceContainer, 0.72)
                                            colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                                            onClicked: root.openOrMountRoot(partBtn.modelData)

                                            contentItem: RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 8
                                                anchors.rightMargin: 8
                                                spacing: 6

                                                MaterialSymbol {
                                                    text: String(partBtn.modelData.icon || "hard_drive")
                                                    iconSize: 13
                                                    fill: 1
                                                    color: partBtn.pMounted
                                                        ? (partBtn.pRatio > 0.65 ? FileManagerStyle.colAmber : FileManagerStyle.colPrimary)
                                                        : FileManagerStyle.colSubtext
                                                }

                                                StyledText {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    text: String(partBtn.modelData.label ?? partBtn.modelData.device ?? "")
                                                    font.pixelSize: 12
                                                    font.weight: Font.DemiBold
                                                    color: FileManagerStyle.colOnSurface
                                                }

                                                StyledText {
                                                    visible: !drvCard.narrowCard && String(partBtn.modelData.fs ?? "").length > 0
                                                    text: String(partBtn.modelData.fs ?? "").toUpperCase()
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                    opacity: 0.55
                                                    color: FileManagerStyle.colSubtext
                                                }

                                                StyledText {
                                                    text: drvCard.narrowCard
                                                        ? (partBtn.pMounted ? `${Math.round(partBtn.pRatio * 100)}%` : Translation.tr("Mount"))
                                                        : (partBtn.pMounted
                                                            ? `${Math.round(partBtn.pRatio * 100)}% · ${Fmt.fmtSize(Math.max(0, partBtn.pTotal - partBtn.pUsed), 0)}`
                                                            : `${Fmt.fmtSize(partBtn.pTotal, 0)} · ${Translation.tr("Mount")}`)
                                                    font.family: FileManagerStyle.fontDigits
                                                    font.pixelSize: 11
                                                    font.weight: Font.Medium
                                                    color: partBtn.pMounted ? FileManagerStyle.colOnSurfaceVariant : FileManagerStyle.colSubtext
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
        }
    }
}
