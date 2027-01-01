import QtQuick
import Quickshell.Widgets
import qs.gallery
import qs.monitor

/// A column at a page's side: it scrolls by itself, or (`flat`) is as tall as what it holds.
ClippingRectangle {
    id: root
    property bool flat: false
    property real end: 20
    property alias spacing: body.spacing
    default property alias items: body.items
    readonly property alias flick: body
    implicitHeight: body.contentHeight + 20
    radius: MonitorStyle.radiusCard
    color: MonitorStyle.l1
    contentUnderBorder: true

    ClippingRectangle {
        anchors {
            fill: parent
            margins: 20
            bottomMargin: root.flat ? 0 : 12
        }
        radius: root.flat ? 0 : 18
        color: "transparent"
        contentUnderBorder: true

        Scroller {
            id: body
            anchors.fill: parent
            interactive: !root.flat
            spacing: 14
            end: root.flat ? 20 : root.end
            layer.enabled: !root.flat && GraphicsInfo.api !== GraphicsInfo.Software && (contentY > 1 || contentY + height < contentHeight - 1)
            layer.effect: EdgeFadeMask {
                readonly property real h: Math.max(1, body.height)
                startClear: 0
                startSolid: body.contentY > 1 ? Math.min(0.06, 18 / h) : 0
                endSolid: body.contentY + body.height < body.contentHeight - 1 ? Math.max(0.92, 1 - 22 / h) : 1
                endClear: 1
            }
        }
    }
}
