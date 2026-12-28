// Tool row for the transition editor: tool tabs, Listen/Stop preview button,
// bar-length selector (1–32), and zoom controls. Exact prototype geometry & outlined icons.
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

Item {
    id: root

    property var ed: null

    implicitWidth: 1244
    // Two rows once the lengths no longer fit beside the tools.
    readonly property bool stacked: width < 1200
    readonly property bool iconTabs: width < 710
    implicitHeight: root.stacked ? MusicStyle.mixToolbarLarge * 2 + 8 : MusicStyle.mixToolbarLarge

    readonly property var toolItems: [
        { id: "waves",  label: Translation.tr("Waves"),   symbol: "airwave",      enabled: true, tooltip: Translation.tr("Align entry and exit beats") },
        { id: "volume", label: Translation.tr("Volume"),  symbol: "volume_up",    enabled: true, tooltip: Translation.tr("Volume curves") },
        { id: "eq",     label: Translation.tr("EQ"),      symbol: "equalizer",    enabled: true, tooltip: Translation.tr("Equalizer bands") },
        { id: "filter", label: Translation.tr("DJ filter"),  symbol: "filter_alt",   enabled: true, tooltip: Translation.tr("DJ filter sweep") },
        { id: "fx",     label: Translation.tr("Effects"), symbol: "magic_button", enabled: true, tooltip: Translation.tr("Deck effects") }
    ]

    readonly property var barValues: [1, 2, 4, 8, 16, 32]

    readonly property string zoomLabel: {
        const z = Number(root.ed?.zoom || 1.0);
        return (Math.abs(z - Math.round(z)) < 0.05 ? String(Math.round(z)) : MusicStyle.decimal(z.toFixed(1))) + "×";
    }

    Flickable {
        id: toolFlick
        anchors.fill: parent
        contentWidth: Math.max(width, row.implicitWidth)
        contentHeight: height
        clip: true
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds

        GridLayout {
            id: row
            width: toolFlick.contentWidth
            height: toolFlick.height
            columns: 5
            columnSpacing: 0
            rowSpacing: 8

            // Tool tabs (52 px height, 22 px outlined icons, 18 px side padding, 8 px gap)
            RowLayout {
                Layout.alignment: Qt.AlignVCenter
                spacing: MusicStyle.mixGroupGap

                Repeater {
                    model: root.toolItems
                    delegate: RippleButton {
                        id: tabBtn
                        required property var modelData
                        required property int index
                        readonly property bool isFirst: index === 0
                        readonly property bool isLast: index === root.toolItems.length - 1
                        readonly property bool active: String(root.ed?.tool || "waves") === String(modelData.id)

                        Layout.preferredHeight: MusicStyle.mixToolbarLarge
                        implicitWidth: tabRow.implicitWidth + (root.iconTabs ? 26 : 36)
                        topLeftRadius: (tabBtn.active || tabBtn.isFirst) ? 26 : 7
                        bottomLeftRadius: (tabBtn.active || tabBtn.isFirst) ? 26 : 7
                        topRightRadius: (tabBtn.active || tabBtn.isLast) ? 26 : 7
                        bottomRightRadius: (tabBtn.active || tabBtn.isLast) ? 26 : 7

                        Behavior on topLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                        Behavior on bottomLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                        Behavior on topRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                        Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }

                        colBackground: tabBtn.active ? MusicStyle.colPrimary : MusicStyle.colSecondaryContainer
                        colBackgroundHover: tabBtn.active ? MusicStyle.colPrimaryHover : MusicStyle.colSecondaryContainerHover
                        colRipple: tabBtn.active ? MusicStyle.colPrimaryActive : MusicStyle.colSecondaryContainerActive
                        activeFocusOnTab: true
                        Accessible.name: String(modelData.label)
                        Accessible.role: Accessible.RadioButton
                        Accessible.checked: tabBtn.active
                        onClicked: root.ed?.setTool(String(tabBtn.modelData.id))

                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                id: tabRow
                                anchors.centerIn: parent
                                spacing: 8

                                MusicIcon {
                                    symbol: String(tabBtn.modelData.symbol)
                                    size: 22
                                    filled: MusicStyle.mixIconFilled
                                    color: tabBtn.active ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
                                    anchors.verticalCenter: parent.verticalCenter
                                    // The colour of its curve behind the others.
                                    Rectangle {
                                        visible: MusicStore.mixCurvesBehind && !tabBtn.active && tabBtn.index > 0
                                        x: parent.width - 5
                                        y: -3
                                        width: 8
                                        height: 8
                                        radius: 4
                                        color: MusicStyle.mixCurveColor(String(tabBtn.modelData.id), MusicStyle.colOnSecondaryContainer)
                                    }
                                }

                                MusicText {
                                    visible: !root.iconTabs || tabBtn.active
                                    text: String(tabBtn.modelData.label)
                                    font.pixelSize: 15
                                    font.weight: 700
                                    color: tabBtn.active ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }

                        MusicToolTip { visible: tabBtn.hovered; text: String(tabBtn.modelData.tooltip) }
                        MusicFocusRing { target: tabBtn }
                    }
                }
            }

            Item { Layout.fillWidth: true; Layout.minimumWidth: root.iconTabs ? 6 : 16 }

            // Listen / Stop / Loading button (124×52, filled play icon)
            RippleButton {
                id: listenBtn
                Layout.alignment: Qt.AlignVCenter | (root.stacked ? Qt.AlignRight : 0)
                Layout.columnSpan: root.stacked ? 3 : 1
                Layout.preferredHeight: MusicStyle.mixToolbarLarge
                implicitWidth: root.iconTabs ? listenRow.implicitWidth + 24 : Math.max(124, listenRow.implicitWidth + 40)
                enabled: Boolean(root.ed) && !root.ed.loading
                opacity: enabled ? 1.0 : 0.45
                buttonRadius: MusicStyle.pill(MusicStyle.mixToolbarLarge)
                colBackground: root.ed?.previewPlaying ? MusicStyle.colTertiary : MusicStyle.colPrimary
                colBackgroundHover: root.ed?.previewPlaying ? MusicStyle.mixDark(MusicStyle.colTertiary, 0.9) : MusicStyle.colPrimaryHover
                colRipple: root.ed?.previewPlaying ? MusicStyle.mixDark(MusicStyle.colTertiary, 0.8) : MusicStyle.colPrimaryActive
                activeFocusOnTab: true
                Accessible.name: root.ed?.previewPlaying ? Translation.tr("Stop preview") : Translation.tr("Listen")
                onClicked: root.ed?.togglePreview()

                contentItem: Item {
                    anchors.fill: parent
                    Row {
                        id: listenRow
                        anchors.centerIn: parent
                        spacing: 6

                        MusicIcon {
                            visible: !root.ed?.previewBusy
                            symbol: root.ed?.previewPlaying ? "stop" : "play_arrow"
                            size: 26
                            filled: true
                            color: root.ed?.previewPlaying ? MusicStyle.colOnTertiary : MusicStyle.colOnPrimary
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        MusicIcon {
                            visible: Boolean(root.ed?.previewBusy)
                            symbol: "progress_activity"
                            size: 22
                            filled: false
                            color: root.ed?.previewPlaying ? MusicStyle.colOnTertiary : MusicStyle.colOnPrimary
                            anchors.verticalCenter: parent.verticalCenter
                            RotationAnimator on rotation {
                                running: Boolean(root.ed?.previewBusy) && visible && MusicStyle.animate
                                from: 0; to: 360; duration: 900; loops: Animation.Infinite
                            }
                        }

                        MusicText {
                            text: root.ed?.previewBusy
                                ? Translation.tr("Loading…")
                                : (root.ed?.previewPlaying ? Translation.tr("Stop") : Translation.tr("Listen"))
                            font.pixelSize: 16
                            font.weight: 700
                            color: root.ed?.previewPlaying ? MusicStyle.colOnTertiary : MusicStyle.colOnPrimary
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }

                MusicToolTip {
                    visible: listenBtn.hovered
                    text: root.ed?.previewPlaying
                        ? Translation.tr("Stop preview (Space)")
                        : Translation.tr("Preview transition (Space)")
                }
                MusicFocusRing { target: listenBtn }
            }

            Item { visible: !root.stacked; Layout.fillWidth: true; Layout.minimumWidth: 16 }

            RowLayout {
                Layout.row: root.stacked ? 1 : 0
                Layout.column: root.stacked ? 0 : 4
                Layout.columnSpan: root.stacked ? 5 : 1
                Layout.fillWidth: root.stacked
                spacing: 0

                // Bars label + equal 44×52 cells
                MusicText {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.rightMargin: 12
                    visible: !root.iconTabs
                    text: Translation.tr("Length in bars")
                    font.pixelSize: 13
                    font.weight: 600
                    color: MusicStyle.colOnSurfaceVariant
                }

                RowLayout {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: MusicStyle.mixGroupGap

                    Repeater {
                        model: root.barValues
                        delegate: RippleButton {
                            id: barBtn
                            required property int modelData
                            required property int index
                            readonly property bool isFirst: index === 0
                            readonly property bool isLast: index === root.barValues.length - 1
                            readonly property bool active: !root.ed?.isNoMix && !root.ed?.isHardCut && Number(root.ed?.bars ?? 8) === modelData

                            Layout.preferredWidth: 44
                            Layout.preferredHeight: MusicStyle.mixToolbarLarge
                            topLeftRadius: (barBtn.active || barBtn.isFirst) ? 26 : 7
                            bottomLeftRadius: (barBtn.active || barBtn.isFirst) ? 26 : 7
                            topRightRadius: (barBtn.active || barBtn.isLast) ? 26 : 7
                            bottomRightRadius: (barBtn.active || barBtn.isLast) ? 26 : 7

                            Behavior on topLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                            Behavior on bottomLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                            Behavior on topRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                            Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }

                            colBackground: barBtn.active ? MusicStyle.colPrimary : MusicStyle.colSecondaryContainer
                            colBackgroundHover: barBtn.active ? MusicStyle.colPrimaryHover : MusicStyle.colSecondaryContainerHover
                            colRipple: barBtn.active ? MusicStyle.colPrimaryActive : MusicStyle.colSecondaryContainerActive
                            activeFocusOnTab: true
                            Accessible.name: MusicStyle.plural(modelData, "%1 bar", "%1 bars")
                            Accessible.role: Accessible.RadioButton
                            Accessible.checked: barBtn.active
                            onClicked: root.ed?.setBars(barBtn.modelData)

                            contentItem: Item {
                                anchors.fill: parent
                                MusicText {
                                    anchors.centerIn: parent
                                    text: String(barBtn.modelData)
                                    font.pixelSize: 15
                                    font.weight: 650
                                    color: barBtn.active ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
                                }
                            }
                            MusicToolTip { visible: barBtn.hovered; text: MusicStyle.plural(barBtn.modelData, "%1 bar", "%1 bars") }
                            MusicFocusRing { target: barBtn }
                        }
                    }
                }

                Item { visible: root.stacked; Layout.fillWidth: true }

                // Zoom controls
                RowLayout {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.leftMargin: 12
                    spacing: 2

                    RippleButton {
                        id: zoomOutBtn
                        Layout.preferredWidth: 40
                        Layout.preferredHeight: 40
                        buttonRadius: 20
                        enabled: Number(root.ed?.zoom || 1) > 1.01
                        opacity: enabled ? 1.0 : 0.38
                        colBackground: "transparent"
                        colBackgroundHover: MusicStyle.colSurfaceHighHover
                        colRipple: MusicStyle.colSurfaceHighActive
                        Accessible.name: Translation.tr("Zoom out")
                        onClicked: root.ed?.zoomBy(1.0 / 1.5, 0.5)
                        contentItem: Item {
                            anchors.fill: parent
                            MusicIcon {
                                anchors.centerIn: parent
                                symbol: "zoom_out"
                                size: 22
                                filled: MusicStyle.mixIconFilled
                                color: MusicStyle.colOnSurface
                            }
                        }
                        MusicToolTip { visible: zoomOutBtn.hovered; text: Translation.tr("Zoom out") }
                        MusicFocusRing { target: zoomOutBtn }
                    }

                    MusicText {
                        Layout.minimumWidth: 38
                        horizontalAlignment: Text.AlignHCenter
                        text: root.zoomLabel
                        font.pixelSize: 15
                        font.weight: 700
                        color: MusicStyle.colOnSurface
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.ed?.resetZoom()
                        }
                    }

                    RippleButton {
                        id: zoomInBtn
                        Layout.preferredWidth: 40
                        Layout.preferredHeight: 40
                        buttonRadius: 20
                        enabled: Number(root.ed?.zoom || 1) < 15.99
                        opacity: enabled ? 1.0 : 0.38
                        colBackground: "transparent"
                        colBackgroundHover: MusicStyle.colSurfaceHighHover
                        colRipple: MusicStyle.colSurfaceHighActive
                        Accessible.name: Translation.tr("Zoom in")
                        onClicked: root.ed?.zoomBy(1.5, 0.5)
                        contentItem: Item {
                            anchors.fill: parent
                            MusicIcon {
                                anchors.centerIn: parent
                                symbol: "zoom_in"
                                size: 22
                                filled: MusicStyle.mixIconFilled
                                color: MusicStyle.colOnSurface
                            }
                        }
                        MusicToolTip { visible: zoomInBtn.hovered; text: Translation.tr("Zoom in") }
                        MusicFocusRing { target: zoomInBtn }
                    }
                }
            }
        }
    }
}
