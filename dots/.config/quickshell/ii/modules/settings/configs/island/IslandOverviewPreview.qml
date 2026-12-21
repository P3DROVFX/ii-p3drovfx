import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.ii.overview

Item {
    id: overviewFace
    readonly property real searchHeight: 54
    readonly property real gap: 8
    readonly property real contentTargetWidth: Math.max(Config.options.search.baseWidth ?? 440, grid.implicitWidth)
    readonly property real contentTargetHeight: overviewFace.searchHeight + overviewFace.gap + grid.implicitHeight

    SearchBar {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        y: 4
        height: overviewFace.searchHeight - 8
        searchingText: ""
    }
    OverviewWidget {
        id: grid
        anchors.horizontalCenter: parent.horizontalCenter
        y: overviewFace.searchHeight + overviewFace.gap
        hosted: true
        panelWindow: overviewFace.QsWindow.window
        monitorIndex: Math.max(0, Quickshell.screens.indexOf(overviewFace.QsWindow.window?.screen ?? null))
        gridRows: 2
        gridColumns: 3
        fixedScale: 0.15
        suppressEntrance: true
    }
}
