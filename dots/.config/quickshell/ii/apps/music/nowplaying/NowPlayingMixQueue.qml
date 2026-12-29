pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Full-page Queue matching MixFila (solid colPrimaryContainer page, rows full width).
// Next song is big (92 px), others are 66 px; transition rows sit between songs when Mix is on.
Rectangle {
    id: root

    required property var np
    signal tabPicked(string tab)

    readonly property color pc: MusicStyle.colPrimaryContainer
    readonly property color onpc: MusicStyle.colOnPrimaryContainer
    readonly property color tc: MusicStyle.colTertiaryContainer
    readonly property color ontc: MusicStyle.colOnTertiaryContainer
    readonly property color rowBg: MusicStyle.mixDark(root.pc, 0.82)
    readonly property bool mixOn: MusicMix.playback.active
    readonly property string playlistId: MusicMix.playback.activePlaylistId || ""
    readonly property bool compact: width < 700

    readonly property int curIdx: MusicPlayer.currentIndex
    property var upcomingTracks: []

    function _rebuildUpcoming(): void {
        const out = [];
        const q = MusicPlayer.queue;
        const n = q ? q.count : 0;
        const start = Math.max(0, MusicPlayer.currentIndex + 1);
        for (let i = start; i < n; i++) {
            const row = q.get(i);
            if (!row) continue;
            const durMs = Number(row.durationMs || 0);
            const durSec = durMs > 0 ? durMs / 1000 : Number(row.duration || 0);
            out.push({
                queueIndex: i,
                videoId: String(row.videoId || ""),
                title: String(row.title || ""),
                artistsText: String(row.artistsText || ""),
                coverUrl: String(row.coverUrl || row.thumbnail || ""),
                duration: durSec,
                bpm: Number(row.bpm || 0)
            });
        }
        root.upcomingTracks = out;
    }

    Component.onCompleted: root._rebuildUpcoming()
    Connections {
        target: MusicPlayer
        function onQueueVersionChanged() { root._rebuildUpcoming(); }
        function onCurrentIndexChanged() { root._rebuildUpcoming(); }
    }

    readonly property int totalCount: root.upcomingTracks.length
    readonly property int totalDurationSec: {
        let s = 0;
        for (let i = 0; i < root.upcomingTracks.length; i++) {
            s += Math.max(0, Math.round(Number(root.upcomingTracks[i].duration || 0)));
        }
        return s;
    }
    readonly property string summaryText: {
        const songsPart = MusicStyle.plural(root.totalCount, "1 song", "%1 songs");
        const mins = Math.max(1, Math.round(root.totalDurationSec / 60));
        return songsPart + " · " + Translation.tr("%1 min").arg(mins);
    }

    color: root.pc

    // Drag-to-reorder state: the held row follows the pointer, the others make room for it.
    property int dragFrom: -1
    property int dragTo: -1
    property real dragY: 0
    property real dragStep: 0
    property bool settling: false
    property bool swapping: false

    function _trackAt(queueIdx: int): var {
        const q = MusicPlayer.queue;
        if (!q || queueIdx < 0 || queueIdx >= q.count) return null;
        return q.get(queueIdx);
    }

    // Changing the queue rebuilds the rows: stay at the same place of the list.
    function _keepScroll(change): void {
        const y = list.contentY;
        change();
        Qt.callLater(() => {
            list.forceLayout();
            list.contentY = Math.max(list.originY, Math.min(y, list.originY + Math.max(0, list.contentHeight - list.height)));
        });
    }

    function _slotOf(queueIdx: int): var {
        for (let i = 0; i < list.count; i++) {
            if (root.upcomingTracks[i]?.queueIndex === queueIdx) return list.itemAtIndex(i);
        }
        return null;
    }

    // Released: glide to the free place, then change the queue.
    function _finishDrag(): void {
        if (root.dragFrom < 0 || root.settling) return;
        const from = root._slotOf(root.dragFrom), to = root._slotOf(root.dragTo);
        let target = 0;
        if (from && to && from !== to)
            target = root.dragTo > root.dragFrom ? to.y + to.height - from.height - from.y : to.y - from.y;
        root.settling = true;
        settle.to = target;
        settle.restart();
    }
    function _dropDone(): void {
        const from = root.dragFrom, to = root.dragTo;
        const apply = () => {
            root.dragFrom = -1;
            root.dragTo = -1;
            root.dragY = 0;
            root.settling = false;
        };
        if (from >= 0 && to >= 0 && from !== to) {
            // The new rows are already in place: they must not glide there again.
            root.swapping = true;
            root._keepScroll(() => { MusicPlayer.queueMove(from, to); apply(); });
            root.swapping = false;
        }
        else
            apply();
    }
    NumberAnimation {
        id: settle
        target: root
        property: "dragY"
        duration: MusicStyle.animate ? 180 : 0
        easing.type: Easing.OutCubic
        onFinished: root._dropDone()
    }

    // Header + list area
    Item {
        id: contentArea
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.leftMargin: root.compact ? 16 : 32
        anchors.rightMargin: root.compact ? 16 : 32
        anchors.topMargin: 88
        anchors.bottomMargin: 112

        RowLayout {
            id: headerRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 56
            spacing: 16

            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Up next")
                font.pixelSize: root.compact ? 32 : 44
                axes: MusicStyle.axesMixStageB
                lineHeightMode: Text.FixedHeight
                lineHeight: root.compact ? 36 : 50
                font.letterSpacing: -0.02 * (root.compact ? 32 : 44)
                color: root.onpc
                elide: Text.ElideRight
            }

            MusicText {
                visible: root.totalCount > 0 && !root.compact
                text: root.summaryText
                font.pixelSize: 15
                font.weight: 600
                color: root.onpc
            }

            RippleButton {
                id: mixToggle
                Layout.preferredHeight: 48
                Layout.preferredWidth: mixRow.implicitWidth + 40
                buttonRadius: 24
                colBackground: root.mixOn ? root.tc : root.rowBg
                colBackgroundHover: root.mixOn ? root.tc : MusicStyle.mixDark(root.pc, 0.74)
                colRipple: root.mixOn
                    ? Qt.rgba(root.ontc.r, root.ontc.g, root.ontc.b, 0.14)
                    : MusicStyle.mixDark(root.pc, 0.66)
                enabled: MusicPlayer.queue.count > 1 && (root.mixOn || MusicMix.available)
                opacity: enabled ? 1 : 0.45
                Accessible.name: Translation.tr("Mix")
                Accessible.role: Accessible.CheckBox
                Accessible.checkable: true
                Accessible.checked: root.mixOn
                onClicked: MusicPlayer.toggleQueueMix()
                Behavior on colBackground { enabled: MusicStyle.animate; ColorAnimation { duration: MusicStyle.motionFast.duration } }

                Row {
                    id: mixRow
                    anchors.centerIn: parent
                    spacing: 8
                    MusicIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: "join_inner"
                        filled: MusicStyle.mixIconFilled
                        size: 22
                        color: root.mixOn ? root.ontc : root.onpc
                    }
                    MusicText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("Mix")
                        font.pixelSize: 15
                        font.weight: 700
                        color: root.mixOn ? root.ontc : root.onpc
                    }
                }
                MusicFocusRing { target: mixToggle; radiusValue: 24; ringColor: root.onpc }
            }
        }

        ListView {
            id: list
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: headerRow.bottom
            anchors.bottom: parent.bottom
            anchors.topMargin: 8
            clip: true
            spacing: 3
            model: root.upcomingTracks
            boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds

            delegate: Column {
                id: slot
                required property var modelData
                required property int index
                readonly property bool isFirst: index === 0
                readonly property bool isLast: index === list.count - 1
                readonly property int qIdx: modelData.queueIndex
                readonly property var prevTrack: root._trackAt(slot.qIdx - 1)
                readonly property var analysis: modelData.videoId ? MusicMix.analysis.analysisOf(modelData.videoId) : null
                readonly property int bpmVal: Math.round(Number(slot.analysis?.bpm || modelData.bpm || 0))
                readonly property bool held: root.dragFrom >= 0 && slot.qIdx === root.dragFrom
                property bool leaving: false
                readonly property real makeRoom: root.dragFrom < 0 || slot.held ? 0
                    : (slot.qIdx > root.dragFrom && slot.qIdx <= root.dragTo ? -root.dragStep
                    : (slot.qIdx < root.dragFrom && slot.qIdx >= root.dragTo ? root.dragStep : 0))
                property real shift: slot.makeRoom
                Behavior on shift {
                    enabled: MusicStyle.animate && root.dragFrom >= 0 && !root.swapping
                    NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                }
                z: slot.held ? 5 : 0
                transform: Translate { y: slot.held ? root.dragY : slot.shift }

                function leave(): void {
                    if (slot.leaving) return;
                    if (!MusicStyle.animate) { root._keepScroll(() => MusicPlayer.queueRemove(slot.qIdx)); return; }
                    slot.leaving = true;
                    leaveAnim.start();
                }
                NumberAnimation {
                    id: leaveAnim
                    target: slot
                    property: "opacity"
                    to: 0
                    duration: MusicStyle.motionFast.duration
                    onFinished: root._keepScroll(() => MusicPlayer.queueRemove(slot.qIdx))
                }

                width: list.width
                spacing: 3

                // Transition row above this track (hidden while dragging touched rows)
                Loader {
                    width: parent.width
                    active: root.mixOn && !!slot.prevTrack
                    visible: active
                    // The pairs change with the order: they step aside while a row is held.
                    opacity: root.dragFrom >= 0 ? 0 : 1
                    Behavior on opacity { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
                    height: active ? 40 : 0
                    sourceComponent: NowPlayingMixTransitionRow {
                        width: slot.width
                        height: 40
                        primaryPage: true
                        playlistId: root.playlistId || "queue"
                        fromTrack: slot.prevTrack
                        toTrack: slot.modelData
                    }
                }

                // Song row
                Rectangle {
                    id: rowRect
                    width: parent.width
                    height: slot.isFirst ? 92 : 66
                    topLeftRadius: 8
                    topRightRadius: 8
                    bottomLeftRadius: slot.isLast ? 32 : 8
                    bottomRightRadius: slot.isLast ? 32 : 8
                    color: slot.held ? MusicStyle.mixDark(root.pc, 0.68) : (rowHover.containsMouse || removeBtn.hovered ? MusicStyle.mixDark(root.pc, 0.76) : root.rowBg)
                    Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: MusicStyle.motionFast.duration } }

                    MouseArea {
                        id: rowHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: MusicPlayer.selectTrack(slot.qIdx)
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 16
                        spacing: 16

                        // Cover wrapper (76px wide so small and big covers stay aligned)
                        Item {
                            Layout.preferredWidth: slot.isFirst ? 76 : 76
                            Layout.preferredHeight: slot.isFirst ? 72 : 46
                            MusicCover {
                                anchors.centerIn: parent
                                width: slot.isFirst ? 72 : 46
                                height: width
                                radius: slot.isFirst ? 20 : 13
                                url: slot.modelData.coverUrl
                            }
                        }

                        // Title
                        MusicText {
                            Layout.fillWidth: true
                            text: slot.modelData.title
                            font.pixelSize: slot.isFirst ? (root.compact ? 26 : 40) : (root.compact ? 20 : 28)
                            axes: MusicStyle.axesMixQueueTitle
                            font.letterSpacing: -0.02 * (slot.isFirst ? 40 : 28)
                            color: root.onpc
                            elide: Text.ElideRight
                        }

                        // Artist
                        MusicText {
                            visible: !root.compact
                            Layout.preferredWidth: 150
                            text: slot.modelData.artistsText
                            font.pixelSize: 15
                            font.weight: 600
                            color: root.onpc
                            elide: Text.ElideRight
                        }

                        // BPM
                        MusicText {
                            visible: root.width > 820 && slot.bpmVal > 0
                            Layout.preferredWidth: 72
                            text: Translation.tr("%1 BPM").arg(slot.bpmVal)
                            font.pixelSize: 15
                            font.weight: 600
                            color: root.onpc
                        }

                        // Duration, which gives its place to "remove" under the pointer: no column moves.
                        Item {
                            Layout.preferredWidth: root.width > 640 ? 40 : 28
                            Layout.preferredHeight: 28
                            MusicText {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                visible: root.width > 640 && slot.modelData.duration > 0
                                opacity: 1 - removeBtn.opacity
                                text: MusicStyle.formatDuration(slot.modelData.duration)
                                font.pixelSize: 15
                                font.weight: 600
                                color: root.onpc
                            }
                            RippleButton {
                                id: removeBtn
                                readonly property bool shown: (rowHover.containsMouse || removeBtn.hovered || removeBtn.visualFocus) && root.dragFrom < 0
                                opacity: shown ? 1 : 0
                                Behavior on opacity { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 28
                                height: 28
                                buttonRadius: 14
                                colBackground: "transparent"
                                colBackgroundHover: Qt.rgba(root.onpc.r, root.onpc.g, root.onpc.b, 0.16)
                                Accessible.name: Translation.tr("Remove from queue")
                                onClicked: slot.leave()
                                contentItem: MusicIcon {
                                    anchors.centerIn: parent
                                    symbol: "close"
                                    filled: MusicStyle.mixIconFilled
                                    size: 18
                                    color: root.onpc
                                }
                                MusicToolTip { text: Translation.tr("Remove from queue") }
                            }
                        }

                        // Drag handle
                        Item {
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 36
                            MusicIcon {
                                anchors.centerIn: parent
                                symbol: "drag_indicator"
                                filled: MusicStyle.mixIconFilled
                                size: 22
                                color: root.onpc
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                preventStealing: true
                                property real grabY: 0
                                onPressed: mouse => {
                                    if (root.settling || root.dragFrom >= 0) return;
                                    grabY = mapToItem(contentArea, mouse.x, mouse.y).y + list.contentY;
                                    root.dragStep = slot.height + list.spacing;
                                    root.dragY = 0;
                                    root.dragTo = slot.qIdx;
                                    root.dragFrom = slot.qIdx;
                                }
                                onPositionChanged: mouse => {
                                    if (!pressed || root.dragFrom !== slot.qIdx || root.settling) return;
                                    root.dragY = mapToItem(contentArea, mouse.x, mouse.y).y + list.contentY - grabY;
                                    // Where the middle of the held row is now.
                                    const idx = list.indexAt(20, slot.y + slot.height / 2 + root.dragY);
                                    if (idx >= 0 && idx < root.upcomingTracks.length) {
                                        root.dragTo = root.upcomingTracks[idx].queueIndex;
                                    }
                                }
                                onReleased: root._finishDrag()
                                onCanceled: {
                                    root.dragTo = root.dragFrom;
                                    root._finishDrag();
                                }
                            }
                        }
                    }
                }
            }

            // Empty state
            MusicEmptyState {
                anchors.centerIn: parent
                width: Math.min(parent.width, 400)
                visible: root.totalCount === 0
                symbol: "queue_music"
                title: Translation.tr("Queue is empty")
                text: Translation.tr("Add songs to see upcoming mixes")
            }
        }

        // Soft bottom fade so scrolled rows don't cut hard above the transport bar
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 40
            opacity: list.atYEnd ? 0 : 1
            Behavior on opacity { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(root.pc.r, root.pc.g, root.pc.b, 0) }
                GradientStop { position: 1.0; color: root.pc }
            }
        }
    }

    NowPlayingMixChrome {
        anchors.fill: parent
        np: root.np
        activeTab: "queue"
        onTabPicked: tab => root.tabPicked(tab)
    }
}
