pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

import "./widgets"
import "utilities" as Utility
import "utilities/DockUtilityCatalog.js" as DockUtilityCatalog

/**
 * The dock's trash: its own icon on a pill, which shows what is in it, takes
 * files dropped on it (DockContent.updateFileDrop) and empties on screen.
 */
Item {
    id: root
    readonly property Utility.DockWidgetColors theme: Utility.DockWidgetColors { kind: "trash" }
    readonly property string widgetShape: Config.options?.dock?.widgetShapes?.trash ?? ""

    property bool isVertical: false
    property var dockContent: null
    property int delegateIndex: -1
    /** For previews: a level to show instead of the real one. */
    property real shownLevel: -1

    readonly property int trashCount: TrashService.count
    readonly property real level: root.shownLevel >= 0 ? root.shownLevel
        // Any item shows at the mouth; about thirty make a heap.
        : root.trashCount === 0 ? 0 : Math.min(1, 0.46 + 0.54 * Math.log(root.trashCount) / Math.log(30))
    readonly property bool offered: (root.dockContent?.fileDropAppIndex ?? -1) >= 0
        && root.dockContent.fileDropAppIndex === root.delegateIndex

    readonly property real buttonSize: Appearance.sizes.dockButtonSize
    readonly property real dotMargin: root.dockContent?.dotMargin ?? Math.max(1, Math.round((Config.options?.dock.height ?? 60) * 0.2) - 2)
    readonly property real dotMarginV: root.dockContent?.dotMarginV ?? root.dotMargin
    readonly property real slotWidth: root.dockContent?.buttonSlotSize ?? (root.buttonSize + root.dotMargin * 2)
    readonly property real slotHeight: root.dockContent
        ? (root.isVertical ? root.dockContent.buttonSlotSize : root.dockContent.buttonSlotHeight)
        : (root.buttonSize + root.dotMarginV * 2)
    readonly property bool hovered: interaction.containsMouse

    width: root.slotWidth * DockUtilityCatalog.buttonSlots(Config.options?.dock, "trash", root.isVertical)
    height: root.slotHeight
    implicitWidth: width
    implicitHeight: height

    readonly property real pressProgress: interaction.pressed && (interaction.pressedButtons & Qt.LeftButton)
        && !interaction.dragActive ? 1 : 0
    transform: [attention.shift, attention.grow, attention.turn]
    DockAttentionAnimation {
        id: attention
        host: root
        dockPos: root.dockContent?.dockPos ?? "bottom"
    }

    property int _lastCount: 0
    Component.onCompleted: root._lastCount = root.trashCount
    onTrashCountChanged: {
        if (root.trashCount === 0)
            icon.clear();
        else if (root.trashCount > root._lastCount && countSettled.done)
            icon.receive();
        root._lastCount = root.trashCount;
    }
    // The first listing is not something falling in.
    Timer {
        id: countSettled
        property bool done: false
        interval: 1500
        running: true
        onTriggered: done = true
    }
    Connections {
        target: TrashService
        function onEmptyingChanged() {
            if (TrashService.emptying)
                icon.clear();
        }
    }

    Rectangle {
        id: pill
        anchors.centerIn: parent
        width: root.width - root.dotMargin * 2
        height: root.isVertical ? root.buttonSize : root.height - root.dotMarginV * 2
        radius: Math.min(width, height) / 2
        color: !root.widgetShape ? pill.plateColor : "transparent"
        property color plateColor: root.theme.card(root.offered ? Appearance.colors.colPrimaryContainer
            : root.hovered ? Appearance.colors.colSurfaceContainerHighest
            : Appearance.colors.colSurfaceContainerHigh)
        Behavior on plateColor {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
        scale: root.dockContent ? root.dockContent._getSlotMagScale(root) : 1
        transformOrigin: root.dockContent?.magnificationTransformOrigin ?? Item.Bottom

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

        DockTrashIcon {
            id: icon
            anchors.centerIn: parent
            // Its grid leaves room over the bin for the heap.
            anchors.verticalCenterOffset: -height * 0.14
            height: Math.min(pill.width, pill.height)
            width: height
            theme: root.theme
            level: root.level
            offered: root.offered
            renderScale: root.dockContent?.magnificationRenderScale ?? 1
        }
    }

    MouseArea {
        id: interaction
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        preventStealing: true
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        property real pressCoord: 0
        property bool dragActive: false

        onEntered: {
            if (!(root.dockContent?.suppressHover ?? false))
                root.dockContent?.onButtonEntered(root);
        }
        onExited: root.dockContent?.onButtonExited(root)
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
            } else if (event.button === Qt.RightButton) {
                menu.open();
            } else {
                if (!Appearance.reducedMotion)
                    attention.playLaunch(Config.options?.dock?.launchAnimation ?? "bounce");
                TrashService.open();
            }
        }
        onCanceled: {
            if (!dragActive)
                return;
            dragActive = false;
            root.dockContent?.cancelDrag();
        }
    }

    DockTrashContextMenu {
        id: menu
        trashCount: root.trashCount
        level: root.level
        anchorItem: root
        geometryItem: pill
        onActiveChanged: root._holdDock(active)
    }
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
    Component.onDestruction: root._holdDock(false)

    DockTooltip {
        parentItem: pill
        text: root.trashCount === 0 ? Translation.tr("Trash · empty")
            : root.trashCount === 1 ? Translation.tr("Trash · 1 item") : Translation.tr("Trash · %1 items").arg(root.trashCount)
        showTooltip: ((Config.options?.dock?.enableAppTooltip ?? false) || GlobalStates.editMode
            || (Config.options?.dock?.enablePreview ?? true)) && root.hovered && !menu.active
        tooltipOffset: -root.dotMargin
    }
}
