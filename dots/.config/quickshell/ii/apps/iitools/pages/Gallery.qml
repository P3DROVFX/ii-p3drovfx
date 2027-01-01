import QtQuick
import QtQuick.Controls as Controls
import Quickshell.Widgets
import qs.gallery
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// The phone's photos and videos by day, and one of them large.
Item {
    id: root
    readonly property var gallery: PhoneLink.gallery
    readonly property bool ready: root.gallery.state === "ready"
    readonly property var items: root.gallery.items
    readonly property real rowHeight: root.width <= 520 ? 118 : 190
    Follow { topics: ["gallery", "files"] }

    function thumb(id: string): string {
        return PhoneLink.files.thumbs.includes(id) ? `${root.gallery.thumbs}/${id}.jpg` : "";
    }
    function dayName(ms: real): string {
        const day = new Date(ms), now = new Date();
        const start = d => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
        const back = Math.round((start(now) - start(day)) / 86400000);
        if (!(ms > 0))
            return Translation.tr("Unknown date");
        if (back <= 1)
            return back === 1 ? Translation.tr("Yesterday") : Translation.tr("Today");
        const text = day.toLocaleDateString(Qt.locale(Translation.languageCode), day.getFullYear() === now.getFullYear() ? Translation.tr("dddd, MMMM d") : Translation.tr("MMMM d, yyyy"));
        return text[0].toLocaleUpperCase() + text.slice(1);
    }

    // Lines of the list: a day's name, then its photos in rows that fill the width.
    readonly property var lines: {
        const lines = [], w = root.width - 2, h = root.rowHeight;
        let day = null, row = null, sum = 0;
        const close = last => {
            if (!row)
                return;
            // Every photo grows with its own shape; a short last row stops at 640.
            const spare = w - 3 * (row.cells.length - 1) - sum * h;
            for (const c of row.cells)
                c.w = Math.min(640, c.ar * h + Math.max(-sum * h, spare) * c.ar / sum);
            row.last = last;
            lines.push(row);
            row = null;
            sum = 0;
        };
        root.items.forEach((item, index) => {
            const name = root.dayName(item.taken);
            if (day?.name !== name) {
                close(true);
                day = { type: "day", name: name, count: 0 };
                lines.push(day);
            }
            day.count++;
            const ar = Math.max(0.5, Math.min(2.4, item.w > 0 && item.h > 0 ? item.w / item.h : 1));
            if (row && (sum + ar) * h + 3 * row.cells.length > w)
                close(false);
            row = row ?? { type: "row", first: lines[lines.length - 1] === day, cells: [] };
            row.cells.push({ item: item, ar: ar, index: index });
            sum += ar;
        });
        close(true);
        return lines;
    }

    // ── The grid ──
    ClippingRectangle {
        anchors.fill: parent
        visible: root.ready && ToolsStore.photo === "" && root.items.length > 0
        topLeftRadius: MonitorStyle.radiusCard
        topRightRadius: MonitorStyle.radiusCard
        bottomLeftRadius: 0
        bottomRightRadius: 0
        color: "transparent"
        contentUnderBorder: true

        ListView {
            id: list
            anchors.fill: parent
            clip: true
            model: root.lines.length
            cacheBuffer: 400
            boundsBehavior: Flickable.StopAtBounds
            reuseItems: true
            Controls.ScrollBar.vertical: StyledScrollBar {}
            WheelGlide { target: list }
            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software && contentY > 1
            layer.effect: EdgeFadeMask {
                readonly property real h: Math.max(1, list.height)
                startClear: 0
                startSolid: Math.min(0.05, 18 / h)
                endSolid: 1
                endClear: 1
            }
        onContentYChanged: ask.restart()
        onVisibleChanged: if (visible) ask.restart()
        header: Item {
            width: list.width
            height: strip.height + 18
            Flickable {
                id: strip
                width: parent.width - 60 - (total.visible ? total.width + 20 : 0)
                height: 134
                contentWidth: albums.width
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                Row {
                    id: albums
                    spacing: 4
                    Repeater {
                        model: [{ id: "", name: Translation.tr("All"), count: root.gallery.total, cover: root.gallery.albums[0]?.cover }, ...root.gallery.albums]
                        DynCard {
                            id: album
                            required property var modelData
                            readonly property bool on: String(album.modelData.id) === root.gallery.album
                            width: 116
                            height: 134
                            radii: 23
                            clickable: true
                            base: "transparent"
                            color: hovered ? MonitorStyle.alpha(MonitorStyle.tx, 0.05) : "transparent"
                            label: album.modelData.name
                            onClicked: PhoneLink.ask("gallery.album", String(album.modelData.id))
                            ShapedImage {
                                id: cover
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 8
                                width: 84
                                height: 84
                                shape: album.on ? MonitorStyle.shapes.cookie12 : ""
                                radii: 26
                                source: root.thumb(String(album.modelData.cover ?? ""))
                            }
                            Rectangle {
                                anchors { horizontalCenter: parent.horizontalCenter; top: cover.bottom; topMargin: 8 }
                                width: Math.min(104, name.implicitWidth + 20)
                                height: 26
                                radius: 13
                                color: album.on ? MonitorStyle.sc : "transparent"
                                MText { id: name; x: 10; width: parent.width - 20; anchors.verticalCenter: parent.verticalCenter; text: album.modelData.name || Translation.tr("Untitled"); size: 13; tabular: false; axes: MonitorStyle.axesStrong; color: album.on ? MonitorStyle.onsc : MonitorStyle.tx }
                            }
                            Tip { text: `${album.modelData.name} · ${ToolsFormat.number(album.modelData.count ?? 0)}`; shown: album.hovered }
                        }
                    }
                }
            }
            Column {
                id: total
                visible: root.width > 520 && root.gallery.total >= 0
                anchors { right: refresh.left; rightMargin: 16; bottom: strip.bottom; bottomMargin: 10 }
                MText { anchors.right: parent.right; text: ToolsFormat.number(root.gallery.albums.find(a => String(a.id) === root.gallery.album)?.count ?? root.gallery.total); size: 52; leading: 47; axes: MonitorStyle.axesDigits; color: MonitorStyle.p }
                MText { anchors.right: parent.right; text: Translation.tr("photos and videos"); size: 13; leading: 18; color: MonitorStyle.sub }
            }
            RoundButton { id: refresh; anchors { right: parent.right; rightMargin: 4; bottom: strip.bottom; bottomMargin: 10 } icon: "refresh"; spinning: root.gallery.loading; text: Translation.tr("Refresh"); onClicked: PhoneLink.ask("gallery.refresh") }
        }
        footer: Item {
            width: list.width
            height: root.gallery.more ? 180 : 104
            TextButton { visible: root.gallery.more; anchors.horizontalCenter: parent.horizontalCenter; y: 16; icon: "expand_more"; enabled: !root.gallery.loading; text: root.gallery.loading ? Translation.tr("Loading gallery…") : Translation.tr("Load more"); onClicked: PhoneLink.ask("gallery.more") }
        }
        delegate: Item {
            id: line
            required property int index
            readonly property var row: root.lines[line.index]
            width: list.width
            height: line.row?.type === "day" ? 52 : root.rowHeight + (line.row?.last ? 18 : 3)
            Row {
                visible: line.row?.type === "day"
                x: 6
                y: 12
                spacing: 10
                MText { text: line.row?.name ?? ""; size: 18; leading: 24; tabular: false; axes: MonitorStyle.axesStrong }
                MText { text: line.row?.count ?? ""; size: 22; leading: 24; axes: MonitorStyle.axesDigits; color: MonitorStyle.sub }
            }
            Row {
                spacing: 3
                Repeater {
                    model: line.row?.cells ?? []
                    ShapedImage {
                        id: cell
                        required property var modelData
                        required property int index
                        readonly property bool head: line.row.first && index === 0
                        readonly property bool tail: line.row.first && index === line.row.cells.length - 1
                        width: modelData.w
                        height: root.rowHeight
                        source: root.thumb(modelData.item.id)
                        radii: over.hovered ? 32 : [head ? 23 : 6, tail ? 23 : 6, line.row.last && index === line.row.cells.length - 1 ? 23 : 6, line.row.last && index === 0 ? 23 : 6]
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: Translation.tr("Open %1").arg(modelData.item.name)
                        Keys.onReturnPressed: ToolsStore.photo = modelData.item.id
                        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: ToolsStore.photo = cell.modelData.item.id }
                        Rectangle {
                            visible: cell.modelData.item.kind === "video"
                            x: 8
                            y: parent.height - 32
                            width: length.implicitWidth + 30
                            height: 24
                            radius: 12
                            color: MonitorStyle.sc
                            MaterialSymbol { x: 5; anchors.verticalCenter: parent.verticalCenter; text: "play_arrow"; iconSize: 16; fill: 1; color: MonitorStyle.onsc }
                            MText { id: length; x: 22; anchors.verticalCenter: parent.verticalCenter; text: ToolsFormat.clock(cell.modelData.item.duration); size: 12; axes: MonitorStyle.axesValue; color: MonitorStyle.onsc }
                        }
                    }
                }
            }
        }
        }
    }
    // Asks the phone for the thumbnails near what is on screen, and for the next page near the end.
    Timer {
        id: ask
        interval: 120
        running: true
        onTriggered: {
            if (!root.ready || !list.visible)
                return;
            const from = Math.max(0, list.indexAt(10, list.contentY - 300)), bottom = list.indexAt(10, list.contentY + list.height + 300);
            const ids = root.lines.slice(from, bottom < 0 ? undefined : bottom + 1).slice(0, 60).reduce((all, l) => all.concat((l.cells ?? []).map(c => c.item.id)), []);
            // The covers ride along: a request replaces the phone's queue.
            PhoneLink.ask("gallery.thumbs", ids.concat(root.gallery.albums.slice(0, 24).map(a => String(a.cover ?? "")).filter(Boolean)));
            if (root.gallery.more && !root.gallery.loading && list.contentY + list.height > list.contentHeight - 400)
                PhoneLink.ask("gallery.more");
        }
    }
    onLinesChanged: ask.restart()

    // ── Without it ──
    Item {
        anchors.fill: parent
        visible: !root.ready || root.items.length === 0
        readonly property bool loading: root.ready && root.gallery.loading && root.gallery.error === ""
        Column {
            visible: parent.loading
            width: parent.width
            spacing: 18
            MText { x: 6; text: Translation.tr("Loading gallery…"); size: 18; leading: 24; axes: MonitorStyle.axesStrong }
            Grid {
                spacing: 3
                columns: Math.max(2, Math.floor(root.width / 200))
                Repeater {
                    model: 18
                    Rectangle { width: (root.width - 3 * (parent.columns - 1)) / parent.columns; height: root.rowHeight; radius: 6; color: MonitorStyle.l2 }
                }
            }
            clip: true
        }
        BigMessage {
            id: message
            visible: !parent.loading
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -40
            width: Math.min(460, root.width - 32)
            readonly property bool setup: !root.ready
            readonly property bool failed: root.ready && root.gallery.error !== ""
            icon: setup ? "photo_library" : failed ? "cloud_off" : "imagesmode"
            shape: setup ? MaterialShape.Shape.Cookie9Sided : failed ? MaterialShape.Shape.Cookie6Sided : MaterialShape.Shape.Flower
            title: !PhoneLink.device.isIi ? Translation.tr("The gallery comes through ii tools") : setup ? Translation.tr("Set up gallery on the phone") : failed ? Translation.tr("Couldn't load gallery") : Translation.tr("No photos or videos")
            body: !PhoneLink.device.isIi ? Translation.tr("KDE Connect does not list photos. Pair the phone with ii tools to see them here.") : setup ? Translation.tr("This page updates by itself once it is on.") : failed ? Translation.tr("The phone did not answer") : Translation.tr("Photos and videos from your phone will appear here.")
            Column {
                visible: message.setup && PhoneLink.device.isIi
                width: Math.min(440, message.width)
                spacing: 3
                Repeater {
                    model: [Translation.tr("Open <b>ii tools</b> on the phone"), Translation.tr("Go to <b>Tools → Phone gallery</b>"), Translation.tr("Allow <b>Photos and videos</b>"), Translation.tr("Turn on <b>Let the PC browse gallery</b>")]
                    DynCard {
                        id: step
                        required property string modelData
                        required property int index
                        width: parent.width
                        height: 64
                        radii: [index === 0 ? 23 : 6, index === 0 ? 23 : 6, index === 3 ? 23 : 6, index === 3 ? 23 : 6]
                        ShapeBadge { x: 12; anchors.verticalCenter: parent.verticalCenter; size: 38; shape: ToolsShapes.turn(step.index); color: ToolsShapes.tone(step.index)[0]
                            MText { anchors.centerIn: parent; text: step.index + 1; size: 20; axes: MonitorStyle.axesDigits; color: ToolsShapes.tone(step.index)[1] } }
                        MText { x: 62; width: parent.width - 76; anchors.verticalCenter: parent.verticalCenter; text: step.modelData.replace(/<\/?b>/g, ""); axes: MonitorStyle.axesStrong; wrapMode: Text.Wrap }
                    }
                }
            }
            TextButton { visible: message.failed; tone: "primary"; icon: "refresh"; text: Translation.tr("Retry"); onClicked: PhoneLink.ask("gallery.refresh") }
        }
    }

    Loader {
        anchors.fill: parent
        active: ToolsStore.photo !== ""
        sourceComponent: PhotoView {}
    }
}
