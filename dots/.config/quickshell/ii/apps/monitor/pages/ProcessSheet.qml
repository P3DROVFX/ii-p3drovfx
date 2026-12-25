import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.monitor
import qs.monitor.components

Rectangle {
    id: root
    radius: MonitorStyle.radiusCard
    color: MonitorStyle.hi

    readonly property int pid: MonitorStore.selected
    readonly property var detail: {
        MonitorData.beat;
        return MonitorData.detail && MonitorData.detail.pid === root.pid ? MonitorData.detail : null;
    }
    readonly property var info: {
        MonitorData.beat;
        return MonitorData.info[root.pid] ?? null;
    }
    readonly property var procInfo: {
        MonitorData.beat;
        MonitorData.fixtureNames;
        return MonitorNames.of(root.pid);
    }
    readonly property string activeMetric: MonitorProcesses.sort === "name" ? "cpu" : MonitorProcesses.sort
    readonly property bool isSuspended: MonitorProcesses.suspended(root.pid)

    property bool confirming: false

    readonly property var metricLabels: ({
        cpu: Translation.tr("CPU"),
        mem: Translation.tr("Memory"),
        gpu: Translation.tr("GPU"),
        disk: Translation.tr("Disk"),
        net: Translation.tr("Network")
    })
    /// The parent first, then the children; two fit on the sheet, the rest is a count.
    readonly property var relatives: {
        MonitorData.beat;
        const all = MonitorProcesses.relatives(root.pid);
        return Object.keys(all).map(k => ({ pid: Number(k), parent: all[k] === "parent" })).sort((a, b) => b.parent - a.parent || a.pid - b.pid);
    }
    readonly property var shownRelatives: root.relatives.slice(0, 2)

    readonly property var otherMetrics: {
        const out = [];
        for (let i = 0; i < MonitorProcesses.metrics.length; i++) {
            const k = MonitorProcesses.metrics[i];
            if (k !== root.activeMetric)
                out.push(k);
        }
        return out;
    }
    readonly property var tileRadii: [
        [23, 6, 6, 6],
        [6, 23, 6, 6],
        [6, 6, 6, 23],
        [6, 6, 23, 6]
    ]
    readonly property var currentParts: MonitorFormat.parts(root.activeMetric, MonitorProcesses.value(root.pid, root.activeMetric))
    readonly property var trailSamples: {
        const t = root.detail?.trail;
        return t ? (t[root.activeMetric] ?? []) : [];
    }
    readonly property string ageText: {
        const a = root.detail?.age;
        if (a === null || a === undefined || isNaN(a))
            return MonitorFormat.dash;
        return a < 4 ? Translation.tr("moments ago") : Translation.tr("%1 ago").arg(MonitorFormat.duration(Math.max(4, a)));
    }
    readonly property string threadsText: {
        const th = root.detail?.threads ?? MonitorProcesses.threads(root.pid);
        return th > 0 ? String(th) : MonitorFormat.dash;
    }
    readonly property string cmdText: root.detail?.cmd ?? root.info?.cmd ?? ""

    onPidChanged: root.confirming = false

    Connections {
        target: MonitorData
        function onDetailChanged() {
            const d = MonitorData.detail;
            if (d && d.pid === root.pid && d.gone)
                MonitorStore.closeSheet();
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 0

        // Sheet header
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            spacing: 12

            ProgramIcon {
                Layout.fillWidth: false
                Layout.fillHeight: false
                who: root.procInfo
                badge: true
                badgeSize: 48
                size: 42
                symbolSize: 24
                badgeColor: MonitorStyle.p
                color: MonitorStyle.onp
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                spacing: 0

                MLine {
                    Layout.fillWidth: true
                    text: root.procInfo.name
                    size: 24
                    tightness: 1.15
                    axes: MonitorStyle.axesWide
                    spacing: -0.03
                }
                MText {
                    Layout.fillWidth: true
                    text: root.info?.user
                        ? Translation.tr("PID %1 · %2").arg(root.pid).arg(root.info.user)
                        : Translation.tr("PID %1").arg(root.pid)
                    size: 14
                    leading: 18
                    axes: MonitorStyle.axesText
                    color: MonitorStyle.sub
                }
            }

            IconButton {
                Layout.fillWidth: false
                Layout.fillHeight: false
                icon: "close"
                base: MonitorStyle.hst
                label: Translation.tr("Close panel")
                onClicked: MonitorStore.closeSheet()
            }
        }

        // Big value + 30-capsule chart
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.topMargin: 14
            Layout.preferredHeight: 168

            ProcessChart {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 74
                samples: root.trailSamples
                foreground: MonitorStyle.p
                background: MonitorStyle.hi
            }

            MLine {
                x: 4
                y: -2
                text: root.currentParts.n
                unit: root.currentParts.u
                size: 112
                unitSize: 40
                unitGap: 6
                tightness: 0.8
                axes: MonitorStyle.axesDigits
                color: MonitorStyle.tx
            }

            MText {
                anchors.right: parent.right
                anchors.rightMargin: 4
                y: 2
                text: Translation.tr("%1 now").arg(root.metricLabels[root.activeMetric])
                size: 15
                axes: MonitorStyle.axesStrong
                color: MonitorStyle.sub
            }
        }

        // Four remaining metrics in a 2x2 grid
        GridLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.topMargin: 10
            columns: 2
            columnSpacing: 3
            rowSpacing: 3

            Repeater {
                model: 4
                DynCard {
                    required property int index
                    readonly property string metricKey: root.otherMetrics[index] ?? ""
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    Layout.preferredHeight: 58
                    radii: root.tileRadii[index]
                    base: MonitorStyle.hst

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        anchors.topMargin: 9
                        anchors.bottomMargin: 9
                        spacing: 0

                        MText {
                            Layout.fillWidth: true
                            text: root.metricLabels[parent.parent.metricKey] ?? ""
                            size: 13
                            leading: 17
                            axes: MonitorStyle.axesStrong
                            color: MonitorStyle.sub
                        }
                        MText {
                            Layout.fillWidth: true
                            text: parent.parent.metricKey ? MonitorFormat.text(parent.parent.metricKey, MonitorProcesses.value(root.pid, parent.parent.metricKey)) : MonitorFormat.dash
                            size: 18
                            leading: 23
                            axes: MonitorStyle.axesValue
                            color: MonitorStyle.tx
                        }
                    }
                }
            }
        }

        // Priority selector
        MText {
            Layout.fillWidth: true
            Layout.topMargin: 13
            Layout.leftMargin: 6
            Layout.bottomMargin: 8
            text: Translation.tr("Priority")
            size: 14
            axes: MonitorStyle.axesValue
            color: MonitorStyle.tx
        }

        Segments {
            Layout.fillWidth: true
            Layout.fillHeight: false
            fill: true
            model: [
                { id: "low", label: Translation.tr("Lower priority") },
                { id: "normal", label: Translation.tr("Normal") },
                { id: "high", label: Translation.tr("Higher priority") }
            ]
            current: MonitorStore.priorityOf(root.detail?.nice ?? 0)
            onPicked: id => MonitorStore.setPriority(root.pid, id)
        }

        // Metadata list
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.topMargin: 13
            Layout.leftMargin: 6
            Layout.rightMargin: 6
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 16
                MText { text: Translation.tr("Opened"); size: 15; leading: 20; color: MonitorStyle.sub }
                Item { Layout.fillWidth: true; Layout.fillHeight: false }
                MText { text: root.ageText; size: 15; leading: 20; axes: MonitorStyle.axesStrong; color: MonitorStyle.tx }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 16
                MText { text: Translation.tr("Threads"); size: 15; leading: 20; color: MonitorStyle.sub }
                Item { Layout.fillWidth: true; Layout.fillHeight: false }
                MText { text: root.threadsText; size: 15; leading: 20; axes: MonitorStyle.axesStrong; color: MonitorStyle.tx }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 16
                MText { text: Translation.tr("Command"); size: 15; leading: 20; color: MonitorStyle.sub }
                MText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    text: root.cmdText
                    size: 15
                    leading: 20
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.tx
                    elide: Text.ElideRight
                }
            }
        }

        // Who opened it and what it opened, one click away
        Row {
            id: kin
            readonly property real share: (width - (more.visible ? more.width : 0) - spacing * 2) / Math.max(1, root.shownRelatives.length)
            visible: root.relatives.length > 0 && !root.confirming
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.topMargin: 12
            Layout.preferredHeight: 36
            spacing: 4

            Repeater {
                model: root.shownRelatives.length
                DynCard {
                    id: relative
                    required property int index
                    readonly property var item: root.shownRelatives[relative.index] ?? ({ pid: 0, parent: false })
                    readonly property var who: MonitorNames.of(relative.item.pid)
                    height: 36
                    width: Math.min(role.width + relativeName.implicitWidth + 33, kin.share)
                    radii: 18
                    base: MonitorStyle.hst
                    clickable: true
                    activationPid: relative.item.pid
                    label: relative.who.name
                    onClicked: MonitorStore.selected = relative.item.pid

                    MText {
                        id: role
                        x: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: relative.item.parent ? Translation.tr("Parent") : Translation.tr("Child")
                        size: 14
                        color: MonitorStyle.sub
                    }
                    MText {
                        id: relativeName
                        anchors.left: role.right
                        anchors.leftMargin: 5
                        anchors.right: parent.right
                        anchors.rightMargin: 13
                        anchors.verticalCenter: parent.verticalCenter
                        text: relative.who.name
                        size: 14
                        axes: MonitorStyle.axesStrong
                        elide: Text.ElideRight
                    }
                }
            }
            MText {
                id: more
                visible: root.relatives.length > root.shownRelatives.length
                height: 36
                leftPadding: 6
                verticalAlignment: Text.AlignVCenter
                text: "+" + (root.relatives.length - root.shownRelatives.length)
                size: 14
                axes: MonitorStyle.axesStrong
                color: MonitorStyle.sub
            }
        }

        Item {
            Layout.fillWidth: false
            Layout.fillHeight: true
        }

        // Bottom actions (normal)
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            visible: !root.confirming
            spacing: 8

            DynCard {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 52
                radii: 26
                base: root.isSuspended ? MonitorStyle.p : MonitorStyle.sc
                clickable: true
                label: root.isSuspended ? Translation.tr("Continue") : Translation.tr("Suspend")
                onClicked: MonitorStore.suspendProcess(root.pid, !root.isSuspended)

                Row {
                    anchors.centerIn: parent
                    spacing: 8
                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.isSuspended ? "play_arrow" : "pause"
                        iconSize: 20
                        fill: 1
                        color: root.isSuspended ? MonitorStyle.onp : MonitorStyle.onsc
                    }
                    MText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.isSuspended ? Translation.tr("Continue") : Translation.tr("Suspend")
                        size: 15
                        axes: MonitorStyle.axesStrong
                        color: root.isSuspended ? MonitorStyle.onp : MonitorStyle.onsc
                    }
                }
            }

            DynCard {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 52
                radii: 26
                base: MonitorStyle.erc
                clickable: true
                label: Translation.tr("End")
                onClicked: {
                    if (MonitorStore.settings.confirm)
                        root.confirming = true;
                    else
                        MonitorStore.endProcess(root.pid, false);
                }

                Row {
                    anchors.centerIn: parent
                    spacing: 8
                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "close"
                        iconSize: 20
                        color: MonitorStyle.tx
                    }
                    MText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("End")
                        size: 15
                        axes: MonitorStyle.axesStrong
                        color: MonitorStyle.tx
                    }
                }
            }
        }

        // Bottom actions (confirmation dialog)
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: false
            visible: root.confirming
            radius: 23
            color: MonitorStyle.erc
            implicitHeight: confirmCol.implicitHeight + 28

            ColumnLayout {
                id: confirmCol
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12

                MText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 6
                    Layout.rightMargin: 6
                    text: Translation.tr("Unsaved work will be lost.")
                    size: 15
                    leading: 20
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.tx
                    wrapMode: Text.WordWrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    spacing: 8

                    DynCard {
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        Layout.preferredHeight: 44
                        radii: 22
                        base: MonitorStyle.alpha(MonitorStyle.tx, 0.10)
                        clickable: true
                        label: Translation.tr("Cancel")
                        onClicked: root.confirming = false

                        MText {
                            anchors.centerIn: parent
                            text: Translation.tr("Cancel")
                            size: 15
                            axes: MonitorStyle.axesStrong
                            color: MonitorStyle.tx
                        }
                    }

                    DynCard {
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        Layout.preferredHeight: 44
                        radii: 22
                        base: MonitorStyle.er
                        clickable: true
                        label: Translation.tr("End")
                        onClicked: MonitorStore.endProcess(root.pid, false)

                        MText {
                            anchors.centerIn: parent
                            text: Translation.tr("End")
                            size: 15
                            axes: MonitorStyle.axesStrong
                            color: MonitorStyle.erc
                        }
                    }
                }

                DynCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    Layout.preferredHeight: 40
                    radii: 20
                    base: MonitorStyle.alpha(MonitorStyle.er, 0.18)
                    clickable: true
                    label: Translation.tr("Force quit")
                    onClicked: MonitorStore.endProcess(root.pid, true)

                    MText {
                        anchors.centerIn: parent
                        text: Translation.tr("Force quit")
                        size: 14
                        axes: MonitorStyle.axesStrong
                        color: MonitorStyle.er
                    }
                }
            }
        }
    }
}
