import QtQuick
import Quickshell.Widgets
import qs.gallery
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// Controls on the left, the phone's apps in the middle, and the mirror tall in the right sidebar.
Item {
    id: root
    readonly property bool wide: root.width >= 1240
    readonly property bool stacked: root.width < 860
    readonly property real barRoom: 104
    readonly property real stageWidth: root.width >= 1660 ? 420 : 372
    Component.onCompleted: PhoneLink.ask("apps.load")

    Loader { // one scroller for everything on a narrow window, panes beside the stage otherwise
        anchors.fill: parent
        sourceComponent: root.stacked ? column : root.wide ? three : two
    }
    Component {
        id: three
        Item {
            MirrorPane { width: 312; height: parent.height - 12; end: root.barRoom }
            AppsPane { x: 324; width: parent.width - 324 - root.stageWidth - 12; height: parent.height - 12; end: root.barRoom }
            Stage { x: parent.width - root.stageWidth; width: root.stageWidth; height: parent.height - 12; bare: true }
        }
    }
    Component {
        id: two
        Item {
            ClippingRectangle {
                width: parent.width - root.stageWidth - 12
                height: parent.height
                topLeftRadius: MonitorStyle.radiusCard
                topRightRadius: MonitorStyle.radiusCard
                bottomLeftRadius: 0
                bottomRightRadius: 0
                color: "transparent"
                contentUnderBorder: true

                Scroller {
                    id: side
                    anchors.fill: parent
                    spacing: 12
                    end: root.barRoom + 12
                    layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software && contentY > 1
                    layer.effect: EdgeFadeMask {
                        readonly property real h: Math.max(1, side.height)
                        startClear: 0
                        startSolid: Math.min(0.05, 18 / h)
                        endSolid: 1
                        endClear: 1
                    }
                    MirrorPane { width: side.width; height: implicitHeight; flat: true }
                    AppsPane { width: side.width; height: implicitHeight; flat: true }
                }
            }
            Stage { x: parent.width - root.stageWidth; width: root.stageWidth; height: parent.height - 12; bare: false }
        }
    }
    Component {
        id: column
        ClippingRectangle {
            topLeftRadius: MonitorStyle.radiusCard
            topRightRadius: MonitorStyle.radiusCard
            bottomLeftRadius: 0
            bottomRightRadius: 0
            color: "transparent"
            contentUnderBorder: true

            Scroller {
                id: all
                anchors.fill: parent
                spacing: 12
                end: root.barRoom + 12
                Stage { width: all.width; height: 620; bare: true; view: all }
                MirrorPane { width: all.width; height: implicitHeight; flat: true }
                AppsPane { width: all.width; height: implicitHeight; flat: true }
            }
        }
    }
}
