import QtQuick

/**
 * Where one item of a DockMorphPopup is on its way between the tile and the
 * card. `source` is its picture's rect on the tile (null when the tile does not
 * show it); the item rests at `restX`/`restY` with a picture `size` wide.
 *
 * Bind the host item's `transform` to a Scale (origin 0,0) by `scale` followed
 * by a Translate by `x`/`y`, and its opacity to `opacity`.
 */
QtObject {
    id: root

    property var popup: null
    property int index: 0
    property real restX: 0
    property real restY: 0
    property real size: 1

    readonly property var source: root.popup?.sourceRects[root.index] ?? null
    readonly property rect home: root.popup?.homeRect ?? Qt.rect(0, 0, 0, 0)
    // An item the tile has no room for comes out of its middle, half a picture wide.
    readonly property real fromSize: root.source ? root.source.width : Math.min(root.home.width, root.home.height) * 0.2
    readonly property real fromX: root.source ? root.source.x : root.home.x + (root.home.width - root.fromSize) / 2
    readonly property real fromY: root.source ? root.source.y : root.home.y + (root.home.height - root.fromSize) / 2

    readonly property real progressX: root.popup?.progressX ?? 1
    readonly property real progressY: root.popup?.progressY ?? 1
    readonly property real progressSize: Math.min(root.progressX, root.progressY)

    readonly property real x: (1 - root.progressX) * (root.fromX - (root.popup?.contentX ?? 0) - root.restX)
    readonly property real y: (1 - root.progressY) * (root.fromY - (root.popup?.contentY ?? 0) - root.restY)
    readonly property real scale: Math.max(0.01, 1 + (1 - root.progressSize) * (root.fromSize / Math.max(1, root.size) - 1))
    readonly property real opacity: root.source ? 1 : (root.popup?.phase(0.15, 0.6) ?? 1)
}
