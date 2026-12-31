import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.iitools.components
import qs.monitor

/**
 * The window: a header, one page, the floating bar and at most one side sheet. Only the page on
 * screen exists, and so does only its sheet.
 */
Rectangle {
    id: root
    signal closed
    color: MonitorStyle.bg
    readonly property bool compact: root.width <= 760
    readonly property bool sheetOpen: ToolsStore.sheet !== ""
    readonly property string pageName: ({ home: "Home", screen: "Screen", camera: "Camera", gallery: "Gallery", people: "People", settings: "Settings" })[ToolsStore.page]

    // What the frame itself shows, whatever the page: the phone, the badges, the dots.
    Follow { topics: ["device", "notifs", "mirror", "camera", "mic", "apps", "config"] }

    focus: true
    Keys.onEscapePressed: {
        if (ToolsStore.sheet !== "")
            ToolsStore.sheet = "";
        else if (ToolsStore.photo !== "")
            ToolsStore.photo = "";
        else if (ToolsStore.editing)
            ToolsStore.editing = false;
    }
    Repeater {
        model: ToolsStore.pages
        Item {
            required property string modelData
            required property int index
            Shortcut {
                sequences: [`Ctrl+${parent.index + 1}`]
                onActivated: ToolsStore.go(parent.modelData)
            }
        }
    }

    Header {
        id: header
        x: 16
        y: 4
        width: parent.width - 32
        height: 64
        compact: root.compact
        tiny: root.width <= 480
        onClosed: root.closed()
    }
    Item {
        id: body
        anchors {
            top: header.bottom
            left: parent.left; leftMargin: 12
            right: parent.right; rightMargin: 12
            bottom: parent.bottom; bottomMargin: 12
        }

        Item {
            id: stage
            width: body.width - (root.sheetOpen && !root.compact ? 412 : 0)
            height: body.height

            Loader {
                id: page
                anchors.fill: parent
                asynchronous: true
                source: Qt.resolvedUrl(`pages/${ToolsStore.connected || ToolsStore.page === "settings" ? root.pageName : "Away"}.qml`)
                onSourceChanged: page.opacity = 0
                onLoaded: enter.restart()
                transform: Translate { id: rise }
                ParallelAnimation {
                    id: enter
                    NumberAnimation { target: page; property: "opacity"; from: 0; to: 1; duration: MonitorStyle.still ? 0 : MonitorStyle.spatial; easing.type: Easing.OutCubic }
                    NumberAnimation { target: rise; property: "y"; from: MonitorStyle.still ? 0 : 24; to: 0; duration: MonitorStyle.still ? 0 : MonitorStyle.spatial; easing.type: Easing.OutCubic }
                }
            }
            NavBar {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 16
                room: stage.width
                visible: ToolsStore.photo === ""
            }
        }
        Loader {
            id: sheet
            active: root.sheetOpen
            anchors.right: parent.right
            width: root.compact ? body.width : 400
            height: body.height
            source: root.sheetOpen ? Qt.resolvedUrl(`sheets/${ToolsStore.sheet[0].toUpperCase()}${ToolsStore.sheet.slice(1)}Sheet.qml`) : ""
            onLoaded: slide.restart()
            transform: Translate { id: shift }
            ParallelAnimation {
                id: slide
                NumberAnimation { target: sheet; property: "opacity"; from: 0; to: 1; duration: MonitorStyle.still ? 0 : MonitorStyle.spatial; easing.type: Easing.OutCubic }
                NumberAnimation { target: shift; property: "x"; from: MonitorStyle.still ? 0 : 24; to: 0; duration: MonitorStyle.still ? 0 : MonitorStyle.spatial; easing.type: Easing.OutCubic }
            }
        }
    }

    DropZone { anchors.fill: parent }
    Toast {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 74
        room: root.width
    }
}
