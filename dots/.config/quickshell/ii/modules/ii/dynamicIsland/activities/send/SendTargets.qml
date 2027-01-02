pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.core
import qs.modules.ii.dynamicIsland.activities.send

/**
 * Where what is being dragged can land: the ways to send it that work right now, and the
 * shelf. Only the one under the pointer is lit, and it takes room from its neighbours.
 *
 * One way out of a single place reads as a card, with a line for what letting go does.
 */
Item {
    id: root

    readonly property var source: IslandPolicy.sourceFor(root.parent, "localSend")
    /** Held through the fade: what was dropped can change what there is. */
    property var targets: []
    readonly property var live: root.source?.dragHovering ? root.source.targets : null
    onLiveChanged: if (root.live) root.targets = root.live
    Component.onCompleted: root.targets = root.live ?? []

    readonly property string aimed: root.source?.dragTarget ?? ""
    readonly property real pad: 10
    readonly property real gap: 8

    // ── Shares of the row ────────────────────────────────────────────────────
    /** One slot for each target there is, so that one coming or going moves the others. */
    readonly property var keys: ["localSend", "shelf", "phone", "prompter"]
    readonly property real weights: {
        let sum = 0;
        for (let i = 0; i < slots.count; i++)
            sum += slots.itemAt(i)?.weight ?? 0;
        return Math.max(0.001, sum);
    }
    readonly property real room: root.width - 2 * root.pad - root.gap * Math.max(0, root.targets.length - 1)
    function slotX(index) {
        let x = root.pad;
        for (let i = 0; i < index; i++) {
            const slot = slots.itemAt(i);
            x += slot ? slot.width + root.gap * slot.presence : 0;
        }
        return x;
    }

    Repeater {
        id: slots
        model: root.keys
        delegate: SendTarget {
            id: slot
            required property string modelData
            required property int index
            readonly property bool present: root.targets.includes(slot.modelData)
            property real presence: slot.present ? 1 : 0
            property real weight: !slot.present ? 0 : root.targets.length < 2 || root.aimed === "" ? 1
                : slot.lit ? 1.3 : 1 - 0.3 / (root.targets.length - 1)

            x: root.slotX(slot.index)
            y: root.pad
            width: root.room * slot.weight / root.weights
            height: root.height - 2 * root.pad
            visible: slot.presence > 0.01
            opacity: slot.presence

            lit: root.aimed === slot.modelData
            alone: root.targets.length < 2
            pointer: Qt.point((root.source?.dragPoint.x ?? 0) - slot.x, (root.source?.dragPoint.y ?? 0) - slot.y)
            name: root.source?.nameOf(slot.modelData) ?? ""
            symbol: root.source?.symbolOf(slot.modelData) ?? ""
            picture: slot.modelData === "phone" ? BluetoothDeviceImages.sourceForPhone(KdeConnectService.activeDeviceDisplayName) : ""
            detail: slot.modelData === "phone" ? SendModes.phone?.name ?? ""
                : slot.modelData === "localSend" ? Translation.tr("On this network")
                : slot.modelData === "shelf" ? Translation.tr("Keep for later") : ""
            promise: slot.modelData === "shelf" ? Translation.tr("Release to keep")
                : slot.modelData === "prompter" ? Translation.tr("Release to read") : Translation.tr("Release to send")

            Behavior on weight {
                enabled: !Appearance.reducedMotion
                NumberAnimation {
                    duration: Appearance.animation.elementMoveEnter.duration
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on presence {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(slot)
            }
        }
    }
}
