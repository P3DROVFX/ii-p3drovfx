pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * A background job as a pill: how far it is round the rim, its glyph and the percentage.
 * Done, the rim closes in the success colour; failed, it turns to the error's.
 */
Item {
    id: progress
    required property var host

    readonly property var jobs: ProgressService.jobs ?? []
    readonly property var job: progress.jobs.find(j => j && j.state === "running") ?? progress.jobs[0] ?? null
    readonly property int percent: Math.max(0, Math.min(100, Math.round(Number(progress.job?.percent ?? 0))))
    // While it announces a job, that one: the service drops a finished job before the
    // announcement is over, and the pill went back to "running" under its own words.
    readonly property string jobState: progress.host.news ? (progress.host.news.failed ? "failed" : "completed")
        : String(progress.job?.state ?? "running")
    readonly property int others: Math.max(0, progress.jobs.filter(j => j && j.state === "running").length - 1)
    readonly property color ink: progress.jobState === "failed" ? Appearance.m3colors.m3error
        : (progress.jobState === "completed" ? Appearance.m3colors.m3success : Appearance.colors.colPrimary)

    readonly property real glyphRoom: progress.host.diameter - rim.inset
    readonly property real preferredWidth: Math.max(Math.round(progress.host.diameter * 2.3),
        progress.glyphRoom + label.implicitWidth + progress.host.endPadding)
    // The digits come and go ("9%", "10%"): weighed by the widest.
    readonly property real balanceWidth: Math.max(Math.round(progress.host.diameter * 2.3),
        progress.glyphRoom + widest.width + progress.host.endPadding)
    readonly property var heroItems: [glyph]

    TextMetrics {
        id: widest
        font: label.font
        text: "100%"
    }

    PillRim {
        id: rim
        x: progress.host.toRight ? 0 : progress.width - rim.width
        width: Math.max(progress.host.diameter, progress.host.handOff > 0
            ? Math.min(progress.host.width, progress.host.revealedWidth) : progress.host.revealedWidth / progress.host.swell)
        height: progress.host.diameter
        progress: progress.jobState === "running" ? progress.percent / 100 : 1
        rimColor: progress.ink
        chromeOpacity: 1 - Math.min(1, progress.host.handOff / 0.35)
    }

    Item {
        id: glyph
        width: progress.host.diameter
        height: progress.host.diameter

        MaterialSymbol {
            anchors.centerIn: parent
            text: {
                if (progress.jobState === "completed")
                    return "check";
                if (progress.jobState === "failed")
                    return "error";
                return progress.job?.icon || (progress.job?.source === "notification" ? "download" : "sync");
            }
            fill: 1
            iconSize: progress.host.glyphSize(0.5)
            color: progress.ink
        }
    }

    StyledText {
        id: label
        anchors.verticalCenter: parent.verticalCenter
        x: progress.glyphRoom
        text: progress.others > 0 ? `${progress.percent}% · +${progress.others}` : `${progress.percent}%`
        font.pixelSize: Appearance.font.pixelSize.small
        font.weight: Font.DemiBold
        font.features: { "tnum": 1 }
        color: progress.host.colText
        opacity: progress.host.compact ? 0 : 1
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(label)
        }
    }
}
