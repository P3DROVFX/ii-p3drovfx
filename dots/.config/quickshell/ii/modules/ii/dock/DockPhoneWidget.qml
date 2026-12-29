pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

import "./widgets"
import "utilities" as Utility
import "utilities/DockUtilityCatalog.js" as DockUtilityCatalog

/**
 * Compact phone mirror shortcut for the dock: a Pixel on a pill.
 *
 * KDE Connect remains the source of truth for the active reachable device;
 * scrcpy is launched through KdeConnectService so this shortcut shares the
 * same ADB, wireless and process lifecycle as the Phone sidebar card.
 */
Item {
    id: root
    readonly property Utility.DockWidgetColors theme: Utility.DockWidgetColors { kind: "phone" }
    readonly property string widgetShape: Config.options?.dock?.widgetShapes?.phone ?? ""

    property bool isVertical: false
    property var dockContent: null
    property int delegateIndex: -1
    property bool phoneHovered: false

    readonly property real buttonSize: Appearance.sizes.dockButtonSize
    readonly property real dotMargin: root.dockContent?.dotMargin ?? Math.max(1, Math.round((Config.options?.dock.height ?? 60) * 0.2) - 2)
    readonly property real dotMarginV: root.dockContent?.dotMarginV ?? root.dotMargin
    readonly property real slotWidth: root.dockContent?.buttonSlotSize ?? (root.buttonSize + root.dotMargin * 2)
    readonly property real slotHeight: root.dockContent
        ? (root.isVertical ? root.dockContent.buttonSlotSize : root.dockContent.buttonSlotHeight)
        : (root.buttonSize + root.dotMarginV * 2)
    readonly property real magnification: root.dockContent ? root.dockContent._getSlotMagScale(root) : 1.0
    readonly property int magnificationTransformOrigin: {
        const pos = root.dockContent?.dockPos ?? "bottom";
        if (pos === "top")
            return Item.Top;
        if (pos === "left")
            return Item.Left;
        if (pos === "right")
            return Item.Right;
        return Item.Bottom;
    }
    readonly property bool hasDevice: KdeConnectService.activeDeviceId !== "" && KdeConnectService.activeReachable
    readonly property bool dropHovering: phoneDropArea.containsDrag
    readonly property string deviceName: KdeConnectService.activeDeviceDisplayName || Translation.tr("No connected phone")
    readonly property int deviceCharge: KdeConnectService.activeDevice?.charge ?? -1
    readonly property bool isRunning: PhoneScrcpyService.mirrorRunning || KdeConnectService.scrcpyRunning
    readonly property bool isLaunching: PhoneScrcpyService.mirrorLaunching || KdeConnectService.scrcpyLaunching

    readonly property string mirrorStatus: {
        if (!PhoneScrcpyService.available && !KdeConnectService.scrcpyAvailable)
            return Translation.tr("scrcpy unavailable");
        if (isRunning)
            return Translation.tr("Mirror running · click to focus");
        if (isLaunching)
            return Translation.tr("Launching scrcpy…");
        if (!KdeConnectService.adbReachable)
            return Translation.tr("ADB not connected");
        return Translation.tr("Click to launch mirror / DeX");
    }
    readonly property string tooltipText: {
        const battery = root.deviceCharge >= 0 ? " · " + String(root.deviceCharge) + "%" : "";
        return root.deviceName + battery + " · KDE Connect\n" + root.mirrorStatus;
    }

    readonly property real pressProgress: interactionArea.pressed && !interactionArea.dragActive ? 1 : 0

    width: root.slotWidth * DockUtilityCatalog.buttonSlots(Config.options?.dock, "phone", root.isVertical)
    height: root.slotHeight
    implicitWidth: width
    implicitHeight: height

    transform: [attention.shift, attention.grow, attention.turn]

    DockAttentionAnimation {
        id: attention
        host: root
        dockPos: root.dockContent?.dockPos ?? "bottom"
    }

    onIsRunningChanged: {
        if (isRunning)
            attention.settle();
    }

    function openMirror(): void {
        if (!root.hasDevice)
            return;
        if (isRunning) {
            PhoneScrcpyService.focusMirror();
            KdeConnectService.focusScrcpyWindow();
            return;
        }

        if (!isLaunching) {
            attention.playLaunch(Config.options?.dock?.launchAnimation ?? "bounce");
            PhoneScrcpyService.openMirrorWindow();
        }
    }

    MouseArea {
        id: interactionArea
        anchors.fill: parent
        z: 10
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        hoverEnabled: true
        property real pressCoord: 0
        property bool dragActive: false

        onEntered: {
            root.phoneHovered = true;
            if (root.dockContent?.suppressHover)
                return;
            root.dockContent?.onButtonEntered(root);
        }
        onExited: {
            root.phoneHovered = false;
            root.dockContent?.onButtonExited(root);
        }
        onPressed: event => {
            if (event.button === Qt.LeftButton)
                pressCoord = root.isVertical ? event.y : event.x;
        }
        onPositionChanged: event => {
            if (!pressed)
                return;
            const currentCoord = root.isVertical ? event.y : event.x;
            const distance = Math.abs(currentCoord - pressCoord);
            if (!dragActive && distance > 5 && root.delegateIndex >= 0) {
                dragActive = true;
                root.dockContent?.startItemDrag(root.delegateIndex, interactionArea, event.x, event.y);
            }
            if (dragActive)
                root.dockContent?.moveItemDrag(interactionArea, event.x, event.y);
        }
        onReleased: event => {
            if (dragActive) {
                dragActive = false;
                root.dockContent?.endItemDrag();
                return;
            }
            if (event.button === Qt.RightButton) {
                if (root.dockContent) {
                    root.dockContent.buttonHovered = false;
                    root.dockContent.lastHoveredButton = null;
                }
                phoneContextMenu.open();
                return;
            }
            if (event.button === Qt.LeftButton)
                root.openMirror();
        }
        onCanceled: {
            if (dragActive) {
                dragActive = false;
                root.dockContent?.cancelDrag();
            }
        }
    }

    DropArea {
        id: phoneDropArea
        anchors.fill: parent
        z: 20
        onDropped: drop => {
            const urls = [];
            for (const u of drop.urls ?? [])
                urls.push(u.toString());
            if (urls.length === 0 && drop.hasText) {
                for (const line of String(drop.text).split(/\r?\n/)) {
                    if (line.indexOf("file://") === 0)
                        urls.push(line.trim());
                }
            }
            if (urls.length > 0 && FileShelf.sendToPhone(urls))
                drop.accept(Qt.CopyAction);
        }
    }

    Rectangle {
        id: pill
        anchors.centerIn: parent
        width: root.width - root.dotMargin * 2
        height: root.isVertical ? root.buttonSize : root.height - root.dotMarginV * 2
        // Lit while the phone's screen is open on this one, or when files hover to drop.
        radius: Math.min(width, height) / 2
        color: !root.widgetShape ? pill.plateColor : "transparent"
        property color plateColor: root.theme.card(root.dropHovering ? Appearance.colors.colPrimary
            : root.isRunning ? Appearance.colors.colPrimaryContainer
            : root.phoneHovered ? Appearance.colors.colSurfaceContainerHighest
            : Appearance.colors.colSurfaceContainerHigh)
        Behavior on plateColor {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
        scale: root.magnification
        transformOrigin: root.magnificationTransformOrigin

        Utility.DockGlass {
            radius: pill.radius
            shown: pill.color.a > 0
        }

        Utility.WidgetPlate {
            anchors.centerIn: parent
            width: Math.min(pill.width, pill.height)
            height: width
            shapeName: root.widgetShape
            outlined: true
            color: pill.plateColor
            renderScale: root.dockContent?.magnificationRenderScale ?? 1
        }

        DockPixelPhone {
            anchors.centerIn: parent
            height: Math.round(Math.min(pill.width, pill.height) * 0.7)
            width: implicitWidth
            renderScale: root.dockContent?.magnificationRenderScale ?? 1
            bodyColor: root.theme.themed ? root.theme.accent : root.isRunning ? Appearance.colors.colPrimary : Appearance.colors.colSecondary
            cameraColor: root.theme.themed ? root.theme.accentText : root.isRunning ? Appearance.colors.colPrimaryContainer : Appearance.colors.colSecondaryContainer
            opacity: root.hasDevice ? 1 : 0.4
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }
    }

    Rectangle {
        id: phoneIndicator
        visible: root.isRunning
        width: Math.max(3, Math.round(root.buttonSize * 0.08))
        height: width
        anchors.margins: Math.max(1, root.dotMarginV * 0.35)
        state: root.dockContent?.dockPos ?? "bottom"
        // Swap anchors atomically, as DockRunningIndicator does on orientation changes.
        states: [
            State {
                name: "top"
                AnchorChanges { target: phoneIndicator; anchors.top: parent.top; anchors.horizontalCenter: parent.horizontalCenter }
            },
            State {
                name: "bottom"
                AnchorChanges { target: phoneIndicator; anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter }
            },
            State {
                name: "left"
                AnchorChanges { target: phoneIndicator; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter }
            },
            State {
                name: "right"
                AnchorChanges { target: phoneIndicator; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter }
            }
        ]
        radius: Appearance.rounding.full
        color: root.theme.themed ? root.theme.accent : Appearance.colors.colPrimary
    }

    DockPhoneContextMenu {
        id: phoneContextMenu
        anchorItem: root
        // The pill carries the magnification; the widget itself never scales.
        geometryItem: pill
    }

    Connections {
        target: phoneContextMenu
        function onActiveChanged() {
            if (!root.dockContent)
                return;
            if (phoneContextMenu.active)
                root.dockContent.registerContextMenuOpen();
            else
                root.dockContent.registerContextMenuClose();
        }
    }

    // Safety: if this widget is destroyed while its menu is open, clean up the counter
    Component.onDestruction: {
        if (root.dockContent && phoneContextMenu.active)
            root.dockContent.registerContextMenuClose();
    }

    DockTooltip {
        id: phoneTooltip
        // Anchor to the transformed pill so magnification is included
        // when calculating the gap between the pill and the tooltip.
        parentItem: pill
        text: root.tooltipText
        // Follow the dock's "Hover content" setting like app buttons do. A phone
        // has no window to preview, so window-preview mode gives it the name too.
        showTooltip: ((Config.options?.dock?.enableAppTooltip ?? false) || GlobalStates.editMode
            || (Config.options?.dock?.enablePreview ?? true))
            && root.phoneHovered && !phoneContextMenu.active
        tooltipOffset: -root.dotMargin
    }
}
