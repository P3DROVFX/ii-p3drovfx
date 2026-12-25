pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/** The announcement, shown once when an update turns up. The card is UpdateExpanded. */
Item {
    id: root
    anchors.fill: parent

    property bool isExpanded: false
    // 0 is "unknown" (offline, rate-limited, not a GitHub remote), not "level".
    readonly property int behind: ShellUpdates.commitsBehind
    readonly property string target: "%1 · %2".arg(ShellUpdates.forkLabel(ShellUpdates.activeFork))
        .arg(ShellUpdates.activeBranch)
    readonly property string headline: root.behind > 0
        ? (root.behind === 1 ? Translation.tr("1 new commit") : Translation.tr("%1 new commits").arg(root.behind))
        : Translation.tr("Update available")

    // ── Contracted: the announcement ─────────────────────────────────────────
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 14
        spacing: 10
        visible: !root.isExpanded

        MaterialSymbol {
            Layout.alignment: Qt.AlignVCenter
            text: "deployed_code_update"
            iconSize: Math.max(14, Math.min(20, root.height - 12))
            color: Appearance.colors.colPrimary
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: -2

            StyledText {
                Layout.fillWidth: true
                text: root.headline
                elide: Text.ElideRight
                font.family: Appearance.font.family.title
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.Bold
                color: Appearance.colors.colOnLayer0
            }

            StyledText {
                Layout.fillWidth: true
                text: root.target
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colSubtext
            }
        }
    }
}
