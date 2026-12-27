pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell

StyledListView { // Scrollable window
    id: root
    property bool popup: false
    property int entranceTrigger: -1
    property bool entranceAnimationsEnabled: false
    // Silent section starts collapsed in notification lists (never used in popups).
    property bool silentExpanded: false
    // Only the floating popup is user-resizable; the sidebar notification
    // center and phone mirror always render at their normal size.
    property real zoom: popup ? (Config.options.notifications.zoomPercent / 100) : 1.0
    dismissToLeft: popup && (Config.options.notifications.position ?? "top_right").endsWith("left")
    useSlideInAnimation: popup
    // Panel rows animate their own height on removal. Let the view place
    // siblings on each frame, even when several sections disappear together.
    //
    // The popup owns its motion in the delegate instead (NotificationGroup): a
    // vertical slide in from the nearest screen edge, and every later shift
    // (a card added above, one removed, a reorder, a height change) played as a
    // visual offset over the position the ListView already settled. ListView y
    // transitions capture their target when they start, so two cards arriving
    // together — each still resolving its height — finished on stale slots and
    // painted over each other. Only the exit stays a ListView transition: the
    // `remove` x slide to the side the popup is anchored to.
    popin: false
    animateAppearance: popup
    animateAdd: false
    animatePopulate: false
    animateDisplacement: false
    animateMovement: false
    // Groups reorder by latest activity (Notifications.appNameList), and reused delegates
    // leak per-item UI state (expanded, lazyLimit, implicitHeight animation) across
    // different notification groups, causing stuck height/overlap glitches.
    reuseItems: false

    spacing: 3

    function sectionTitle(section) {
        switch (section) {
        case "live": return Translation.tr("Live");
        case "priority": return Translation.tr("Priority");
        case "silent": return Translation.tr("Silent");
        default: return Translation.tr("General");
        }
    }

    function sectionIcon(section) {
        switch (section) {
        case "live": return "sensors";
        case "priority": return "priority_high";
        case "silent": return "notifications_paused";
        default: return "notifications";
        }
    }

    readonly property var listRows: root.popup
        ? Notifications.popupAppNameList
        : Notifications.sectionRows(root.silentExpanded)

    model: ScriptModel {
        values: root.listRows
        objectProp: root.popup ? "" : "key"
    }

    delegate: Loader {
        id: rowDelegate
        required property int index
        required property var modelData
        readonly property bool isHeader: !root.popup && modelData?.kind === "header"
        readonly property bool expanded: item?.expanded ?? false

        width: ListView.view.width // https://doc.qt.io/qt-6/qml-qtquick-listview.html
        height: implicitHeight
        clip: ListView.delayRemove
        enabled: !ListView.delayRemove

        // Adding a notification while reading the panel is independent of
        // the optional stagger when the whole dashboard opens.
        ListView.onAdd: {
            if (!root.popup && !isHeader && root.visible)
                item?.startEntrance(true);
        }

        ListView.onRemove: {
            if (root.popup || Appearance.reducedMotion || !root.visible)
                return;
            ListView.delayRemove = true;
            closeRow.start();
        }

        ParallelAnimation {
            id: closeRow
            NumberAnimation {
                target: rowDelegate
                property: "opacity"
                to: 0
                duration: Math.round(150 * Appearance.animMultiplier)
                easing.type: Easing.OutQuad
            }
            NumberAnimation {
                target: rowDelegate
                property: "height"
                to: 0
                duration: Notifications.rowExitDuration
                easing.type: Easing.InOutQuad
            }
            onFinished: rowDelegate.ListView.delayRemove = false
        }

        z: root.popup ? (100 - Math.max(0, index)) : 1
        sourceComponent: isHeader ? sectionHeaderComponent : groupComponent

        Component {
            id: sectionHeaderComponent
            Item {
                id: headerRoot
                readonly property string section: rowDelegate.modelData?.section ?? "general"
                readonly property int count: rowDelegate.modelData?.count ?? 0
                readonly property bool isSilent: section === "silent"
                implicitHeight: headerRow.implicitHeight + (rowDelegate.index > 0 ? 12 : 4) * root.zoom

                RowLayout {
                    id: headerRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: 4 * root.zoom
                    anchors.rightMargin: 2 * root.zoom
                    anchors.bottomMargin: 2 * root.zoom
                    spacing: 6 * root.zoom

                    RippleButton {
                        id: headerToggleButton
                        Layout.fillWidth: true
                        enabled: headerRoot.isSilent
                        // Only Silent folds; the others are labels, not disabled buttons.
                        opacity: 1
                        implicitHeight: 26 * root.zoom
                        buttonRadius: Appearance.rounding.small * root.zoom
                        colBackground: "transparent"
                        colBackgroundHover: headerRoot.isSilent ? Appearance.colors.colLayer2Hover : "transparent"
                        onClicked: {
                            if (headerRoot.isSilent)
                                root.silentExpanded = !root.silentExpanded;
                        }

                        // The style's own padding leaves less height than the text needs, which
                        // pushes the row below the centre.
                        padding: 0
                        leftPadding: 8 * root.zoom
                        rightPadding: 8 * root.zoom

                        contentItem: Item {
                            RowLayout {
                                anchors.fill: parent
                                spacing: 6 * root.zoom
                                MaterialSymbol {
                                    text: root.sectionIcon(headerRoot.section)
                                    iconSize: Appearance.font.pixelSize.small * root.zoom
                                    color: headerRoot.section === "priority"
                                        ? Appearance.colors.colPrimary
                                        : Appearance.colors.colSubtext
                                }
                                StyledText {
                                    text: root.sectionTitle(headerRoot.section)
                                    font.pixelSize: Appearance.font.pixelSize.smaller * root.zoom
                                    font.weight: Font.Medium
                                    color: headerRoot.section === "priority"
                                        ? Appearance.colors.colPrimary
                                        : Appearance.colors.colSubtext
                                }
                                Rectangle {
                                    radius: Appearance.rounding.full
                                    color: Appearance.colors.colLayer2
                                    implicitWidth: countLabel.implicitWidth + 10 * root.zoom
                                    implicitHeight: countLabel.implicitHeight + 2 * root.zoom
                                    StyledText {
                                        id: countLabel
                                        anchors.centerIn: parent
                                        text: String(headerRoot.count)
                                        font.pixelSize: Appearance.font.pixelSize.smallest * root.zoom
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                                Item { Layout.fillWidth: true }
                                MaterialSymbol {
                                    visible: headerRoot.isSilent
                                    text: root.silentExpanded ? "expand_less" : "expand_more"
                                    iconSize: Appearance.font.pixelSize.normal * root.zoom
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }
                    }

                    RippleButton {
                        visible: headerRoot.isSilent && headerRoot.count > 0
                        implicitWidth: clearRow.implicitWidth + 12 * root.zoom
                        implicitHeight: 24 * root.zoom
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        onClicked: Notifications.discardSection("silent")

                        padding: 0

                        contentItem: Item {
                            RowLayout {
                                id: clearRow
                                anchors.centerIn: parent
                                spacing: 4 * root.zoom
                                MaterialSymbol {
                                    text: "delete_sweep"
                                    iconSize: Appearance.font.pixelSize.small * root.zoom
                                    color: Appearance.colors.colSubtext
                                }
                                StyledText {
                                    text: Translation.tr("Clear")
                                    font.pixelSize: Appearance.font.pixelSize.smallest * root.zoom
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }

                        StyledToolTip {
                            requireOverlay: false
                            text: Translation.tr("Clear silent notifications")
                        }
                    }
                }
            }
        }

        Component {
            id: groupComponent
            NotificationGroup {
                popup: root.popup
                zoom: root.zoom
                qmlParent: root
                listViewRef: root
                slotItem: rowDelegate
                rowIndex: rowDelegate.index
                readonly property var currentGroup: root.popup
                    ? Notifications.popupGroupsByAppName[rowDelegate.modelData]
                    : (rowDelegate.modelData?.group ?? Notifications.sectionGroupsByKey[rowDelegate.modelData?.key])
                // A removed row stays alive through its exit after the group left the
                // model; keep drawing the last group instead of collapsing to an empty card.
                property var lastGroup: null
                onCurrentGroupChanged: if (currentGroup) lastGroup = currentGroup
                Component.onCompleted: lastGroup = currentGroup ?? null
                notificationGroup: currentGroup ?? lastGroup
                entranceTrigger: root.entranceTrigger
                entranceAnimationsEnabled: root.entranceAnimationsEnabled
                globalIndex: rowDelegate.index
            }
        }
    }
}
