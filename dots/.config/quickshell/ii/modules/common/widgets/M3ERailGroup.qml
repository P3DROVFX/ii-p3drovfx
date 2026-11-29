pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * Vertical 3px-spaced group of M3ERailItem rows that coordinates dynamic notch
 * corner rounding across active, pressed, and drag-over neighbors.
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
ColumnLayout {
    id: root

    property var rows: []               // [{ key, label, icon, loc, active, badge, badgeTone, usageRatio, usageColor, trailingText, trailingIcon, trailingClickable, trailingTooltip }]
    property string currentLoc: ""
    property bool collapsed: false
    property int dragOverIdx: -1

    signal rowTriggered(var row)
    signal trailingTriggered(var row)

    property int _pressedIdx: -1

    spacing: 3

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
        for (let i = 0; i < rowRepeater.count; i++) {
            const it = rowRepeater.itemAt(i);
            if (!it || !it.visible)
                continue;
            const pt = surface.mapToItem(it, winX, winY);
            if (pt.x >= 0 && pt.y >= 0 && pt.x <= it.width && pt.y <= it.height)
                return { index: i, row: (root.rows ?? [])[i] };
        }
        return null;
    }

    Repeater {
        id: rowRepeater
        model: root.rows ?? []

        delegate: M3ERailItem {
            id: itemDelegate
            required property var modelData
            required property int index

            Layout.fillWidth: true
            collapsed: root.collapsed
            symbol: String(modelData.icon ?? "folder")
            label: String(modelData.label ?? "")
            badgeText: modelData.badge !== undefined && modelData.badge !== null ? String(modelData.badge) : ""
            badgeTone: String(modelData.badgeTone ?? "plain")
            trailingText: String(modelData.trailingText ?? "")
            trailingIcon: String(modelData.trailingIcon ?? "")
            trailingClickable: !!modelData.trailingClickable
            trailingTooltip: String(modelData.trailingTooltip ?? "")
            usageRatio: modelData.usageRatio !== undefined ? Number(modelData.usageRatio) : -1
            usageColor: modelData.usageColor !== undefined ? modelData.usageColor : Appearance.colors.colPrimary

            current: index === root.activeIdx
            dragOver: index === root.dragOverIdx
            isFirst: index === 0
            isLast: index === ((root.rows?.length ?? 1) - 1)
            prevHot: root.isHotIndex(index - 1)
            nextHot: root.isHotIndex(index + 1)

            onDownChanged: {
                if (down)
                    root._pressedIdx = index;
                else if (root._pressedIdx === index)
                    root._pressedIdx = -1;
            }
            onTriggered: root.rowTriggered(itemDelegate.modelData)
            onTrailingClicked: root.trailingTriggered(itemDelegate.modelData)
        }
    }
}
