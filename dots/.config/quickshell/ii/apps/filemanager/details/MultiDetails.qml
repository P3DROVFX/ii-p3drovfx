pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../views"
import "../FileManagerFormat.js" as Fmt

/**
 * Multi-selection contextual details view matching Details.tsx:MultiDetails.
 *
 * Renders up to 3 fanned preview cards with unclipped drop shadows underneath
 * each card, spatial fan/entrance animations, centered 88px expressive count
 * digits, composition bar, and real Compress to .zip action.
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

    // Fanned 3-card preview stack with unclipped shadows + spatial entrance
    Item {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 8
        implicitWidth: 230
        implicitHeight: 190

        Repeater {
            model: root.stackItems

            delegate: Item {
                id: cardSlot
                required property var modelData
                required property int index

                readonly property real offsetIdx: index - (root.stackItems.length - 1) / 2.0
                readonly property bool isDir: !!(modelData?.isDir || modelData?.kind === "folder")
                readonly property real targetX: 40 + offsetIdx * 44
                readonly property real targetY: 20 + Math.abs(offsetIdx) * 12

                property bool entered: FileManagerStyle.reducedMotion

                width: 150
                height: 150
                x: entered ? targetX : 40
                y: entered ? targetY : (targetY + 14)
                z: index === Math.floor(root.stackItems.length / 2) ? 3 : 1
                opacity: entered ? 1.0 : 0.0
                scale: entered ? 1.0 : 0.88

                Component.onCompleted: {
                    if (!FileManagerStyle.reducedMotion)
                        enterTimer.start();
                }

                Timer {
                    id: enterTimer
                    interval: Math.max(1, cardSlot.index * 45)
                    repeat: false
                    onTriggered: cardSlot.entered = true
                }

                Behavior on x {
                    enabled: !FileManagerStyle.reducedMotion
                    NumberAnimation {
                        duration: 500
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                    }
                }
                Behavior on y {
                    enabled: !FileManagerStyle.reducedMotion
                    NumberAnimation {
                        duration: 500
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                    }
                }
                Behavior on scale {
                    enabled: !FileManagerStyle.reducedMotion
                    NumberAnimation {
                        duration: 460
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                    }
                }
                Behavior on opacity {
                    enabled: !FileManagerStyle.reducedMotion
                    NumberAnimation { duration: 220 }
                }

                // Unclipped drop shadow underneath each card (matching Details.tsx shadow-[0_10px_24px_rgba(0,0,0,.35)])
                // Uses RectangularShadow directly so it remains visible even when shell popup transparency is on.
                RectangularShadow {
                    anchors.fill: cardSurface
                    radius: cardSurface.radius
                    blur: 24
                    spread: 0
                    offset: Qt.vector2d(0, 10)
                    color: Qt.rgba(0, 0, 0, 0.34)
                    cached: true
                }

                ClippingRectangle {
                    id: cardSurface
                    anchors.fill: parent
                    radius: 24
                    color: FileManagerStyle.colSurfaceHighest

                    FolderArt {
                        visible: cardSlot.isDir
                        anchors.centerIn: parent
                        width: 110
                        height: 88
                        item: cardSlot.modelData
                        customIcon: root.store?.folderCustomIcon(cardSlot.modelData?.path ?? "") ?? ""
                        customHue: root.store?.folderCustomHue(cardSlot.modelData?.path ?? "") ?? ""
                    }

                    FileThumb {
                        visible: !cardSlot.isDir
                        anchors.fill: parent
                        item: cardSlot.modelData
                        thumbBucket: 256
                        radius: 24
                    }
                }
            }
        }
    }

    // 88px count digits + centered summary
    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: 8
        spacing: 2

        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: String((root.items ?? []).length)
            font.family: FileManagerStyle.fontDigits
            font.pixelSize: 88
            font.weight: Font.Bold
            font.variableAxes: FileManagerStyle.axesDigits
            lineHeight: 0.88
            color: FileManagerStyle.colOnSurface
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: 4
            horizontalAlignment: Text.AlignHCenter
            text: Translation.tr("items selected")
            font.pixelSize: 15
            font.weight: Font.Bold
            font.variableAxes: FileManagerStyle.axesRound
            color: FileManagerStyle.colOnSurface
        }

        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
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
