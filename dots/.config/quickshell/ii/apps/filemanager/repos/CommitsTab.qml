pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Commits tab with multi-lane branch/merge graph matching Expressive File Manager's Repos.tsx:CommitsTab.
 */
ColumnLayout {
    id: root

    required property var store
    required property var repo

    readonly property var commits: repo?.commits ?? []
    readonly property string defBranch: String(repo?.defaultBranch || "main")
    readonly property int rowH: 62
    readonly property int laneW: 16

    readonly property var laneColors: [
        FileManagerStyle.colPrimary,
        FileManagerStyle.colTertiary,
        FileManagerStyle.colAmber,
        FileManagerStyle.colRose,
        FileManagerStyle.colViolet,
        FileManagerStyle.colBlue
    ]

    readonly property var graphMeta: {
        const lanes = {};
        lanes[root.defBranch] = 0;
        let laneCount = 1;
        const first = {};
        const last = {};
        for (let i = 0; i < root.commits.length; i++) {
            const c = root.commits[i];
            const b = String(c.branch || root.defBranch);
            if (lanes[b] === undefined) lanes[b] = laneCount++;
            if (c.merge && lanes[c.merge] === undefined) lanes[c.merge] = laneCount++;
        }
        for (let i = 0; i < root.commits.length; i++) {
            const c = root.commits[i];
            const l = lanes[String(c.branch || root.defBranch)];
            if (first[l] === undefined) first[l] = i;
            last[l] = i;
            if (c.merge) {
                const ml = lanes[c.merge];
                if (first[ml] === undefined) first[ml] = i;
                last[ml] = i;
            }
        }
        return { lanes: lanes, laneCount: laneCount, first: first, last: last };
    }

    function fmtAgoMin(mins: int): string {
        const m = Math.max(0, Number(mins || 0));
        if (m < 1) return Translation.tr("just now");
        if (m < 60) return `${m}m`;
        const h = Math.floor(m / 60);
        if (h < 24) return `${h}h`;
        return `${Math.floor(h / 24)}d`;
    }

    spacing: 0
    Item {
        visible: root.commits.length === 0
        Layout.fillWidth: true
        implicitHeight: commitsEmpty.implicitHeight + 64
        M3EEmptyState {
            id: commitsEmpty
            anchors.centerIn: parent
            width: Math.min(parent.width - 32, 420)
            shape: MaterialShape.Shape.Flower
            icon: "commit"
            title: Translation.tr("No commits yet")
            subtitle: Translation.tr("Make your first commit in the Changes tab.")
        }
    }

    ListView {
        visible: root.commits.length > 0
        Layout.fillWidth: true
        implicitHeight: Math.min(contentHeight, root.commits.length * root.rowH)
        interactive: false
        model: root.commits
        cacheBuffer: 360

        delegate: Rectangle {
            id: cRow
            required property var modelData
            required property int index

            readonly property int lane: root.graphMeta.lanes[String(modelData.branch || root.defBranch)] ?? 0
            readonly property color laneCol: root.laneColors[lane % root.laneColors.length]

            width: ListView.view ? ListView.view.width : 600
            height: root.rowH
            radius: 20
            color: rowHover.hovered ? Qt.rgba(FileManagerStyle.colOnSurface.r, FileManagerStyle.colOnSurface.g, FileManagerStyle.colOnSurface.b, 0.04) : "transparent"

            HoverHandler { id: rowHover }

            RowLayout {
                anchors.fill: parent
                anchors.rightMargin: 12
                spacing: 12

                // Lane graph
                Canvas {
                    id: laneCanvas
                    implicitWidth: 10 + root.graphMeta.laneCount * root.laneW
                    implicitHeight: root.rowH
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        const mid = root.rowH / 2;
                        const xOf = (l) => 8 + l * root.laneW;
                        const n = root.commits.length;
                        const i = cRow.index;
                        const c = cRow.modelData;

                        ctx.lineWidth = 2.5;
                        for (let l = 0; l < root.graphMeta.laneCount; l++) {
                            const col = root.laneColors[l % root.laneColors.length];
                            ctx.strokeStyle = col;
                            if (l === 0) {
                                ctx.beginPath();
                                ctx.moveTo(xOf(0), i === 0 ? mid : 0);
                                ctx.lineTo(xOf(0), i === n - 1 ? mid : root.rowH);
                                ctx.stroke();
                                continue;
                            }
                            const f = root.graphMeta.first[l];
                            const ls = root.graphMeta.last[l];
                            if (f === undefined || ls === undefined || i < f || i > ls)
                                continue;
                            const mergeHere = c.merge && root.graphMeta.lanes[c.merge] === l;
                            if (i === f && mergeHere) {
                                ctx.beginPath();
                                ctx.moveTo(xOf(0), mid);
                                ctx.bezierCurveTo(xOf(0), root.rowH, xOf(l), mid, xOf(l), root.rowH);
                                ctx.stroke();
                            } else {
                                const y1 = i === f ? mid : 0;
                                if (i === ls) {
                                    ctx.beginPath();
                                    ctx.moveTo(xOf(l), y1);
                                    ctx.lineTo(xOf(l), mid);
                                    ctx.stroke();
                                    ctx.beginPath();
                                    ctx.moveTo(xOf(l), mid);
                                    ctx.bezierCurveTo(xOf(l), root.rowH, xOf(0), mid, xOf(0), root.rowH);
                                    ctx.stroke();
                                } else {
                                    ctx.beginPath();
                                    ctx.moveTo(xOf(l), y1);
                                    ctx.lineTo(xOf(l), root.rowH);
                                    ctx.stroke();
                                }
                            }
                        }

                        // Commit node circle
                        ctx.fillStyle = cRow.laneCol;
                        ctx.beginPath();
                        ctx.arc(xOf(cRow.lane), mid, c.merge ? 7 : 6, 0, Math.PI * 2);
                        ctx.fill();

                        if (c.pushed === false) {
                            ctx.fillStyle = FileManagerStyle.colSurfaceLow;
                            ctx.beginPath();
                            ctx.arc(xOf(cRow.lane), mid, 2.8, 0, Math.PI * 2);
                            ctx.fill();
                        }
                    }
                    Component.onCompleted: requestPaint()
                }

                RepoAvatar { author: cRow.modelData.author || ""; size: 30 }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: cRow.modelData.msg || ""
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            color: FileManagerStyle.colOnSurface
                        }

                        Rectangle {
                            visible: String(cRow.modelData.tag || "").length > 0
                            implicitHeight: 20
                            implicitWidth: tagRow.implicitWidth + 12
                            radius: 10
                            color: FileManagerStyle.colVioletContainer
                            RowLayout {
                                id: tagRow
                                anchors.centerIn: parent
                                spacing: 2
                                MaterialSymbol { text: "sell"; iconSize: 11; color: FileManagerStyle.colOnVioletContainer }
                                StyledText {
                                    text: cRow.modelData.tag || ""
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnVioletContainer
                                }
                            }
                        }
                    }

                    RowLayout {
                        spacing: 6
                        StyledText {
                            text: cRow.modelData.author || ""
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: FileManagerStyle.colOnSurfaceVariant
                        }
                        StyledText { text: `· ${root.fmtAgoMin(cRow.modelData.when)} ·`; font.pixelSize: 12; color: FileManagerStyle.colSubtext }
                        StyledText {
                            text: cRow.modelData.branch || ""
                            font.pixelSize: 12
                            font.variableAxes: FileManagerStyle.axesCondensed
                            color: cRow.laneCol
                        }
                        StyledText {
                            visible: Number(cRow.modelData.add || 0) > 0 || Number(cRow.modelData.del || 0) > 0
                            text: `· +${cRow.modelData.add}`
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesCondensed
                            color: FileManagerStyle.colPrimary
                        }
                        StyledText {
                            visible: Number(cRow.modelData.del || 0) > 0
                            text: `−${cRow.modelData.del}`
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesCondensed
                            color: FileManagerStyle.colRose
                        }
                    }
                }

                Rectangle {
                    visible: cRow.modelData.pushed === false
                    implicitHeight: 24
                    implicitWidth: locRow.implicitWidth + 16
                    radius: 12
                    color: FileManagerStyle.colTertiaryContainer
                    RowLayout {
                        id: locRow
                        anchors.centerIn: parent
                        spacing: 4
                        MaterialSymbol { text: "cloud_off"; iconSize: 13; color: FileManagerStyle.colOnTertiaryContainer }
                        StyledText {
                            text: Translation.tr("local")
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnTertiaryContainer
                        }
                    }
                }

                Rectangle {
                    implicitHeight: 24
                    implicitWidth: hLbl.implicitWidth + 16
                    radius: 8
                    color: FileManagerStyle.colSurfaceHighest
                    StyledText {
                        id: hLbl
                        anchors.centerIn: parent
                        text: cRow.modelData.hash || ""
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesCondensed
                        color: FileManagerStyle.colOnSurfaceVariant
                    }
                }

                RippleButton {
                    opacity: rowHover.hovered ? 1.0 : 0.0
                    implicitWidth: 30
                    implicitHeight: 30
                    buttonRadius: 15
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: FileManagerStyle.colLayer2Hover
                    onClicked: {
                        Quickshell.clipboardText = String(cRow.modelData.hash || "");
                        root.store.showToast(Translation.tr("Copied %1").arg(cRow.modelData.hash), "content_copy", "", null);
                    }
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "content_copy"; iconSize: 15; color: FileManagerStyle.colOnSurface }
                    StyledToolTip { text: Translation.tr("Copy hash") }
                }
            }
        }
    }
}
