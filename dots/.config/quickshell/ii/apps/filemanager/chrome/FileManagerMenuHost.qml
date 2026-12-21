pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.contextMenu

/**
 * The Files app's menu host. Dropdowns and pickers use M3EGroupedMenu as
 * before; the menus the user can arrange in Settings (ContextMenus:
 * fileManagerItem, fileManagerFolder, …) open through openContext /
 * openContextAtItem.
 *
 * Entries come in M3EGroupedMenu's shape plus a registry id:
 * { id, icon, label, shortcut, danger, disabled, checked, onClick }, and a
 * runtime run is { id, items: [...] }. ContextMenus.arrange puts them in the
 * user's order and adds the user's own commands, which run with
 * `opts.target` as $II_CONTEXT_TARGET. Comfortable draws the arranged groups
 * as the grouped menu; compact draws the shell's compact card (icon bar,
 * 34 px rows, no shortcut hints) inside this window.
 */
M3EGroupedMenu {
    id: root

    property bool compactOpen: false
    property var compactBar: []
    property var compactRows: []
    property string _target: ""

    visible: root.opened || root.compactOpen

    function openContext(menuId: string, x: real, y: real, entries, opts): void {
        const o = opts ?? {};
        const arranged = ContextMenus.arrange(menuId, entries);
        root._target = String(o.target ?? "");
        if (!ContextMenus.compact) {
            root.compactOpen = false;
            const groups = ContextMenus.groupsOf(arranged.rows).map(g => g.map(e => e.custom
                ? { icon: e.symbol, label: e.title, onClick: () => ContextMenus.runCustom(e, root._target) }
                : e));
            root.openAtPoint(x, y, groups, o);
            return;
        }
        root.close();
        root.anchorX = x;
        root.anchorY = y;
        root.align = o.align ? String(o.align) : "left";
        root.compactBar = arranged.bar.map(e => root._asCompact(e));
        root.compactRows = arranged.rows.map(e => e.separator ? e : root._asCompact(e));
        // A re-open from a right-click on another item replays the entrance.
        root.compactOpen = false;
        root.compactOpen = true;
    }

    function openContextAtItem(menuId: string, targetItem: Item, entries, opts): void {
        if (!targetItem)
            return;
        const alignMode = (opts && opts.align) ? String(opts.align) : "left";
        const pt = targetItem.mapToItem(root, alignMode === "right" ? targetItem.width : 0, targetItem.height + 6);
        root.openContext(menuId, pt.x, pt.y, entries, opts);
    }

    function closeCompact(): void {
        root.compactOpen = false;
    }

    function _asCompact(e): var {
        if (e.custom)
            return e;
        return {
            "id": e.id,
            "symbol": e.icon ?? "",
            "title": e.label ?? "",
            "destructive": e.danger === true,
            "enabled": e.disabled !== true,
            "selected": e.checked === true,
            "onClick": e.onClick
        };
    }

    function _activate(entry): void {
        const target = root._target;
        // Closing unloads the row that was clicked; let it finish its release first.
        Qt.callLater(() => {
            root.closeCompact();
            if (entry.custom)
                ContextMenus.runCustom(entry, target);
            else if (entry.onClick)
                entry.onClick();
        });
    }

    Loader {
        anchors.fill: parent
        active: root.compactOpen

        sourceComponent: FocusScope {
            id: overlay
            anchors.fill: parent
            focus: true

            readonly property real padding: ContextMenus.compactPadding
            readonly property real zoom: ContextMenus.scale
            readonly property real cardWidth: Math.max(ContextMenus.compactMinWidth, Math.min(ContextMenus.compactMaxWidth,
                Math.ceil(Math.max(list.implicitWidth, bar.implicitWidth) + overlay.padding * 2)))
            readonly property real cardHeight: column.implicitHeight + overlay.padding * 2
            // Placed and clamped by the size it takes on screen.
            readonly property real clampedX: {
                const raw = root.align === "right" ? root.anchorX - overlay.cardWidth * overlay.zoom : root.anchorX;
                return Math.max(12, Math.min(raw, overlay.width - overlay.cardWidth * overlay.zoom - 12));
            }
            readonly property real clampedY: Math.max(12, Math.min(root.anchorY, overlay.height - overlay.cardHeight * overlay.zoom - 12))

            Keys.onEscapePressed: root.closeCompact()
            Component.onCompleted: {
                overlay.forceActiveFocus();
                motion.playEnter(true);
            }

            ContextMenuMotion {
                id: motion
                compact: true
            }

            // Click or wheel anywhere outside closes the menu.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: root.closeCompact()
                onWheel: wheel => {
                    wheel.accepted = false;
                    root.closeCompact();
                }
            }

            Item {
                x: overlay.clampedX
                y: overlay.clampedY
                width: overlay.cardWidth
                height: overlay.cardHeight
                scale: motion.scale * overlay.zoom
                // The clamp above places the scaled card's left edge.
                transformOrigin: Item.TopLeft
                opacity: motion.reveal

                StyledRectangularShadow {
                    target: card
                }

                Rectangle {
                    id: card
                    anchors.fill: parent
                    radius: Appearance.rounding.windowRounding
                    // The shell's compact cards: one tone under the icon
                    // bar's buttons, so their plates read.
                    color: Appearance.m3colors.m3surfaceContainer

                    // Swallow clicks on the card so they don't dismiss it.
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.AllButtons
                        onPressed: mouse => mouse.accepted = true
                    }

                    ColumnLayout {
                        id: column
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.margins: overlay.padding
                        spacing: 4

                        ContextMenuIconBar {
                            id: bar
                            Layout.fillWidth: true
                            entries: root.compactBar
                            hostPadding: overlay.padding
                            onActivated: (entry, button) => root._activate(entry)
                        }

                        ContextMenuList {
                            id: list
                            Layout.fillWidth: true
                            visible: root.compactRows.length > 0
                            rows: root.compactRows
                            dense: true
                            hostPadding: overlay.padding
                            onActivated: (entry, row) => root._activate(entry)
                        }
                    }
                }
            }
        }
    }
}
