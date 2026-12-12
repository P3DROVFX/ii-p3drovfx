pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Settings v2 – Sidebar
 *
 * Structure
 * ─────────
 *  • Fixed outer Rectangle (colLayer0 bg)
 *  • User header button (full-radius, avatar circle + greeting)
 *  • Scrollable group area
 *      For each group:
 *        – Group title label
 *        – Repeater of SidebarNavButton (smart-radius system)
 *
 * The sidebar is fully data-driven via `root.groups` (array of group objects).
 * No page items are hard-coded here.
 *
 * Expected shape of root.groups:
 *   [
 *     {
 *       name: "Look & Feel",
 *       pages: [
 *         { name: "Colors & Themes", icon: "palette", pageIndex: 0 },
 *         ...
 *       ]
 *     },
 *     ...
 *   ]
 *
 * root.currentPage (int) and root.onCurrentPageChanged are expected to live
 * in the parent scope (settings.qml root).
 */
Item {
    id: sidebarRoot

    // ── Public API ─────────────────────────────────────────────────────────
    // Array of group objects – provided by the parent (settings.qml)
    property var groups: []
    property int currentPage: 0
    signal pageSelected(int pageIndex)
    signal pagePressed(int pageIndex)

    // Keep layout independent of the loaded buttons. Only the viewport
    // and a few rows on either side need icons, labels and animations.
    readonly property int rowHeight: 52
    readonly property int rowSpacing: 4
    readonly property int overscan: 3 * sidebarRoot.rowHeight

    // ── Geometry ───────────────────────────────────────────────────────────
    property real sidebarPadding: 10

    // ── Layout ─────────────────────────────────────────────────────────────
    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // ── Pages container rectangle ───────────────────────────────────────
        Rectangle {
            id: sidebarContainer
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Appearance.colors.colLayer0
            radius: Appearance.rounding.windowRounding
            // Scrolled buttons are rounded off by painted corners over the
            // opaque background (see CornerCutouts); a mask layer is only
            // needed when the background is translucent.
            readonly property bool opaqueBackground: Appearance.colors.colLayer0.a >= 1

            layer.enabled: !opaqueBackground
            layer.effect: OpacityMask {
                maskSource: Rectangle {
                    width: sidebarContainer.width
                    height: sidebarContainer.height
                    radius: sidebarContainer.radius
                }
            }

            StyledFlickable {
                id: pagesScrollView
                anchors.fill: parent
                clip: true
                contentHeight: groupsColumn.implicitHeight + topMargin + bottomMargin
                contentWidth: width
                flickableDirection: Flickable.VerticalFlick

                topMargin: 10
                bottomMargin: 10
                leftMargin: 10
                rightMargin: 10

                ColumnLayout {
                    id: groupsColumn
                    width: pagesScrollView.width - pagesScrollView.leftMargin - pagesScrollView.rightMargin
                    spacing: 12   // gap between groups

                    Repeater {
                        id: groupRepeater
                        model: sidebarRoot.groups

                        // ── Single group ────────────────────────────────────
                        delegate: ColumnLayout {
                            id: groupDelegate
                            required property var modelData
                            required property int index

                            Layout.fillWidth: true
                            spacing: 4   // gap between pages within a group

                            readonly property string groupId: modelData.id ?? ""
                            readonly property bool containsCurrentPage: (modelData.pages ?? []).some(p => p.pageIndex === sidebarRoot.currentPage)
                            readonly property bool expanded: groupId === "" || Persistent.states.settings.collapsedGroups.indexOf(groupId) === -1

                            function setCollapsed(collapsed) {
                                if (groupId === "")
                                    return;
                                const list = Array.from(Persistent.states.settings.collapsedGroups);
                                const i = list.indexOf(groupId);
                                if (collapsed && i === -1)
                                    list.push(groupId);
                                else if (!collapsed && i !== -1)
                                    list.splice(i, 1);
                                else
                                    return;
                                Persistent.states.settings.collapsedGroups = list;
                            }

                            // Jumping to a page (search, deep link) reveals its group
                            onContainsCurrentPageChanged: {
                                if (containsCurrentPage)
                                    setCollapsed(false);
                            }
                            Component.onCompleted: {
                                if (containsCurrentPage)
                                    setCollapsed(false);
                            }

                            // Group title — click to collapse/expand
                            Item {
                                Layout.fillWidth: true
                                Layout.leftMargin: 10
                                Layout.rightMargin: 6
                                Layout.bottomMargin: 2
                                implicitHeight: groupHeaderRow.implicitHeight

                                RowLayout {
                                    id: groupHeaderRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    spacing: 4

                                    StyledText {
                                        text: Translation.tr(groupDelegate.modelData.name)
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnLayer1
                                        opacity: groupHeaderMouse.containsMouse ? 0.85 : 0.55
                                        Layout.fillWidth: true

                                        Behavior on opacity {
                                            NumberAnimation {
                                                duration: 150
                                            }
                                        }
                                    }

                                    MaterialSymbol {
                                        text: "keyboard_arrow_down"
                                        iconSize: 16
                                        color: Appearance.colors.colOnLayer1
                                        opacity: groupHeaderMouse.containsMouse ? 0.85 : 0.55
                                        rotation: groupDelegate.expanded ? 0 : -90

                                        Behavior on rotation {
                                            NumberAnimation {
                                                duration: 150
                                                easing.type: Easing.OutQuad
                                            }
                                        }
                                    }
                                }

                                MouseArea {
                                    id: groupHeaderMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: groupDelegate.setCollapsed(groupDelegate.expanded)
                                }
                            }

                            // Pages in this group, clipped away when collapsed
                            Item {
                                Layout.fillWidth: true
                                id: pageArea
                                readonly property real fullHeight: pageRepeater.count * sidebarRoot.rowHeight
                                    + Math.max(0, pageRepeater.count - 1) * sidebarRoot.rowSpacing
                                Layout.preferredHeight: groupDelegate.expanded ? fullHeight : 0
                                clip: !groupDelegate.expanded || height < fullHeight

                                Behavior on Layout.preferredHeight {
                                    NumberAnimation {
                                        duration: 200
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                                    }
                                }

                                Repeater {
                                    id: pageRepeater
                                    model: groupDelegate.modelData.pages
                                    property int pressedIndex: -1

                                    delegate: Loader {
                                        id: row
                                        required property var modelData
                                        required property int index
                                        width: pageArea.width
                                        height: sidebarRoot.rowHeight
                                        y: index * (height + sidebarRoot.rowSpacing)
                                        readonly property real rowTop: groupDelegate.y + pageArea.y + y
                                        // Before layout every group is at y=0.
                                        // Keep a pressed button alive through release.
                                        active: pageRepeater.pressedIndex === index
                                            || ((groupDelegate.index === 0 || groupDelegate.y > 0)
                                                && (groupDelegate.expanded || pageArea.height > 0)
                                                && rowTop + height >= pagesScrollView.contentY - sidebarRoot.overscan
                                                && rowTop <= pagesScrollView.contentY + pagesScrollView.height + sidebarRoot.overscan)

                                        sourceComponent: SidebarNavButton {
                                            itemHeight: sidebarRoot.rowHeight
                                            isFirst: row.index === 0
                                            isLast: row.index === pageRepeater.count - 1
                                            isActive: sidebarRoot.currentPage === row.modelData.pageIndex
                                            prevIsActive: !isFirst && sidebarRoot.currentPage === groupDelegate.modelData.pages[row.index - 1]?.pageIndex
                                            nextIsActive: !isLast && sidebarRoot.currentPage === groupDelegate.modelData.pages[row.index + 1]?.pageIndex
                                            prevIsPressed: !isFirst && pageRepeater.pressedIndex === row.index - 1
                                            nextIsPressed: pageRepeater.pressedIndex === row.index + 1
                                            onIsPressedChanged: {
                                                if (isPressed) {
                                                    pageRepeater.pressedIndex = row.index;
                                                    sidebarRoot.pagePressed(row.modelData.pageIndex);
                                                } else if (pageRepeater.pressedIndex === row.index) {
                                                    pageRepeater.pressedIndex = -1;
                                                }
                                            }
                                            iconName: row.modelData.icon
                                            pageLabel: Translation.tr(row.modelData.name)
                                            onClicked: sidebarRoot.pageSelected(row.modelData.pageIndex)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            CornerCutouts {
                anchors.fill: parent
                visible: sidebarContainer.opaqueBackground
                radius: sidebarContainer.radius
                color: Appearance.colors.colLayer0
            }
        }
    }
}
