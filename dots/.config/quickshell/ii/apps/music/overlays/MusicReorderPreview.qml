pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music
import "../MusicMixLogic.js" as MixLogic

// Phase 4 Smart Reorder Preview Modal (100% Material 3 / Matugen palette via MusicStyle).
// Lets the user inspect the optimized track order (Nearest-Neighbor + Multi-Start + 2-opt),
// compare Global Optimal vs Starting From Current Track, see cost reduction & preserved custom transitions,
// and Save or Cancel cleanly.
Item {
    id: root
    anchors.fill: parent
    focus: true

    readonly property var req: MusicMix.reorderPreviewRequest
    readonly property string playlistId: String(req?.playlistId || "")
    readonly property var rawTracks: Array.isArray(req?.rawTracks) ? req.rawTracks : []
    readonly property var curTracks: Array.isArray(req?.curTracks) ? req.curTracks : []
    readonly property string anchorVideoId: String(req?.anchorVideoId || "")

    property bool multiStart: true
    property var plan: null
    property var previewRows: []

    Component.onCompleted: recomputePreview()
    onMultiStartChanged: recomputePreview()

    function recomputePreview(): void {
        if (!root.curTracks || root.curTracks.length < 3) return;
        const st = MusicMix.stateOf(root.playlistId);
        const existingTrs = Array.isArray(st?.transitions) ? st.transitions : [];
        root.plan = null;
        root.previewRows = [];
        const request = root.req;
        const multi = root.multiStart;
        MusicMix.requestOrder(root.playlistId, root.curTracks, root.anchorVideoId, multi, res => {
            if (MusicMix.reorderPreviewRequest === request && multi === root.multiStart)
                root.showPlan(res, existingTrs);
        });
    }

    function showPlan(res, existingTrs): void {
        root.plan = res;

        // Build display rows with original index & edge compatibility metadata
        const origIndexById = {};
        const trackById = {};
        for (let i = 0; i < root.curTracks.length; i++) {
            const t = root.curTracks[i];
            const vid = String(t?.videoId || "");
            if (vid && origIndexById[vid] === undefined) {
                origIndexById[vid] = i;
                trackById[vid] = t;
            }
        }
        const customMap = {};
        for (let k = 0; k < existingTrs.length; k++) {
            const tr = existingTrs[k];
            if (tr && (tr.mode === "custom" || tr.mode === "none" || MixLogic.isNoMix(tr))) {
                const fk = String(tr.from_track_id || tr.fromVideoId || "");
                const tk = String(tr.to_track_id || tr.toVideoId || "");
                if (fk && tk) customMap[fk + "->" + tk] = tr;
            }
        }

        const ids = res.videoIds || [];
        const rows = [];
        for (let j = 0; j < ids.length; j++) {
            const vid = ids[j];
            const trk = trackById[vid] || {};
            const meta = MusicMix.analysis.analysisOf(vid) || {};
            const nextVid = (j + 1 < ids.length) ? ids[j + 1] : "";
            const nextMeta = nextVid ? (MusicMix.analysis.analysisOf(nextVid) || {}) : null;
            let edgeLabel = "";
            let edgePreserved = false;
            let edgeDist = 2;
            if (nextVid) {
                edgePreserved = Boolean(customMap[vid + "->" + nextVid]);
                const ba = Number(meta.bpm || 0);
                const bb = Number(nextMeta?.bpm || 0);
                const dBpm = (ba > 0 && bb > 0)
                    ? Math.round(Math.min(Math.abs(ba - bb), Math.abs(ba - 2 * bb), Math.abs(ba - 0.5 * bb)) * 10) / 10
                    : -1;
                edgeDist = MixLogic.camelotDistance(meta.camelot, nextMeta?.camelot);
                const hLbl = MixLogic.harmonicCompatibilityLabel(meta.camelot, nextMeta?.camelot);
                edgeLabel = (dBpm >= 0 ? ("Δ" + dBpm + " BPM · ") : "") + hLbl
                    + (edgePreserved ? (" · " + Translation.tr("Custom conservada")) : (" · " + Translation.tr("Auto")));
            }
            rows.push({
                newIdx: j,
                origIdx: origIndexById[vid] !== undefined ? origIndexById[vid] : j,
                videoId: vid,
                title: String(trk.title || vid),
                subtitle: MusicStore.subtitle(trk),
                coverUrl: String(trk.coverUrl || trk.thumbnail || ""),
                bpm: Number(meta.bpm || 0),
                camelot: String(meta.camelot || ""),
                hasNext: nextVid.length > 0,
                edgeLabel: edgeLabel,
                edgePreserved: edgePreserved,
                edgeHarmonic: edgeDist <= 1
            });
        }
        root.previewRows = rows;
    }

    Keys.onEscapePressed: event => {
        MusicMix.closeReorderPreview();
        event.accepted = true;
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.56)
        MouseArea {
            anchors.fill: parent
            onClicked: MusicMix.closeReorderPreview()
        }
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - 32, 740)
        height: Math.min(parent.height - 36, 660)
        radius: MusicStyle.radiusHuge
        color: MusicStyle.colFloatingSurface
        border.width: 1
        border.color: Qt.rgba(MusicStyle.colOnSurface.r, MusicStyle.colOnSurface.g, MusicStyle.colOnSurface.b, 0.14)
        clip: true

        MouseArea { anchors.fill: parent; z: -1 }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    Layout.preferredWidth: 36; Layout.preferredHeight: 36; radius: 18
                    color: MusicStyle.colPrimaryContainer
                    MusicIcon {
                        anchors.centerIn: parent
                        symbol: "auto_awesome"
                        size: 19
                        color: MusicStyle.colOnPrimaryContainer
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    MusicText {
                        text: Translation.tr("Vista previa · Smart Reorder")
                        color: MusicStyle.colOnSurface
                        font.pixelSize: MusicStyle.textTitleRowSize + 2
                        font.weight: Font.Bold
                    }
                    MusicText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: Translation.tr("Optimiza saltos de BPM, armonía Camelot y energía · Nunca pisa tus transiciones Custom consecutivas")
                        color: MusicStyle.colSubtext
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                }
                MusicIconButton {
                    kind: "text-neutral"
                    size: MusicStyle.buttonHeightSmall
                    symbol: "close"
                    label: Translation.tr("Cerrar")
                    onClicked: MusicMix.closeReorderPreview()
                }
            }

            // Mode switch + Stats summary bar
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: statsCol.implicitHeight + 16
                radius: MusicStyle.radiusLarge
                color: MusicStyle.colLayer1

                ColumnLayout {
                    id: statsCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: 10
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        MusicButton {
                            kind: root.multiStart ? "filled" : "tonal"
                            size: MusicStyle.buttonHeightSmall
                            symbol: "route"
                            label: Translation.tr("Óptimo global (Multi-Start)")
                            onClicked: root.multiStart = true
                        }
                        MusicButton {
                            visible: root.anchorVideoId.length > 0
                            kind: !root.multiStart ? "filled" : "tonal"
                            size: MusicStyle.buttonHeightSmall
                            symbol: "play_arrow"
                            label: Translation.tr("Desde pista actual")
                            onClicked: root.multiStart = false
                        }
                        Item { Layout.fillWidth: true }
                    }

                    RowLayout {
                        id: statsRow
                        Layout.fillWidth: true
                        spacing: 12
                        readonly property var st: root.plan?.stats || ({})

                        MusicText {
                            text: Translation.tr("Costo: %1 → %2 (-%3%)")
                                .arg(statsRow.st.beforeCost ?? 0)
                                .arg(statsRow.st.afterCost ?? 0)
                                .arg(statsRow.st.costReductionPct ?? 0)
                            color: MusicStyle.colPrimary
                            font.pixelSize: 12
                            font.weight: Font.Bold
                        }
                        MusicText {
                            text: Translation.tr("· ΔBPM prom.: %1").arg(statsRow.st.avgBpmJump ?? 0)
                            color: MusicStyle.colOnSurface
                            font.pixelSize: 12
                        }
                        MusicText {
                            text: Translation.tr("· Armónicos: %1/%2").arg(statsRow.st.harmonicPairs ?? 0).arg(statsRow.st.totalPairs ?? 0)
                            color: MusicStyle.colOnSurface
                            font.pixelSize: 12
                        }
                        MusicText {
                            visible: Number(statsRow.st.preservedCustomCount || 0) > 0
                            text: Translation.tr("· %1 Custom intactas").arg(statsRow.st.preservedCustomCount || 0)
                            color: MusicStyle.colPrimary
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                        Item { Layout.fillWidth: true }
                    }
                }
            }

            // Preview track list
            ListView {
                id: previewList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 4
                model: root.previewRows

                delegate: Column {
                    id: rowWrap
                    required property var modelData
                    width: previewList.width
                    spacing: 3

                    Rectangle {
                        width: parent.width
                        height: 48
                        radius: MusicStyle.radiusNormal
                        color: MusicStyle.colLayer1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10

                            MusicText {
                                Layout.preferredWidth: 24
                                horizontalAlignment: Text.AlignRight
                                text: String(rowWrap.modelData.newIdx + 1)
                                color: MusicStyle.colSubtext
                                font.pixelSize: 12
                                font.weight: Font.Bold
                            }

                            MusicCover {
                                size: 34
                                radius: MusicStyle.radiusSmall
                                url: rowWrap.modelData.coverUrl
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 1
                                MusicText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: rowWrap.modelData.title
                                    color: MusicStyle.colOnSurface
                                    font.pixelSize: MusicStyle.textBodySize
                                    font.weight: Font.DemiBold
                                }
                                MusicText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    visible: rowWrap.modelData.subtitle.length > 0
                                    text: rowWrap.modelData.subtitle
                                    color: MusicStyle.colSubtext
                                    font.pixelSize: MusicStyle.textSmallSize - 1
                                }
                            }

                            MusicText {
                                visible: rowWrap.modelData.origIdx !== rowWrap.modelData.newIdx
                                text: rowWrap.modelData.origIdx > rowWrap.modelData.newIdx
                                    ? ("↑" + (rowWrap.modelData.origIdx - rowWrap.modelData.newIdx))
                                    : ("↓" + (rowWrap.modelData.newIdx - rowWrap.modelData.origIdx))
                                color: MusicStyle.colSubtext
                                opacity: 0.78
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                            }

                            Rectangle {
                                visible: rowWrap.modelData.bpm > 0
                                Layout.preferredHeight: 22
                                Layout.preferredWidth: metaTxt.implicitWidth + 14
                                radius: 11
                                color: MusicStyle.colLayer2
                                MusicText {
                                    id: metaTxt
                                    anchors.centerIn: parent
                                    text: Math.round(rowWrap.modelData.bpm) + " BPM"
                                        + (rowWrap.modelData.camelot ? (" · " + rowWrap.modelData.camelot) : "")
                                    color: MusicStyle.colOnSurface
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }

                    // Compact transition edge preview between track i and i+1
                    Row {
                        visible: rowWrap.modelData.hasNext
                        leftPadding: 44
                        spacing: 6
                        height: 18

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 6; height: 6; radius: 3
                            color: rowWrap.modelData.edgePreserved || rowWrap.modelData.edgeHarmonic
                                ? MusicStyle.colPrimary
                                : MusicStyle.colSubtext
                            opacity: rowWrap.modelData.edgePreserved || rowWrap.modelData.edgeHarmonic ? 1.0 : 0.45
                        }
                        MusicText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: rowWrap.modelData.edgeLabel
                            color: rowWrap.modelData.edgePreserved ? MusicStyle.colPrimary : MusicStyle.colSubtext
                            opacity: rowWrap.modelData.edgePreserved ? 1.0 : 0.80
                            font.pixelSize: 10
                            font.weight: rowWrap.modelData.edgePreserved ? Font.Bold : Font.Medium
                        }
                    }
                }
            }

            // Action buttons
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Item { Layout.fillWidth: true }
                MusicButton {
                    kind: "tonal"
                    size: MusicStyle.buttonHeight
                    label: Translation.tr("Cancelar")
                    onClicked: MusicMix.closeReorderPreview()
                }
                MusicButton {
                    kind: "filled"
                    size: MusicStyle.buttonHeight
                    symbol: "check"
                    label: Translation.tr("Guardar orden")
                    isEnabled: root.plan !== null && (root.plan.videoIds?.length || 0) > 0
                    onClicked: {
                        MusicMix.commitSmartReorder(root.playlistId, root.rawTracks, root.plan);
                        MusicMix.closeReorderPreview();
                    }
                }
            }
        }
    }
}
