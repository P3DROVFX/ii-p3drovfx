import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// The mirror in the middle, what it does at one side and the phone's apps at the other.
Item {
    id: root
    readonly property bool wide: root.width >= 1240
    readonly property bool stacked: root.width < 860
    readonly property real barRoom: 104
    Component.onCompleted: PhoneLink.ask("apps.load")

    Loader { // one scroller for everything on a narrow window, panes beside the stage otherwise
        anchors.fill: parent
        sourceComponent: root.stacked ? column : root.wide ? three : two
    }
    Component {
        id: three
        Item {
            MirrorPane { width: 320; height: parent.height; end: root.width < 1572 ? root.barRoom : 20 }
            Stage { x: 332; width: parent.width - 332 - 376; height: parent.height }
            AppsPane { x: parent.width - 364; width: 364; height: parent.height; end: root.width < 1572 ? root.barRoom : 20 }
        }
    }
    Component {
        id: two
        Item {
            Stage { width: parent.width - 356; height: parent.height }
            Scroller {
                id: side
                x: parent.width - 344
                width: 344
                height: parent.height
                spacing: 12
                end: root.barRoom
                MirrorPane { width: side.width; height: implicitHeight; flat: true }
                AppsPane { width: side.width; height: implicitHeight; flat: true }
            }
        }
    }
    Component {
        id: column
        Scroller {
            id: all
            spacing: 12
            end: root.barRoom
            Stage { width: all.width; height: 620; bare: true; view: all }
            MirrorPane { width: all.width; height: implicitHeight; flat: true }
            AppsPane { width: all.width; height: implicitHeight; flat: true }
        }
    }
}
