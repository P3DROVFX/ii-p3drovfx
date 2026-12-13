pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Home contextual details view matching Details.tsx:HomeDetails,
 * backed by real FileManagerService.roots and real recent files.
 */
ColumnLayout {
    id: root

    required property var store

    property var recentItems: []

    readonly property var rootsList: FileManagerService.roots ?? []
    readonly property var driveGroups: Fmt.groupStorageDrives(root.rootsList, true)
    readonly property var mountedRoots: {
        const out = [];
        for (let i = 0; i < rootsList.length; i++) {
            const r = rootsList[i];
            if (r && r.mounted !== false && Number(r.total ?? 0) > 0)
                out.push(r);
        }
        return out;
    }
    readonly property int unmountedCount: {
        let c = 0;
        for (let i = 0; i < rootsList.length; i++) {
            const r = rootsList[i];
            if (r && r.mounted === false && Number(r.total ?? 0) > 0)
                c++;
        }
        return c;
    }
    readonly property real unmountedBytes: {
        let s = 0;
        for (let i = 0; i < rootsList.length; i++) {
            const r = rootsList[i];
            if (r && r.mounted === false && Number(r.total ?? 0) > 0)
                s += Number(r.total ?? 0);
        }
        return s;
    }
    readonly property real barTotalBytes: {
        let s = 0;
        for (let i = 0; i < rootsList.length; i++)
            s += Number(rootsList[i]?.total ?? 0);
        return Math.max(1, s);
    }
    readonly property real totalBytes: {
        let s = 0;
        for (let i = 0; i < mountedRoots.length; i++)
            s += Number(mountedRoots[i]?.total ?? 0);
        return Math.max(1, s);
    }
    readonly property real usedBytes: {
        let s = 0;
        for (let i = 0; i < mountedRoots.length; i++)
            s += Number(mountedRoots[i]?.used ?? 0);
        return s;
    }
    readonly property real freeBytes: mountedRoots.length > 0 ? Math.max(0, totalBytes - usedBytes) : 0

    readonly property var feedShapes: [
        MaterialShape.Shape.Clover4Leaf,
        MaterialShape.Shape.Cookie6Sided,
        MaterialShape.Shape.Sunny,
        MaterialShape.Shape.Flower,
        MaterialShape.Shape.Pentagon,
        MaterialShape.Shape.Cookie9Sided
    ]

    Component.onCompleted: {
        FileManagerService.loadRecent(6, res => {
            if (res && res.ok && Array.isArray(res.items))
                root.recentItems = res.items;
        });
    }

    Layout.fillWidth: true
    spacing: 0

    // ── Total Storage Card ──────────────────────────────────────────────
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: storageCol.implicitHeight + 36
        radius: 28
        color: FileManagerStyle.colLayer2

        ColumnLayout {
            id: storageCol
            anchors.fill: parent
            anchors.margins: 18
            spacing: 8

            StyledText {
                text: Translation.tr("TOTAL STORAGE")
                font.pixelSize: 10
                font.weight: Font.Bold
                font.variableAxes: FileManagerStyle.axesCaption
                color: FileManagerStyle.colOnSurfaceVariant
            }

            Row {
                spacing: 6
                StyledText {
                    text: Fmt.fmtSize(root.freeBytes, 1).split(" ")[0]
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 52
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: FileManagerStyle.colOnSurface
                }
                StyledText {
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 6
                    text: Translation.tr("%1 free").arg(Fmt.fmtSize(root.freeBytes, 1).split(" ")[1] || "B")
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesWide
                    color: FileManagerStyle.colOnSurface
                }
            }

            // Segmented multi-drive bar
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 12
                Layout.minimumHeight: 12
                spacing: 3

                Repeater {
                    model: root.rootsList
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        readonly property bool isMounted: modelData.mounted !== false && Number(modelData.total ?? 0) > 0
                        readonly property var hues: ["primary", "tertiary", "blue", "amber", "violet", "rose"]
                        readonly property real ratio: isMounted ? (Number(modelData.used ?? 0) / Number(modelData.total ?? 1)) : 0
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: Math.max(12, Math.round((Number(modelData.total ?? 1) / root.barTotalBytes) * 1000))
                        radius: 5
                        color: isMounted ? FileManagerStyle.hueTokens(hues[index % hues.length]).accent : FileManagerStyle.colSurfaceContainer
                        opacity: isMounted ? (0.35 + ratio * 0.65) : 0.45
                        HoverHandler { id: drvSegHover }
                        StyledToolTip {
                            extraVisibleCondition: drvSegHover.hovered
                            text: modelData.mounted !== false
                                ? `${modelData.label}: ${Fmt.fmtSize(modelData.used, 0)} / ${Fmt.fmtSize(modelData.total, 0)}`
                                : `${modelData.label}: ${Translation.tr("Unmounted · %1").arg(Fmt.fmtSize(modelData.total, 0))}`
                        }
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: root.unmountedCount > 0
                    ? Translation.tr("%1 of %2 across %3 mounted · %4 unmounted (%5)")
                        .arg(Fmt.fmtSize(root.usedBytes, 1))
                        .arg(Fmt.fmtSize(root.totalBytes, 0))
                        .arg(root.mountedRoots.length)
                        .arg(root.unmountedCount)
                        .arg(Fmt.fmtSize(root.unmountedBytes, 0))
                    : Translation.tr("%1 of %2 across %3 locations")
                        .arg(Fmt.fmtSize(root.usedBytes, 1))
                        .arg(Fmt.fmtSize(root.totalBytes, 0))
                        .arg(root.mountedRoots.length)
                font.pixelSize: 12
                color: FileManagerStyle.colSubtext
            }

            Rectangle {
                visible: root.driveGroups.length > 0
                Layout.fillWidth: true
                Layout.topMargin: 4
                implicitHeight: 1
                color: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
            }

            ColumnLayout {
                visible: root.driveGroups.length > 0
                Layout.fillWidth: true
                spacing: 8

                Repeater {
                    model: root.driveGroups

                    delegate: ColumnLayout {
                        id: ovDrv
                        required property var modelData
                        readonly property real capB: Number(modelData.diskSize ?? 0) > 0
                            ? Number(modelData.diskSize)
                            : (Number(modelData.mountedTotal ?? 0) + Number(modelData.unmountedTotal ?? 0))

                        Layout.fillWidth: true
                        spacing: 3

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            MaterialSymbol {
                                text: modelData.type === "phone" ? "smartphone" : "hard_drive_2"
                                iconSize: 14
                                fill: 1
                                color: FileManagerStyle.colOnSurfaceVariant
                            }

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: String(ovDrv.modelData.model ?? "")
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: FileManagerStyle.colOnSurface
                            }

                            StyledText {
                                visible: ovDrv.capB > 0
                                text: Fmt.fmtSize(ovDrv.capB, 0)
                                font.family: FileManagerStyle.fontDigits
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                color: FileManagerStyle.colSubtext
                            }
                        }

                        Repeater {
                            model: ovDrv.modelData.partitions ?? []

                            delegate: RippleButton {
                                id: ovPart
                                required property var modelData
                                readonly property bool pMounted: modelData.mounted !== false && String(modelData.mount ?? "").length > 0
                                readonly property real pTotal: Number(modelData.total ?? 0)
                                readonly property real pUsed: ovPart.pMounted ? Math.max(0, Number(modelData.used ?? 0)) : 0
                                readonly property real pPct: (ovPart.pMounted && ovPart.pTotal > 0) ? Math.round((ovPart.pUsed / ovPart.pTotal) * 100) : 0

                                Layout.fillWidth: true
                                Layout.leftMargin: 10
                                implicitHeight: 26
                                buttonRadius: 8
                                padding: 0
                                colBackground: "transparent"
                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                                onClicked: {
                                    if (ovPart.pMounted) {
                                        root.store.navigate(String(ovPart.modelData.mount));
                                    } else if (ovPart.modelData.device) {
                                        const dev = String(ovPart.modelData.device);
                                        const lbl = String(ovPart.modelData.label ?? dev);
                                        root.store.showToast(Translation.tr("Mounting %1…").arg(lbl), "hard_drive", "", null);
                                        FileManagerService.mountDevice(dev, res => {
                                            if (res && res.ok && res.mount) {
                                                root.store.navigate(String(res.mount));
                                                root.store.showToast(Translation.tr("Mounted %1").arg(lbl), "check_circle", "", null);
                                            } else {
                                                root.store.showToast(String(res?.error ?? Translation.tr("Failed to mount %1").arg(lbl)), "error", "", null);
                                            }
                                        });
                                    }
                                }

                                contentItem: RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 6
                                    anchors.rightMargin: 6
                                    spacing: 6

                                    MaterialSymbol {
                                        text: String(ovPart.modelData.icon || "hard_drive")
                                        iconSize: 13
                                        fill: 1
                                        color: ovPart.pMounted ? FileManagerStyle.colPrimary : FileManagerStyle.colSubtext
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: String(ovPart.modelData.label ?? ovPart.modelData.device ?? "")
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        color: FileManagerStyle.colOnSurface
                                    }

                                    StyledText {
                                        visible: String(ovPart.modelData.fs ?? "").length > 0
                                        text: String(ovPart.modelData.fs ?? "").toUpperCase()
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        opacity: 0.55
                                        color: FileManagerStyle.colSubtext
                                    }

                                    StyledText {
                                        text: ovPart.pMounted
                                            ? `${ovPart.pPct}% · ${Fmt.fmtSize(Math.max(0, ovPart.pTotal - ovPart.pUsed), 0)} free`
                                            : Translation.tr("Unmounted · %1").arg(Fmt.fmtSize(ovPart.pTotal, 0))
                                        font.family: FileManagerStyle.fontDigits
                                        font.pixelSize: 11
                                        color: FileManagerStyle.colSubtext
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Recent Activity Timeline (real recent files) ────────────────────
    DetailsSectionTitle {
        visible: root.recentItems.length > 0
        title: Translation.tr("Activity")
        trailing: Translation.tr("recent")
    }

    Item {
        visible: root.recentItems.length > 0
        Layout.fillWidth: true
        implicitHeight: feedCol.implicitHeight

        // Vertical timeline rail
        Rectangle {
            visible: root.recentItems.length > 1
            x: 19
            y: 18
            width: 2
            height: Math.max(0, parent.height - 36)
            radius: 1
            color: Qt.alpha(FileManagerStyle.colOnSurface, 0.12)
        }

        ColumnLayout {
            id: feedCol
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 4

            Repeater {
                model: root.recentItems

                delegate: RippleButton {
                    id: actBtn
                    required property var modelData
                    required property int index
                    readonly property var hTok: FileManagerStyle.hueTokens(Fmt.hueForItem(modelData))

                    Layout.fillWidth: true
                    implicitHeight: 54
                    buttonRadius: 16
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.05)
                    onClicked: {
                        const p = String(modelData.path ?? "");
                        const sl = p.lastIndexOf("/");
                        if (sl > 0) {
                            root.store.navigate(p.slice(0, sl));
                            root.store.setSel([p], p);
                        }
                    }

                    contentItem: Item {
                        anchors.fill: parent
                        RowLayout {
                            anchors.fill: parent
                            spacing: 12

                            MaterialShapeWrappedMaterialSymbol {
                                shape: root.feedShapes[actBtn.index % root.feedShapes.length]
                                text: Fmt.iconForItem(actBtn.modelData)
                                iconSize: 18
                                padding: 11
                                color: actBtn.hTok.container
                                colSymbol: actBtn.hTok.onContainer
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: String(actBtn.modelData?.name ?? "")
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: FileManagerStyle.colOnSurface
                                }
                                StyledText {
                                    text: `${Fmt.fmtClock(actBtn.modelData?.mtime ?? 0)} · ${Fmt.fmtAgo(actBtn.modelData?.mtime ?? 0)}`
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    font.variableAxes: FileManagerStyle.axesCondensed
                                    color: FileManagerStyle.colSubtext
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Customize Home button ───────────────────────────────────────────
    RippleButton {
        Layout.fillWidth: true
        Layout.topMargin: 16
        implicitHeight: 42
        buttonRadius: 21
        padding: 0
        colBackground: "transparent"
        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
        onClicked: root.store.editHome = !root.store.editHome

        DashedBorder {
            anchors.fill: parent
            color: FileManagerStyle.colOutline
            borderWidth: 2
            dashLength: 6
            gapLength: 4
            radius: 21
        }

        contentItem: Item {
            anchors.fill: parent
            Row {
                anchors.centerIn: parent
                spacing: 8
                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "tune"; iconSize: 18; color: FileManagerStyle.colOnSurface }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.store.editHome ? Translation.tr("Finish editing home") : Translation.tr("Customize home")
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: FileManagerStyle.colOnSurface
                }
            }
        }
    }
}
