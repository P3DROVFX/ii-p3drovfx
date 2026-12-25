pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * A background job: what it is, how far, how long still - and calling it off, for the jobs
 * that can be. Its progress is the card's own rim, as a timer's is. With more than one, the
 * others wait at the foot, and a click brings one up.
 */
Item {
    id: root
    anchors.fill: parent

    /** Example data from the Settings preview (IslandPreviewStage); null on the island. */
    property var sample: null
    readonly property var jobs: Array.from((root.sample ? root.sample.jobs : ProgressService.jobs) ?? []).filter(job => job)
    property string chosen: ""
    readonly property var live: root.jobs.find(job => root.keyOf(job) === root.chosen)
        ?? root.jobs.find(job => job.state === "running") ?? root.jobs[0] ?? null
    /** Kept through the fold, when the job has already gone. */
    property var job: null
    onLiveChanged: if (root.live) root.job = root.live
    readonly property var others: root.jobs.filter(job => root.keyOf(job) !== root.keyOf(root.job)).slice(0, 3)

    readonly property string jobState: String(root.job?.state ?? "running")
    readonly property bool done: root.jobState === "completed"
    readonly property bool failed: root.jobState === "failed"
    readonly property int percent: Math.max(0, Math.min(100, Math.round(Number(root.job?.percent ?? 0))))
    readonly property bool canCancel: root.jobState === "running" && typeof root.job?.cancel === "function"
    readonly property color accent: root.failed ? Appearance.m3colors.m3error : root.done ? Appearance.m3colors.m3success : Appearance.colors.colPrimary
    readonly property var heroItems: [portrait]

    property rect hostFrame: Qt.rect(0, 0, root.width, root.height)
    property real hostRadius: Appearance.rounding.large
    readonly property real margin: 26
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real chipsY: root.margin + portrait.size + (root.canCancel ? 14 + 52 : 0) + 12
    readonly property real preferredExpandedHeight: root.others.length > 0 ? root.chipsY + 36 + root.margin
        : root.chipsY - 12 + root.margin
    implicitHeight: root.preferredExpandedHeight

    function keyOf(job) {
        return job ? String(job.source ?? "") + "|" + String(job.id ?? "") : "";
    }
    function glyphOf(job) {
        return job?.icon || (job?.source === "notification" ? "download" : job?.source === "dbus" ? "content_copy" : "sync");
    }
    onDoneChanged: if (root.done) rim.flash()

    LiveRim {
        id: rim
        x: root.hostFrame.x
        y: root.hostFrame.y
        width: root.hostFrame.width
        height: root.hostFrame.height
        radius: root.hostRadius
        progress: root.done || root.failed ? 1 : root.percent / 100
        rimColor: root.accent
        glow: root.done || root.failed ? 0 : 1
    }

    DevicePortrait {
        id: portrait
        x: root.margin
        y: root.margin
        size: 88
        source: ""
        symbol: root.done ? "check" : root.failed ? "priority_high" : root.glyphOf(root.job)
        shape: root.done ? MaterialShape.Shape.Circle : root.failed ? MaterialShape.Shape.Cookie4Sided : MaterialShape.Shape.Cookie7Sided
        fill: root.failed ? Appearance.colors.colErrorContainer : root.done ? Appearance.m3colors.m3successContainer
            : Appearance.colors.colSecondaryContainer
        ink: root.failed ? Appearance.colors.colOnErrorContainer : root.done ? Appearance.m3colors.m3onSuccessContainer
            : Appearance.colors.colOnSecondaryContainer
    }
    Column {
        anchors.verticalCenter: portrait.verticalCenter
        x: portrait.x + portrait.size + 18
        width: root.margin + root.inner - x
        spacing: -2
        CardTitle {
            id: title
            width: parent.width
            text: (root.jobState !== "running" ? String(root.job?.doneText ?? "") : "")
                || String(root.job?.message || root.job?.appName || "").replace(/\s+/g, " ")
            readonly property bool hovered: titleHover.hovered
            HoverHandler {
                id: titleHover
            }
            StyledToolTip {
                text: title.text
                extraVisibleCondition: title.truncated
            }
        }
        BatteryNumber {
            level: root.percent
            warns: false
            size: 40
        }
        StyledText {
            width: parent.width
            visible: text !== ""
            text: root.jobState !== "running" ? "" : [root.job?.progressText, root.job?.speedText, root.job?.etaText]
                .map(part => String(part ?? "").trim()).filter(part => part !== "").slice(-2).join(" · ")
            elide: Text.ElideRight
            textFormat: Text.PlainText
            font.pixelSize: Appearance.font.pixelSize.normal
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 560 })
            font.features: ({ "tnum": 1 })
            color: Appearance.colors.colSubtext
        }
    }

    NeuralButton {
        visible: root.canCancel
        x: root.margin
        y: root.margin + portrait.size + 14
        width: root.inner
        height: 52
        tone: NeuralButton.Tone.Danger
        materialIcon: "close"
        iconSize: 24
        mainText: Translation.tr("Cancel")
        textWidth: 112
        textSize: Appearance.font.pixelSize.large
        onClicked: root.job.cancel()
    }

    Item {
        visible: root.others.length > 0
        x: root.margin
        y: root.chipsY
        width: root.inner
        height: 36
        clip: true
        Row {
            spacing: 6
            Repeater {
                // By position: the list is a new one with every percent.
                model: root.others.length
                delegate: TrayChip {
                    id: chip
                    required property int index
                    readonly property var other: root.others[chip.index] ?? null
                    symbol: root.glyphOf(chip.other)
                    label: Math.round(Number(chip.other?.percent ?? 0)) + "%"
                    counting: true
                    Accessible.name: String(chip.other?.message || chip.other?.appName || "")
                    onClicked: root.chosen = root.keyOf(chip.other)
                    StyledToolTip {
                        text: chip.Accessible.name
                    }
                }
            }
        }
    }
}
