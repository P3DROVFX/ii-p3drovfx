pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../views"
import "../FileManagerFormat.js" as Fmt

/**
 * Recently Added Timeline Bento Block matching Home.tsx:Recent.
 *
 * Displays real recently used/modified files from FileManagerService.loadRecent()
 * along a vertical timeline with 22px Google Sans Flex clock digits.
 */
ClippingRectangle {
    id: root

    required property var store
    property int paneIndex: 0

    property var recentList: []

    function refreshRecent(): void {
        FileManagerService.loadRecent(7, res => {
            if (!root)
                return;
            if (res && res.ok && Array.isArray(res.items)) {
                root.recentList = res.items;
                FileManagerService.requestThumbs(res.items);
            }
        });
    }

    Component.onCompleted: root.refreshRecent()

    Connections {
        target: FileManagerService
        function onDirectoryMutated() {
            root.refreshRecent();
        }
    }
    radius: 28
    color: FileManagerStyle.colSurfaceContainer

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        anchors.topMargin: 18
        anchors.bottomMargin: 0
        spacing: 10

        RowLayout {
            Layout.fillWidth: true

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Recently added")
                elide: Text.ElideRight
                font.pixelSize: 15
                font.weight: Font.Bold
                font.variableAxes: FileManagerStyle.axesRound
                color: FileManagerStyle.colOnSurface
            }

            RippleButton {
                implicitHeight: 30
                implicitWidth: linkRow.implicitWidth + 18
                buttonRadius: 15
                padding: 0
                colBackground: "transparent"
                colBackgroundHover: Qt.alpha(FileManagerStyle.colPrimary, 0.12)
                onClicked: root.store.navigate("recent", root.paneIndex)

                contentItem: Item {
                    anchors.fill: parent
                    Row {
                        id: linkRow
                        anchors.centerIn: parent
                        spacing: 2
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Recent"); font.pixelSize: 12; font.weight: Font.Bold; color: FileManagerStyle.colPrimary }
                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "chevron_right"; iconSize: 17; color: FileManagerStyle.colPrimary }
                    }
                }
            }
        }

        // Empty fallback
        StyledText {
            visible: root.recentList.length === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            text: Translation.tr("No recent files yet")
            font.pixelSize: 13
            color: FileManagerStyle.colSubtext
        }

        // Scrollable clock-digit timeline
        Flickable {
            visible: root.recentList.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: tlCol.implicitHeight + 12
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            // Vertical timeline bar
            Rectangle {
                visible: root.recentList.length > 1
                x: 61
                y: 14
                width: 2
                height: Math.max(0, tlCol.implicitHeight - 28)
                radius: 1
                color: Qt.alpha(FileManagerStyle.colOnSurface, 0.12)
            }

            ColumnLayout {
                id: tlCol
                width: parent.width
                spacing: 4

                Repeater {
                    model: root.recentList

                    delegate: RippleButton {
                        id: recRow
                        required property var modelData
                        readonly property var hTok: FileManagerStyle.hueTokens(Fmt.hueForItem(modelData))

                        Layout.fillWidth: true
                        implicitHeight: 46
                        buttonRadius: 15
                        padding: 0
                        colBackground: "transparent"
                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                        onClicked: {
                            const p = String(modelData.path ?? "");
                            const sl = p.lastIndexOf("/");
                            if (sl > 0) {
                                root.store.navigate(p.slice(0, sl), root.paneIndex);
                                root.store.setSel([p], p, root.paneIndex);
                            }
                        }

                        contentItem: Item {
                            anchors.fill: parent

                            RowLayout {
                                anchors.fill: parent
                                anchors.rightMargin: 8
                                spacing: 10

                                StyledText {
                                    Layout.preferredWidth: 46
                                    horizontalAlignment: Text.AlignRight
                                    text: Fmt.fmtClock(recRow.modelData?.mtime ?? 0)
                                    font.family: FileManagerStyle.fontDigits
                                    font.pixelSize: 20
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesDigits
                                    color: recRow.hovered ? FileManagerStyle.colPrimary : FileManagerStyle.colOnSurfaceVariant
                                }

                                Rectangle {
                                    width: 12
                                    height: 12
                                    radius: 6
                                    color: FileManagerStyle.colSurfaceContainer

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: 2
                                        radius: 4
                                        color: recRow.hTok.accent
                                    }
                                }

                                FileThumb {
                                    Layout.preferredWidth: 34
                                    Layout.preferredHeight: 34
                                    item: recRow.modelData
                                    thumbBucket: 128
                                    radius: 10
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    StyledText {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: String(recRow.modelData?.name ?? "")
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        color: FileManagerStyle.colOnSurface
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: {
                                            const p = String(recRow.modelData?.path ?? "");
                                            const sl = p.lastIndexOf("/");
                                            const par = sl > 0 ? p.slice(0, sl).split("/").pop() : "/";
                                            return `${Fmt.fmtAgo(recRow.modelData?.mtime ?? 0)} · ${par}`;
                                        }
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
}
