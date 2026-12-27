// Right curve/effects panel: Edit target (A/B/Both), optional EQ band selector,
// Grid snap, Stroke mode + Range steppers, Generators (Gate/Wave/Up and down),
// Alternate A & B toggle, and Eraser button.
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

Rectangle {
    id: root

    property var ed: null

    radius: 28
    color: MusicStyle.colLayer1
    // Range and the switch take rows of their own when the four rows get too narrow.
    readonly property bool tight: width < 610
    implicitHeight: root.tight ? 24 + 36 * 4 + 40 * 2 + 7 * 5 : 194

    readonly property var targetItems: [
        { id: "A",    label: "A" },
        { id: "B",    label: "B" },
        { id: "both", label: Translation.tr("Both songs") }
    ]

    readonly property var eqBandItems: [
        { id: "high", label: Translation.tr("Treble band") },
        { id: "mid",  label: Translation.tr("Mid") },
        { id: "low",  label: Translation.tr("Bass band") }
    ]

    readonly property var snapItems: [
        { id: "1bar", label: Translation.tr("1 bar grid") },
        { id: "1/2",  label: "½" },
        { id: "1/4",  label: "¼" },
        { id: "1/8",  label: "⅛" },
        { id: "1/16", label: "1/16" },
        { id: "1/32", label: "1/32" },
        { id: "free", label: Translation.tr("Free") }
    ]

    readonly property var strokeItems: [
        { id: "smooth", label: Translation.tr("Smooth") },
        { id: "linear", label: Translation.tr("Straight curve") },
        { id: "step",   label: Translation.tr("Step") }
    ]

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        anchors.topMargin: 12
        anchors.bottomMargin: 12
        spacing: 7

        // Row 1: Edit target + EQ band (when tool === "eq")
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MusicText {
                Layout.preferredWidth: 48
                text: Translation.tr("Edit")
                font.pixelSize: 13
                font.weight: 600
                color: MusicStyle.colOnSurfaceVariant
            }

            MixSegment {
                controlHeight: 36
                innerRadius: 7
                idleColor: MusicStyle.colSecondaryContainer
                idleTextColor: MusicStyle.colOnSecondaryContainer
                idleHoverColor: MusicStyle.colSecondaryContainerHover
                idleActiveColor: MusicStyle.colSecondaryContainerActive
                selectedColor: MusicStyle.colPrimary
                selectedTextColor: MusicStyle.colOnPrimary
                fontSize: 14
                fontWeight: 650
                minItemWidth: 40
                items: root.targetItems
                selectedId: String(root.ed?.curveTarget || "both")
                onPicked: id => root.ed?.setCurveTarget(id)
            }

            Item { Layout.fillWidth: true }

            MixSegment {
                visible: root.ed?.tool === "eq"
                controlHeight: 36
                innerRadius: 7
                idleColor: MusicStyle.colSecondaryContainer
                idleTextColor: MusicStyle.colOnSecondaryContainer
                idleHoverColor: MusicStyle.colSecondaryContainerHover
                idleActiveColor: MusicStyle.colSecondaryContainerActive
                selectedColor: MusicStyle.colPrimary
                selectedTextColor: MusicStyle.colOnPrimary
                fontSize: 14
                fontWeight: 650
                minItemWidth: root.width < 470 ? 48 : 60
                sidePadding: root.width < 470 ? 7 : 11
                items: root.eqBandItems
                selectedId: String(root.ed?.eqBand || "low")
                onPicked: id => root.ed?.setEqBand(id)
            }
        }

        // Row 2: Grid snap
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MusicText {
                Layout.preferredWidth: 48
                text: Translation.tr("Grid")
                font.pixelSize: 13
                font.weight: 600
                color: MusicStyle.colOnSurfaceVariant
            }

            MixSegment {
                controlHeight: 36
                innerRadius: 7
                idleColor: MusicStyle.colSecondaryContainer
                idleTextColor: MusicStyle.colOnSecondaryContainer
                idleHoverColor: MusicStyle.colSecondaryContainerHover
                idleActiveColor: MusicStyle.colSecondaryContainerActive
                selectedColor: MusicStyle.colPrimary
                selectedTextColor: MusicStyle.colOnPrimary
                fontSize: 13
                fontWeight: 650
                minItemWidth: 40
                sidePadding: 9
                items: root.snapItems
                selectedId: String(root.ed?.snapId || "1/4")
                onPicked: id => root.ed?.setSnapId(id)
            }

            Item { Layout.fillWidth: true }
        }

        // Row 3: Stroke + Range
        GridLayout {
            Layout.fillWidth: true
            columns: 4
            columnSpacing: 8
            rowSpacing: 7

            MusicText {
                Layout.preferredWidth: 48
                text: Translation.tr("Stroke")
                font.pixelSize: 13
                font.weight: 600
                color: MusicStyle.colOnSurfaceVariant
            }

            MixSegment {
                controlHeight: 36
                innerRadius: 7
                idleColor: MusicStyle.colSecondaryContainer
                idleTextColor: MusicStyle.colOnSecondaryContainer
                idleHoverColor: MusicStyle.colSecondaryContainerHover
                idleActiveColor: MusicStyle.colSecondaryContainerActive
                selectedColor: MusicStyle.colPrimary
                selectedTextColor: MusicStyle.colOnPrimary
                fontSize: 13
                fontWeight: 650
                minItemWidth: 50
                sidePadding: 11
                items: root.strokeItems
                selectedId: String(root.ed?.segmentMode || "smooth")
                onPicked: id => root.ed?.setSegmentModeAll(id)
            }

            Item { Layout.fillWidth: true }

            RowLayout {
                Layout.row: root.tight ? 1 : 0
                Layout.column: root.tight ? 0 : 3
                Layout.columnSpan: root.tight ? 4 : 1
                spacing: 8

                MusicText {
                    Layout.preferredWidth: root.tight ? 48 : -1
                    text: Translation.tr("Range")
                    font.pixelSize: 13
                    font.weight: 600
                    color: MusicStyle.colOnSurfaceVariant
                }

                RippleButton {
                    id: allBtn
                    Layout.preferredHeight: 36
                    implicitWidth: allLbl.implicitWidth + 28
                    buttonRadius: 18
                    colBackground: root.ed?.isFullRange ? MusicStyle.colPrimary : MusicStyle.colSecondaryContainer
                    colBackgroundHover: root.ed?.isFullRange ? MusicStyle.colPrimaryHover : MusicStyle.colSecondaryContainerHover
                    colRipple: root.ed?.isFullRange ? MusicStyle.colPrimaryActive : MusicStyle.colSecondaryContainerActive
                    activeFocusOnTab: true
                    Accessible.name: Translation.tr("All bars")
                    onClicked: root.ed?.resetRange()
                    contentItem: Item {
                        MusicText {
                            id: allLbl
                            anchors.centerIn: parent
                            text: Translation.tr("All bands")
                            font.pixelSize: 14
                            font.weight: 650
                            color: root.ed?.isFullRange ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
                        }
                    }
                    MusicFocusRing { target: allBtn }
                }

                MixStepper {
                    bare: true
                    controlHeight: 36
                    buttonWidth: 32
                    minValueWidth: 28
                    fontSize: 15
                    valueText: String(root.ed?.rangeStartBar ?? 1)
                    canDecrement: (root.ed?.rangeStartBar ?? 1) > 1
                    canIncrement: (root.ed?.rangeStartBar ?? 1) < (root.ed?.rangeEndBar ?? 8)
                    decrementLabel: Translation.tr("Previous start bar")
                    incrementLabel: Translation.tr("Next start bar")
                    onDecremented: root.ed?.setRange(root.ed.rangeStartBar - 1, root.ed.rangeEndBar)
                    onIncremented: root.ed?.setRange(root.ed.rangeStartBar + 1, root.ed.rangeEndBar)
                }

                MixStepper {
                    bare: true
                    controlHeight: 36
                    buttonWidth: 32
                    minValueWidth: 28
                    fontSize: 15
                    valueText: String(root.ed?.rangeEndBar ?? 8)
                    canDecrement: (root.ed?.rangeEndBar ?? 8) > (root.ed?.rangeStartBar ?? 1)
                    canIncrement: (root.ed?.rangeEndBar ?? 8) < Math.max(1, root.ed?.bars ?? 8)
                    decrementLabel: Translation.tr("Previous end bar")
                    incrementLabel: Translation.tr("Next end bar")
                    onDecremented: root.ed?.setRange(root.ed.rangeStartBar, root.ed.rangeEndBar - 1)
                    onIncremented: root.ed?.setRange(root.ed.rangeStartBar, root.ed.rangeEndBar + 1)
                }
            }
        }

        // Row 4: Generators + Alternate switch + Eraser
        GridLayout {
            Layout.fillWidth: true
            columns: 3
            columnSpacing: 8
            rowSpacing: 7

            RowLayout {
                spacing: MusicStyle.mixGroupGap

                Repeater {
                    model: [
                        { id: "gate", label: Translation.tr("Gate"),        icon: "density_medium" },
                        { id: "wave", label: Translation.tr("Wave"),        icon: "airwave" },
                        { id: "pump", label: Translation.tr("Up and down"), icon: "compress" }
                    ]
                    delegate: RippleButton {
                        id: genBtn
                        required property var modelData
                        required property int index
                        Layout.preferredHeight: 40
                        implicitWidth: genRow.implicitWidth + 28
                        topLeftRadius: index === 0 ? 20 : 8
                        bottomLeftRadius: index === 0 ? 20 : 8
                        topRightRadius: index === 2 ? 20 : 8
                        bottomRightRadius: index === 2 ? 20 : 8
                        colBackground: MusicStyle.colTertiaryContainer
                        colBackgroundHover: MusicStyle.colTertiaryContainerHover
                        colRipple: MusicStyle.colTertiaryContainerActive
                        activeFocusOnTab: true
                        Accessible.name: String(modelData.label)
                        onClicked: root.ed?.applyGenerator(String(modelData.id))
                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                id: genRow
                                anchors.centerIn: parent
                                spacing: 8
                                MusicIcon {
                                    symbol: String(genBtn.modelData.icon)
                                    size: 20
                                    filled: MusicStyle.mixIconFilled
                                    color: MusicStyle.colOnTertiaryContainer
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                MusicText {
                                    text: String(genBtn.modelData.label)
                                    font.pixelSize: 14
                                    font.weight: 650
                                    color: MusicStyle.colOnTertiaryContainer
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }
                        MusicFocusRing { target: genBtn }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            RowLayout {
                Layout.row: root.tight ? 1 : 0
                Layout.column: root.tight ? 0 : 2
                Layout.columnSpan: root.tight ? 3 : 1
                spacing: 8

                RowLayout {
                    spacing: 8
                    MusicText {
                        text: Translation.tr("Alternate A and B")
                        font.pixelSize: 13
                        font.weight: 600
                        color: MusicStyle.colOnSurface
                    }
                    MixSwitch {
                        checked: Boolean(root.ed?.alternatePhase)
                        accessibleLabel: Translation.tr("Alternate A and B")
                        onToggled: c => root.ed?.setAlternatePhase(c)
                    }
                }

                RippleButton {
                    id: eraseBtn
                    Layout.preferredWidth: 40
                    Layout.preferredHeight: 40
                    buttonRadius: 20
                    colBackground: MusicStyle.colSecondaryContainer
                    colBackgroundHover: MusicStyle.colSecondaryContainerHover
                    colRipple: MusicStyle.colSecondaryContainerActive
                    activeFocusOnTab: true
                    Accessible.name: Translation.tr("Clear curve")
                    onClicked: root.ed?.clearActiveCurve()
                    contentItem: Item {
                        anchors.fill: parent
                        MusicIcon {
                            anchors.centerIn: parent
                            symbol: "ink_eraser"
                            size: 20
                            filled: MusicStyle.mixIconFilled
                            color: MusicStyle.colOnSecondaryContainer
                        }
                    }
                    MusicToolTip { visible: eraseBtn.hovered; text: Translation.tr("Clear curve") }
                    MusicFocusRing { target: eraseBtn }
                }
            }
        }
    }
}
