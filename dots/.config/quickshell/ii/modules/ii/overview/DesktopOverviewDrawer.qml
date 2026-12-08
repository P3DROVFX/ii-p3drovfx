import QtQuick
import qs.modules.tablet.appDrawer

TabletAppDrawer {
    toolHostComponent: appDrawerToolHost
    showTabletSystemApps: false
    allowHomeScreenPlacement: false
    allowDragToLaunch: false

    Component {
        id: appDrawerToolHost
        SearchPanelHost {}
    }
}
