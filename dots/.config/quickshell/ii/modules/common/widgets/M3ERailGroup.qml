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
 * In `editing: true` mode, rows live in a keyed ListModel shown by
 * `StyledListView { animateMovement: true }` + `Drag` + `DropArea`, so users can drag
 * any row with animated reflow, OR click ↑/↓ buttons, and a new `rows` array is diffed
 * into the model instead of rebuilding every delegate.
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
Item {
    id: root

    property var rows: []               // [{ key, label, icon, loc, active, badge, badgeTone, usageRatio, usageColor, trailingText, trailingIcon, trailingClickable, trailingTooltip, trailingOnHover, hiddenRow, pin }]
    property string currentLoc: ""
    property bool collapsed: false
    property bool editing: false
    // When true, ↑/↓ only emit rowEditMove and the host writes the new order
    // (the keyed model then animates to it); otherwise the group moves the row itself.
    property bool hostHandlesMove: false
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
    property real rowHeight: 46
    readonly property real entryH: root.rowHeight
    readonly property real rowSpacing: 3
    readonly property real totalH: rowCount <= 0 ? 0 : (rowCount * entryH + (rowCount - 1) * rowSpacing)

    // Edit rows are all entryH tall; normal rows can be shorter (nested tree rows).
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
                rowHeight: root.rowHeight
                collapsed: root.collapsed
                indentLevel: Number(modelData.indentLevel ?? 0)
                trailingSubtle: !!modelData.trailingSubtle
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

    // ── Edit Mode: keyed ListModel + StyledListView animated drag ──────
    // The view owns a ListModel of row keys. Row data is looked up by key, so a
    // new `rows` array (a hide toggle, a committed order, a roots refresh) only
    // diffs the keys — delegates under the pointer survive and the dropped row
    // stays where it landed instead of the whole list being rebuilt.
    readonly property var rowByKey: {
        const map = {};
        const list = root.rows ?? [];
        for (let i = 0; i < list.length; i++)
            map[String(list[i]?.key ?? "")] = list[i];
        return map;
    }

    function _rowIsCurrent(row): bool {
        if (!row)
            return false;
        if (row.active !== undefined)
            return !!row.active;
        return String(row.loc ?? "") === root.currentLoc && root.currentLoc.length > 0;
    }

    function editOrderedKeys(): var {
        const keys = [];
        for (let i = 0; i < editRowsModel.count; i++)
            keys.push(editRowsModel.get(i).key);
        return keys;
    }

    function _syncEditRows(): void {
        if (root.dragging)
            return; // resynced on release
        if (!root.editing) {
            if (editRowsModel.count > 0)
                editRowsModel.clear();
            return;
        }
        const target = (root.rows ?? []).map(r => String(r?.key ?? ""));
        const want = {};
        for (let i = 0; i < target.length; i++)
            want[target[i]] = true;
        for (let i = editRowsModel.count - 1; i >= 0; i--) {
            if (!want[editRowsModel.get(i).key])
                editRowsModel.remove(i, 1);
        }
        for (let i = 0; i < target.length; i++) {
            let at = -1;
            for (let j = i; j < editRowsModel.count; j++) {
                if (editRowsModel.get(j).key === target[i]) {
                    at = j;
                    break;
                }
            }
            if (at < 0)
                editRowsModel.insert(i, { key: target[i] });
            else if (at !== i)
                editRowsModel.move(at, i, 1);
        }
    }

    onRowsChanged: root._syncEditRows()
    onEditingChanged: root._syncEditRows()
    Component.onCompleted: root._syncEditRows()

    ListModel {
        id: editRowsModel
    }

    Component {
        id: editRowDelegate

        Item {
            id: wrapper
            required property string key
            required property int index
            readonly property var rowData: root.rowByKey[wrapper.key] ?? ({})
            readonly property Item railGroupOwner: root

            width: editListView.width
            height: root.entryH
            implicitHeight: root.entryH

            property bool rowHeld: rightDragArea.held || leftDragArea.held

            function commitDrop(): void {
                const keys = root.editOrderedKeys();
                root.dragging = false;
                root.rowOrderCommitted(keys);
                root._syncEditRows();
            }

            M3ERailItem {
                id: editRowContent
                rowHeight: root.rowHeight
                width: wrapper.width
                height: wrapper.height
                anchors.left: parent ? parent.left : undefined
                anchors.right: parent ? parent.right : undefined
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined

                collapsed: root.collapsed
                indentLevel: Number(wrapper.rowData.indentLevel ?? 0)
                symbol: String(wrapper.rowData.icon ?? "folder")
                label: String(wrapper.rowData.label ?? "")
                current: root._rowIsCurrent(wrapper.rowData)
                dragOver: wrapper.rowHeld
                isFirst: wrapper.index === 0
                isLast: wrapper.index === (editRowsModel.count - 1)
                prevHot: false
                nextHot: false

                editing: true
                hiddenRow: !!wrapper.rowData.hiddenRow
                isPinRow: !!wrapper.rowData.pin
                // A host can scope ↑/↓ (e.g. to siblings in a tree); default is the whole list.
                canMoveUp: wrapper.rowData.canMoveUp !== undefined ? !!wrapper.rowData.canMoveUp : wrapper.index > 0
                canMoveDown: wrapper.rowData.canMoveDown !== undefined ? !!wrapper.rowData.canMoveDown : wrapper.index < (editRowsModel.count - 1)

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

                // On drop, glide from where the pointer let go into the row's slot
                // instead of snapping there.
                transitions: Transition {
                    to: ""
                    enabled: !Appearance.reducedMotion
                    ParentAnimation {
                        AnchorAnimation {
                            duration: Appearance.animation.elementMoveFast.duration
                            easing.type: Appearance.animation.elementMoveFast.type
                            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                        }
                    }
                }

                onEditToggleHide: root.rowEditToggleHide(wrapper.rowData)
                onEditUnpin: root.rowEditUnpin(wrapper.rowData)
                onEditIconClicked: root.rowEditIcon(wrapper.rowData, editRowContent)
                onEditMove: delta => {
                    if (root.hostHandlesMove) {
                        root.rowEditMove(wrapper.rowData, delta);
                        return;
                    }
                    const fromIdx = wrapper.index;
                    const toIdx = fromIdx + delta;
                    if (toIdx < 0 || toIdx >= editRowsModel.count)
                        return;
                    editRowsModel.move(fromIdx, toIdx, 1);
                    root.rowOrderCommitted(root.editOrderedKeys());
                }
            }

            DropArea {
                anchors.fill: parent
                keys: ["m3e-rail-row"]
                onEntered: drag => {
                    if (!drag.source || drag.source.railGroupOwner !== root || drag.source.index === undefined)
                        return;
                    const fromIdx = drag.source.index;
                    const toIdx = wrapper.index;
                    if (fromIdx !== toIdx && fromIdx >= 0 && toIdx >= 0)
                        editRowsModel.move(fromIdx, toIdx, 1);
                }
            }

            // Drag handle over the ⋮⋮ glyph. Sized from the row's own controls so it
            // never covers the eye/unpin button, whatever the icon font's metrics.
            MouseArea {
                id: rightDragArea
                property bool held: false

                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: editRowContent.editHandleWidth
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
                        held = false;
                        wrapper.commitDrop();
                    }
                }
                onCanceled: {
                    held = false;
                    root.dragging = false;
                    root._syncEditRows();
                }
            }

            // Secondary drag handle on the icon + label area; stops short of the
            // ↑/↓/eye controls and leaves the pin icon picker clickable.
            MouseArea {
                id: leftDragArea
                property bool held: false

                anchors.left: parent.left
                anchors.leftMargin: wrapper.rowData.pin ? 44 : 0
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                anchors.rightMargin: editRowContent.editControlsWidth + 2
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
                        held = false;
                        wrapper.commitDrop();
                    }
                }
                onCanceled: {
                    held = false;
                    root.dragging = false;
                    root._syncEditRows();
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
        model: editRowsModel
        delegate: editRowDelegate
        animatePopulate: false
        animateAppearance: !Appearance.reducedMotion
        animateMovement: !Appearance.reducedMotion
    }
}
