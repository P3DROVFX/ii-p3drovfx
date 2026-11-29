pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../views"
import "../FileManagerFormat.js" as Fmt

/**
 * Multi-selection contextual details view matching Details.tsx:MultiDetails.
 */
ColumnLayout {
    id: root

    required property var store
    required property var items   // array of selected item objects

    readonly property var stackItems: (root.items ?? []).slice(0, 3)
    readonly property real totalBytes: {
        let sum = 0;
        const list = root.items ?? [];
        for (let i = 0; i < list.length; i++)
            sum += Number(list[i]?.size ?? 0);
        return sum;
    }

    Layout.fillWidth: true
    spacing: 0

    // Fanned 3-card preview stack
    Item {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 6
        implicitWidth: 230
        implicitHeight: 186

        Repeater {
            model: root.stackItems

            delegate: Rectangle {
                id: stackCard
                required property var modelData
                required property int index

                readonly property real offsetIdx: index - (root.stackItems.length - 1) / 2.0
                readonly property bool isDir: !!(modelData?.isDir || modelData?.kind === "folder")

                width: 146
                height: 146
                x: 42 + offsetIdx * 42
                y: 18 + Math.abs(offsetIdx) * 12
                z: index === Math.floor(root.stackItems.length / 2) ? 3 : 1
                radius: 24
                color: FileManagerStyle.colSurfaceHighest
                clip: true

                StyledRectangularShadow {
                    target: stackCard
                }

                FolderArt {
                    visible: stackCard.isDir
                    anchors.centerIn: parent
                    width: 108
                    height: 86
                    item: stackCard.modelData
                }

                FileThumb {
                    visible: !stackCard.isDir
                    anchors.fill: parent
                    item: stackCard.modelData
                    thumbBucket: 256
                    radius: 24
                }
            }
        }
    }

    // 88px count digits + summary
    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: 6
        spacing: 2

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: String((root.items ?? []).length)
            font.family: FileManagerStyle.fontDigits
            font.pixelSize: 84
            font.weight: Font.Bold
            font.variableAxes: FileManagerStyle.axesDigits
            color: FileManagerStyle.colOnSurface
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: Translation.tr("items selected")
            font.pixelSize: 15
            font.weight: Font.Bold
            font.variableAxes: FileManagerStyle.axesRound
            color: FileManagerStyle.colOnSurface
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: Translation.tr("%1 in total").arg(Fmt.fmtSize(root.totalBytes))
            font.pixelSize: 13
            color: FileManagerStyle.colSubtext
        }
    }

    DetailsSectionTitle { title: Translation.tr("By type") }
    DetailsComposition { items: root.items }

    // Compress to .zip real action
    RippleButton {
        Layout.fillWidth: true
        Layout.topMargin: 20
        implicitHeight: 44
        buttonRadius: 22
        padding: 0
        colBackground: FileManagerStyle.colPrimary
        colBackgroundHover: FileManagerStyle.colPrimaryHover
        onClicked: {
            const paths = [];
            for (let i = 0; i < root.items.length; i++) {
                if (root.items[i]?.path)
                    paths.push(root.items[i].path);
            }
            if (paths.length === 0)
                return;
            const loc = root.store.currentLocation;
            const destDir = root.store.isVirtual(loc) ? root.store.homePath : loc;
            const destZip = destDir + "/Archive.zip";
            FileManagerService.compressItems(paths, destZip, res => {
                if (res && res.ok) {
                    FileManagerService.directoryMutated(destDir);
                    root.store.showToast(Translation.tr("Created Archive.zip"), "folder_zip", "", null);
                } else {
                    root.store.showToast(String(res?.error ?? Translation.tr("Compression failed")), "error", "", null);
                }
            });
        }

        contentItem: Item {
            anchors.fill: parent
            Row {
                anchors.centerIn: parent
                spacing: 8
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "folder_zip"
                    iconSize: 20
                    color: FileManagerStyle.colOnPrimary
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr("Compress to .zip")
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesRound
                    color: FileManagerStyle.colOnPrimary
                }
            }
        }
    }
}
