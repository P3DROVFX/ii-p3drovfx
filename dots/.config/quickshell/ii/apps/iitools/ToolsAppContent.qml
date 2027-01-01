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
    property string shownSheet: ToolsStore.sheet
    property real sheetProgress: root.sheetOpen ? 1 : 0
    onSheetOpenChanged: {
        if (root.sheetOpen)
            root.shownSheet = ToolsStore.sheet;
    }
    Connections {
        target: ToolsStore
        function onSheetChanged() {
            if (ToolsStore.sheet !== "")
                root.shownSheet = ToolsStore.sheet;
        }
    }
    Behavior on sheetProgress {
        enabled: !MonitorStyle.still
        NumberAnimation {
            duration: MonitorStyle.spatial
            easing.type: Easing.OutCubic
        }
    }
    onSheetProgressChanged: {
        if (!root.sheetOpen && root.sheetProgress === 0)
            root.shownSheet = "";
    }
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
    Instantiator {
        model: ToolsStore.pages
        Shortcut {
            required property string modelData
            required property int index
            sequences: [`Ctrl+${index + 1}`]
            onActivated: ToolsStore.go(modelData)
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
            bottom: parent.bottom; bottomMargin: 0
        }

        Item {
            id: stage
            width: body.width - (!root.compact ? Math.round(412 * root.sheetProgress) : 0)
            height: body.height
            readonly property bool barShown: ToolsStore.photo === ""
            readonly property url targetSource: Qt.resolvedUrl(`pages/${ToolsStore.connected || ToolsStore.page === "settings" ? root.pageName : "Away"}.qml`)
            property bool useB: false
            readonly property Item activePage: useB ? slotB : slotA

            Component.onCompleted: {
                slotA.source = targetSource;
                slotA.opacity = 1;
                slotA.yOffset = 0;
                slotA.scale = 1;
            }
            onTargetSourceChanged: {
                const next = useB ? slotA : slotB;
                const prev = useB ? slotB : slotA;
                if (prev.source === targetSource)
                    return;
                next.entering = true;
                next.opacity = 0;
                next.yOffset = MonitorStyle.still ? 0 : 18;
                next.scale = MonitorStyle.still ? 1 : 0.985;
                next.z = 1;
                prev.z = 0;
                next.source = targetSource;
                if (next.status === Loader.Ready)
                    stage.swap();
            }
            function swap(): void {
                const next = useB ? slotA : slotB;
                const prev = useB ? slotB : slotA;
                if (!next.entering)
                    return;
                next.entering = false;
                useB = !useB;
                if (MonitorStyle.still) {
                    next.opacity = 1;
                    next.yOffset = 0;
                    next.scale = 1;
                    prev.opacity = 0;
                    prev.source = "";
                    return;
                }
                crossIn.target = next;
                crossOut.target = prev;
                crossIn.restart();
                crossOut.restart();
            }

            Item {
                id: pageHost
                anchors.fill: parent

                component PageSlot: Loader {
                    id: slot
                    property bool entering: false
                    property real yOffset: 0
                    anchors.fill: parent
                    asynchronous: false
                    visible: opacity > 0 || entering
                    transform: Translate { y: slot.yOffset }
                    onLoaded: if (slot.entering) stage.swap()
                }
                PageSlot { id: slotA }
                PageSlot { id: slotB; opacity: 0 }
            }

            ParallelAnimation {
                id: crossIn
                property Item target: slotA
                NumberAnimation { target: crossIn.target; property: "opacity"; to: 1; duration: Math.round(MonitorStyle.spatial * 0.78); easing.type: Easing.OutCubic }
                NumberAnimation { target: crossIn.target; property: "yOffset"; to: 0; duration: Math.round(MonitorStyle.spatial * 0.85); easing.type: Easing.OutCubic }
                NumberAnimation { target: crossIn.target; property: "scale"; to: 1; duration: Math.round(MonitorStyle.spatial * 0.85); easing.type: Easing.OutCubic }
            }
            SequentialAnimation {
                id: crossOut
                property Loader target: slotB
                ParallelAnimation {
                    NumberAnimation { target: crossOut.target; property: "opacity"; to: 0; duration: Math.round(MonitorStyle.fast * 0.9); easing.type: Easing.OutCubic }
                    NumberAnimation { target: crossOut.target; property: "yOffset"; to: -10; duration: Math.round(MonitorStyle.fast * 0.9); easing.type: Easing.OutCubic }
                }
                ScriptAction {
                    script: {
                        if (crossOut.target && crossOut.target !== stage.activePage && !crossOut.target.entering)
                            crossOut.target.source = "";
                    }
                }
            }

            NavBar {
                id: navBar
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 20
                room: stage.width
                backdrop: pageHost
                opacity: stage.barShown ? 1 : 0
                visible: opacity > 0
                transform: Translate {
                    y: stage.barShown ? 0 : 24
                    Behavior on y { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutCubic } }
                }
                Behavior on opacity { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutCubic } }
            }
        }
        Loader {
            id: sheet
            active: root.shownSheet !== ""
            anchors.right: parent.right
            width: root.compact ? body.width : 400
            height: body.height - 12
            opacity: root.sheetProgress
            source: root.shownSheet !== "" ? Qt.resolvedUrl(`sheets/${root.shownSheet[0].toUpperCase()}${root.shownSheet.slice(1)}Sheet.qml`) : ""
            transform: Translate {
                x: MonitorStyle.still ? 0 : Math.round((1 - root.sheetProgress) * 44)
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
