pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Branches tab with strictly aligned columns and diverging Behind/Ahead bars.
 * Matches Expressive File Manager's Repos.tsx:BranchesTab.
 */
ColumnLayout {
    id: root

    required property var store
    required property var repo

    readonly property var branches: repo?.branches ?? []
    readonly property int maxDelta: {
        let m = 1;
        for (let i = 0; i < branches.length; i++) {
            const b = branches[i];
            if (Number(b.ahead || 0) > m) m = Number(b.ahead || 0);
            if (Number(b.behind || 0) > m) m = Number(b.behind || 0);
        }
        return m;
    }

    function fmtAgoMin(mins: int): string {
        const m = Math.max(0, Number(mins || 0));
        if (m < 1) return Translation.tr("just now");
        if (m < 60) return `${m}m`;
        const h = Math.floor(m / 60);
        if (h < 24) return `${h}h`;
        return `${Math.floor(h / 24)}d`;
    }

    function submitNewBranch(): void {
        const clean = newBranchInput.text.trim().replace(/\s+/g, "-");
        if (!clean) return;
        GitService.createBranch(root.repo.id, clean, res => {
            if (res && res.ok) {
                newBranchInput.text = "";
                root.store.showToast(Translation.tr("Created branch %1").arg(clean), "account_tree", "", null);
            } else {
                root.store.showToast(String(res?.error || Translation.tr("Failed to create branch")), "error", "", null);
            }
        });
    }

    spacing: 8

    // New branch form
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 52
        radius: 20
        color: FileManagerStyle.colSurfaceContainer

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 8
            spacing: 10

            MaterialSymbol { text: "add_link"; iconSize: 20; color: FileManagerStyle.colPrimary }

            StyledTextInput {
                id: newBranchInput
                Layout.fillWidth: true
                font.pixelSize: 14
                font.variableAxes: FileManagerStyle.axesCondensed
                onAccepted: root.submitNewBranch()

                StyledText {
                    visible: newBranchInput.text.length === 0
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    text: Translation.tr("New branch from %1…").arg(root.repo?.branch || "main")
                    font.pixelSize: 14
                    font.variableAxes: FileManagerStyle.axesCondensed
                    color: FileManagerStyle.colSubtext
                }
            }

            RippleButtonWithIcon {
                implicitHeight: 36
                buttonRadius: 18
                horizontalPadding: 14
                colBackground: FileManagerStyle.colPrimary
                colBackgroundHover: FileManagerStyle.colPrimaryHover
                materialIcon: "add"
                mainText: Translation.tr("Create")
                onClicked: root.submitNewBranch()
            }
        }
    }

    // Column headers (explicit anchors matching every row below)
    Item {
        Layout.fillWidth: true
        Layout.topMargin: 4
        implicitHeight: 20

        StyledText {
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            text: Translation.tr("Branch")
            font.pixelSize: 11
            font.weight: Font.Bold
            color: FileManagerStyle.colSubtext
        }

        StyledText {
            anchors.right: parent.right
            anchors.rightMargin: 16 + 120 + 12
            anchors.verticalCenter: parent.verticalCenter
            width: 220
            horizontalAlignment: Text.AlignHCenter
            text: `${Translation.tr("Behind · Ahead of")} ${root.repo?.defaultBranch || "main"}`
            font.pixelSize: 11
            font.weight: Font.Bold
            color: FileManagerStyle.colSubtext
        }
    }

    Repeater {
        model: root.branches
        delegate: Rectangle {
            id: brRow
            required property var modelData
            readonly property bool isCurrent: modelData.name === root.repo?.branch
            readonly property bool isDefault: modelData.name === root.repo?.defaultBranch
            readonly property color fg: isCurrent ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface

            Layout.fillWidth: true
            implicitHeight: 60
            radius: 20
            color: isCurrent ? FileManagerStyle.colSecondaryContainer : FileManagerStyle.colSurfaceContainer

            // Right-anchored actions column (fixed 120px)
            RowLayout {
                id: actionsCol
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                width: 120
                spacing: 4

                Item { Layout.fillWidth: true }

                RippleButton {
                    visible: !brRow.isCurrent
                    implicitHeight: 34
                    implicitWidth: coLbl.implicitWidth + 24
                    buttonRadius: 17
                    padding: 0
                    colBackground: FileManagerStyle.colSecondaryContainer
                    colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                    onClicked: GitService.checkout(root.repo.id, brRow.modelData.name, res => {
                        if (res && res.ok)
                            root.store.showToast(Translation.tr("Switched to %1").arg(brRow.modelData.name), "account_tree", "", null);
                        else
                            root.store.showToast(String(res?.error || Translation.tr("Checkout failed")), "error", "", null);
                    })
                    contentItem: Item {
                        anchors.fill: parent
                        StyledText {
                            id: coLbl
                            anchors.centerIn: parent
                            text: Translation.tr("Checkout")
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnSecondaryContainer
                        }
                    }
                }

                RippleButton {
                    visible: !brRow.modelData.protected && Number(brRow.modelData.ahead || 0) > 0 && root.repo?.owner !== "local"
                    implicitWidth: 36
                    implicitHeight: 36
                    buttonRadius: 18
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: FileManagerStyle.colLayer2Hover
                    onClicked: Qt.openUrlExternally(`https://github.com/${root.repo.owner}/${root.repo.name}/compare/${brRow.modelData.name}?expand=1`)
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "merge"; iconSize: 19; color: brRow.fg }
                    StyledToolTip { requireOverlay: false; text: Translation.tr("Open pull request") }
                }
            }

            // Middle-anchored diverging Behind | Ahead column (fixed 220px)
            RowLayout {
                id: barsCol
                anchors.right: actionsCol.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 220
                spacing: 6

                StyledText {
                    Layout.preferredWidth: 26
                    Layout.minimumWidth: 26
                    Layout.maximumWidth: 26
                    horizontalAlignment: Text.AlignRight
                    text: String(brRow.modelData.behind || 0)
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: brRow.fg
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: 12
                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: Math.round(parent.width * (Number(brRow.modelData.behind || 0) / root.maxDelta))
                        topLeftRadius: 6
                        bottomLeftRadius: 6
                        topRightRadius: 3
                        bottomRightRadius: 3
                        color: FileManagerStyle.colAmber
                    }
                }

                Rectangle {
                    implicitWidth: 2
                    implicitHeight: 20
                    radius: 1
                    color: Qt.rgba(FileManagerStyle.colOnSurface.r, FileManagerStyle.colOnSurface.g, FileManagerStyle.colOnSurface.b, 0.3)
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: 12
                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: Math.round(parent.width * (Number(brRow.modelData.ahead || 0) / root.maxDelta))
                        topLeftRadius: 3
                        bottomLeftRadius: 3
                        topRightRadius: 6
                        bottomRightRadius: 6
                        color: FileManagerStyle.colPrimary
                    }
                }

                StyledText {
                    Layout.preferredWidth: 26
                    Layout.minimumWidth: 26
                    Layout.maximumWidth: 26
                    text: String(brRow.modelData.ahead || 0)
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: brRow.fg
                }
            }

            // Left-anchored Branch icon + name column (fills remaining width)
            RowLayout {
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.right: barsCol.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12

                MaterialSymbol {
                    text: brRow.modelData.protected ? "shield" : "account_tree"
                    iconSize: 20
                    color: brRow.isCurrent ? brRow.fg : FileManagerStyle.colOnSurfaceVariant
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        StyledText {
                            Layout.maximumWidth: Math.max(60, parent.width - 100)
                            elide: Text.ElideRight
                            text: brRow.modelData.name
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesCondensed
                            color: brRow.fg
                        }
                        Rectangle {
                            visible: brRow.isCurrent
                            implicitHeight: 18
                            implicitWidth: curLbl.implicitWidth + 14
                            radius: 9
                            color: FileManagerStyle.colPrimary
                            StyledText {
                                id: curLbl
                                anchors.centerIn: parent
                                text: Translation.tr("current")
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: FileManagerStyle.colOnPrimary
                            }
                        }
                        Rectangle {
                            visible: brRow.isDefault
                            implicitHeight: 18
                            implicitWidth: defLbl.implicitWidth + 14
                            radius: 9
                            color: Qt.rgba(FileManagerStyle.colOnSurface.r, FileManagerStyle.colOnSurface.g, FileManagerStyle.colOnSurface.b, 0.1)
                            StyledText {
                                id: defLbl
                                anchors.centerIn: parent
                                text: Translation.tr("default")
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: brRow.fg
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }

                    StyledText {
                        text: root.fmtAgoMin(brRow.modelData.last)
                        font.pixelSize: 12
                        opacity: 0.75
                        color: brRow.fg
                    }
                }
            }
        }
    }
}
