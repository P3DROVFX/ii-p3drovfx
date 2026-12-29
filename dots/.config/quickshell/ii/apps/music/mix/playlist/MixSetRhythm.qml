// "Set rhythm" BPM skyline card matching MixPlaylist and MixCurtidas prototypes.
// One bar per song, height scaled by BPM, overlap/gap by transition kind, pending dimmed.
// Scales from 2 to 500 songs (thin bars without numbers when narrow).
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music
import "../../MusicMixLogic.js" as MixLogic

Rectangle {
    id: root

    property string playlistId: ""
    property var tracks: []
    property int maxVisualBars: 120

    signal trackClicked(int trackIndex)

    readonly property int totalTracks: root.tracks ? root.tracks.length : 0
    readonly property var _barsInfo: {
        void MusicMix.stateVersion;
        void MusicMix.analysis.analysisVersion;
        const list = Array.from(root.tracks || []);
        const count = list.length;
        const bpms = [];
        let minBpm = 999;
        let maxBpm = 0;
        let firstBpm = 0;
        let lastBpm = 0;
        let transitionCount = 0;
        let adjustedCount = 0;

        for (let i = 0; i < count; i++) {
            const vid = String(list[i]?.videoId || "");
            const meta = vid ? MusicMix.analysis.analysisOf(vid) : null;
            const bpm = Number(meta?.bpm || 0);
            bpms.push(bpm);
            if (bpm > 0) {
                if (firstBpm === 0) firstBpm = Math.round(bpm);
                lastBpm = Math.round(bpm);
                if (bpm < minBpm) minBpm = bpm;
                if (bpm > maxBpm) maxBpm = bpm;
            }
            if (i < count - 1) {
                const nvid = String(list[i + 1]?.videoId || "");
                const tr = (root.playlistId && vid && nvid) ? MusicMix.shownTransition(root.playlistId, vid, nvid) : null;
                const d = MixLogic.transitionDisplay(tr);
                if (d.kind === "mix") transitionCount++;
                if (d.adjusted) adjustedCount++;
            }
        }
        if (minBpm >= maxBpm) {
            minBpm = 85;
            maxBpm = 135;
        }
        return {
            bpms: bpms,
            minBpm: minBpm,
            maxBpm: maxBpm,
            firstBpm: firstBpm,
            lastBpm: lastBpm,
            transitions: transitionCount,
            adjusted: adjustedCount
        };
    }

    // Sub-sample only for rendering > maxVisualBars so 500 tracks never choke layout
    readonly property int displayCount: Math.min(root.totalTracks, root.maxVisualBars)
    readonly property real chartH: 136
    readonly property real innerPadX: 20

    radius: MusicStyle.radiusHuge
    color: MusicStyle.colLayer1
    implicitHeight: 276
    implicitWidth: 410

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: root.innerPadX
        anchors.rightMargin: root.innerPadX
        anchors.topMargin: 18
        anchors.bottomMargin: 18
        spacing: 14

        // Header row: title + BPM range
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MusicText {
                text: Translation.tr("Set rhythm")
                font.pixelSize: 18
                font.weight: 700
                color: MusicStyle.colOnSurface
            }

            Item { Layout.fillWidth: true }

            MusicText {
                visible: root._barsInfo.firstBpm > 0 && root._barsInfo.lastBpm > 0
                text: Translation.tr("%1 → %2 BPM").arg(root._barsInfo.firstBpm).arg(root._barsInfo.lastBpm)
                font.pixelSize: 14
                font.weight: 600
                font.features: MusicStyle.tabular
                color: MusicStyle.colSubtext
            }
        }

        // Skyline bars container
        Item {
            id: chartArea
            Layout.fillWidth: true
            Layout.fillHeight: true

            readonly property int n: root.displayCount
            readonly property bool showNumbers: n > 0 && n <= 16 && (width / n) >= 28
            readonly property real baseGap: {
                if (n <= 1) return 0;
                if (n > 40) return 1;
                if (n > 18) return 2;
                return -6; // overlap like prototype when spacious
            }
            readonly property bool overlap: baseGap < 0
            // Gap before each bar: joined songs overlap, a cut touches, no mix leaves air.
            readonly property var gaps: {
                void MusicMix.stateVersion;
                const out = [];
                for (let i = 1; i < n; i++) {
                    if (!overlap) { out.push(baseGap); continue; }
                    const a = String(root.tracks[i - 1]?.videoId || ""), b = String(root.tracks[i]?.videoId || "");
                    const kind = a && b && root.playlistId
                        ? MixLogic.transitionDisplay(MusicMix.shownTransition(root.playlistId, a, b)).kind : "mix";
                    out.push(kind === "nomix" ? 6 : kind === "cut" ? 1 : -6);
                }
                return out;
            }
            readonly property var starts: {
                const out = [0];
                for (const g of gaps) out.push(out[out.length - 1] + g);
                return out;
            }
            readonly property real barW: n <= 0 ? 0 : Math.max(2, (width - (starts[n - 1] || 0)) / n)

            Repeater {
                model: root.displayCount
                delegate: Item {
                    id: barWrap
                    required property int index

                    readonly property int srcIdx: root.displayCount === root.totalTracks
                        ? index
                        : Math.floor(index * root.totalTracks / Math.max(1, root.displayCount))
                    readonly property var trackObj: root.tracks[srcIdx] || ({})
                    readonly property real bpm: root._barsInfo.bpms[srcIdx] || 0
                    readonly property bool pending: bpm <= 0
                    readonly property bool isDeckA: (srcIdx % 2) === 0
                    readonly property real norm: {
                        if (pending) return 0.4;
                        const span = Math.max(1, root._barsInfo.maxBpm - root._barsInfo.minBpm);
                        return Math.max(0, Math.min(1, (bpm - root._barsInfo.minBpm) / span));
                    }
                    readonly property real targetH: Math.min(chartArea.height, Math.round(44 + 72 * norm))
                    readonly property real nextGap: chartArea.gaps[index] ?? 0

                    x: index * chartArea.barW + (chartArea.starts[index] || 0)
                    y: chartArea.height - height
                    width: chartArea.barW
                    height: targetH
                    z: index

                    Behavior on height {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motion.duration; easing.type: Easing.OutCubic }
                    }

                    // Ring in the card's colour: overlapping bars stay apart.
                    Rectangle {
                        visible: chartArea.overlap
                        anchors.fill: parent
                        anchors.margins: -2
                        radius: barRect.radius + 2
                        color: root.color
                    }
                    Rectangle {
                        id: barRect
                        anchors.fill: parent
                        radius: Math.min(14, width / 2)
                        color: barWrap.isDeckA ? MusicStyle.colPrimaryContainer : MusicStyle.colTertiaryContainer
                        opacity: barWrap.pending ? 0.3 : (barHover.hovered ? 0.88 : 1.0)

                        Behavior on opacity {
                            enabled: MusicStyle.animate
                            NumberAnimation { duration: MusicStyle.motionFast.duration }
                        }

                        MusicText {
                            visible: chartArea.showNumbers
                            anchors.top: parent.top
                            anchors.topMargin: 9
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.horizontalCenterOffset: barWrap.nextGap < 0 ? -3 : 0
                            text: barWrap.pending ? "…" : String(Math.round(barWrap.bpm))
                            font.pixelSize: 13
                            font.weight: 750
                            font.features: MusicStyle.tabular
                            color: barWrap.isDeckA ? MusicStyle.colOnPrimaryContainer : MusicStyle.colOnTertiaryContainer
                        }
                    }

                    HoverHandler {
                        id: barHover
                        cursorShape: Qt.PointingHandCursor
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.trackClicked(barWrap.srcIdx)
                    }

                    MusicToolTip {
                        visible: barHover.hovered
                        text: {
                            const t = String(barWrap.trackObj?.title || "");
                            return barWrap.pending
                                ? t
                                : Translation.tr("%1 · %2 BPM").arg(t).arg(Math.round(barWrap.bpm));
                        }
                    }
                }
            }
        }

        // Caption line counting real transitions & user-adjusted ones
        MusicText {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: {
                const trPart = MusicStyle.plural(root._barsInfo.transitions, "%1 transition", "%1 transitions");
                if (root._barsInfo.adjusted > 0) {
                    const adjPart = root._barsInfo.adjusted === 1
                        ? Translation.tr("1 adjusted by you")
                        : Translation.tr("%1 adjusted by you").arg(root._barsInfo.adjusted);
                    return trPart + " · " + adjPart;
                }
                return trPart;
            }
            font.pixelSize: 14
            font.weight: 450
            color: MusicStyle.colSubtext
        }
    }
}
