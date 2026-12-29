import QtQuick
import qs.modules.common

// Lets the light pass between the NeuralButtons inside it, at any depth.
// Buttons find their group on their own. NeuralCard already is one.
Item {
    id: neuralGroup

    readonly property bool isNeuralGroup: true
    readonly property alias hovered: groupHover.inside
    property Item hoveredButton: null
    // The last position is kept on exit, so light fades where the pointer left.
    property point hoverPosition: Qt.point(width / 2, height / 2)

    NeuralHoverHandler {
        id: groupHover
        onPositionChanged: if (inside && !Appearance.reducedMotion) neuralGroup.hoverPosition = position
        onInsideChanged: if (inside && !Appearance.reducedMotion) neuralGroup.hoverPosition = position
    }

    property var neuralButtons: []
    function register(button: Item): void {
        neuralButtons.push(button)
        Qt.callLater(arrange)
    }
    // Number the buttons in declaration order, which picks their resting
    // arcs. They complete in no useful order, so compare places in the tree.
    function arrange(): void {
        const path = button => {
            const steps = []
            for (let item = button; item && item !== neuralGroup; item = item.parent)
                steps.unshift(Array.from(item.parent?.children ?? []).indexOf(item))
            return steps
        }
        const placed = neuralButtons.map(button => ({ button, path: path(button) }))
        placed.sort((a, b) => {
            const at = a.path.findIndex((step, i) => step !== b.path[i])
            return at < 0 ? a.path.length - b.path.length : a.path[at] - (b.path[at] ?? -1)
        })
        placed.forEach((entry, i) => entry.button.groupIndex = i)
    }
    function unregister(button: Item): void {
        neuralButtons = neuralButtons.filter(other => other !== button)
        if (hoveredButton === button)
            hoveredButton = null
        if (leaving === button)
            leaving = null
        if (entering === button)
            entering = null
        if (releasedBy === button)
            releasedBy = null
    }

    property Item leaving: null
    property Item entering: null
    property Item releasedBy: null
    property point releasePoint
    property real releaseTime: 0
    function buttonHoverChanged(button: Item, inside: bool): void {
        if (inside) {
            hoveredButton = button
            entering = button
        } else {
            if (hoveredButton === button)
                hoveredButton = null
            leaving = button
        }
        // Settle both ends one tick later, when the new position is known.
        Qt.callLater(passLight)
    }
    function passLight(): void {
        const now = Date.now()
        if (leaving) {
            const from = leaving
            const at = from.mapFromItem(neuralGroup, hoverPosition.x, hoverPosition.y)
            const edge = from.clampPoint(at)
            const dx = at.x - edge.x, dy = at.y - edge.y, length = Math.hypot(dx, dy)
            let next = false
            if (length > 0) {
                const x = at.x + dx / length * 10, y = at.y + dy / length * 10
                next = neuralButtons.some(other => other !== from && other.visible && other.contains(other.mapFromItem(from, x, y)))
            }
            from.setDoor(edge, next)
            releasedBy = from
            releasePoint = from.mapToItem(neuralGroup, edge.x, edge.y)
            releaseTime = now
        }
        if (entering) {
            const at = entering.mapFromItem(neuralGroup, releasePoint.x, releasePoint.y)
            entering.setDoor(entering.clampPoint(at), releasedBy !== null && releasedBy !== entering && now - releaseTime < 300)
        }
        leaving = null
        entering = null
    }
}
