pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Pull requests tab matching Expressive File Manager's Repos.tsx:PRsTab.
 */
ColumnLayout {
    id: root

    required property var store
    required property var repo

    readonly property var prs: repo?.prs ?? []

    function fmtAgoMin(mins: int): string {
        const m = Math.max(0, Number(mins || 0));
        if (m < 1) return Translation.tr("just now");
        if (m < 60) return `${m}m`;
        const h = Math.floor(m / 60);
        if (h < 24) return `${h}h`;
        return `${Math.floor(h / 24)}d`;
    }

    spacing: 8

    StyledText {
        visible: root.prs.length === 0
        Layout.fillWidth: true
        Layout.topMargin: 48
        Layout.bottomMargin: 48
        horizontalAlignment: Text.AlignHCenter
        text: Translation.tr("No pull requests yet. Push a branch and open one from the Branches tab.")
        font.pixelSize: 14
        color: FileManagerStyle.colSubtext
    }

    Repeater {
        model: root.prs
        delegate: RippleButton {
            id: prRow
            required property var modelData
            readonly property string st: String(modelData.state || "open")
            readonly property var hue: FileManagerStyle.hueTokens(st === "open" ? "tertiary" : st === "merged" ? "violet" : "secondary")

            Layout.fillWidth: true
            implicitHeight: 64
            buttonRadius: 22
            padding: 0
            colBackground: FileManagerStyle.colSurfaceContainer
            colBackgroundHover: FileManagerStyle.colSurfaceHigh
            onClicked: {
                if (prRow.modelData.url)
                    Qt.openUrlExternally(prRow.modelData.url);
                else if (root.repo?.owner && root.repo.owner !== "local")
                    Qt.openUrlExternally(`https://github.com/${root.repo.owner}/${root.repo.name}/pull/${prRow.modelData.num}`);
            }

            contentItem: RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 12

                Rectangle {
                    implicitWidth: 40
                    implicitHeight: 40
                    radius: 14
                    color: prRow.hue.container
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: prRow.st === "open" ? "call_merge" : prRow.st === "merged" ? "merge" : "draft"
                        iconSize: 21
                        color: prRow.hue.onContainer
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        StyledText {
                            Layout.maximumWidth: Math.max(80, parent.width - 54)
                            elide: Text.ElideRight
                            text: prRow.modelData.title || ""
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnSurface
                        }
                        StyledText {
                            text: `#${prRow.modelData.num}`
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            font.variableAxes: FileManagerStyle.axesCondensed
                            color: FileManagerStyle.colSubtext
                        }
                        Item { Layout.fillWidth: true }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: `${prRow.st} · ${prRow.modelData.from} → ${root.repo?.defaultBranch || "main"} · ${prRow.modelData.author} · ${root.fmtAgoMin(prRow.modelData.when)}`
                        font.pixelSize: 12
                        color: FileManagerStyle.colSubtext
                    }
                }

                StyledText {
                    text: `+${prRow.modelData.add || 0}`
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesCondensed
                    color: FileManagerStyle.colPrimary
                }

                StyledText {
                    text: `−${prRow.modelData.del || 0}`
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesCondensed
                    color: FileManagerStyle.colRose
                }

                RowLayout {
                    spacing: 2
                    MaterialSymbol { text: "chat_bubble"; iconSize: 15; color: FileManagerStyle.colSubtext }
                    StyledText {
                        text: String(prRow.modelData.comments || 0)
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: FileManagerStyle.colSubtext
                    }
                }

                Rectangle {
                    implicitWidth: 10
                    implicitHeight: 10
                    radius: 5
                    color: prRow.modelData.checks === "passing" ? FileManagerStyle.colTertiary
                         : prRow.modelData.checks === "failing" ? FileManagerStyle.colError
                         : FileManagerStyle.colAmber
                }
            }
        }
    }
}
