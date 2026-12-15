pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.texteditor

/**
 * Connected button group (e.g., Undo/Redo, Previous/Next) (§7.3).
 *
 * Gap 4, outer corners 22 (radiusGroupOuter), inner junctions 6 (radiusGroupInner).
 * Pressed segment morphs to full pill and widens 46 -> 58 (motionSmall).
 *
 * Model entries: [{ icon, tooltip, enabled, action }]
 */
Row {
    id: root

    property var items: []
    property int buttonHeight: TeStyle.controlHeight
    property int baseWidth: 46
    property int pressedWidth: 58
    property int iconSize: 20
    property int pressedIdx: -1

    signal triggered(int index)

    spacing: 4

    Repeater {
        model: root.items

        delegate: TeIconButton {
            id: segBtn
            required property var modelData
            required property int index

            readonly property bool isFirst: index === 0
            readonly property bool isLast: index === (root.items.length - 1)
            readonly property bool isPressed: root.pressedIdx === index
            readonly property real rOuter: TeStyle.pill(height)
            readonly property real rInner: TeStyle.radiusGroupInner

            symbol: String(modelData.icon ?? "")
            iconSize: root.iconSize
            tooltip: String(modelData.tooltip ?? "")
            enabled: modelData.enabled !== undefined ? Boolean(modelData.enabled) : true
            interactiveScale: false
            variant: "control"

            implicitHeight: root.buttonHeight
            implicitWidth: isPressed ? root.pressedWidth : root.baseWidth

            topLeftRadius: (isFirst || isPressed) ? rOuter : rInner
            bottomLeftRadius: topLeftRadius
            topRightRadius: (isLast || isPressed) ? rOuter : rInner
            bottomRightRadius: topRightRadius

            Behavior on implicitWidth {
                enabled: !TeStyle.reducedMotion
                animation: TeStyle.motionSmall.numberAnimation.createObject(this)
            }
            Behavior on topLeftRadius {
                enabled: !TeStyle.reducedMotion
                animation: TeStyle.motionSmall.numberAnimation.createObject(this)
            }
            Behavior on topRightRadius {
                enabled: !TeStyle.reducedMotion
                animation: TeStyle.motionSmall.numberAnimation.createObject(this)
            }

            onDownChanged: {
                if (down)
                    root.pressedIdx = index;
                else if (root.pressedIdx === index)
                    root.pressedIdx = -1;
            }

            onClicked: {
                if (typeof modelData.action === "function")
                    modelData.action();
                root.triggered(index);
            }
        }
    }
}
