pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.video
import "../../modules/common/video/VideoShortcuts.js" as Shortcuts
import qs.modules.common.widgets
import qs.services

StyledFlickable {
    id: root

    property var session: null
    readonly property var groups: Shortcuts.list()

    contentHeight: bodyCol.implicitHeight + 16
    clip: true

    ColumnLayout {
        id: bodyCol
        width: root.width
        spacing: 10

        Repeater {
            model: root.groups

            ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 4

                StyledText {
                    Layout.topMargin: 4
                    text: Translation.tr(String(modelData.title || ""))
                    font.family: VideoStyle.family
                    font.pixelSize: 12
                    font.variableAxes: VideoStyle.axesStrong
                    color: VideoStyle.colSubtext
                }

                Repeater {
                    model: modelData.items || []

                    Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        height: 40
                        radius: VideoStyle.radiusSmall
                        color: VideoStyle.colField

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 8

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: Translation.tr(String(modelData.label || ""))
                                font.family: VideoStyle.family
                                font.pixelSize: 12
                                font.variableAxes: VideoStyle.axesText
                                color: VideoStyle.colText
                            }

                            Rectangle {
                                height: 24
                                width: keyText.implicitWidth + 14
                                radius: VideoStyle.pill(height)
                                color: VideoStyle.colSecondaryContainer

                                StyledText {
                                    id: keyText
                                    anchors.centerIn: parent
                                    text: String(modelData.keys || "")
                                    font.family: VideoStyle.family
                                    font.pixelSize: 11
                                    font.variableAxes: VideoStyle.axesStrong
                                    color: VideoStyle.colOnSecondaryContainer
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
