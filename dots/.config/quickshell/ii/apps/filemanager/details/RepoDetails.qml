pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Git Repositories contextual details skeleton (fully populated with GitService in Phase 9).
 */
ColumnLayout {
    id: root

    required property var store

    readonly property var tracked: root.store?.trackedRepos ?? []

    Layout.fillWidth: true
    spacing: 0

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 168
        radius: 28
        color: FileManagerStyle.colPrimaryContainer

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 4

            StyledText {
                text: Translation.tr("REPOSITORIES")
                font.pixelSize: 10
                font.weight: Font.Bold
                font.variableAxes: FileManagerStyle.axesCaption
                opacity: 0.78
                color: FileManagerStyle.colOnPrimaryContainer
            }

            StyledText {
                text: String(root.tracked.length)
                font.family: FileManagerStyle.fontDigits
                font.pixelSize: 64
                font.weight: Font.Bold
                font.variableAxes: FileManagerStyle.axesDigits
                color: FileManagerStyle.colOnPrimaryContainer
            }

            StyledText {
                text: Translation.tr("tracked local repositories")
                font.pixelSize: 14
                font.weight: Font.Bold
                font.variableAxes: FileManagerStyle.axesWide
                color: FileManagerStyle.colOnPrimaryContainer
            }
        }
    }

    DetailsSectionTitle {
        visible: root.tracked.length > 0
        title: Translation.tr("Tracked folders")
    }

    ColumnLayout {
        visible: root.tracked.length > 0
        Layout.fillWidth: true
        spacing: 4

        Repeater {
            model: root.tracked
            delegate: RippleButton {
                id: rpBtn
                required property string modelData
                Layout.fillWidth: true
                implicitHeight: 44
                buttonRadius: 14
                padding: 0
                colBackground: FileManagerStyle.colSurfaceHighest
                colBackgroundHover: FileManagerStyle.colLayer2Hover
                onClicked: root.store.navigate(modelData)

                contentItem: Item {
                    anchors.fill: parent
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8
                        MaterialSymbol { text: "book_2"; iconSize: 18; color: FileManagerStyle.colPrimary }
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: rpBtn.modelData.replace(/\/+$/, "").split("/").pop() || rpBtn.modelData
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: FileManagerStyle.colOnSurface
                        }
                        MaterialSymbol { text: "chevron_right"; iconSize: 18; color: FileManagerStyle.colSubtext }
                    }
                }
            }
        }
    }
}
