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

    radius: 28
    color: FileManagerStyle.colSurfaceContainer
    clip: true

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 12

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
            rowSpacing: 10

            Repeater {
                model: root.diskList.slice(0, root.cols * 2)

                delegate: RippleButton {
                    id: drvBtn
                    required property var modelData
                    readonly property real totalB: Math.max(1, Number(modelData.total ?? 1))
                    readonly property real usedB: Math.max(0, Number(modelData.used ?? 0))
                    readonly property real pct: Math.max(0, Math.min(1, usedB / totalB))

                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    implicitHeight: 128
                    buttonRadius: 20
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                    onClicked: root.store.navigate(String(modelData.mount ?? "/"), root.paneIndex)

                    contentItem: Item {
                        anchors.fill: parent

                        Column {
                            anchors.centerIn: parent
                            spacing: 4

                            Item {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 82
                                height: 82

                                M3EWavyProgressRing {
                                    anchors.fill: parent
                                    value: drvBtn.pct
                                    strokeWidth: 7
                                    amplitude: 2.2
                                    waves: 9
                                    indicatorColor: drvBtn.pct > 0.65 ? FileManagerStyle.colAmber : FileManagerStyle.colPrimary
                                    trackColor: FileManagerStyle.colSurfaceHighest
                                }

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 1
                                    StyledText {
                                        text: String(Math.round(drvBtn.pct * 100))
                                        font.family: FileManagerStyle.fontDigits
                                        font.pixelSize: 22
                                        font.weight: Font.Bold
                                        font.variableAxes: FileManagerStyle.axesDigits
                                        color: FileManagerStyle.colOnSurface
                                    }
                                    StyledText {
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: 2
                                        text: "%"
                                        font.family: FileManagerStyle.fontDigits
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        opacity: 0.65
                                        color: FileManagerStyle.colOnSurface
                                    }
                                }
                            }

                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.min(implicitWidth, drvBtn.width - 12)
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: String(drvBtn.modelData.label ?? drvBtn.modelData.mount ?? "")
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesRound
                                color: FileManagerStyle.colOnSurface
                            }

                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: Translation.tr("%1 free").arg(Fmt.fmtSize(Math.max(0, drvBtn.totalB - drvBtn.usedB), 0))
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
