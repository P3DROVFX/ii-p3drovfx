// Waves tool panel: 3-column layout matching the MixEditor prototype.
// Left: Deck A exit cue nudge, loop, beat alignment status.
// Center: 2×2 tempo mode grid with morphing pill radius.
// Right: Deck B entry cue nudge, loop, soft entry.
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

GridLayout {
    id: root

    property var ed: null

    // Narrow: the two songs side by side with the tempo below, then one column.
    readonly property bool compact: width < 1100
    readonly property bool single: width < 800
    columns: 3
    columnSpacing: 10
    rowSpacing: 10

    readonly property var loopItems: [
        { id: "0",     label: Translation.tr("No loop") },
        { id: "0.125", label: "⅛" },
        { id: "0.25",  label: "¼" },
        { id: "0.5",   label: "½" },
        { id: "1",     label: "1" },
        { id: "2",     label: "2" },
        { id: "4",     label: "4" },
        { id: "8",     label: "8" },
        { id: "16",    label: "16" }
    ]

    readonly property var softItems: [
        { id: "0",    label: Translation.tr("Direct") },
        { id: "0.25", label: "¼" },
        { id: "0.5",  label: "½" },
        { id: "1",    label: "1" },
        { id: "2",    label: "2" }
    ]

    readonly property var tempoModes: [
        { id: "ramp",              title: Translation.tr("Auto ramp"),       desc: Translation.tr("A walks to B's BPM") },
        { id: "hold_a",            title: Translation.tr("Hold A's BPM"),    desc: Translation.tr("B enters at A's tempo") },
        { id: "half_double_smart", title: Translation.tr("Half or double"),  desc: Translation.tr("For very distant tempos") },
        { id: "off",               title: Translation.tr("Each its own"),    desc: Translation.tr("Without changing tempo") }
    ]

    function fmtCue(sec) {
        const s = Number(sec || 0);
        const neg = s < 0;
        const abs = Math.abs(s);
        const m = Math.floor(abs / 60);
        const r = Math.floor(abs % 60);
        return (neg ? "−" : "") + m + ":" + String(r).padStart(2, "0");
    }

    component NudgeGroup: RowLayout {
        property bool isDeckA: true
        spacing: MusicStyle.mixGroupGap

        Repeater {
            model: [
                { icon: "keyboard_double_arrow_left",  dir: -1, fine: false, label: Translation.tr("Back 1 bar") },
                { icon: "chevron_left",                dir: -1, fine: true,  label: Translation.tr("Back ¼ beat") },
                { icon: "chevron_right",               dir:  1, fine: true,  label: Translation.tr("Forward ¼ beat") },
                { icon: "keyboard_double_arrow_right", dir:  1, fine: false, label: Translation.tr("Forward 1 bar") }
            ]
            delegate: RippleButton {
                id: nb
                required property var modelData
                required property int index
                Layout.preferredWidth: 44
                Layout.preferredHeight: 40
                topLeftRadius: index === 0 ? 20 : 8
                bottomLeftRadius: index === 0 ? 20 : 8
                topRightRadius: index === 3 ? 20 : 8
                bottomRightRadius: index === 3 ? 20 : 8
                colBackground: MusicStyle.colSecondaryContainer
                colBackgroundHover: MusicStyle.colSecondaryContainerHover
                colRipple: MusicStyle.colSecondaryContainerActive
                activeFocusOnTab: true
                Accessible.name: String(modelData.label)
                onClicked: root.ed?.nudgeCue(isDeckA, modelData.dir, modelData.fine)
                contentItem: Item {
                    anchors.fill: parent
                    MusicIcon {
                        anchors.centerIn: parent
                        symbol: String(nb.modelData.icon)
                        size: 20
                        filled: MusicStyle.mixIconFilled
                        color: MusicStyle.colOnSecondaryContainer
                    }
                }
                MusicToolTip { visible: nb.hovered; text: String(nb.modelData.label) }
                MusicFocusRing { target: nb }
            }
        }
    }

    component LoopBar: RowLayout {
        property bool isDeckA: true
        readonly property real currentVal: Number(root.ed ? (isDeckA ? root.ed.loopABeats : root.ed.loopBBeats) : 0)
        spacing: MusicStyle.mixGroupGap

        Repeater {
            model: root.loopItems
            delegate: RippleButton {
                id: lb
                required property var modelData
                required property int index
                readonly property bool isFirst: index === 0
                readonly property bool isLast: index === root.loopItems.length - 1
                readonly property bool active: Math.abs(parseFloat(modelData.id) - currentVal) < 0.001

                Layout.fillWidth: !lb.isFirst
                Layout.preferredHeight: 36
                Layout.minimumWidth: lb.isFirst ? Math.ceil(lbLbl.implicitWidth) + 20 : 28
                Layout.preferredWidth: lb.isFirst ? Math.ceil(lbLbl.implicitWidth) + 20 : 34
                implicitWidth: Layout.preferredWidth
                topLeftRadius: (lb.active || lb.isFirst) ? 18 : 7
                bottomLeftRadius: (lb.active || lb.isFirst) ? 18 : 7
                topRightRadius: (lb.active || lb.isLast) ? 18 : 7
                bottomRightRadius: (lb.active || lb.isLast) ? 18 : 7

                Behavior on topLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                Behavior on bottomLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                Behavior on topRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }

                colBackground: lb.active ? MusicStyle.colPrimary : MusicStyle.colSecondaryContainer
                colBackgroundHover: lb.active ? MusicStyle.colPrimaryHover : MusicStyle.colSecondaryContainerHover
                colRipple: lb.active ? MusicStyle.colPrimaryActive : MusicStyle.colSecondaryContainerActive
                activeFocusOnTab: true
                Accessible.name: String(modelData.label)
                Accessible.role: Accessible.RadioButton
                Accessible.checked: lb.active
                onClicked: root.ed?.setLoop(isDeckA, parseFloat(lb.modelData.id))

                contentItem: Item {
                    anchors.fill: parent
                    MusicText {
                        id: lbLbl
                        anchors.centerIn: parent
                        text: String(lb.modelData.label)
                        font.pixelSize: 13
                        font.weight: 650
                        color: lb.active ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
                    }
                }
                MusicFocusRing { target: lb }
            }
        }
    }

    // Left card: Deck A exit
    Rectangle {
        Layout.fillWidth: true
        Layout.row: 0
        Layout.column: 0
        Layout.columnSpan: root.single ? 3 : 1
        Layout.preferredWidth: 1
        Layout.preferredHeight: 194
        radius: 28
        color: MusicStyle.colLayer1

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            anchors.topMargin: 14
            anchors.bottomMargin: 14
            spacing: 0

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 52

                ColumnLayout {
                    anchors.left: parent.left
                    anchors.right: nudgeA.left
                    anchors.rightMargin: 8
                    anchors.top: parent.top
                    spacing: 0

                    MusicText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: Translation.tr("%1 exits at").arg(String(root.ed?.fromTrack?.title || Translation.tr("Track A")))
                        font.pixelSize: 13
                        font.weight: 600
                        color: MusicStyle.colOnSurfaceVariant
                    }
                    MusicText {
                        text: root.fmtCue(root.ed?.outCueSec)
                        font.pixelSize: 26
                        font.features: MusicStyle.tabular
                        axes: MusicStyle.axesMixCueValue
                        color: MusicStyle.colOnSurface
                    }
                }

                NudgeGroup {
                    id: nudgeA
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: 2
                    isDeckA: true
                }
            }

            Item { Layout.preferredHeight: 17 }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                spacing: 6

                MusicText {
                    Layout.preferredWidth: 40
                    text: Translation.tr("Loop")
                    font.pixelSize: 13
                    font.weight: 600
                    color: MusicStyle.colOnSurfaceVariant
                }

                LoopBar {
                    Layout.fillWidth: true
                    isDeckA: true
                }
            }

            Item { Layout.preferredHeight: 25 }

            RowLayout {
                Layout.preferredHeight: 36
                spacing: 6
                MusicIcon {
                    symbol: root.ed?.beatsAligned ? "check_circle" : "schedule"
                    size: 20
                    filled: MusicStyle.mixIconFilled
                    color: root.ed?.beatsAligned ? MusicStyle.colOnSurfaceVariant : MusicStyle.colError
                }
                MusicText {
                    text: root.ed?.beatsAligned
                        ? Translation.tr("Beats aligned")
                        : Translation.tr("Off by %1 ms").arg(Math.abs(root.ed?.alignmentErrorMs || 0))
                    font.pixelSize: 14
                    font.weight: 650
                    color: root.ed?.beatsAligned ? MusicStyle.colOnSurfaceVariant : MusicStyle.colError
                }
                Item { Layout.fillWidth: true }

                // How far apart the kicks of the two songs land; pressed, B moves to close it.
                RippleButton {
                    id: kicks
                    readonly property var off: root.ed?.kickOffset ?? null
                    readonly property bool fixable: Boolean(root.ed?.canAlignKicks)
                    visible: (root.ed?.bars ?? 0) > 0 && kicks.off !== null
                    enabled: kicks.fixable
                    Layout.fillWidth: true
                    Layout.minimumWidth: 40
                    Layout.maximumWidth: implicitWidth
                    Layout.preferredHeight: 32
                    implicitWidth: kicksLabel.implicitWidth + (kicks.fixable ? 24 : 0)
                    buttonRadius: 16
                    colBackground: kicks.fixable ? MusicStyle.colSecondaryContainer : "transparent"
                    colBackgroundHover: MusicStyle.colSecondaryContainerHover
                    colRipple: MusicStyle.colSecondaryContainerActive
                    activeFocusOnTab: kicks.fixable
                    Accessible.name: kicksLabel.text
                    onClicked: root.ed?.alignKicks()
                    contentItem: Item {
                        MusicText {
                            id: kicksLabel
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width)
                            elide: Text.ElideRight
                            text: {
                                if (!kicks.off) return "";
                                if (root.ed.kicksTogether) return Translation.tr("Kicks together");
                                if (!kicks.off.steady) return Translation.tr("Kicks drift apart");
                                return (kicks.off.ms > 0 ? Translation.tr("Kicks of B %1 ms late") : Translation.tr("Kicks of B %1 ms early")).arg(Math.abs(kicks.off.ms));
                            }
                            font.pixelSize: 14
                            font.weight: 650
                            font.features: MusicStyle.tabular
                            color: kicks.fixable ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurfaceVariant
                        }
                    }
                    MusicToolTip { visible: kicks.hovered && kicks.fixable; text: Translation.tr("Move B so the kicks land together") }
                    MusicFocusRing { target: kicks }
                }
            }

            Item { Layout.fillHeight: true }
        }
    }

    // Center card: Tempo mode 2x2 grid
    Rectangle {
        Layout.fillWidth: true
        Layout.row: root.compact ? 1 : 0
        Layout.column: root.compact ? 0 : 1
        Layout.columnSpan: root.single ? 3 : root.compact ? 2 : 1
        Layout.preferredWidth: 1
        Layout.preferredHeight: 194
        radius: 28
        color: MusicStyle.colLayer1

        GridLayout {
            anchors.fill: parent
            anchors.margins: 14
            columns: 2
            columnSpacing: MusicStyle.mixGroupGap
            rowSpacing: MusicStyle.mixGroupGap

            Repeater {
                model: root.tempoModes
                delegate: RippleButton {
                    id: tmBtn
                    required property var modelData
                    required property int index
                    readonly property bool active: String(root.ed?.beatmatchMode || "ramp") === String(modelData.id)

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    topLeftRadius: active ? 24 : (index === 0 ? 18 : 6)
                    topRightRadius: active ? 24 : (index === 1 ? 18 : 6)
                    bottomLeftRadius: active ? 24 : (index === 2 ? 18 : 6)
                    bottomRightRadius: active ? 24 : (index === 3 ? 18 : 6)

                    Behavior on topLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                    Behavior on topRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                    Behavior on bottomLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                    Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }

                    colBackground: active ? MusicStyle.colPrimary : MusicStyle.colLayer2
                    colBackgroundHover: active ? MusicStyle.colPrimaryHover : MusicStyle.colSurfaceHighHover
                    colRipple: active ? MusicStyle.colPrimaryActive : MusicStyle.colSurfaceHighActive
                    activeFocusOnTab: true
                    Accessible.name: String(modelData.title)
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: active
                    onClicked: root.ed?.setBeatmatchMode(String(modelData.id))

                    contentItem: ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        anchors.topMargin: 10
                        anchors.bottomMargin: 10
                        spacing: 3

                        Item { Layout.fillHeight: true }
                        MusicText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: String(tmBtn.modelData.title)
                            font.pixelSize: 15
                            font.weight: 700
                            color: tmBtn.active ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface
                        }
                        MusicText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            text: String(tmBtn.modelData.desc)
                            font.pixelSize: 13
                            font.weight: 450
                            color: tmBtn.active ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface
                            opacity: tmBtn.active ? 0.92 : 0.78
                        }
                        Item { Layout.fillHeight: true }
                    }
                    MusicFocusRing { target: tmBtn }
                }
            }
        }
    }

    // Right card: Deck B entry
    Rectangle {
        Layout.fillWidth: true
        Layout.row: root.single ? 2 : 0
        Layout.column: root.single ? 0 : root.compact ? 1 : 2
        Layout.columnSpan: root.single ? 3 : 1
        Layout.preferredWidth: 1
        Layout.preferredHeight: 194
        radius: 28
        color: MusicStyle.colLayer1

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            anchors.topMargin: 14
            anchors.bottomMargin: 14
            spacing: 0

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 52

                ColumnLayout {
                    anchors.left: parent.left
                    anchors.right: nudgeB.left
                    anchors.rightMargin: 8
                    anchors.top: parent.top
                    spacing: 0

                    MusicText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: Translation.tr("%1 enters at").arg(String(root.ed?.toTrack?.title || Translation.tr("Track B")))
                        font.pixelSize: 13
                        font.weight: 600
                        color: MusicStyle.colOnSurfaceVariant
                    }
                    RowLayout {
                        spacing: 8
                        MusicText {
                            // Before its start the song only waits: it still enters at 0:00.
                            text: root.fmtCue(Math.max(0, root.ed?.inCueSec ?? 0))
                            font.pixelSize: 26
                            font.features: MusicStyle.tabular
                            axes: MusicStyle.axesMixCueValue
                            color: MusicStyle.colOnSurface
                        }
                        MusicText {
                            Layout.alignment: Qt.AlignBaseline
                            visible: (root.ed?.inCueSec ?? 0) <= -0.05
                            text: Translation.tr("after %1 s").arg(MusicStyle.decimal((-(root.ed?.inCueSec ?? 0)).toFixed(1)))
                            font.pixelSize: 14
                            font.weight: 600
                            font.features: MusicStyle.tabular
                            color: MusicStyle.colSubtext
                        }
                    }
                }

                NudgeGroup {
                    id: nudgeB
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: 2
                    isDeckA: false
                }
            }

            Item { Layout.preferredHeight: 17 }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                spacing: 6

                MusicText {
                    Layout.preferredWidth: 40
                    text: Translation.tr("Loop")
                    font.pixelSize: 13
                    font.weight: 600
                    color: MusicStyle.colOnSurfaceVariant
                }

                LoopBar {
                    Layout.fillWidth: true
                    isDeckA: false
                }
            }

            Item { Layout.preferredHeight: 25 }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                spacing: 6

                MusicText {
                    Layout.preferredWidth: 40
                    text: Translation.tr("Soft")
                    font.pixelSize: 13
                    font.weight: 600
                    color: MusicStyle.colOnSurfaceVariant
                }

                RowLayout {
                    spacing: MusicStyle.mixGroupGap

                    Repeater {
                        model: root.softItems
                        delegate: RippleButton {
                            id: sb
                            required property var modelData
                            required property int index
                            readonly property bool isFirst: index === 0
                            readonly property bool isLast: index === root.softItems.length - 1
                            readonly property bool active: Math.abs(parseFloat(modelData.id) - Number(root.ed?.softEntryBeats ?? 0)) < 0.001

                            Layout.preferredWidth: sb.isFirst ? Math.max(61, Math.ceil(sbLbl.implicitWidth) + 22) : 44
                            Layout.preferredHeight: 36
                            topLeftRadius: (sb.active || sb.isFirst) ? 18 : 7
                            bottomLeftRadius: (sb.active || sb.isFirst) ? 18 : 7
                            topRightRadius: (sb.active || sb.isLast) ? 18 : 7
                            bottomRightRadius: (sb.active || sb.isLast) ? 18 : 7

                            Behavior on topLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                            Behavior on bottomLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                            Behavior on topRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                            Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }

                            colBackground: sb.active ? MusicStyle.colPrimary : MusicStyle.colSecondaryContainer
                            colBackgroundHover: sb.active ? MusicStyle.colPrimaryHover : MusicStyle.colSecondaryContainerHover
                            colRipple: sb.active ? MusicStyle.colPrimaryActive : MusicStyle.colSecondaryContainerActive
                            activeFocusOnTab: true
                            Accessible.name: String(modelData.label)
                            Accessible.role: Accessible.RadioButton
                            Accessible.checked: sb.active
                            onClicked: root.ed?.setSoftEntry(parseFloat(sb.modelData.id))

                            contentItem: Item {
                                anchors.fill: parent
                                MusicText {
                                    id: sbLbl
                                    anchors.centerIn: parent
                                    text: String(sb.modelData.label)
                                    font.pixelSize: 13
                                    font.weight: 650
                                    color: sb.active ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
                                }
                            }
                            MusicFocusRing { target: sb }
                        }
                    }
                }

                Item { Layout.fillWidth: true }
            }

            Item { Layout.fillHeight: true }
        }
    }
}
