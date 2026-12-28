import QtQuick

// Only a desktop widget canvas supplies a lock pointer. Other Neural surfaces
// keep using normal hover, including the lock layout preview in Edit Mode.
HoverHandler {
    id: tracker
    readonly property Item canvas: {
        for (let node = parent; node; node = node.parent) {
            if ("lockHoverPoint" in node)
                return node;
        }
        return null;
    }
    readonly property var lockPoint: enabled && parent?.visible ? canvas?.lockHoverPoint : null
    readonly property point position: lockPoint ? parent.mapFromItem(null, lockPoint.x, lockPoint.y) : point.position
    readonly property bool inside: lockPoint ? parent.contains(position) : hovered
}
