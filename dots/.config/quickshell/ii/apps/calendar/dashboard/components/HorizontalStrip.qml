pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.calendar.dashboard

/** Scroll a single horizontal row with a wheel, touchpad or the end buttons. */
RowLayout {
    id: strip
    default property alias items: container.data
    property alias rowWidth: viewport.contentWidth
    property real increment: 180
    readonly property bool overflow: strip.rowWidth > strip.width + 1
    spacing: 4

    function moveBy(delta: real): void {
        viewport.cancelFlick();
        viewport.contentX = Math.max(0, Math.min(viewport.contentWidth - viewport.width, viewport.contentX + delta));
    }

    IconButton {
        visible: strip.overflow
        size: 32
        symbol: "chevron_left"
        tooltip: Translation.tr("Previous")
        enabled: !viewport.atXBeginning
        opacity: enabled ? 1 : 0.35
        onClicked: strip.moveBy(-strip.increment)
    }

    Flickable {
        id: viewport
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumWidth: 0
        clip: true
        contentHeight: height
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalFlick
        onContentWidthChanged: returnToBounds()
        onWidthChanged: returnToBounds()

        Item {
            id: container
            width: viewport.contentWidth
            height: viewport.height
        }

        WheelHandler {
            target: null
            enabled: strip.overflow
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const pixels = event.pixelDelta;
                const angle = event.angleDelta;
                const delta = pixels.x || pixels.y || (angle.x || angle.y) * strip.increment / 240;
                strip.moveBy(-delta);
                event.accepted = true;
            }
        }
    }

    IconButton {
        visible: strip.overflow
        size: 32
        symbol: "chevron_right"
        tooltip: Translation.tr("Next")
        enabled: !viewport.atXEnd
        opacity: enabled ? 1 : 0.35
        onClicked: strip.moveBy(strip.increment)
    }
}
