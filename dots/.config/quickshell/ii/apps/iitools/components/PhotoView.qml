import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// One photo or video, as large as it fits, and what can be done with it on this PC.
Rectangle {
    id: root
    readonly property var items: PhoneLink.gallery.items.some(i => i.id === ToolsStore.photo) ? PhoneLink.gallery.items : PhoneLink.recents.items
    readonly property int at: root.items.findIndex(i => i.id === ToolsStore.photo)
    readonly property var item: root.items[root.at] ?? null
    readonly property var files: PhoneLink.files
    readonly property bool video: root.item?.kind === "video"
    readonly property string full: root.files.full[ToolsStore.photo] ?? ""
    readonly property bool reachable: PhoneLink.gallery.files // the phone's folders are open to this PC
    readonly property bool ok: root.video ? root.reachable : root.full !== ""
    readonly property bool saved: root.files.saved.includes(ToolsStore.photo)
    readonly property string failure: root.files.errors[ToolsStore.photo] ?? ""
    readonly property string needFiles: Translation.tr("Turn on Phone files to play videos")

    radius: MonitorStyle.radiusCard
    color: MonitorStyle.l1
    clip: true
    focus: true
    opacity: 0
    scale: MonitorStyle.still ? 1 : 0.96
    Component.onCompleted: {
        root.forceActiveFocus();
        openAnim.restart();
    }
    ParallelAnimation {
        id: openAnim
        NumberAnimation { target: root; property: "opacity"; to: 1; duration: MonitorStyle.still ? 0 : MonitorStyle.spatial; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "scale"; to: 1; duration: MonitorStyle.still ? 0 : MonitorStyle.spatial; easing.type: Easing.OutCubic }
    }
    Follow { topics: ["recents"] }

    function step(by: int): void {
        const next = root.items[root.at + by];
        if (next)
            ToolsStore.photo = next.id;
    }
    readonly property string wanted: root.item && !root.video ? root.item.id : ""
    onWantedChanged: if (root.wanted !== "") PhoneLink.ask("gallery.get", root.wanted)
    Keys.onLeftPressed: root.step(-1)
    Keys.onRightPressed: root.step(1)
    Keys.onEscapePressed: ToolsStore.photo = ""

    Item {
        id: head
        x: 14
        y: 14
        width: parent.width - 34
        height: 46
        RoundButton { id: back; icon: "arrow_back"; text: Translation.tr("Back to gallery"); onClicked: ToolsStore.photo = "" }
        Column {
            anchors { left: back.right; leftMargin: 12; right: place.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            MText { width: parent.width; text: root.item?.name ?? ""; size: 18; leading: 24; tabular: false; axes: MonitorStyle.axesStrong }
            MText {
                width: parent.width
                text: !root.item ? "" : [root.item.taken > 0 ? new Date(root.item.taken).toLocaleString(Qt.locale(Translation.languageCode), Translation.tr("MMMM d, hh:mm")) : "", root.video ? Translation.tr("%1 video").arg(ToolsFormat.clock(root.item.duration)) : root.item.w > 0 ? `${root.item.w} × ${root.item.h}` : "",
                    PhoneLink.gallery.albums.find(a => String(a.id) === root.item.album)?.name ?? ""].filter(Boolean).join(" · ")
                size: 13
                leading: 18
                tabular: false
                color: MonitorStyle.sub
            }
        }
        Row {
            id: place
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 6
            MText { id: number; text: root.at + 1; size: 38; leading: 36; axes: MonitorStyle.axesDigits }
            MText { anchors.baseline: number.baseline; text: `/ ${ToolsFormat.number(PhoneLink.gallery.album === "" ? Math.max(PhoneLink.gallery.total, root.items.length) : root.items.length)}`; size: 22; axes: MonitorStyle.axesDigits; color: MonitorStyle.sub }
        }
    }
    Item {
        id: frame
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: tools.top; leftMargin: 20; rightMargin: 20; topMargin: 16; bottomMargin: 16 }
        readonly property real ratio: root.item?.w > 0 && root.item?.h > 0 ? root.item.w / root.item.h : 1
        ShapedImage { // what is already here, until the whole picture is
            id: small
            anchors.centerIn: parent
            width: Math.min(frame.width, frame.height * frame.ratio)
            height: width / frame.ratio
            radii: 23
            source: root.files.thumbs.includes(ToolsStore.photo) ? `${PhoneLink.gallery.thumbs || PhoneLink.recents.thumbs}/${ToolsStore.photo}.jpg` : ""
        }
        ShapedImage {
            anchors.fill: small
            visible: ready
            empty: "transparent"
            radii: 23
            source: root.video ? "" : root.full
        }
        RoundButton {
            visible: root.video
            anchors.centerIn: parent
            size: 84
            iconSize: 44
            filled: true
            icon: "play_arrow"
            base: MonitorStyle.p
            ink: MonitorStyle.onp
            enabled: root.reachable
            text: root.reachable ? Translation.tr("Open video") : root.needFiles
            onClicked: PhoneLink.ask("gallery.open", ToolsStore.photo)
        }
        Rectangle {
            visible: says.text !== ""
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 8 }
            width: Math.min(parent.width, says.implicitWidth + 50)
            height: 40
            radius: 20
            color: root.failure ? MonitorStyle.erc : MonitorStyle.sc
            MaterialSymbol { x: 14; anchors.verticalCenter: parent.verticalCenter; text: root.failure ? "error" : root.video ? "info" : "downloading"; iconSize: 18; color: says.color }
            MText {
                id: says
                x: 38
                width: parent.width - 50
                anchors.verticalCenter: parent.verticalCenter
                text: root.video ? (root.reachable ? "" : root.needFiles) : root.full !== "" ? "" : root.failure ? Translation.tr("Download failed: %1").arg(root.failure) : Translation.tr("Loading full resolution…")
                size: 13
                axes: MonitorStyle.axesStrong
                color: root.failure ? MonitorStyle.onerc : MonitorStyle.onsc
            }
        }
    }
    Row {
        id: tools
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 18 }
        spacing: 8
        Rectangle {
            width: buttons.width + 14
            height: 64
            radius: 32
            color: MonitorStyle.hi
            Row {
                id: buttons
                x: 7
                y: 7
                spacing: 4
                component Tool: RoundButton { size: 50; quiet: true; ink: MonitorStyle.tx }
                Tool { icon: "chevron_left"; enabled: root.at > 0; text: Translation.tr("Previous"); onClicked: root.step(-1) }
                Tool { visible: root.video; enabled: root.reachable; icon: "download"; text: root.reachable ? Translation.tr("Save to Pictures/Phone") : Translation.tr("Turn on Phone files to save videos"); onClicked: PhoneLink.ask("gallery.save", ToolsStore.photo) }
                Tool { enabled: root.ok; icon: "content_copy"; text: Translation.tr("Copy"); onClicked: PhoneLink.ask("gallery.copy", ToolsStore.photo) }
                Tool { visible: !root.video; enabled: root.ok; icon: "open_in_new"; text: Translation.tr("Open"); onClicked: PhoneLink.ask("gallery.open", ToolsStore.photo) }
                Tool { enabled: root.saved || root.reachable; icon: "folder_open"; text: Translation.tr("Show in folder"); onClicked: PhoneLink.ask("gallery.reveal", ToolsStore.photo) }
                Tool { icon: "chevron_right"; enabled: root.at < root.items.length - 1; text: Translation.tr("Next"); onClicked: root.step(1) }
            }
        }
        TextButton {
            readonly property bool roomy: root.width > 560
            height: 64
            radii: 23
            tone: "primary"
            compact: !roomy
            enabled: root.ok
            icon: root.video ? "play_arrow" : root.saved ? "check" : "download"
            text: root.video ? Translation.tr("Play on the PC") : root.saved ? Translation.tr("Saved") : Translation.tr("Save")
            onClicked: PhoneLink.ask(root.video ? "gallery.open" : "gallery.save", ToolsStore.photo)
        }
    }
}
