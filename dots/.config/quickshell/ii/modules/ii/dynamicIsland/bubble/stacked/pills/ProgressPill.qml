import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * A background job: its glyph, the percentage, and how far it is round the rim. Done, the
 * rim closes in the success colour; failed, it turns to the error's.
 */
MarkerPill {
    id: work

    readonly property var jobs: ProgressService.jobs ?? []
    readonly property var job: work.jobs.find(j => j && j.state === "running") ?? work.jobs[0] ?? null
    readonly property int percent: Math.max(0, Math.min(100, Math.round(Number(work.job?.percent ?? 0))))
    // While it announces a job, that one: the service drops a finished job before the
    // announcement is over, and the pill went back to "running" under its own words.
    readonly property string jobState: work.host.news ? (work.host.news.failed ? "failed" : "completed")
        : String(work.job?.state ?? "running")
    readonly property int others: Math.max(0, work.jobs.filter(j => j && j.state === "running").length - 1)

    symbol: work.jobState === "completed" ? "check" : work.jobState === "failed" ? "priority_high"
        : work.job?.icon || (work.job?.source === "notification" ? "download" : work.job?.source === "dbus" ? "content_copy" : "sync")
    shape: work.jobState === "running" ? MaterialShape.Shape.Cookie7Sided
        : work.jobState === "completed" ? MaterialShape.Shape.Circle : MaterialShape.Shape.Cookie4Sided
    text: work.others > 0 ? `${work.percent}% · +${work.others}` : `${work.percent}%`
    tabular: true
    progress: work.jobState === "running" ? work.percent / 100 : 1
    markerColor: work.jobState === "failed" ? Appearance.m3colors.m3error
        : work.jobState === "completed" ? Appearance.m3colors.m3success : Appearance.colors.colPrimary
    markerInk: work.jobState === "failed" ? Appearance.m3colors.m3onError
        : work.jobState === "completed" ? Appearance.m3colors.m3onSuccess : Appearance.colors.colOnPrimary
    rimColor: work.markerColor

    // The digits come and go ("9%", "10%"): weighed by the widest.
    readonly property real balanceWidth: work.preferredWidth + widest.width - now.width
    TextMetrics {
        id: widest
        font.family: Appearance.font.family.main
        font.pixelSize: Appearance.font.pixelSize.small
        font.weight: Font.Bold
        text: "100%"
    }
    TextMetrics {
        id: now
        font: widest.font
        text: work.percent + "%"
    }
}
