pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Material 3 Expressive tab bar matching Expressive File Manager's TopBar.tsx:
 *   - Active tab merges seamlessly into the Toolbar below with inverted bottom corners (RoundCorner)
 *   - Inactive tabs render as floating pills with hover-revealed close button
 *   - Split-pane tabs show both pane locations separated by a vertical divider
 *   - Right side: Split / Dual pane morphing pill + morphing circle -> cookie7 window close button
 */
Item {
    id: root

    required property var store
    signal closeWindowRequested()

    readonly property bool split: root.store?.splitActive ?? false

    implicitHeight: 52

    RowLayout {
        anchors.fill: parent
        spacing: 4

        // ── Tabs strip ──────────────────────────────────────────────────
        Row {
            id: tabsRow
            Layout.alignment: Qt.AlignBottom
            spacing: 4

            Repeater {
                model: root.store?.tabs ?? []

                delegate: Item {
                    id: tabItem
                    required property var modelData
                    required property int index

                    readonly property bool isFirst: index === 0
                    readonly property bool isActive: root.store.activeTabId === modelData.id
                    readonly property var panesList: modelData.panes ?? []

                    implicitHeight: isActive ? 46 : 40
                    implicitWidth: Math.min(240, tabInner.implicitWidth + 24)
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: isActive ? 0 : 6
                    z: isActive ? 2 : 1

                    HoverHandler {
                        id: tabHover
                    }

                    // Inverted concave bottom corners joining the Toolbar seamlessly
                    RoundCorner {
                        visible: tabItem.isActive && !tabItem.isFirst && Appearance.rounding.scale > 0
                        corner: RoundCorner.CornerEnum.BottomRight
                        implicitSize: 16
                        color: FileManagerStyle.colSurfaceLow
                        anchors.right: tabBg.left
                        anchors.bottom: tabBg.bottom
                    }

                    RoundCorner {
                        visible: tabItem.isActive && Appearance.rounding.scale > 0
                        corner: RoundCorner.CornerEnum.BottomLeft
                        implicitSize: 16
                        color: FileManagerStyle.colSurfaceLow
                        anchors.left: tabBg.right
                        anchors.bottom: tabBg.bottom
                    }

                    Item {
                        id: tabBg
                        anchors.fill: parent

                        readonly property real tabR: Math.round(20 * Appearance.rounding.scale)

                        // Separate opacity layers prevent RGB-through-black color flashing on hover/click
                        Rectangle {
                            anchors.fill: parent
                            topLeftRadius: tabBg.tabR
                            topRightRadius: tabBg.tabR
                            bottomLeftRadius: tabItem.isActive ? 0 : tabBg.tabR
                            bottomRightRadius: tabItem.isActive ? 0 : tabBg.tabR
                            color: tabMouse.pressed ? FileManagerStyle.colLayer2Active : FileManagerStyle.colLayer2
                            opacity: (!tabItem.isActive && (tabHover.hovered || tabMouse.pressed)) ? 1.0 : 0.0

                            Behavior on opacity {
                                enabled: !FileManagerStyle.reducedMotion
                                NumberAnimation { duration: 130; easing.type: Easing.OutCubic }
                            }
                        }

                        Rectangle {
                            anchors.fill: parent
                            topLeftRadius: tabBg.tabR
                            topRightRadius: tabBg.tabR
                            bottomLeftRadius: 0
                            bottomRightRadius: 0
                            color: FileManagerStyle.colSurfaceLow
                            opacity: tabItem.isActive ? 1.0 : 0.0

                            Behavior on opacity {
                                enabled: !FileManagerStyle.reducedMotion
                                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                            }
                        }

                        MouseArea {
                            id: tabMouse
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mouse => {
                                if (mouse.button === Qt.MiddleButton)
                                    root.store.closeTab(tabItem.modelData.id);
                                else
                                    root.store.switchTab(tabItem.modelData.id);
                            }
                        }

                        RowLayout {
                            id: tabInner
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: tabItem.isActive ? -2 : 0
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 14
                            anchors.rightMargin: 6
                            spacing: 6

                            Repeater {
                                model: tabItem.panesList

                                delegate: RowLayout {
                                    id: paneEntry
                                    required property var modelData
                                    required property int index
                                    readonly property string pLoc: {
                                        const hist = modelData.history ?? [];
                                        const i = Math.max(0, Math.min(modelData.idx ?? 0, hist.length - 1));
                                        return hist[i] || "home";
                                    }
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Rectangle {
                                        visible: paneEntry.index > 0
                                        implicitWidth: 2
                                        implicitHeight: 16
                                        radius: 1
                                        color: Qt.alpha(FileManagerStyle.colOnSurface, 0.25)
                                    }

                                    MaterialSymbol {
                                        text: root.store.locationIcon(paneEntry.pLoc)
                                        iconSize: 18
                                        fill: 1
                                        color: tabItem.isActive
                                            ? FileManagerStyle.colPrimary
                                            : FileManagerStyle.colOnSurfaceVariant
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        Layout.maximumWidth: tabItem.panesList.length > 1 ? 82 : 160
                                        text: Translation.tr(root.store.locationLabel(paneEntry.pLoc))
                                        elide: Text.ElideRight
                                        font.pixelSize: 14
                                        font.variableAxes: FileManagerStyle.axesRound
                                        font.weight: tabItem.isActive ? Font.Bold : Font.Medium
                                        color: tabItem.isActive
                                            ? FileManagerStyle.colOnSurface
                                            : FileManagerStyle.colOnSurfaceVariant
                                    }
                                }
                            }

                            RippleButton {
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: 14
                                opacity: tabItem.isActive ? 0.8 : (tabHover.hovered ? 0.7 : 0.0)
                                enabled: opacity > 0.1
                                colBackground: "transparent"
                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                                onClicked: root.store.closeTab(tabItem.modelData.id)

                                Behavior on opacity {
                                    enabled: !FileManagerStyle.reducedMotion
                                    animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
                                }

                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "close"
                                    iconSize: 16
                                    color: FileManagerStyle.colOnSurface
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── New tab (+) button ──────────────────────────────────────────
        RippleButton {
            Layout.alignment: Qt.AlignBottom
            Layout.bottomMargin: 6
            Layout.leftMargin: 4
            implicitWidth: 36
            implicitHeight: 36
            buttonRadius: 18
            colBackground: "transparent"
            colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
            onClicked: root.store.newTab("home")

            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "add"
                iconSize: 20
                color: FileManagerStyle.colOnSurfaceVariant
            }

            StyledToolTip {
                text: Translation.tr("New tab (Ctrl+T)")
            }
        }

        Item { Layout.fillWidth: true }

        // ── Split / Dual pane toggle button ─────────────────────────────
        RippleButton {
            id: splitBtn
            Layout.alignment: Qt.AlignBottom
            Layout.bottomMargin: 6
            implicitHeight: 40
            implicitWidth: splitRow.implicitWidth + 32
            padding: 0
            toggled: root.split
            buttonRadius: root.split ? 14 : 20
            colBackground: FileManagerStyle.colLayer2
            colBackgroundHover: FileManagerStyle.colLayer2Hover
            colBackgroundToggled: FileManagerStyle.colTertiaryContainer
            colBackgroundToggledHover: FileManagerStyle.colTertiaryContainerHover
            onClicked: root.store.toggleSplit()

            Behavior on buttonRadius {
                enabled: !FileManagerStyle.reducedMotion
                animation: FileManagerStyle.motionSmall.numberAnimation.createObject(this)
            }

            StyledToolTip {
                text: root.split ? Translation.tr("Dual pane (Ctrl+S)") : Translation.tr("Split view (Ctrl+S)")
            }

            contentItem: Item {
                anchors.fill: parent

                Row {
                    id: splitRow
                    anchors.centerIn: parent
                    spacing: 8

                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.split ? "view_column_2" : "splitscreen_right"
                        iconSize: 20
                        fill: 1
                        color: root.split
                            ? FileManagerStyle.colOnTertiaryContainer
                            : FileManagerStyle.colOnSurface
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.split ? Translation.tr("Dual pane") : Translation.tr("Split")
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        font.variableAxes: FileManagerStyle.axesRound
                        color: root.split
                            ? FileManagerStyle.colOnTertiaryContainer
                            : FileManagerStyle.colOnSurface
                    }
                }
            }
        }

        // ── Window Close button (circle -> cookie7 morph on hover) ──────
        Item {
            id: closeWrap
            readonly property bool hovered: closeHover.hovered
            Layout.alignment: Qt.AlignBottom
            Layout.bottomMargin: 4
            Layout.leftMargin: 4
            implicitWidth: 44
            implicitHeight: 44

            HoverHandler {
                id: closeHover
            }

            scale: closeMouse.pressed ? 0.94 : (closeHover.hovered ? 1.03 : 1.0)
            Behavior on scale {
                enabled: !FileManagerStyle.reducedMotion
                animation: FileManagerStyle.motionSmall.numberAnimation.createObject(this)
            }

            MaterialShapeWrappedMaterialSymbol {
                anchors.centerIn: parent
                shape: closeHover.hovered ? MaterialShape.Shape.Cookie7Sided : MaterialShape.Shape.Circle
                text: "close"
                iconSize: 22
                padding: 11
                color: closeHover.hovered ? FileManagerStyle.colRoseContainer : FileManagerStyle.colLayer2
                colSymbol: closeHover.hovered ? FileManagerStyle.colOnRoseContainer : FileManagerStyle.colOnSurface
            }

            MouseArea {
                id: closeMouse
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.closeWindowRequested()
            }

            StyledToolTip {
                extraVisibleCondition: closeHover.hovered
                text: Translation.tr("Close")
            }
        }
    }
}
