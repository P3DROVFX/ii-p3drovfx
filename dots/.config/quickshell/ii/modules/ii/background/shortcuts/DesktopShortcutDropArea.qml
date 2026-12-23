pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.modules.common

DropArea {
    id: root
    required property string screenName
    property var iconsLayer: null
    property bool available: true
    enabled: available && PanelFamily.isIi && !GlobalStates.screenLocked
        && !GlobalStates.isMediaModeActiveForScreen(screenName)
        && !DesktopShortcuts.hidden
    keys: ["application/x-ii-desktop-item", "application/x-ii-desktop-shortcut", "text/uri-list"]

    function isDesktopItem(event) {
        return event.formats.indexOf("application/x-ii-desktop-item") !== -1;
    }

    function pointFor(event) {
        return root.iconsLayer ? root.iconsLayer.mapFromItem(root, event.x, event.y) : Qt.point(event.x, event.y);
    }
    // External imports create a new desktop entry, even over an app group.
    // Preview its first free spot, never the group-merge affordance.
    property bool previewing: false
    property point requested: Qt.point(-1, -1)
    function placement(p) {
        return Qt.point(Math.max(0, Math.min(root.width - DesktopShortcuts.cellWidth, p.x - DesktopShortcuts.cellWidth / 2)),
            Math.max(0, Math.min(root.height - DesktopShortcuts.cellHeight, p.y - DesktopShortcuts.cellHeight / 2)));
    }
    function preview(p) {
        const at = placement(p);
        const x = Math.round(at.x / 10) * 10;
        const y = Math.round(at.y / 10) * 10;
        if (previewing && x === requested.x && y === requested.y)
            return;
        requested = Qt.point(x, y);
        const spot = DesktopShortcuts.importSpot(DesktopShortcuts.grid(screenName),
            DesktopShortcuts.itemsFor(screenName), x, y);
        ghost.x = Math.max(0, Math.min(root.width - ghost.width, Math.round(spot.x / 10) * 10));
        ghost.y = Math.max(0, Math.min(root.height - ghost.height, Math.round(spot.y / 10) * 10));
        previewing = true;
    }

    Rectangle {
        id: ghost
        width: DesktopShortcuts.cellWidth
        height: DesktopShortcuts.cellHeight
        radius: Appearance.rounding.large
        color: Qt.alpha(Appearance.colors.colPrimary, 0.14)
        border.color: Qt.alpha(Appearance.colors.colPrimary, 0.7)
        border.width: 2
        visible: opacity > 0
        opacity: root.previewing && root.enabled ? 1 : 0
        scale: Appearance.reducedMotion ? 1 : 0.91 + 0.09 * opacity
        Behavior on opacity {
            enabled: !Appearance.reducedMotion
            NumberAnimation { duration: 130 * Appearance.animMultiplier; easing.type: Easing.OutCubic }
        }
        Behavior on x {
            enabled: root.previewing && !Appearance.reducedMotion
            NumberAnimation { duration: 85 * Appearance.animMultiplier; easing.type: Easing.OutCubic }
        }
        Behavior on y {
            enabled: root.previewing && !Appearance.reducedMotion
            NumberAnimation { duration: 85 * Appearance.animMultiplier; easing.type: Easing.OutCubic }
        }
    }
    onEnabledChanged: if (!enabled) previewing = false
    // A desktop icon's own drag follows through the layer that started it,
    // which owns the merge target and the landing ghost.
    function follow(event) {
        if (root.isDesktopItem(event)) {
            if (root.iconsLayer)
                root.iconsLayer.systemDragMove(root.pointFor(event));
            return;
        }
        root.preview(root.pointFor(event));
    }
    onEntered: event => root.follow(event)
    onPositionChanged: event => root.follow(event)
    onExited: {
        root.previewing = false;
        if (iconsLayer) {
            iconsLayer.dropTargetId = "";
            iconsLayer.systemDragLeave();
        }
    }
    onDropped: event => {
        root.previewing = false;
        root.handleDrop(event);
    }
    function handleDrop(event) {
        const p = root.pointFor(event);
        if (root.isDesktopItem(event)) {
            if (root.iconsLayer && root.iconsLayer.systemDragDrop(p)) {
                event.accept(Qt.MoveAction);
                return;
            }
            try {
                const data = JSON.parse(event.getDataAsString("application/x-ii-desktop-item"));
                if (data.screen && data.screen !== root.screenName) {
                    DesktopShortcuts.moveToScreen(data.screen, root.screenName, data.ids);
                    event.accept(Qt.MoveAction);
                }
            } catch (error) {
                console.warn("[DesktopShortcuts] Invalid desktop item drop:", error);
            }
            return;
        }
        const { x, y } = root.placement(p);
        if (event.formats.indexOf("application/x-ii-desktop-shortcut") !== -1) {
            try {
                const data = JSON.parse(event.getDataAsString("application/x-ii-desktop-shortcut"));
                const appIds = Array.isArray(data.apps) ? data.apps : (data.id ? [data.id] : []);
                if (appIds.length > 0 && DesktopShortcuts.addDockApps(root.screenName, appIds, x, y))
                    event.accept(Qt.CopyAction);
            } catch (error) {
                console.warn("[DesktopShortcuts] Invalid dock drop:", error);
            }
        } else if (event.hasUrls && DesktopShortcuts.importUrls(root.screenName,
            Array.from(event.urls, url => String(url)), x, y, "", root.width, root.height)) {
            event.accept(Qt.CopyAction);
        }
    }
}
