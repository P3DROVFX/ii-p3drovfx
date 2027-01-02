import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.common.dock
import qs.modules.ii.editMode
import qs
import QtQuick

import "./widgets"

DockButton {
    id: root

    property var appToplevel: null
    property var dockContent: null
    property int delegateIndex: -1
    property int lastFocused: -1

    readonly property real dockHeight: Config.options?.dock.height ?? 60
    // The delegate wrapper owns the dock geometry. Keep the button on that
    // same slot so its indicator can sit outside the icon without shifting it.
    readonly property real slotWidth: root.dockContent?.buttonSlotSize ?? root.buttonSize
    readonly property real slotHeight: root.dockContent ? (root.isVertical ? root.dockContent.buttonSlotSize : root.dockContent.buttonSlotHeight) : root.buttonSize

    readonly property var desktopEntry: appToplevel ? TaskbarApps.getCachedDesktopEntry(appToplevel.appId) : null
    property bool isVertical: dockContent?.isVertical ?? false

    readonly property bool appIsActive: focusedWindowIndex >= 0

    /// Activation alone is not enough: Hyprland leaves it set on a window sent to another
    /// workspace with a silent move, which kept the dot lit under an app that had left
    /// the screen. It has to still be somewhere the user can see it.
    readonly property int focusedWindowIndex: {
        if (!appToplevel || !appToplevel.toplevels)
            return -1;
        for (let i = 0; i < appToplevel.toplevels.length; i++) {
            const toplevel = appToplevel.toplevels[i];
            if (toplevel?.activated && HyprlandData.toplevelOnScreen(toplevel))
                return i;
        }
        return -1;
    }

    readonly property bool appIsRunning: appToplevel && appToplevel.toplevels && appToplevel.toplevels.length > 0

    property bool _pressed: false

    readonly property real magScale: root.dockMagnificationScale

    transformOrigin: {
        let pos = root.dockPos;
        if (pos === "top")
            return Item.Top;
        if (pos === "left")
            return Item.Left;
        if (pos === "right")
            return Item.Right;
        return Item.Bottom;
    }

    readonly property string dockPos: dockContent?.dockPos ?? "bottom"
    readonly property string launchAnimation: Config.options?.dock?.launchAnimation ?? "bounce"
    readonly property string notificationAnimation: Config.options?.dock?.notificationAnimation ?? "bounce"

    transform: [attention.shift, attention.grow, attention.turn]

    DockAttentionAnimation {
        id: attention
        host: root
        dockPos: root.dockPos
    }

    function playLaunchAnimation() {
        attention.playLaunch(root.launchAnimation);
    }

    /** The notification animation alone, for the Settings preview. */
    function playNotificationAnimation() {
        attention.playNotification(root.notificationAnimation);
    }

    // Launched, no window yet: the indicator waits for it under the icon.
    property bool launching: false
    Timer {
        interval: 12000
        running: root.launching
        onTriggered: root.launching = false
    }
    function beginLaunch() {
        root.playLaunchAnimation();
        root.launching = !root.appIsRunning;
    }

    onAppIsRunningChanged: {
        if (!appIsRunning)
            return;
        attention.settle();
        if (root.launching) {
            root.launching = false;
            root.landRequested();
        }
    }
    /** For the slot's springs: touch down, or shake the click off. */
    signal landRequested()
    signal refuseRequested()

    // Scroll over an app with several windows walks through them.
    property real _wheelTravel: 0
    function cycleWindows(delta: real): void {
        root._wheelTravel += delta;
        if (Math.abs(root._wheelTravel) < 100)
            return;
        const windows = root.appToplevel.toplevels;
        const step = root._wheelTravel < 0 ? 1 : -1;
        root._wheelTravel = 0;
        const from = root.focusedWindowIndex >= 0 ? root.focusedWindowIndex : Math.max(0, root.lastFocused);
        root.lastFocused = (from + step + windows.length) % windows.length;
        windows[root.lastFocused].activate();
    }

    // The slot's springs draw the press (DockItemSprings).
    readonly property real pressProgress: _pressed ? 1 : 0
    scale: magScale
    // Two tiers only (see the delegate wrapper's z): the proportional form
    // re-ordered the render stack on every frame the lens moved.
    z: magScale > 1.01 ? 2 : 1
    width: root.slotWidth
    height: root.slotHeight

    // Unified hover + click + drag MouseArea (replaces two Loader { active: true } MouseAreas)
    MouseArea {
        id: interactionArea
        anchors.fill: parent
        z: 10
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        property point pressPoint: Qt.point(0, 0)
        property int pressButton: Qt.NoButton
        property bool dragActive: false
        property bool longPressTriggered: false

        onWheel: wheel => {
            if (GlobalStates.editMode || !(Config.options?.dock?.scrollCyclesWindows ?? true)
                    || (root.appToplevel?.toplevels?.length ?? 0) < 2) {
                wheel.accepted = false;
                return;
            }
            root.cycleWindows(wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x);
        }
        onEntered: {
            if (dockContent?.suppressHover)
                return;
            dockContent?.onButtonEntered(root);
            if (appIsRunning && appToplevel?.toplevels)
                lastFocused = appToplevel.toplevels.length - 1;
        }
        onExited: {
            dockContent?.onButtonExited(root);
        }
        onPressed: event => {
            pressButton = event.button;
            longPressTriggered = false;
            root._pressed = event.button === Qt.LeftButton;
            // Local coordinates move under a stationary pointer as the
            // icon magnifies. Only scene movement can start a real drag.
            pressPoint = interactionArea.mapToItem(null, event.x, event.y);
        }
        onPressAndHold: event => {
            if (dragActive || GlobalStates.editMode || pressButton !== Qt.LeftButton)
                return;
            longPressTriggered = true;
            root._pressed = false;
            dockContent?.openAppContextMenu(root, root.appToplevel, root.desktopEntry);
        }
        onPositionChanged: event => {
            if (!pressed || pressButton !== Qt.LeftButton || longPressTriggered)
                return;
            const point = interactionArea.mapToItem(null, event.x, event.y);
            const dist = Math.max(Math.abs(point.x - pressPoint.x), Math.abs(point.y - pressPoint.y));
            // Only allow drag when delegateIndex >= 0 (reorderable items)
            if (!dragActive && dist > 5 && root.delegateIndex >= 0) {
                dragActive = true;
                root._pressed = false;
                if (dockContent) {
                    dockContent.buttonHovered = false;
                    dockContent.lastHoveredButton = null;
                    dockContent.startItemDrag(root.delegateIndex, interactionArea, event.x, event.y);
                }
            }
            if (dragActive) {
                if (dockContent)
                    dockContent.moveItemDrag(interactionArea, event.x, event.y);
            }
        }
        onReleased: event => {
            root._pressed = false;
            if (longPressTriggered) {
                longPressTriggered = false;
                return;
            }
            if (dragActive) {
                dragActive = false;
                if (dockContent)
                    dockContent.endItemDrag();
                return;
            }
            // In Edit Mode a click is inert: the drag reorders, the badge
            // unpins, and nothing launches.
            if (GlobalStates.editMode)
                return;
            if (event.button === Qt.RightButton) {
                dockContent?.openAppContextMenu(root, root.appToplevel, root.desktopEntry);
                return;
            }
            if (event.button === Qt.MiddleButton) {
                root.playLaunchAnimation();
                GlobalStates.launchDesktopEntry(root.desktopEntry, dockContent?.screenName ?? "");
                return;
            }
            if (!appToplevel || appToplevel.toplevels.length === 0) {
                root.beginLaunch();
                GlobalStates.launchDesktopEntry(root.desktopEntry, dockContent?.screenName ?? "");
                return;
            }
            // Its only window already has the focus: say so.
            if (appToplevel.toplevels.length === 1 && root.focusedWindowIndex === 0)
                root.refuseRequested();
            lastFocused = (lastFocused + 1) % appToplevel.toplevels.length;
            appToplevel.toplevels[lastFocused].activate();
        }
        onCanceled: {
            root._pressed = false;
            longPressTriggered = false;
            if (dragActive) {
                dragActive = false;
                if (dockContent)
                    dockContent.cancelDrag();
            }
        }
    }

    // Spring-loaded dock hover: hovering a file/text drag over a running app focuses its
    // window (and switches to its workspace) after 500 ms without dropping the drag.
    // Files stay with the dock's own DropArea, which opens them with the app or pins them;
    // it says when they rest on this icon. Only text is taken here.
    readonly property bool fileSpringTarget: root.delegateIndex >= 0 && root.appIsRunning && !GlobalStates.editMode
        && (root.dockContent?.fileDropAppIndex ?? -1) === root.delegateIndex
    onFileSpringTargetChanged: {
        if (root.fileSpringTarget)
            springLoadTimer.restart();
        else
            springLoadTimer.stop();
    }
    Timer {
        id: springLoadTimer
        interval: 500
        repeat: false
        onTriggered: {
            if (root.appToplevel && root.appToplevel.toplevels && root.appToplevel.toplevels.length > 0) {
                const idx = Math.min(Math.max(0, root.lastFocused), root.appToplevel.toplevels.length - 1);
                root.appToplevel.toplevels[idx].activate();
            }
        }
    }

    Rectangle {
        anchors.centerIn: parent
        width: root.buttonSize + 4
        height: root.buttonSize + 4
        radius: Appearance.rounding.normal + 2
        z: 12
        color: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.26)
        visible: springLoadDrop.containsDrag || root.fileSpringTarget
    }

    DropArea {
        id: springLoadDrop
        anchors.fill: parent
        z: 11
        keys: ["text/plain"]
        enabled: !GlobalStates.editMode && root.appIsRunning
        onEntered: drag => {
            if (drag.hasUrls) {
                drag.accepted = false;
                return;
            }
            drag.accept(Qt.CopyAction);
            springLoadTimer.restart();
        }
        onExited: springLoadTimer.stop()
        onDropped: springLoadTimer.stop()
    }

    // ── Edit Mode: pinned, or merely here ────────────────────────────────────
    readonly property bool editPinned: root.appToplevel?.pinned ?? false
    readonly property bool editBadgesActive: GlobalStates.editMode && (GlobalStates.editProgress > 0.85 || Appearance.reducedMotion)

    Loader {
        anchors.centerIn: parent
        z: -1
        active: root.editBadgesActive && (root.appToplevel?.appId ?? "") !== ""
        width: root.buttonSize
        height: root.buttonSize
        sourceComponent: Item {
            Rectangle {
                anchors.fill: parent
                radius: Appearance.rounding.normal
                visible: root.editPinned
                color: ColorUtils.transparentize(Appearance.colors.colPrimaryContainer, 0.45)
            }
            DashedBorder {
                anchors.fill: parent
                visible: !root.editPinned
                radius: Appearance.rounding.normal
                borderWidth: 1
                dashLength: 4
                gapLength: 3
                color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.6)
            }
        }
    }

    // Edit Mode: the unpin badge, with both stores it touches in one history
    // entry.
    Loader {
        anchors.top: parent.top
        anchors.right: parent.right
        z: 11
        active: root.editBadgesActive && root.editPinned
        sourceComponent: EditRemoveBadge {
            onClicked: {
                const appId = root.appToplevel?.appId ?? "";
                if (!appId)
                    return;
                const pinnedBefore = Array.from(Config.options.dock.pinnedApps ?? []);
                const orderBefore = Array.from(Config.options.dock.order ?? []);
                TaskbarApps.togglePin(appId);
                const pinnedAfter = Array.from(Config.options.dock.pinnedApps ?? []);
                const orderAfter = Array.from(Config.options.dock.order ?? []);
                GlobalStates.editHistoryPush({
                    "undo": () => { Config.options.dock.pinnedApps = pinnedBefore; Config.options.dock.order = orderBefore; },
                    "redo": () => { Config.options.dock.pinnedApps = pinnedAfter; Config.options.dock.order = orderAfter; }
                });
            }
        }
    }

    // Edit Mode: the other half of it. An app that is only open can be kept
    // from here, so the dock is arranged where it is drawn rather than only
    // from the catalogue.
    Loader {
        anchors.top: parent.top
        anchors.right: parent.right
        z: 11
        active: root.editBadgesActive && !root.editPinned
            && (root.appToplevel?.appId ?? "") !== ""
        sourceComponent: EditAddBadge {
            onClicked: {
                const appId = root.appToplevel?.appId ?? "";
                if (!appId)
                    return;
                const pinnedBefore = Array.from(Config.options.dock.pinnedApps ?? []);
                const orderBefore = Array.from(Config.options.dock.order ?? []);
                TaskbarApps.togglePin(appId);
                const pinnedAfter = Array.from(Config.options.dock.pinnedApps ?? []);
                const orderAfter = Array.from(Config.options.dock.order ?? []);
                GlobalStates.editHistoryPush({
                    "undo": () => { Config.options.dock.pinnedApps = pinnedBefore; Config.options.dock.order = orderBefore; },
                    "redo": () => { Config.options.dock.pinnedApps = pinnedAfter; Config.options.dock.order = orderAfter; }
                });
            }
        }
    }

    altAction: () => {
        dockContent?.openAppContextMenu(root, root.appToplevel, root.desktopEntry);
    }

    Component.onCompleted: dockContent?.registerAppButton(root)
    Component.onDestruction: dockContent?.unregisterAppButton(root)

    DockRunningIndicator {
        // Above the plate: the shape mask covers the bottom of the slot and used
        // to cut the indicator in half.
        z: 1
        toplevels: root.appToplevel?.toplevels ?? []
        // Reuses the dock's filter for a window Hyprland left activated after
        // a silent move to another workspace.
        focusedIndex: root.focusedWindowIndex
        waiting: root.launching
        edge: root.dockPos
        edgeExtent: (root.isVertical ? root.slotHeight : root.slotWidth) * 0.8
        scaleFactor: root.dockHeight / 56
        margin: Math.max(1, (root.dockContent?.dotMarginV ?? 1) * 0.35)
    }
    DockAppIcon {
        z: 0
        anchors.centerIn: parent
        // Dimmed while the mode is on and the app is only open: the plate
        // behind a kept app and the weight of its icon say the same thing
        // twice, which is what makes the two groups readable at a glance.
        opacity: (GlobalStates.editMode && !root.editPinned) ? 0.55 : 1
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
    }

    Loader {
        id: tooltipLoader
        // A tooltip is a native popup window, and this is the dock's most
        // numerous delegate: one per app meant one popup per icon for the whole
        // session — and again every time the dock model is rebuilt — for a
        // label only ever shown on one icon at a time. Load it on the first
        // hover and keep it afterwards: destroying it on every hover would
        // churn a window under a fast cursor instead.
        property bool used: false
        // In window-preview mode a running app shows its preview and no name
        // tooltip; only an app with no window to preview gets the name.
        readonly property bool tooltipsEnabled: (Config.options?.dock?.enableAppTooltip ?? false) || GlobalStates.editMode
            || ((Config.options?.dock?.enablePreview ?? true) && !root.appIsRunning)
        readonly property bool hovered: interactionArea.containsMouse
        // Latched on hover, not onLoaded: writing `used` from onLoaded
        // re-evaluated `active` while it was being applied (a binding loop).
        onHoveredChanged: if (hovered && tooltipsEnabled) used = true
        active: tooltipsEnabled && used
        sourceComponent: DockTooltip {
            parentItem: root
            text: root.desktopEntry?.name ?? (root.appToplevel?.appId ?? "")
            showTooltip: tooltipLoader.tooltipsEnabled && tooltipLoader.hovered
        }
    }
}
