pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

StyledFlickable {
    id: root

    property var session: null

    readonly property var engine: root.session ? root.session.engine : null
    readonly property var caps: root.session ? root.session.caps : ({})
    readonly property real curSpeed: root.engine ? Number(root.engine.speed || 1) : 1
    readonly property real loopA: (root.engine && root.engine.loopA !== undefined) ? Number(root.engine.loopA) : -1
    readonly property real loopB: (root.engine && root.engine.loopB !== undefined) ? Number(root.engine.loopB) : -1
    readonly property var chapters: (root.engine && root.engine.chapters) ? root.engine.chapters : []
    readonly property int curChapter: (root.engine && root.engine.chapter !== undefined) ? Number(root.engine.chapter) : -1
    readonly property bool isHours: root.session ? root.session.duration >= 3600 : false

    readonly property var speedPresets: [
        { value: 0.5, label: "0.5×" },
        { value: 0.75, label: "0.75×" },
        { value: 1, label: "1×" },
        { value: 1.25, label: "1.25×" },
        { value: 1.5, label: "1.5×" },
        { value: 2, label: "2×" }
    ]
    readonly property var atEndOptions: [
        { id: "stop", label: Translation.tr("Stop") },
        { id: "next", label: Translation.tr("Play next") },
        { id: "close", label: Translation.tr("Close player") }
    ]

    contentHeight: bodyCol.implicitHeight + 16
    clip: true

    ColumnLayout {
        id: bodyCol
        width: root.width
        spacing: 8

        SheetSlider {
            Layout.fillWidth: true
            iconName: "speed"
            label: Translation.tr("Playback speed")
            from: 0.25
            to: 4
            stepSize: 0.05
            defaultValue: 1
            value: root.curSpeed
            valueText: (Math.round(value * 100) / 100).toFixed(2).replace(/\.?0+$/, "") + "×"
            onValueEdited: v => { if (root.session) root.session.setSpeed(v); }
            onResetRequested: if (root.session) root.session.setSpeed(1)
        }

        SheetSegmented {
            Layout.fillWidth: true
            options: root.speedPresets
            currentValue: root.curSpeed
            onSelected: v => { if (root.session) root.session.setSpeed(Number(v)); }
        }

        SheetToggle {
            Layout.fillWidth: true
            iconName: "repeat_one"
            label: Translation.tr("Repeat file")
            active: root.engine ? Boolean(root.engine.loopFile) : false
            onValueToggled: on => { if (root.engine) root.engine.loopFile = on; }
        }

        SheetToggle {
            Layout.fillWidth: true
            iconName: "repeat"
            label: Translation.tr("Repeat queue")
            active: Boolean(VideoStore.opt("loopQueue"))
            onValueToggled: on => VideoStore.set("loopQueue", on)
        }

        SheetToggle {
            Layout.fillWidth: true
            iconName: "shuffle"
            label: Translation.tr("Shuffle")
            active: Boolean(VideoStore.opt("shuffle"))
            onValueToggled: on => VideoStore.set("shuffle", on)
        }

        // A-B loop
        StyledText {
            visible: Boolean(root.caps.abLoop)
            Layout.topMargin: 4
            text: Translation.tr("A–B loop")
            font.family: VideoStyle.family
            font.pixelSize: 12
            font.variableAxes: VideoStyle.axesStrong
            color: VideoStyle.colSubtext
        }

        Flow {
            visible: Boolean(root.caps.abLoop)
            Layout.fillWidth: true
            spacing: 4

            SheetChip {
                label: root.loopA >= 0
                    ? Translation.tr("A: %1").arg(VideoStyle.formatTime(root.loopA, root.isHours))
                    : Translation.tr("Set A")
                selected: root.loopA >= 0
                onClicked: {
                    if (!root.engine)
                        return;
                    root.engine.setABLoop(root.engine.position, root.loopB);
                }
            }

            SheetChip {
                label: root.loopB >= 0
                    ? Translation.tr("B: %1").arg(VideoStyle.formatTime(root.loopB, root.isHours))
                    : Translation.tr("Set B")
                selected: root.loopB >= 0
                onClicked: {
                    if (!root.engine)
                        return;
                    root.engine.setABLoop(root.loopA >= 0 ? root.loopA : 0, root.engine.position);
                }
            }

            SheetChip {
                visible: root.loopA >= 0 || root.loopB >= 0
                label: Translation.tr("Clear")
                onClicked: if (root.engine) root.engine.clearABLoop()
            }
        }

        // At the end
        StyledText {
            Layout.topMargin: 4
            text: Translation.tr("At the end")
            font.family: VideoStyle.family
            font.pixelSize: 12
            font.variableAxes: VideoStyle.axesStrong
            color: VideoStyle.colSubtext
        }

        SheetSegmented {
            Layout.fillWidth: true
            options: root.atEndOptions
            currentValue: String(VideoStore.opt("atEnd") || "next")
            onSelected: v => VideoStore.set("atEnd", String(v))
        }

        // Chapters
        StyledText {
            visible: Boolean(root.caps.chapters) && root.chapters.length > 0
            Layout.topMargin: 6
            text: Translation.tr("Chapters")
            font.family: VideoStyle.family
            font.pixelSize: 12
            font.variableAxes: VideoStyle.axesStrong
            color: VideoStyle.colSubtext
        }

        Repeater {
            model: root.caps.chapters ? root.chapters : []

            SheetRow {
                required property var modelData
                required property int index
                readonly property real chTime: Number(modelData?.time ?? 0)
                Layout.fillWidth: true
                clickable: true
                selected: root.curChapter === index
                iconName: "bookmark"
                caption: VideoStyle.formatTime(chTime, root.isHours)
                valueText: String(modelData?.title || Translation.tr("Chapter %1").arg(index + 1))
                onClicked: {
                    if (root.engine)
                        root.engine.selectChapter(index);
                }
            }
        }
    }
}
