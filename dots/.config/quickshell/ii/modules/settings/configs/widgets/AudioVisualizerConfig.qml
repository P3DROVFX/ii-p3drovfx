pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.registry
import "../../../ii/bar/groups"
import "../../../ii/bar/widgets/audioVisualizer"

ContentPage {
    id: root

    signal goBack()
    horizontalBleed: 8
    readonly property var options: Config.options.bar.audioVisualizer

    readonly property bool neural: Config.options.bar.styles.audioVisualizer === "neural"

    component Preview: Loader {
        id: previewSlot
        property bool vertical: false
        sourceComponent: root.neural ? neuralPreview : defaultPreview

        Component {
            id: neuralPreview
            NeuralAudioVisualizer {
                vertical: previewSlot.vertical
                preview: true
            }
        }

        Component {
            id: defaultPreview
            BarGroup {
                id: group
                vertical: previewSlot.vertical
                readonly property BarGroupTheme theme: BarGroupTheme {
                    widgetId: "audio_visualizer"
                    barSection: 0
                    list: []
                    originalIndex: 0
                    isExpressive: false
                    highlighted: false
                    activated: false
                    activeTheme: BarWidgetRegistry.activeTheme
                }
                readonly property real inset: BarWidgetRegistry.widgetInset
                    + (theme.barGroupStyle === 2 ? 0 : Math.max(0, Config.options.bar.widgetSpacing - 2) / 2)
                leftPadding: vertical ? 0 : inset
                rightPadding: leftPadding
                topPadding: vertical ? inset : 0
                bottomPadding: topPadding
                startRadius: theme.startRadius
                endRadius: theme.endRadius
                colBackground: theme.resolvedBackground

                AudioVisualizer {
                    Layout.alignment: Qt.AlignCenter
                    vertical: group.vertical
                    preview: true
                }
            }
        }
    }

    WidgetPageHeader {
        title: Translation.tr("Audio visualizer")
        onBack: root.goBack()
    }

    GridLayout {
        id: layout
        Layout.fillWidth: true
        readonly property bool wide: root.width >= 760
        columns: wide ? 2 : 1
        columnSpacing: 16
        rowSpacing: 12

        // Show both real orientations at bar scale. Keep the stage the same
        // height while adjusting the length, so the slider never moves away.
        Item {
            id: hero
            Layout.fillWidth: true
            implicitHeight: 280
            Layout.fillHeight: layout.wide
            Layout.preferredWidth: 400
            Loader {
                anchors.fill: parent
                active: root.neural
                sourceComponent: NeuralCard {
                    colSurface: Appearance.colors.colLayer1Base
                    sideFade: root.horizontalBleed
                }
            }
            Rectangle {
                anchors.fill: parent
                visible: !root.neural
                radius: Appearance.rounding.verylarge
                color: Appearance.colors.colLayer2
            }

            RowLayout {
                anchors.centerIn: parent
                spacing: 32

                ColumnLayout {
                    spacing: 24
                    Layout.preferredWidth: Math.min(300, hero.width - upright.width - 80)

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.neural ? Translation.tr("Neural") : Translation.tr("Default")
                        font.family: Appearance.font.family.title
                        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 820, wdth: 108 })
                        font.pixelSize: Appearance.font.pixelSize.huge
                    }

                    Preview { Layout.alignment: Qt.AlignHCenter }

                    NeuralPill {
                        Layout.alignment: Qt.AlignHCenter
                        accented: CavaService.active
                        icon: accented ? "graphic_eq" : "preview"
                        label: accented ? Translation.tr("Live preview") : Translation.tr("Sample spectrum")
                    }
                }

                Preview {
                    id: upright
                    vertical: true
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 400
            spacing: 12

            ConfigSelectionArray {
                Layout.alignment: Qt.AlignHCenter
                Layout.fillWidth: false
                currentValue: Config.options.bar.styles.audioVisualizer
                options: BarComponentRegistry.getComponent("audio_visualizer").styleOptions
                onSelected: value => Config.options.bar.styles.audioVisualizer = String(value)
            }

            ColumnLayout {
                visible: root.neural
                Layout.alignment: Qt.AlignHCenter
                spacing: 6

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Translation.tr("Neural variant")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }

                ConfigSelectionArray {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: false
                    currentValue: root.options.neuralVariant
                    options: [
                        { displayName: Translation.tr("Bars"), icon: "graphic_eq", value: "bars" },
                        { displayName: Translation.tr("Wave"), icon: "vital_signs", value: "wave" },
                        { displayName: Translation.tr("Dots"), icon: "grain", value: "dots" }
                    ]
                    onSelected: value => root.options.neuralVariant = String(value)
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                ConfigSlider {
                    buttonIcon: "straighten"
                    text: Translation.tr("Length")
                    from: 88
                    to: 240
                    stepSize: 4
                    value: root.options.lengthPx
                    badgeText: Math.round(value) + " px"
                    tooltipContent: badgeText
                    onMoved: root.options.lengthPx = Math.round(value)
                }

                ConfigSlider {
                    buttonIcon: "equalizer"
                    text: Translation.tr("Sensitivity")
                    from: 25
                    to: 200
                    stepSize: 5
                    value: root.options.sensitivity
                    badgeText: Math.round(value) + "%"
                    tooltipContent: badgeText
                    onMoved: root.options.sensitivity = Math.round(value)
                }

                ConfigSwitch {
                    buttonIcon: "visibility_off"
                    text: Translation.tr("Hide when idle")
                    checked: root.options.hideWhenIdle
                    onCheckedChanged: root.options.hideWhenIdle = checked
                }
            }
        }
    }
}
