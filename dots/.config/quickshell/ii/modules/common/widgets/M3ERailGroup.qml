pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQml.Models
import qs.modules.common
import qs.modules.common.widgets

/**
 * Vertical 3px-spaced group of M3ERailItem rows that coordinates dynamic notch
 * corner rounding across active, pressed, and drag-over neighbors.
 *
 * In `editing: true` mode, uses the exact ConfigListView / Bar Layout Widget Arrangement
 * pattern (`DelegateModel` + `StyledListView { animateMovement: true }` + `Drag` + `DropArea`)
 * so users can drag any page/row smoothly with animated reflow, OR click ↑/↓ buttons.
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
Item {
    id: root

    property var rows: []               // [{ key, label, icon, loc, active, badge, badgeTone, usageRatio, usageColor, trailingText, trailingIcon, trailingClickable, trailingTooltip, trailingOnHover, hiddenRow, pin }]
    property string currentLoc: ""
    property bool collapsed: false
    property bool editing: false
    property int dragOverIdx: -1

    signal rowTriggered(var row)
    signal trailingTriggered(var row)
    signal rowEditToggleHide(var row)
    signal rowEditUnpin(var row)
    signal rowEditMove(var row, int delta)
    signal rowEditIcon(var row, Item sourceItem)
    signal rowOrderCommitted(var orderedKeys)
    signal rowContextMenu(var row, Item sourceItem, real x, real y)

    property int _pressedIdx: -1
    property bool dragging: false

    readonly property int rowCount: (root.rows ?? []).length
    readonly property real entryH: 46
    readonly property real rowSpacing: 3
    readonly property real totalH: rowCount <= 0 ? 0 : (rowCount * entryH + (rowCount - 1) * rowSpacing)

    implicitHeight: root.editing ? root.totalH : normalCol.implicitHeight
    implicitWidth: 240

    readonly property int activeIdx: {
        const list = root.rows ?? [];
        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (r.active !== undefined ? !!r.active : (String(r.loc ?? "") === root.currentLoc && root.currentLoc.length > 0))
                return i;
        }
        return -1;
    }

    function isHotIndex(i: int): bool {
        return i >= 0 && (i === root.activeIdx || i === root._pressedIdx || i === root.dragOverIdx);
    }

    function hitTestRow(surface: Item, winX: real, winY: real): var {
        if (!surface || !root.visible)
            return null;
        if (!root.editing) {
            for (let i = 0; i < rowRepeater.count; i++) {
                const it = rowRepeater.itemAt(i);
                if (!it || !it.visible)
                    continue;
                const pt = surface.mapToItem(it, winX, winY);
                if (pt.x >= 0 && pt.y >= 0 && pt.x <= it.width && pt.y <= it.height)
                    return { index: i, row: (root.rows ?? [])[i] };
            }
        }
        return null;
    }

    // ── Normal Mode: lightweight ColumnLayout + Repeater ────────────────
    ColumnLayout {
        id: normalCol
        visible: !root.editing
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: root.rowSpacing

        Repeater {
            id: rowRepeater
            model: root.editing ? [] : (root.rows ?? [])

            delegate: M3ERailItem {
                id: itemDelegate
                required property var modelData
                required property int index

                Layout.fillWidth: true
                collapsed: root.collapsed
                indentLevel: modelData.indentLevel !== undefined ? Number(modelData.indentLevel) : 0
                symbol: String(modelData.icon ?? "folder")
                label: String(modelData.label ?? "")
                badgeText: modelData.badge !== undefined && modelData.badge !== null ? String(modelData.badge) : ""
                badgeTone: String(modelData.badgeTone ?? "plain")
                trailingText: String(modelData.trailingText ?? "")
                trailingIcon: String(modelData.trailingIcon ?? "")
                trailingClickable: !!modelData.trailingClickable
                trailingTooltip: String(modelData.trailingTooltip ?? "")
                trailingOnHover: !!modelData.trailingOnHover
                usageRatio: modelData.usageRatio !== undefined ? Number(modelData.usageRatio) : -1
                usageColor: modelData.usageColor !== undefined ? modelData.usageColor : Appearance.colors.colPrimary

                current: index === root.activeIdx
                dragOver: index === root.dragOverIdx
                isFirst: index === 0
                isLast: index === ((root.rows?.length ?? 1) - 1)
                prevHot: root.isHotIndex(index - 1)
                nextHot: root.isHotIndex(index + 1)

                editing: false
                hiddenRow: false
                isPinRow: !!modelData.pin

                onDownChanged: {
                    if (down)
                        root._pressedIdx = index;
                    else if (root._pressedIdx === index)
                        root._pressedIdx = -1;
                }
                onTriggered: root.rowTriggered(itemDelegate.modelData)
                onTrailingClicked: root.trailingTriggered(itemDelegate.modelData)
                onContextMenuRequested: (x, y) => root.rowContextMenu(itemDelegate.modelData, itemDelegate, x, y)
            }
        }
    }

    // ── Edit Mode: ConfigListView / Bar Widget Arrangement animated drag ─
    DelegateModel {
        id: editVisualModel
        model: root.editing ? (root.rows ?? []) : []

        delegate: Item {
            id: wrapper
            required property var modelData
            property int visualIndex: DelegateModel.itemsIndex
            readonly property Item railGroupOwner: root

            width: editListView.width
            height: root.entryH
            implicitHeight: root.entryH

            function orderedKeys(): var {
                const keys = [];
                for (let i = 0; i < editVisualModel.items.count; i++) {
                    const entry = editVisualModel.items.get(i).model;
                    const row = entry.modelData ?? entry;
                    keys.push(String(row?.key ?? ""));
                }
                return keys;
            }

            property bool rowHeld: rightDragArea.held || leftDragArea.held

            M3ERailItem {
                id: editRowContent
                width: wrapper.width
                height: wrapper.height
                anchors.left: parent ? parent.left : undefined
                anchors.right: parent ? parent.right : undefined
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined

                collapsed: root.collapsed
                symbol: String(wrapper.modelData.icon ?? "folder")
                label: String(wrapper.modelData.label ?? "")
                current: wrapper.visualIndex === root.activeIdx
                dragOver: wrapper.rowHeld
                isFirst: wrapper.visualIndex === 0
                isLast: wrapper.visualIndex === (root.rowCount - 1)
                prevHot: false
                nextHot: false

                editing: true
                hiddenRow: !!wrapper.modelData.hiddenRow
                isPinRow: !!wrapper.modelData.pin
                canMoveUp: wrapper.visualIndex > 0
                canMoveDown: wrapper.visualIndex < (root.rowCount - 1)

                scale: Appearance.reducedMotion ? 1.0 : (wrapper.rowHeld ? 1.02 : 1.0)
                opacity: Appearance.reducedMotion ? 1.0 : (wrapper.rowHeld ? 0.88 : (hiddenRow ? 0.45 : 1.0))

                Behavior on scale {
                    enabled: !Appearance.reducedMotion
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }

                Drag.active: wrapper.rowHeld
                Drag.keys: ["m3e-rail-row"]
                Drag.source: wrapper
                Drag.hotSpot.x: width / 2
                Drag.hotSpot.y: height / 2

                states: State {
                    when: wrapper.rowHeld
                    ParentChange {
                        target: editRowContent
                        parent: root
                    }
                    AnchorChanges {
                        target: editRowContent
                        anchors {
                            left: undefined
                            right: undefined
                            verticalCenter: undefined
                        }
                    }
                }

                onEditToggleHide: root.rowEditToggleHide(wrapper.modelData)
                onEditUnpin: root.rowEditUnpin(wrapper.modelData)
                onEditIconClicked: root.rowEditIcon(wrapper.modelData, editRowContent)
                onEditMove: delta => {
                    const fromIdx = wrapper.visualIndex;
                    const toIdx = fromIdx + delta;
                    if (toIdx < 0 || toIdx >= editVisualModel.items.count)
                        return;
                    editVisualModel.items.move(fromIdx, toIdx);
                    root.rowOrderCommitted(wrapper.orderedKeys());
                }
            }

            DropArea {
                anchors.fill: parent
                keys: ["m3e-rail-row"]
                onEntered: drag => {
                    if (!drag.source || drag.source.railGroupOwner !== root || drag.source.visualIndex === undefined)
                        return;
                    const fromIdx = drag.source.visualIndex;
                    const toIdx = wrapper.visualIndex;
                    if (fromIdx !== toIdx && fromIdx >= 0 && toIdx >= 0)
                        editVisualModel.items.move(fromIdx, toIdx);
                }
            }

            // Primary drag handle directly over the right-side drag_indicator (⋮⋮) button
            MouseArea {
                id: rightDragArea
                property bool held: false

                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 30
                z: 15
                preventStealing: true
                cursorShape: held ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                drag.target: held ? editRowContent : undefined
                drag.axis: Drag.YAxis
                drag.minimumY: 0
                drag.maximumY: Math.max(0, root.totalH - root.entryH)

                onPressed: {
                    root.dragging = true;
                    held = true;
                }
                onReleased: {
                    if (held) {
                        const keys = wrapper.orderedKeys();
                        held = false;
                        root.dragging = false;
                        root.rowOrderCommitted(keys);
                    }
                }
                onCanceled: {
                    held = false;
                    root.dragging = false;
                }
            }

            // Secondary drag handle on left icon + label area (leaves icon-edit on pins & ↑/↓/eye buttons clickable)
            MouseArea {
                id: leftDragArea
                property bool held: false

                anchors.left: parent.left
                anchors.leftMargin: wrapper.modelData.pin ? 44 : 0
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                anchors.rightMargin: 108
                z: 9
                preventStealing: true
                cursorShape: held ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                drag.target: held ? editRowContent : undefined
                drag.axis: Drag.YAxis
                drag.minimumY: 0
                drag.maximumY: Math.max(0, root.totalH - root.entryH)

                onPressed: {
                    root.dragging = true;
                    held = true;
                }
                onReleased: {
                    if (held) {
                        const keys = wrapper.orderedKeys();
                        held = false;
                        root.dragging = false;
                        root.rowOrderCommitted(keys);
                    }
                }
                onCanceled: {
                    held = false;
                    root.dragging = false;
                }
            }
        }
    }

    StyledListView {
        id: editListView
        visible: root.editing
        anchors.left: parent.left
        anchors.right: parent.right
        height: root.totalH
        interactive: false
        spacing: root.rowSpacing
        cacheBuffer: 0
        model: editVisualModel
        animatePopulate: false
        animateAppearance: !Appearance.reducedMotion
        animateMovement: !Appearance.reducedMotion
    }
}
