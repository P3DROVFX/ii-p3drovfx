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

    readonly property var diskList: {
        const all = FileManagerService.roots ?? [];
        const out = [];
        for (let i = 0; i < all.length; i++) {
            const r = all[i];
            if (r.type !== "cloud" && r.type !== "network")
                out.push(r);
        }
        return out;
    }

    readonly property int cols: root.width > 740 ? 5 : (root.width > 420 ? 3 : 2)
    readonly property var shownDisks: root.diskList.slice(0, root.cols * 2)
    readonly property bool twoRows: root.shownDisks.length > root.cols
    readonly property int ringSize: root.twoRows ? 64 : 82

    radius: 28
    color: FileManagerStyle.colSurfaceContainer
    clip: true

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 8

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
                text: Translation.tr("%1 connected").arg(root.diskList.length)
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: FileManagerStyle.colSubtext
            }
        }

        GridLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            columns: root.cols
            columnSpacing: 8
            rowSpacing: 6

            Repeater {
                model: root.shownDisks

                delegate: RippleButton {
                    id: drvBtn
                    required property var modelData
                    readonly property bool isMounted: modelData.mounted !== false && String(modelData.mount ?? "").length > 0
                    readonly property bool hasStorage: Number(modelData.total ?? 0) > 0
                    readonly property real totalB: Math.max(1, Number(modelData.total ?? 1))
                    readonly property real usedB: hasStorage ? Math.max(0, Number(modelData.used ?? 0)) : 0
                    readonly property real pct: hasStorage ? Math.max(0, Math.min(1, usedB / totalB)) : 0

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    buttonRadius: 20
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                    onClicked: {
                        if (drvBtn.isMounted) {
                            root.store.navigate(String(modelData.mount ?? "/"), root.paneIndex);
                        } else if (modelData.iiLinkDev) {
                            const dev = String(modelData.iiLinkDev);
                            const lbl = String(modelData.label ?? dev);
                            root.store.showToast(Translation.tr("Connecting to %1…").arg(lbl), "smartphone", "", null);
                            FileManagerService.mountIiLinkPhone(dev, res => {
                                if (res && res.ok && res.mount) {
                                    root.store.navigate(String(res.mount), root.paneIndex);
                                    root.store.showToast(Translation.tr("Connected to %1").arg(lbl), "smartphone", "", null);
                                } else {
                                    root.store.showToast(String(res?.error ?? Translation.tr("Could not connect to %1").arg(lbl)), "error", "", null);
                                }
                            });
                        } else if (modelData.device) {
                            const dev = String(modelData.device);
                            const lbl = String(modelData.label ?? dev);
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
                    contentItem: Item {
                        anchors.fill: parent

                        Column {
                            anchors.centerIn: parent
                            spacing: root.twoRows ? 2 : 4

                            Item {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: root.ringSize
                                height: root.ringSize

                                M3EWavyProgressRing {
                                    anchors.fill: parent
                                    value: drvBtn.pct
                                    strokeWidth: root.twoRows ? 6 : 7
                                    amplitude: root.twoRows ? 1.8 : 2.2
                                    waves: 9
                                    indicatorColor: drvBtn.pct > 0.65 ? FileManagerStyle.colAmber : (modelData.type === "phone" ? FileManagerStyle.colTertiary : FileManagerStyle.colPrimary)
                                    trackColor: FileManagerStyle.colSurfaceHighest
                                }

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 1
                                    StyledText {
                                        text: drvBtn.hasStorage ? String(Math.round(drvBtn.pct * 100)) : "—"
                                        font.family: FileManagerStyle.fontDigits
                                        font.pixelSize: root.twoRows ? 18 : 22
                                        font.weight: Font.Bold
                                        font.variableAxes: FileManagerStyle.axesDigits
                                        color: FileManagerStyle.colOnSurface
                                    }
                                    StyledText {
                                        visible: drvBtn.hasStorage
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: 2
                                        text: "%"
                                        font.family: FileManagerStyle.fontDigits
                                        font.pixelSize: root.twoRows ? 10 : 12
                                        font.weight: Font.Bold
                                        opacity: 0.65
                                        color: FileManagerStyle.colOnSurface
                                    }
                                }
                            }

                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.min(implicitWidth, drvBtn.width - 10)
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: String(drvBtn.modelData.label ?? drvBtn.modelData.mount ?? "")
                                font.pixelSize: root.twoRows ? 12 : 13
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesRound
                                color: FileManagerStyle.colOnSurface
                            }

                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.min(implicitWidth, drvBtn.width - 10)
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: drvBtn.isMounted
                                    ? Translation.tr("%1 free").arg(Fmt.fmtSize(Math.max(0, drvBtn.totalB - drvBtn.usedB), 0))
                                    : Translation.tr("Unmounted · %1").arg(Fmt.fmtSize(drvBtn.totalB, 0))
                                font.pixelSize: 11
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
