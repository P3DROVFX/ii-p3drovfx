pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root
    readonly property var settings: Config.options.appearance
    readonly property var presets: [
        { label: Translation.tr("Seamless"), inner: 0, outer: 0, gap: 1 },
        { label: Translation.tr("Compact"), inner: 2, outer: 2, gap: 3 },
        { label: Translation.tr("Balanced"), inner: 4, outer: 5, gap: 6 },
        { label: Translation.tr("Spacious"), inner: 10, outer: 12, gap: 10 }
    ]
    property int trying: -1
    readonly property var preview: presets[trying] ?? null
    readonly property string highlight: inside.engaged ? "gapsIn" : outside.engaged ? "gapsOut"
        : borderControl.engaged || colourHover.hovered ? "border" : ""
    readonly property bool narrow: width < 630

    Layout.fillWidth: true
    implicitHeight: body.implicitHeight + 40
    radius: Appearance.rounding.verylarge
    color: Appearance.colors.colLayer1

    ColumnLayout {
        id: body
        anchors { left: parent.left; top: parent.top; right: parent.right; margins: 20 }
        spacing: 16

        RowLayout {
            spacing: 12
            MaterialShapeWrappedMaterialSymbol {
                text: "select_window"
                iconSize: 24
                padding: 12
                shape: root.preview ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.Cookie9Sided
                color: Appearance.colors.colPrimaryContainer
                colSymbol: Appearance.colors.colOnPrimaryContainer
            }
            ColumnLayout {
                spacing: 0
                StyledText {
                    text: Translation.tr("Window frame")
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                    font.pixelSize: Appearance.font.pixelSize.huge
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    text: Translation.tr("%1 px between windows · %2 px around the screen")
                        .arg(root.preview?.inner ?? root.settings.gapsIn).arg(root.preview?.outer ?? root.settings.gapsOut)
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
        }

        Row {
            id: samples
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: root.presets
                delegate: RippleButton {
                    id: sample
                    required property int index
                    required property var modelData
                    readonly property bool chosen: root.settings.gapsIn === modelData.inner && root.settings.gapsOut === modelData.outer
                    width: Math.max(0, Math.floor((samples.width - 3 * samples.spacing) / 4))
                    height: 98
                    padding: 6
                    buttonRadius: chosen ? Appearance.rounding.large : Appearance.rounding.small
                    colBackground: chosen ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2
                    colBackgroundHover: chosen ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer2Hover
                    colBackgroundActive: chosen ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer2Active
                    Accessible.name: modelData.label
                    onHoveredChanged: {
                        if (hovered)
                            root.trying = index;
                        else if (root.trying === index)
                            root.trying = -1;
                    }
                    onClicked: {
                        root.settings.gapsIn = modelData.inner;
                        root.settings.gapsOut = modelData.outer;
                    }

                    contentItem: Item {
                        Rectangle {
                            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 4 }
                            width: Math.max(0, Math.min(parent.width - 6, 100))
                            height: 54
                            radius: Appearance.rounding.small
                            color: Appearance.colors.colLayer0
                            Row {
                                anchors.fill: parent
                                anchors.margins: sample.modelData.gap
                                spacing: sample.modelData.gap
                                Repeater {
                                    model: 2
                                    Rectangle {
                                        required property int index
                                        width: Math.max(0, (parent.width - parent.spacing) / 2)
                                        height: parent.height
                                        radius: Appearance.rounding.verysmall
                                        color: sample.chosen ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                                        opacity: index === 0 ? 0.9 : 0.45
                                    }
                                }
                            }
                        }
                        StyledText {
                            anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 3 }
                            text: sample.modelData.label
                            color: sample.chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: root.narrow ? 1 : root.settings.bordersManaged ? 3 : 2
            uniformCellWidths: true
            rowSpacing: 8
            columnSpacing: 10

            Dimension {
                id: inside
                label: Translation.tr("Gaps between windows")
                value: root.settings.gapsIn
                onEdited: n => root.settings.gapsIn = n
            }
            Dimension {
                id: outside
                label: Translation.tr("Gaps around the screen")
                value: root.settings.gapsOut
                onEdited: n => root.settings.gapsOut = n
            }
            Dimension {
                id: borderControl
                visible: root.settings.bordersManaged
                label: Translation.tr("Border width")
                maximum: 20
                value: root.settings.borderless ? 0 : root.settings.borderWidth
                onEdited: n => {
                    if (n > 0)
                        root.settings.borderWidth = n;
                    root.settings.borderless = n === 0;
                }
            }
        }

        ColumnLayout {
            visible: root.settings.bordersManaged && !root.settings.borderless
            Layout.fillWidth: true
            spacing: 8
            HoverHandler { id: colourHover }
            StyledText {
                text: Translation.tr("Active border colour")
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.small
            }
            ConfigSelectionArray {
                currentValue: root.settings.borderColorType
                onSelected: newValue => root.settings.borderColorType = newValue
                options: [
                    { displayName: Translation.tr("Primary"), shape: "Circle", color: Appearance.colors.colPrimary, value: "primary" },
                    { displayName: Translation.tr("Secondary"), shape: "Circle", color: Appearance.colors.colSecondary, value: "secondary" },
                    { displayName: Translation.tr("Tertiary"), shape: "Circle", color: Appearance.colors.colTertiary, value: "tertiary" },
                    { displayName: Translation.tr("Primary Container"), shape: "Circle", color: Appearance.colors.colPrimaryContainer, value: "primaryContainer" },
                    { displayName: Translation.tr("Surface"), shape: "Circle", color: Appearance.colors.colOutlineVariant, value: "surface" }
                ]
            }
        }

        ConfigSwitch {
            Layout.fillWidth: true
            buttonIcon: "border_outer"
            text: Translation.tr("Let the shell control borders")
            checked: root.settings.bordersManaged
            onCheckedChanged: root.settings.bordersManaged = checked
            StyledToolTip {
                text: Translation.tr("Turn off to use the border width and colours written in ~/.config/hypr/custom/general.lua.")
            }
        }
    }

    component Dimension: GridLayout {
        id: dimension
        required property string label
        required property int value
        property int maximum: 60
        readonly property bool engaged: pointer.hovered || spin.activeFocus
        signal edited(int n)

        Layout.fillWidth: true
        columns: root.narrow ? 2 : 1
        HoverHandler { id: pointer }
        StyledText {
            Layout.fillWidth: true
            text: dimension.label
            StyledToolTip { text: dimension.label; extraVisibleCondition: pointer.hovered && parent.truncated }
            horizontalAlignment: root.narrow ? Text.AlignLeft : Text.AlignHCenter
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.DemiBold
            color: Appearance.colors.colOnLayer1
            elide: Text.ElideRight
        }
        StyledSpinBox {
            id: spin
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: 156
            Accessible.name: dimension.label
            from: 0
            to: dimension.maximum
            value: dimension.value
            onValueChanged: {
                if (Config.ready && value !== dimension.value && (activeFocus || up.pressed || down.pressed))
                    dimension.edited(value);
            }
        }
    }
}
