import QtQuick
import qs.monitor
import qs.monitor.components

/// The frame: top bar, rail, the page, its side sheet, and the transient message.
FocusScope {
    id: root
    focus: true
    signal closeRequested

    Keys.onEscapePressed: event => {
        if (sheet.open)
            MonitorStore.closeSheet();
        else
            root.closeRequested();
        event.accepted = true;
    }
    Shortcut {
        sequences: ["Ctrl+F"]
        onActivated: {
            MonitorStore.go("proc");
            page.item?.focusSearch();
        }
    }

    Rectangle {
        anchors.fill: parent
        color: MonitorStyle.bg
    }

    // The cards stop fitting below this size (a tiled window): from there on everything shrinks together.
    Item {
        id: desk
        readonly property real fit: root.width <= 0 || root.height <= 0 ? 1 : Math.min(1, root.width / (MonitorStore.railOpen ? 1290 : 1140), root.height / MonitorStyle.windowHeight)
        width: root.width / desk.fit
        height: root.height / desk.fit
        scale: desk.fit
        transformOrigin: Item.TopLeft

        TopBar {
            id: topBar
            anchors {
                left: parent.left; leftMargin: MonitorStyle.pad
                right: parent.right; rightMargin: MonitorStyle.pad
                top: parent.top; topMargin: 4
            }
            height: MonitorStyle.topBar
            onCloseRequested: root.closeRequested()
        }

        Rail {
            id: rail
            x: MonitorStyle.pad
            y: 82
            height: parent.height - y - MonitorStyle.pad
        }

        Loader {
            id: sheet
            readonly property bool open: MonitorStore.sheet.length > 0 || (MonitorStore.selected > 0 && MonitorStore.page === "proc")
            anchors { right: parent.right; rightMargin: MonitorStyle.pad; top: rail.top; bottom: rail.bottom }
            width: sheet.open ? MonitorStyle.sheet : 0
            source: MonitorStore.sheet === "settings" ? "pages/SettingsSheet.qml" : MonitorStore.sheet === "task" ? "pages/TaskSheet.qml" : sheet.open ? "pages/ProcessSheet.qml" : ""
            asynchronous: false
            onOpenChanged: if (!sheet.open) page.forceActiveFocus()
            transform: Translate { id: sheetSlide; x: 0 }
            onLoaded: {
                if (!MonitorStyle.still)
                    sheetEnter.restart();
            }
            ParallelAnimation {
                id: sheetEnter
                NumberAnimation { target: sheetSlide; property: "x"; from: 40; to: 0; duration: MonitorStyle.spatial; easing.type: Easing.BezierSpline; easing.bezierCurve: MonitorStyle.decel }
                NumberAnimation { target: sheet; property: "opacity"; from: 0; to: 1; duration: MonitorStyle.spatial; easing.type: Easing.BezierSpline; easing.bezierCurve: MonitorStyle.decel }
            }
        }

        MonitorSetup {
            anchors.fill: page
            visible: !page.visible
        }

        Loader {
            id: page
            visible: MonitorData.status === "running" || MonitorStore.page === "sys"
            focus: true
            anchors {
                left: rail.right; leftMargin: MonitorStyle.gap
                top: rail.top; bottom: rail.bottom
                right: sheet.open ? sheet.left : parent.right
                rightMargin: MonitorStyle.pad
            }
            source: "pages/" + (MonitorStore.showAll ? "DisksPage" : MonitorStore.isPart ? "PartPage" : ({ home: "HomePage", proc: "ProcessesPage", hw: "HardwarePage", sys: "ServicesPage" })[MonitorStore.page]) + ".qml"
            asynchronous: false
            transform: Translate { id: pageSlide; y: 0 }
            Connections { // the parts share one page, which stays loaded between them
                target: MonitorStore
                function onPageChanged() {
                    if (!MonitorStyle.still)
                        pageEnter.restart();
                }
            }
            ParallelAnimation {
                id: pageEnter
                NumberAnimation { target: pageSlide; property: "y"; from: 24; to: 0; duration: MonitorStyle.spatial; easing.type: Easing.BezierSpline; easing.bezierCurve: MonitorStyle.decel }
                NumberAnimation { target: page; property: "opacity"; from: 0; to: 1; duration: MonitorStyle.spatial; easing.type: Easing.BezierSpline; easing.bezierCurve: MonitorStyle.decel }
            }
        }

        Snack {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 28
            z: 10
        }
    }
}
