pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services

Rectangle {
    id: root

    property string currentPage: "home"
    signal pageSelected(string id)

    readonly property var items: [
        { id: "home", label: Translation.tr("Home"), icon: "home" },
        { id: "library", label: Translation.tr("Library"), icon: "video_library" },
        { id: "playlists", label: Translation.tr("Playlists"), icon: "playlist_play" },
        { id: "settings", label: Translation.tr("Settings"), icon: "settings" }
    ]

    implicitHeight: 68
    radius: VideoStyle.radiusLarge
    color: Appearance.colors.colLayer1

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        spacing: 4

        Repeater {
            model: root.items.length

            AbstractButton {
                id: tabBtn
                required property int index
                readonly property var entry: root.items[index]
                readonly property bool selected: entry.id === root.currentPage

                Layout.fillWidth: true
                Layout.fillHeight: true
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                onClicked: root.pageSelected(tabBtn.entry.id)

                contentItem: ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 2

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 52
                        Layout.preferredHeight: 30
                        radius: VideoStyle.pill(height)
                        color: tabBtn.selected
                            ? VideoStyle.colSecondaryContainer
                            : (tabBtn.hovered ? Appearance.colors.colLayer2Hover : "transparent")

                        Behavior on color {
                            enabled: !VideoStyle.reducedMotion
                            ColorAnimation { duration: VideoStyle.durationFast }
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: tabBtn.entry.icon
                            iconSize: 20
                            fill: tabBtn.selected ? 1 : 0
                            color: tabBtn.selected ? VideoStyle.colOnSecondaryContainer : VideoStyle.colSubtext
                        }
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: tabBtn.entry.label
                        font.family: VideoStyle.family
                        font.pixelSize: 11
                        font.variableAxes: tabBtn.selected ? VideoStyle.axesStrong : VideoStyle.axesText
                        color: tabBtn.selected ? VideoStyle.colText : VideoStyle.colSubtext
                    }
                }

                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
        }
    }
}
