pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.waffle.looks

FooterRectangle {
    id: root
    anchors.fill: parent
    implicitHeight: 230
    property bool silentExpanded: false

    function sectionTitle(section) {
        switch (section) {
        case "live": return Translation.tr("Live");
        case "priority": return Translation.tr("Priority");
        case "silent": return Translation.tr("Silent");
        default: return Translation.tr("General");
        }
    }

    ColumnLayout {
        id: contentLayout
        anchors.fill: parent
        anchors.margins: 4

        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.topMargin: 8

            spacing: 8

            WText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignLeft
                elide: Text.ElideRight
                text: Translation.tr("Notifications")
                font.pixelSize: Looks.font.pixelSize.large
            }

            SmallBorderedIconButton {
                icon.name: "alert-snooze"
                checked: Notifications.silent
                onClicked: {
                    Notifications.silent = !Notifications.silent;
                }
            }

            SmallBorderedIconAndTextButton {
                visible: Notifications.list.length > 0
                iconVisible: false
                text: Translation.tr("Clear all")
                onClicked: {
                    Notifications.discardAllNotifications();
                }
            }
        }

        WListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            model: ScriptModel {
                values: Notifications.sectionRows(root.silentExpanded)
                objectProp: "key"
            }
            delegate: Loader {
                id: waffleRow
                required property int index
                required property var modelData
                width: ListView.view.width
                height: implicitHeight
                sourceComponent: modelData?.kind === "header" ? waffleHeaderComponent : waffleGroupComponent

                Component {
                    id: waffleHeaderComponent
                    Item {
                        id: headerItem
                        readonly property string section: waffleRow.modelData?.section ?? "general"
                        readonly property int count: waffleRow.modelData?.count ?? 0
                        readonly property bool isSilent: section === "silent"
                        implicitHeight: headerRow.implicitHeight + (waffleRow.index > 0 ? 12 : 4)

                        RowLayout {
                            id: headerRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            anchors.bottomMargin: 4
                            spacing: 6

                            MouseArea {
                                Layout.fillWidth: true
                                implicitHeight: labelRow.implicitHeight + 4
                                cursorShape: headerItem.isSilent ? Qt.PointingHandCursor : Qt.ArrowCursor
                                enabled: headerItem.isSilent
                                onClicked: {
                                    if (headerItem.isSilent)
                                        root.silentExpanded = !root.silentExpanded;
                                }

                                RowLayout {
                                    id: labelRow
                                    anchors.fill: parent
                                    spacing: 6

                                    WText {
                                        text: root.sectionTitle(headerItem.section)
                                        font.pixelSize: Looks.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: Looks.colors.subfg
                                    }

                                    WText {
                                        text: `(${headerItem.count})`
                                        font.pixelSize: Looks.font.pixelSize.small
                                        color: Looks.colors.subfg
                                    }

                                    WText {
                                        visible: headerItem.isSilent
                                        text: root.silentExpanded ? "▾" : "▸"
                                        font.pixelSize: Looks.font.pixelSize.small
                                        color: Looks.colors.subfg
                                    }

                                    Item { Layout.fillWidth: true }
                                }
                            }

                            SmallBorderedIconAndTextButton {
                                visible: headerItem.isSilent && headerItem.count > 0
                                iconVisible: false
                                text: Translation.tr("Clear")
                                onClicked: Notifications.discardSection("silent")
                            }
                        }
                    }
                }

                Component {
                    id: waffleGroupComponent
                    WNotificationGroup {
                        notificationGroup: waffleRow.modelData?.group ?? Notifications.sectionGroupsByKey[waffleRow.modelData?.key]
                    }
                }
            }

            EmptyPlaceholder {
                visible: Notifications.list.length === 0
                anchors.centerIn: parent
            }
        }
    }

    component EmptyPlaceholder: WText {
        horizontalAlignment: Text.AlignHCenter
        text: Translation.tr("No new notifications")
    }
}
