pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.dock
import qs.services

import "./widgets"
import "utilities" as Utility

Item {
    id: root
    readonly property Utility.DockWidgetColors theme: Utility.DockWidgetColors {
        kind: "livePreview"
        hasCard: !root.isVertical
    }
    readonly property string widgetShape: Config.options?.dock?.widgetShapes?.livePreview ?? ""

    property bool isVertical: false
    property var dockContent: null
    property bool dockRevealed: false
    property bool dockWindowVisible: true
    property int delegateIndex: -1
    readonly property bool popupOpen: popupLoader.item?.active ?? false

    readonly property var screen: root.dockContent?.currentScreen ?? null
    readonly property string screenName: root.screen?.name ?? ""
    readonly property string appId: String(Config.options?.dock?.livePreviewAppId ?? "").trim()
    readonly property var desktopEntry: root.appId
        ? TaskbarApps.getCachedDesktopEntry(root.appId)
        : null
    readonly property var selectedToplevel: {
        // Explicit reads keep the per-monitor selection reactive when the
        // picker changes app/window policy without creating a second model.
        const preferred = DockLivePreviewService.preferredAppId;
        const follows = DockLivePreviewService.followActiveWindow;
        const locked = DockLivePreviewService.lockedToplevel;
        const revision = DockLivePreviewService.resolutionRevision;
        return DockLivePreviewService.selectedToplevelFor(root.screen);
    }
    readonly property bool hasSelectedApp: root.appId !== ""
    readonly property bool captureModeAllows: (Config.options?.dock?.livePreviewCaptureMode ?? "visible") !== "hover"
        || root.hovered || root.popupOpen
    readonly property bool dockPrivacyAllowsCapture: !GlobalStates.screenLocked
        && !(GlobalStates.oledSaverMonitors ?? []).includes(root.screenName)
        && !(root.screenName && GlobalStates.isMediaModeActiveForScreen(root.screenName))
    readonly property bool widgetActuallyVisible: root.visible && root.width > 1 && root.height > 1
    readonly property bool captureRequested: (Config.options?.dock?.enableLivePreviewWidget ?? false)
        && root.dockRevealed
        && root.dockWindowVisible
        && root.widgetActuallyVisible
        && !root.isVertical
        && !(root.dockContent?.dragging ?? false)
        && root.selectedToplevel !== null
        && root.captureModeAllows
        && root.dockPrivacyAllowsCapture

    property bool captureLease: false
    readonly property bool captureActive: root.captureLease
        && DockLivePreviewService.activeCaptureScreenName === root.screenName
        && (root.captureRequested || captureTeardownTimer.running)

    property var displayedToplevel: null
    property var pendingToplevel: null
    property string transitionPhase: "stable"
    property real previewOpacity: 0.0
    readonly property bool captureReady: root.captureActive
        && root.displayedToplevel !== null
        && windowView.hasContent
        && (root.transitionPhase === "stable" || root.transitionPhase === "enteringNew")
    property bool captureUnavailable: false

    readonly property real buttonSize: Appearance.sizes.dockButtonSize
    readonly property real dotMargin: root.dockContent?.dotMargin
        ?? Math.max(1, Math.round((Config.options?.dock.height ?? 60) * 0.2) - 2)
    readonly property real dotMarginV: root.dockContent?.dotMarginV ?? root.dotMargin
    readonly property real slotWidth: root.dockContent?.buttonSlotSize
        ?? (root.buttonSize + root.dotMargin * 2)
    readonly property real slotHeight: root.dockContent
        ? (root.isVertical ? root.dockContent.buttonSlotSize : root.dockContent.buttonSlotHeight)
        : (root.buttonSize + root.dotMarginV * 2)
    readonly property real previewSlots: Math.max(2, Math.min(6, Config.options?.dock?.livePreviewSlots ?? 2))
    readonly property real iconSize: Math.min(root.buttonSize * 0.72, root.slotHeight - root.dotMarginV * 2)
    readonly property real overlayInset: Math.max(3, Math.round(root.dotMarginV * 0.45))
    readonly property real widgetRadius: (Config.options?.dock?.widgetRadius ?? -1) >= 0
        ? Config.options.dock.widgetRadius
        : Appearance.rounding.normal

    width: root.isVertical ? root.slotWidth : root.slotWidth * root.previewSlots
    height: root.slotHeight
    implicitWidth: width
    implicitHeight: height
    clip: true
    // Magnified with the icons, at the muted share the dock keeps for a widget
    // body: the delegate wrapper grows the slot by exactly the room this scale
    // needs, so the neighbours slide instead of being drawn over.
    readonly property real contentMagnification: root.dockContent ? root.dockContent._getSlotMagScale(root) : 1.0
    scale: root.contentMagnification
    transformOrigin: root.dockContent?.magnificationTransformOrigin ?? Item.Bottom

    function releaseCaptureNow() {
        captureTeardownTimer.stop();
        root.captureLease = false;
        DockLivePreviewService.releaseCapture(root.screenName);
    }

    Component.onDestruction: {
        // The outer DockContent loader can destroy this item while the
        // teardown timer is pending; do not leave the singleton's arbitration
        // lease owned by a component that no longer exists.
        if (root.captureLease)
            DockLivePreviewService.releaseCapture(root.screenName);
        root._holdDock(false);
    }

    function updateCaptureLease() {
        if (root.captureRequested) {
            captureTeardownTimer.stop();
            if (DockLivePreviewService.activeCaptureScreenName !== root.screenName)
                root.captureLease = false;
            if (!root.captureLease)
                root.captureLease = DockLivePreviewService.requestCapture(root.screenName);
            return;
        }

        if (!root.captureLease)
            return;

        if (root.shouldReleaseImmediately)
            root.releaseCaptureNow();
        else
            captureTeardownTimer.restart();
    }

    readonly property bool shouldReleaseImmediately: GlobalStates.screenLocked
        || !(Config.options?.dock?.enableLivePreviewWidget ?? false)
        || root.selectedToplevel === null
        || !(root.screenName && !((GlobalStates.oledSaverMonitors ?? []).includes(root.screenName)))
        || (root.screenName && GlobalStates.isMediaModeActiveForScreen(root.screenName))
        || (root.dockContent?.dragging ?? false)
        || root.isVertical

    function beginSelectionTransition(nextToplevel) {
        root.pendingToplevel = nextToplevel;

        if (root.transitionPhase === "exitingOld")
            return;

        if (root.displayedToplevel === null) {
            root.switchToPendingToplevel();
            return;
        }

        if (root.displayedToplevel === root.pendingToplevel)
            return;

        root.transitionPhase = "exitingOld";
        root.previewOpacity = 0.0;
        sourceTransitionTimer.restart();
    }

    function switchToPendingToplevel() {
        sourceTransitionTimer.stop();
        root.displayedToplevel = root.pendingToplevel;
        root.captureUnavailable = false;
        root.previewOpacity = 0.0;
        root.transitionPhase = root.displayedToplevel ? "waitingForFrame" : "stable";
        if (!root.displayedToplevel)
            root.pendingToplevel = null;
    }

    function goToWindow() {
        if (root.hasSelectedApp)
            DockLivePreviewService.activate(root.selectedToplevel);
        else
            root.openPopup();
    }

    function openPopup() {
        root._popupWanted = true;
        popupLoader.item?.open();
    }

    onCaptureRequestedChanged: root.updateCaptureLease()
    onDockRevealedChanged: root.updateCaptureLease()
    onDockWindowVisibleChanged: root.updateCaptureLease()
    onSelectedToplevelChanged: root.beginSelectionTransition(root.selectedToplevel)
    onCaptureActiveChanged: {
        if (root.captureActive)
            root.captureUnavailable = false;
    }
    onIsVerticalChanged: root.updateCaptureLease()

    // ── Pointer, over the whole slot ─────────────────────────────────────────
    // A press that travels drags the widget along the dock; one that stays
    // opens the big view. The middle button goes straight to the window.
    MouseArea {
        id: interaction
        anchors.fill: parent
        z: 10
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        preventStealing: true
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        property real pressCoord: 0
        property bool dragActive: false

        onEntered: root.dockContent?.onButtonEntered?.(root)
        onExited: root.dockContent?.onButtonExited?.(root)
        onPressed: event => pressCoord = root.isVertical ? event.y : event.x
        onPositionChanged: event => {
            if (!pressed || !(pressedButtons & Qt.LeftButton))
                return;
            const at = root.isVertical ? event.y : event.x;
            if (!dragActive && Math.abs(at - pressCoord) > 5 && root.delegateIndex >= 0) {
                dragActive = true;
                root.dockContent?.startItemDrag(root.delegateIndex, interaction, event.x, event.y);
            }
            if (dragActive)
                root.dockContent?.moveItemDrag(interaction, event.x, event.y);
        }
        onReleased: event => {
            if (dragActive) {
                dragActive = false;
                root.dockContent?.endItemDrag();
            } else if (event.button === Qt.MiddleButton) {
                root.goToWindow();
            } else {
                root.openPopup();
            }
        }
        onCanceled: {
            if (!dragActive)
                return;
            dragActive = false;
            root.dockContent?.cancelDrag();
        }
    }
    readonly property bool hovered: interaction.containsMouse
    readonly property real pressProgress: interaction.pressed && !interaction.dragActive ? 1 : 0
    onHoveredChanged: {
        if (root.hovered)
            root._popupWanted = true;
        if (root.hovered)
            popupLoader.item?.warm();
        else
            popupLoader.item?.cool();
    }

    Timer {
        id: captureTeardownTimer
        interval: 220
        repeat: false
        onTriggered: root.releaseCaptureNow()
    }

    Timer {
        id: sourceTransitionTimer
        interval: 180
        repeat: false
        onTriggered: root.switchToPendingToplevel()
    }

    Connections {
        target: DockLivePreviewService

        function onCaptureArbitrationChanged() {
            root.updateCaptureLease();
        }
    }

    Connections {
        target: GlobalStates

        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked)
                root.releaseCaptureNow();
            else
                root.updateCaptureLease();
        }
    }

    Connections {
        target: root.dockContent

        function onDraggingChanged() {
            if (root.dockContent?.dragging)
                root.releaseCaptureNow();
            else
                root.updateCaptureLease();
        }
    }

    Connections {
        target: root.displayedToplevel

        function onClosed() {
            if (root.displayedToplevel === root.pendingToplevel)
                root.pendingToplevel = null;
            root.beginSelectionTransition(root.selectedToplevel);
        }
    }

    // Built the first time the pointer comes by.
    property bool _popupWanted: false
    Loader {
        id: popupLoader
        active: root._popupWanted
        sourceComponent: DockLivePreviewPopup {
            id: popup
            anchorItem: root
            originItem: root.isVertical ? verticalSurface : horizontalSurface
            faceItem: originItem
            originRadius: root.widgetRadius
            originColor: root.surfaceColor
            toplevel: root.selectedToplevel
            captureAllowed: root.dockPrivacyAllowsCapture
            knownAspect: windowView.aspect
            slotAspect: root.isVertical ? 0 : horizontalSurface.width / Math.max(1, horizontalSurface.height)
            onActiveChanged: root._holdDock(active)
            Component.onDestruction: root._holdDock(false)
        }
    }
    // The dock stays up for as long as the card that grew out of it.
    property bool _holding: false
    function _holdDock(hold) {
        if (root._holding === hold)
            return;
        root._holding = hold;
        if (hold)
            root.dockContent?.registerContextMenuOpen?.();
        else
            root.dockContent?.registerContextMenuClose?.();
    }

    // Frame the app icon, keeping the window preview itself unobstructed.
    component AppBadge: Item {
        Utility.WidgetPlate {
            anchors.fill: parent
            shapeName: root.widgetShape
            color: root.theme.plate(Appearance.colors.colSecondaryContainer)
            renderScale: root.dockContent?.magnificationRenderScale ?? 1
        }
        DockIcon {
            anchors.fill: parent
            anchors.margins: root.widgetShape ? Math.round(parent.width * 0.18) : 0
            visible: root.hasSelectedApp
            appId: root.appId
            desktopEntry: root.desktopEntry
            isRunning: root.selectedToplevel !== null
        }
        MaterialSymbol {
            anchors.centerIn: parent
            visible: !root.hasSelectedApp
            text: "live_tv"
            iconSize: parent.width * (root.widgetShape ? 0.6 : root.isVertical ? 1 : 0.86)
            color: root.widgetShape ? root.theme.ink(Appearance.colors.colOnSecondaryContainer)
                : root.theme.themed ? root.theme.text : Appearance.colors.colOnLayer1
        }
    }

    readonly property color surfaceColor: root.theme.card(Appearance.colors.colLayer1Base)

    ClippingRectangle {
        id: horizontalSurface
        visible: !root.isVertical
        opacity: root.popupCovers ? 0 : 1
        anchors.fill: parent
        anchors.leftMargin: root.dotMargin
        anchors.rightMargin: root.dotMargin
        anchors.topMargin: root.dotMarginV
        anchors.bottomMargin: root.dotMarginV
        radius: root.widgetRadius
        antialiasing: true
        color: root.surfaceColor

        // Over the window's picture, which reaches the edge.
        Utility.DockGlass {
            z: 1
            radius: horizontalSurface.radius
        }

        // With nothing to show: which app it waits for.
        Row {
            anchors.centerIn: parent
            spacing: 8
            opacity: root.captureReady ? 1 - root.previewOpacity : 1
            visible: opacity > 0
            AppBadge {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(root.iconSize * 0.8, horizontalSurface.height * 0.7)
                height: width
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, horizontalSurface.width - root.iconSize - 20)
                visible: root.selectedToplevel === null && width > 34
                text: root.hasSelectedApp ? Translation.tr("Closed") : Translation.tr("Watch")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.theme.themed ? root.theme.muted : Appearance.colors.colSubtext
                elide: Text.ElideRight
            }
        }

        DockWindowView {
            id: windowView
            anchors.fill: parent
            visible: root.captureActive
            opacity: root.captureReady ? root.previewOpacity : 0
            toplevel: root.captureActive ? root.displayedToplevel : null
            // Under the open card the last frame waits for its return.
            live: !root.popupCovers
            paintCursor: Config.options?.dock?.livePreviewPaintCursor ?? false
            zoom: DockLivePreviewService.frame.zoom
            focusX: DockLivePreviewService.frame.x
            focusY: DockLivePreviewService.frame.y

            onHasContentChanged: {
                if (!hasContent || root.transitionPhase !== "waitingForFrame")
                    return;
                root.transitionPhase = "enteringNew";
                previewEnterAnimation.restart();
            }
            onStopped: {
                root.captureUnavailable = true;
                root.previewOpacity = 0.0;
            }
        }

        NumberAnimation {
            id: previewEnterAnimation
            target: root
            property: "previewOpacity"
            from: 0.0
            to: 1.0
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            onFinished: {
                if (root.transitionPhase === "enteringNew")
                    root.transitionPhase = "stable";
            }
        }

        // Which app this is, out of the way while it is being looked at.
        AppBadge {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: root.overlayInset
            width: Math.max(14, horizontalSurface.height * 0.36)
            height: width
            visible: opacity > 0
            opacity: root.captureReady && !root.hovered ? root.previewOpacity : 0
            Behavior on opacity {
                enabled: root.transitionPhase === "stable"
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }
    }
    readonly property bool popupCovers: popupLoader.item?.covering ?? false

    // One slot has no readable width: a side dock shows the app, and the
    // window in the popup.
    AppBadge {
        id: verticalSurface
        visible: root.isVertical
        opacity: root.popupCovers ? 0 : 1
        anchors.centerIn: parent
        width: root.iconSize
        height: width
    }
}
