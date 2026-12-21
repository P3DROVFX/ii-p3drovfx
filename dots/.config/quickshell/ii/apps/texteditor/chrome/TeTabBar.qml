pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.texteditor

/**
 * Top tab strip merging active tab seamlessly into TeToolbar via RoundCorner (§8.1).
 */
Item {
    id: root

    required property TeStore store
    signal closeWindowRequested()

    readonly property bool firstTabActive: !store.settingsTabActive
        && store.documents.length > 0
        && store.documents[0].docId === store.activeDocId

    implicitHeight: TeStyle.tabBarHeight

    RowLayout {
        anchors.fill: parent
        spacing: 6

        // ── Scrollable tabs list (no extra gap before Settings tab) ─────
        Item {
            id: tabsSlot
            Layout.fillHeight: true
            Layout.preferredWidth: Math.min(tabList.contentWidth, Math.max(180, root.width - 360))
            Layout.maximumWidth: Math.max(180, root.width - 360)
            clip: tabList.contentWidth > width

            // Double-click empty area creates Untitled (§8.1)
            MouseArea {
                anchors.fill: parent
                onDoubleClicked: root.store.newDocument("")
            }

            ListView {
                id: tabList
                anchors.fill: parent
                orientation: ListView.Horizontal
                spacing: 4
                clip: contentWidth > width
                boundsBehavior: Flickable.StopAtBounds
                model: root.store.documents

                onCountChanged: {
                    const idx = root.store.indexOfDocId(root.store.activeDocId);
                    if (idx >= 0)
                        positionViewAtIndex(idx, ListView.Contain);
                }

                Connections {
                    target: root.store
                    function onActiveDocIdChanged(): void {
                        const idx = root.store.indexOfDocId(root.store.activeDocId);
                        if (idx >= 0)
                            tabList.positionViewAtIndex(idx, ListView.Contain);
                    }
                }

                delegate: Item {
                    id: tabItem
                    required property var modelData
                    required property int index

                    readonly property bool isFirst: index === 0
                    readonly property bool isActive: !root.store.settingsTabActive && root.store.activeDocId === modelData.docId
                    readonly property bool isDirty: Boolean(modelData.dirty)

                    height: tabList.height
                    width: Math.max(120, Math.min(240, tabRow.implicitWidth + 24))
                    z: isActive ? 2 : 1

                    HoverHandler { id: tabHover }

                    // Concave bottom corners joining the active tab to TeToolbar
                    RoundCorner {
                        visible: tabItem.isActive && !tabItem.isFirst && TeStyle.roundingScale > 0
                        corner: RoundCorner.CornerEnum.BottomRight
                        implicitSize: 16
                        color: TeStyle.colPane
                        anchors.right: tabBg.left
                        anchors.bottom: tabBg.bottom
                    }

                    RoundCorner {
                        visible: tabItem.isActive && TeStyle.roundingScale > 0
                        corner: RoundCorner.CornerEnum.BottomLeft
                        implicitSize: 16
                        color: TeStyle.colPane
                        anchors.left: tabBg.right
                        anchors.bottom: tabBg.bottom
                    }

                    Item {
                        id: tabBg
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: tabItem.isActive ? TeStyle.tabBarHeight : 36
                        anchors.bottomMargin: tabItem.isActive ? 0 : 4

                        // Inactive hover background
                        Rectangle {
                            anchors.fill: parent
                            radius: TeStyle.radiusTabInactive
                            color: Qt.alpha(TeStyle.colPane, 0.5)
                            opacity: (!tabItem.isActive && tabHover.hovered) ? 1.0 : 0.0
                            Behavior on opacity {
                                enabled: !TeStyle.reducedMotion
                                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                            }
                        }

                        // Active tab background
                        Rectangle {
                            anchors.fill: parent
                            topLeftRadius: TeStyle.radiusTab
                            topRightRadius: TeStyle.radiusTab
                            bottomLeftRadius: 0
                            bottomRightRadius: 0
                            color: TeStyle.colPane
                            opacity: tabItem.isActive ? 1.0 : 0.0
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mouse => {
                                if (mouse.button === Qt.MiddleButton)
                                    root.store.closeTab(tabItem.modelData.docId, false);
                                else
                                    root.store.switchTab(tabItem.modelData.docId);
                            }
                        }

                        RowLayout {
                            id: tabRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 12
                            anchors.rightMargin: 6
                            spacing: 6

                            MaterialSymbol {
                                width: 18
                                height: 18
                                iconSize: 18
                                text: tabItem.modelData.isEmptyTab ? "add_notes" : "description"
                                fill: tabItem.isActive ? 1 : 0
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                color: tabItem.isActive ? TeStyle.colPrimary : TeStyle.colSubtext
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: tabItem.modelData.displayName
                                elide: Text.ElideMiddle
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeButton
                                font.weight: tabItem.isActive ? Font.DemiBold : Font.Medium
                                font.variableAxes: tabItem.isActive ? TeStyle.axesDemiBold : TeStyle.axesMain
                                color: tabItem.isActive ? TeStyle.colOnPane : TeStyle.colSubtext
                            }

                            // Dirty dot (8 px, colTertiary)
                            Rectangle {
                                visible: tabItem.isDirty
                                implicitWidth: 8
                                implicitHeight: 8
                                radius: 4
                                color: TeStyle.colTertiary
                            }

                            TeIconButton {
                                symbol: "close"
                                iconSize: 16
                                variant: "ghost"
                                implicitWidth: TeStyle.closeTabButtonSize
                                implicitHeight: TeStyle.closeTabButtonSize
                                tooltip: Translation.tr("Close tab (Ctrl+W)")
                                opacity: tabItem.isActive ? 0.85 : (tabHover.hovered ? 0.75 : 0.0)
                                enabled: opacity > 0.1
                                onClicked: root.store.closeTab(tabItem.modelData.docId, false)
                            }
                        }
                    }
                }
            }
        }

        // ── Optional Settings tab ───────────────────────────────────────
        Item {
            id: settingsTab
            visible: root.store.settingsTabOpen
            Layout.alignment: Qt.AlignBottom
            implicitHeight: root.store.settingsTabActive ? TeStyle.tabBarHeight : 36
            implicitWidth: settingsTabRow.implicitWidth + 24

            HoverHandler { id: settingsHover }

            RoundCorner {
                visible: root.store.settingsTabActive && TeStyle.roundingScale > 0
                corner: RoundCorner.CornerEnum.BottomRight
                implicitSize: 16
                color: TeStyle.colPane
                anchors.right: settingsBg.left
                anchors.bottom: settingsBg.bottom
            }

            RoundCorner {
                visible: root.store.settingsTabActive && TeStyle.roundingScale > 0
                corner: RoundCorner.CornerEnum.BottomLeft
                implicitSize: 16
                color: TeStyle.colPane
                anchors.left: settingsBg.right
                anchors.bottom: settingsBg.bottom
            }

            Rectangle {
                id: settingsBg
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: root.store.settingsTabActive ? 0 : 4
                height: root.store.settingsTabActive ? TeStyle.tabBarHeight : 36
                topLeftRadius: TeStyle.radiusTab
                topRightRadius: TeStyle.radiusTab
                bottomLeftRadius: root.store.settingsTabActive ? 0 : TeStyle.radiusTabInactive
                bottomRightRadius: root.store.settingsTabActive ? 0 : TeStyle.radiusTabInactive
                color: root.store.settingsTabActive
                    ? TeStyle.colPane
                    : (settingsHover.hovered ? Qt.alpha(TeStyle.colPane, 0.5) : "transparent")

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => {
                        if (mouse.button === Qt.MiddleButton)
                            root.store.closeSettingsTab();
                        else
                            root.store.openSettingsTab();
                    }
                }

                RowLayout {
                    id: settingsTabRow
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 12
                    anchors.rightMargin: 6
                    spacing: 6

                    MaterialSymbol {
                        width: 18
                        height: 18
                        iconSize: 18
                        text: "settings"
                        fill: root.store.settingsTabActive ? 1 : 0
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        color: root.store.settingsTabActive ? TeStyle.colPrimary : TeStyle.colSubtext
                    }

                    StyledText {
                        text: Translation.tr("Settings")
                        font.family: TeStyle.fontMain
                        font.pixelSize: TeStyle.sizeButton
                        font.weight: root.store.settingsTabActive ? Font.DemiBold : Font.Medium
                        color: root.store.settingsTabActive ? TeStyle.colOnPane : TeStyle.colSubtext
                    }

                    TeIconButton {
                        symbol: "close"
                        iconSize: 16
                        variant: "ghost"
                        implicitWidth: TeStyle.closeTabButtonSize
                        implicitHeight: TeStyle.closeTabButtonSize
                        tooltip: Translation.tr("Close settings")
                        onClicked: root.store.closeSettingsTab()
                    }
                }
            }
        }

        // ── New tab (+) ─────────────────────────────────────────────────
        TeIconButton {
            Layout.alignment: Qt.AlignVCenter
            symbol: "add"
            iconSize: 20
            variant: "ghost"
            implicitWidth: 36
            implicitHeight: 36
            tooltip: Translation.tr("New tab (Ctrl+N)")
            onClicked: root.store.newDocument("")
        }

        // Spacer pushes Focus + Close to the right (matching prototype)
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            MouseArea {
                anchors.fill: parent
                onDoubleClicked: root.store.newDocument("")
            }
        }

        // ── Focus mode button ───────────────────────────────────────────
        TeButton {
            Layout.alignment: Qt.AlignVCenter
            symbol: "center_focus_strong"
            iconSize: 18
            label: Translation.tr("Focus")
            variant: "control"
            implicitHeight: 40
            sidePadding: 14
            onClicked: root.store.toggleFocusMode()
        }

        // ── Close window button ─────────────────────────────────────────
        TeIconButton {
            Layout.alignment: Qt.AlignVCenter
            symbol: "close"
            iconSize: 20
            variant: "control"
            implicitWidth: 40
            implicitHeight: 40
            tooltip: Translation.tr("Close window")
            onClicked: root.closeWindowRequested()
        }
    }
}
