import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.dock

import ".."

// An app group opened like a phone folder: the tile's icons fly into the grid
// (see DockMorphPopup).
DockMorphPopup {
    id: root

    property var apps: []
    property var dockContent: null
    property string groupId: ""
    // The dock's overflow group has no saved definition to take members out of.
    property bool autoGroup: false
    property string draggingAppId: ""
    property var pendingRemovals: []
    property Item hoveredAppButton: null
    property Item lastHoveredButton: null
    readonly property bool isVertical: dockContent?.isVertical ?? false
    dockPos: dockContent?.dockPos ?? "bottom"
    readonly property bool dragging: draggingAppId !== ""
    readonly property bool buttonHovered: hoveredAppButton !== null
    readonly property bool anyContextMenuOpen: false
    // DockPreviewPopup updates this while its compact window is resizing.
    property bool popupIsResizing: false
    readonly property real maxWindowPreviewHeight: dockContent?.maxWindowPreviewHeight ?? 200
    readonly property real maxWindowPreviewWidth: dockContent?.maxWindowPreviewWidth ?? 300
    readonly property real windowControlsHeight: dockContent?.windowControlsHeight ?? 30
    readonly property point hoveredButtonCenter: {
        const item = root.lastHoveredButton
        if (!item)
            return Qt.point(0, 0)
        return item.mapToItem(null, item.width / 2, item.height / 2)
    }
    readonly property real appButtonSize: root.cellIcon

    motionMargin: root.appButtonSize

    // An icon that passes under the pointer on its way is not being hovered:
    // the window preview waits for the grid to land.
    property Item pointedButton: null
    onPointedButtonChanged: root.syncHoveredButton()
    onRestingChanged: root.syncHoveredButton()
    function syncHoveredButton() {
        root.hoveredAppButton = root.resting ? root.pointedButton : null;
        if (root.hoveredAppButton)
            root.lastHoveredButton = root.hoveredAppButton;
    }

    faceComponent: Item {
        id: face
        // The tile's "+N", at its size and place (DockAppGroupButton).
        readonly property real unit: face.width / 0.92
        Rectangle {
            visible: root.apps.length > 4
            width: Math.max(face.unit * 0.25, Appearance.font.pixelSize.small)
            height: width
            x: face.width - width * 0.82
            y: face.height - height * 0.82
            radius: Appearance.rounding.full
            color: Appearance.colors.colPrimary
            StyledText {
                anchors.centerIn: parent
                text: "+" + String(root.apps.length - 4)
                color: Appearance.colors.colOnPrimary
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.DemiBold
            }
        }
    }

    function launchApp(appData) {
        if (!appData)
            return

        const toplevels = appData.toplevels ?? []
        const fallbackToplevel = toplevels.length > 0 ? toplevels[toplevels.length - 1] : null
        for (const toplevel of toplevels) {
            if (toplevel?.activated) {
                toplevel.activate()
                return
            }
        }

        // A window on another workspace is not `activated`, but it is still
        // the same application instance. Prefer focusing that toplevel over
        // executing the desktop entry and spawning a second instance.
        if (fallbackToplevel) {
            fallbackToplevel.activate()
            return
        }

        const desktopEntry = TaskbarApps.getCachedDesktopEntry(appData.appId ?? "")
        GlobalStates.launchDesktopEntry(desktopEntry, root.dockContent?.screenName ?? "")
    }

    function removeDraggedApp(appData) {
        if (!appData || !root.dockContent)
            return
        return root.dockContent.removeAppFromGroup(root.groupId, appData.appId ?? "")
    }

    function commitRemoval(appData) {
        root.pendingRemovals = root.pendingRemovals.filter(app => app.appId !== appData?.appId);
        const lastMember = root.apps.length === 1;
        const removed = root.removeDraggedApp(appData);
        if (removed && lastMember)
            root.close();
        return removed;
    }

    function _getSlotMagScale() {
        return 1.0
    }

    StableDockModel {
        id: appModel
        sourceValues: root.apps
        keyRole: "appId"
    }

    onClosed: {
        const pending = root.pendingRemovals.slice();
        root.pendingRemovals = [];
        for (const appData of pending)
            root.removeDraggedApp(appData);
        root.draggingAppId = "";
        root.pointedButton = null;
        root.hoveredAppButton = null;
        root.lastHoveredButton = null;
    }

    contentComponent: Item {
        id: appGrid
        readonly property int columns: root.columnsFor(appModel.count)
        implicitWidth: root.cellWidth * columns
        implicitHeight: Math.max(0, Math.ceil(appModel.count / columns) * (root.cellHeight + root.rowGap) - root.rowGap)

        Repeater {
            model: appModel
            delegate: RippleButton {
                id: appButton
                required property string entryKey
                required property int index
                readonly property var appData: appModel.itemsByKey[entryKey] ?? null
                property real removalX: 0
                property real removalY: 0
                property real dragX: 0
                property real dragY: 0
                property bool removing: false
                property real dragStartX: 0
                property real dragStartY: 0
                property bool dragActive: false
                property bool suppressClick: false
                readonly property bool appHovered: root.hoveredAppButton === appButton

                DockMorphFlight {
                    id: flight
                    popup: root
                    index: appButton.index
                    restX: appButton.x
                    restY: appButton.y
                    size: root.appButtonSize
                }
                transform: [
                    Scale {
                        xScale: flight.scale
                        yScale: flight.scale
                    },
                    Translate {
                        x: flight.x
                        y: flight.y
                    }
                ]

                x: (index % appGrid.columns) * root.cellWidth + (root.cellWidth - root.appButtonSize) / 2
                y: Math.floor(index / appGrid.columns) * (root.cellHeight + root.rowGap)
                width: root.appButtonSize
                height: root.appButtonSize
                z: dragActive || removing ? 2 : 0
                enabled: !removing && !root.isClosing
                opacity: flight.opacity * memberMotion.progress
                // Follows the motion's own clock, frame by frame.
                opacityBehaviorEnabled: false
                Behavior on x {
                    enabled: root.resting
                    NumberAnimation {
                        duration: Appearance.animation.elementMoveFast.duration
                        easing.type: Appearance.animation.elementMoveFast.type
                        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                    }
                }
                Behavior on y {
                    enabled: root.resting
                    NumberAnimation {
                        duration: Appearance.animation.elementMoveFast.duration
                        easing.type: Appearance.animation.elementMoveFast.type
                        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                    }
                }
                padding: 0
                buttonRadius: Appearance.rounding.normal
                colBackground: "transparent"
                colBackgroundHover: Appearance.colors.colLayer1Hover
                colRipple: Appearance.colors.colLayer1Active
                DockMotion {
                    id: memberMotion
                    progress: 1
                    onSettled: value => {
                        if (value === 0 && appButton.removing) {
                            if (!root.commitRemoval(appButton.appData)) {
                                appButton.removing = false;
                                appButton.resetDrag();
                                memberMotion.animateTo(1);
                            }
                        }
                    }
                }

                function removeMember() {
                    if (appButton.removing)
                        return;
                    if (root.autoGroup) {
                        appButton.resetDrag();
                        return;
                    }
                    const length = Math.hypot(appButton.dragX, appButton.dragY);
                    appButton.removalX = length > 0 ? appButton.dragX / length : root.motionX;
                    appButton.removalY = length > 0 ? appButton.dragY / length : root.motionY;
                    root.pendingRemovals = root.pendingRemovals.concat([appButton.appData]);
                    appButton.removing = true;
                    root.pointedButton = null;
                    root.lastHoveredButton = null;
                    root.draggingAppId = "";
                    memberMotion.animateTo(0);
                }

                function resetDrag() {
                    appButton.dragActive = false;
                    appButton.dragX = 0;
                    appButton.dragY = 0;
                    root.draggingAppId = "";
                }

                contentItem: DockIcon {
                    anchors.fill: parent
                    appId: appButton.appData?.appId ?? ""
                    desktopEntry: TaskbarApps.getCachedDesktopEntry(appButton.appData?.appId ?? "")
                    isRunning: (appButton.appData?.toplevels?.length ?? 0) > 0
                    scale: 0.6 + 0.4 * memberMotion.progress
                    transform: Translate {
                        x: appButton.dragX + (1 - memberMotion.progress) * appButton.removalX * root.appButtonSize * 0.35
                        y: appButton.dragY + (1 - memberMotion.progress) * appButton.removalY * root.appButtonSize * 0.35
                    }
                }

                StyledText {
                    x: (root.appButtonSize - width) / 2
                    y: root.appButtonSize + root.labelGap
                    width: root.cellWidth - 6
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: TaskbarApps.getCachedDesktopEntry(appButton.appData?.appId ?? "")?.name || (appButton.appData?.appId ?? "")
                    font.pixelSize: root.labelPixelSize
                    color: Appearance.colors.colOnSurface
                    opacity: appButton.dragActive ? 0 : root.labelReveal
                }

                Behavior on dragX {
                    enabled: !appButton.dragActive && !appButton.removing
                    NumberAnimation {
                        duration: Appearance.animation.elementMoveFast.duration
                        easing.type: Appearance.animation.elementMoveFast.type
                        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                    }
                }
                Behavior on dragY {
                    enabled: !appButton.dragActive && !appButton.removing
                    NumberAnimation {
                        duration: Appearance.animation.elementMoveFast.duration
                        easing.type: Appearance.animation.elementMoveFast.type
                        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                    }
                }

                pressedAction: event => {
                    dragStartX = event.x
                    dragStartY = event.y
                    suppressClick = false
                    resetDrag()
                }

                enteredAction: () => {
                    if (root.dragging)
                        return
                    root.pointedButton = appButton
                }

                exitedAction: () => {
                    if (root.pointedButton === appButton)
                        root.pointedButton = null
                }

                altAction: event => {
                    if (event)
                        event.accepted = true;
                    appButton.removeMember();
                }

                positionChangedAction: event => {
                    if (!appButton.down)
                        return

                    const dx = event.x - appButton.dragStartX
                    const dy = event.y - appButton.dragStartY
                    const distance = Math.sqrt(dx * dx + dy * dy)
                    const dragThreshold = Math.max(5, root.appButtonSize * 0.12)
                    if (!appButton.dragActive && distance > dragThreshold) {
                        appButton.dragActive = true
                        root.draggingAppId = appButton.appData?.appId ?? ""
                        root.pointedButton = null
                    }
                    if (appButton.dragActive) {
                        appButton.dragX = dx;
                        appButton.dragY = dy;
                    }
                }

                releaseAction: () => {
                    if (!appButton.dragActive)
                        return

                    const shouldRemove = !root.pointerInsidePopup;
                    appButton.suppressClick = true;
                    if (shouldRemove)
                        appButton.removeMember();
                    else
                        appButton.resetDrag();
                }

                canceledAction: () => {
                    if (appButton.removing)
                        return;
                    appButton.suppressClick = true;
                    appButton.resetDrag();
                    if (root.pointedButton === appButton)
                        root.pointedButton = null;
                }

                onClicked: {
                    if (appButton.suppressClick) {
                        appButton.suppressClick = false
                        return
                    }
                    root.launchApp(appButton.appData)
                    root.close()
                }


            }
        }

        Item {
            width: 0
            height: 0

            Loader {
                active: Config.options?.dock?.enablePreview ?? true
                sourceComponent: DockPreviewPopup {
                    dockRoot: root
                    // This Loader owns the actual PopupWindow created by
                    // DockMorphPopup. Use it as the preview host so the
                    // child preview coordinates stay in the popup's scene.
                    dockWindow: root.item ?? root.QsWindow?.window ?? null
                    anchorItem: root.lastHoveredButton
                    compactMode: true
                    appTopLevel: root.lastHoveredButton?.appData ?? null
                }
            }
        }
    }
}
