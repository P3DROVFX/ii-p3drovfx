import QtQuick
import Quickshell.Widgets
import qs.gallery
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor

/// The phone at the side and, beside it, what is going on: calls and pairing first, then the cards.
Item {
    id: root
    readonly property string form: root.width >= 1240 ? "tall" : root.width > 1010 ? "side" : root.width >= 620 ? "band" : "stack"
    readonly property bool beside: root.form === "tall" || root.form === "side"
    readonly property bool ends: root.form !== "tall" // hero and cards scroll as one

    Follow { topics: ["call"] }

    ClippingRectangle {
        anchors.fill: parent
        anchors.leftMargin: root.ends ? 0 : hero.width + 12
        topLeftRadius: MonitorStyle.radiusCard
        topRightRadius: MonitorStyle.radiusCard
        bottomLeftRadius: 0
        bottomRightRadius: 0
        color: "transparent"
        contentUnderBorder: true

        Scroller {
            id: flow
            anchors.fill: parent
            end: 112
            clip: true
            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software && contentY > 1
            layer.effect: EdgeFadeMask {
                readonly property real h: Math.max(1, flow.height)
                startClear: 0
                startSolid: Math.min(0.05, 18 / h)
                endSolid: 1
                endClear: 1
            }
            Item {
                width: flow.width
                height: root.beside ? Math.max(column.height, root.ends ? hero.height : 0) : hero.height + 12 + column.height
                Column {
                    id: column
                    x: root.form === "side" ? hero.width + 12 : 0
                    y: root.beside ? 0 : hero.height + 12
                    width: parent.width - x
                    spacing: 12
                    Repeater {
                        model: PhoneLink.device.requests
                        PairNotice {
                            required property var modelData
                            width: column.width
                            request: modelData
                        }
                    }
                    Loader {
                        width: column.width
                        active: PhoneLink.call.state !== "idle"
                        visible: active
                        sourceComponent: CallNotice {}
                    }
                    Bento {
                        id: bento
                        width: column.width
                        columns: root.width <= 520 ? 2 : root.width < 1240 ? 4 : 6
                        cell: root.width >= 1700 ? 104 : 88
                        height: implicitHeight
                    }
                    BigMessage {
                        visible: ToolsStore.cards.length === 0 && !ToolsStore.editing
                        width: column.width
                        icon: "dashboard_customize"
                        shape: MaterialShape.Shape.Flower
                        title: Translation.tr("Home is empty")
                        body: Translation.tr("Add the cards you want to see here.")
                        TextButton {
                            tone: "primary"
                            icon: "add"
                            text: Translation.tr("Add cards")
                            onClicked: {
                                ToolsStore.editing = true;
                                ToolsStore.sheet = "cards";
                            }
                        }
                    }
                }
            }
        }
    }
    Hero {
        id: hero
        parent: root.ends ? flow.contentItem : root
        form: root.form
        pageWidth: root.width
        underBar: root.form === "tall" && root.width < 1500
        // Beside a longer column it stays in view.
        y: root.form === "side" ? Math.max(0, Math.min(flow.contentY + Math.min(0, root.height - height - 74), flow.contentHeight - flow.end - height)) : 0
        width: root.form === "tall" ? (root.width >= 1700 ? 600 : root.width <= 1420 ? 440 : 500) : root.form === "side" ? 352 : root.width
        height: root.form === "tall" ? Math.min(root.height - 12, 940) : root.form === "side" ? 664 : root.form === "band" ? 500 : 610
    }
}
