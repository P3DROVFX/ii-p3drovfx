pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * A background job (video render, download, file transfer…): a pill with the job's
 * glyph in a ring that is its progress, and the percentage beside it. Finished, the
 * ring closes in the success colour with a check; failed, it turns error-coloured.
 * With more jobs running, a "+N" follows the percentage.
 */
Item {
    id: progress
    required property var host

    readonly property var jobs: ProgressService.jobs ?? []
    readonly property var job: {
        const running = progress.jobs.find(j => j && j.state === "running");
        return running ?? (progress.jobs.length > 0 ? progress.jobs[0] : null);
    }
    readonly property int percent: progress.job ? Math.max(0, Math.min(100, Math.round(Number(progress.job.percent ?? 0)))) : 0
    readonly property string jobState: progress.job ? String(progress.job.state ?? "running") : "running"
    readonly property int others: Math.max(0, progress.jobs.filter(j => j && j.state === "running").length - 1)

    readonly property real ringSize: Math.round(host.diameter * 0.72)
    readonly property real preferredWidth: row.implicitWidth + 2 * host.endPadding
    // The digits come and go ("9%" → "10%"): weigh the widest so the row is not re-dealt.
    readonly property real balanceWidth: progress.ringSize + row.spacing + widest.width + 2 * host.endPadding
    readonly property var heroItems: [ringItem]

    readonly property color ringColor: progress.jobState === "failed" ? Appearance.m3colors.m3error
        : (progress.jobState === "completed" ? Appearance.m3colors.m3success : Appearance.colors.colPrimary)
    readonly property color trackColor: Appearance.colors.colSurfaceContainerHighest

    onPercentChanged: ring.requestPaint()
    onRingColorChanged: ring.requestPaint()
    onTrackColorChanged: ring.requestPaint()

    TextMetrics {
        id: widest
        font: percentText.font
        text: "100%"
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6

        Item {
            id: ringItem
            anchors.verticalCenter: parent.verticalCenter
            width: progress.ringSize
            height: progress.ringSize

            Canvas {
                id: ring
                anchors.fill: parent
                onPaint: {
                    const ctx = ring.getContext("2d");
                    const line = 2.5;
                    const r = Math.min(ring.width, ring.height) / 2 - line / 2;
                    const cx = ring.width / 2, cy = ring.height / 2;
                    ctx.reset();
                    ctx.lineWidth = line;
                    ctx.lineCap = "round";
                    ctx.strokeStyle = progress.trackColor;
                    ctx.beginPath();
                    ctx.arc(cx, cy, r, 0, 2 * Math.PI);
                    ctx.stroke();
                    const sweep = progress.jobState === "running" ? progress.percent / 100 : 1;
                    if (sweep <= 0)
                        return;
                    ctx.strokeStyle = progress.ringColor;
                    ctx.beginPath();
                    ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + sweep * 2 * Math.PI);
                    ctx.stroke();
                }
            }

            MaterialSymbol {
                anchors.centerIn: parent
                text: {
                    if (progress.jobState === "completed")
                        return "check";
                    if (progress.jobState === "failed")
                        return "error";
                    if (progress.job && progress.job.icon)
                        return progress.job.icon;
                    return progress.job && progress.job.source === "notification" ? "download" : "sync";
                }
                fill: 1
                iconSize: host.glyphSize(0.36)
                color: progress.ringColor
            }
        }

        StyledText {
            id: percentText
            anchors.verticalCenter: parent.verticalCenter
            text: progress.others > 0 ? `${progress.percent}% · +${progress.others}` : `${progress.percent}%`
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
            color: host.colText
        }
    }
}
