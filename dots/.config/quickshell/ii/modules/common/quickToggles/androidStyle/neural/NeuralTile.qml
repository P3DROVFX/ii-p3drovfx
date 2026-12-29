pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle

// The packer owns the outer rectangle. During a resize only surface changes,
// so even the tightest layout is measured in live pixels inside that surface.
AndroidWidgetTileBase {
    id: root

    default property alias face: body.data
    readonly property alias card: card
    readonly property real roomWidth: body.width
    readonly property real roomHeight: body.height
    // Desktop copies still belong to the wallpaper canvas. Its visibility
    // gate pauses polling and its drag handler owns presses on the card.
    readonly property var desktopHost: buttonData?.desktopHost ?? null
    readonly property bool live: shownOnScreen && (desktopHost ? desktopHost.live
        : !panel || pageIndex < 0 || pageIndex === panel.currentPage)
    readonly property bool polling: live && !desktopHost?.isPreview
    readonly property bool responding: live && !editMode && !Appearance.reducedMotion
    readonly property bool lifted: responding && card.hovered && !card.hoveredButton
    readonly property real shortSide: Math.min(surface.width, surface.height)
    readonly property int gutter: Math.round(Math.max(5, Math.min(22, shortSide * 0.088)))
    property real padX: Math.min(surface.width / 4, gutter + (surface.width >= 146 ? 4 : 1))
    property real padY: Math.min(surface.height / 4, gutter)
    property string actionName: ""
    signal activated()

    // Leave a core under the diffuse corners even on a 56 px row.
    surfaceColor: desktopHost ? "transparent" : Qt.alpha(card.colSurface, 0.52)
    // Only paint extends into the gap. The glow fades out halfway to the
    // next tile, without a large clipped layer or an enlarged hit target.
    clipContent: false

    NeuralCard {
        id: card
        anchors.fill: parent
        radius: root.surfaceRadius
        colSurface: root.desktopHost ? root.desktopHost.cardColor : defaultSurface
        paintMargin: root.desktopHost ? 22 : Math.max(1, Math.min(6, root.cellSpacing / 2))
        sideFade: root.desktopHost ? 12 : paintMargin
        enabled: !root.editMode && !root.isUnused
        interactive: !root.desktopHost && root.actionName !== ""
        accessibleName: root.actionName
        requireReleaseInside: true
        onClicked: root.activated()

        Item {
            id: body
            x: root.padX
            y: root.padY
            width: Math.max(0, card.width - 2 * x)
            height: Math.max(0, card.height - 2 * y)
        }
    }
}
