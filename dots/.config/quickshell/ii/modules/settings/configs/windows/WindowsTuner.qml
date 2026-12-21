pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

// One track for the selected quantity. Work in integer ticks, including for
// parameters stored as thousandths, so the +/- buttons always move exactly one step.
Rectangle {
    id: root

    required property var target
    required property var fields
    property int selectedIndex: 0
    readonly property var field: fields[selectedIndex] ?? fields[0] ?? { key: "", label: "", max: 1 }
    readonly property int ticks: read(field)

    function read(f): int {
        return f.key ? Math.round(target[f.key] * (f.factor ?? 1)) : 0;
    }

    function format(f, n): string {
        if (n === 0 && f.zero)
            return f.zero;
        return (n / (f.divisor ?? 1)).toFixed(f.decimals ?? 0) + (f.unit ?? "");
    }

    function write(n): void {
        if (!field.key)
            return;
        const next = Math.max(field.min ?? 0, Math.min(field.max, Math.round(n)));
        target[field.key] = next / (field.factor ?? 1);
    }

    Layout.fillWidth: true
    implicitHeight: body.implicitHeight + 36
    radius: Appearance.rounding.verylarge
    color: Appearance.colors.colLayer1
    opacity: enabled ? 1 : 0.5

    ColumnLayout {
        id: body
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
        spacing: 12

        Grid {
            id: choices
            Layout.fillWidth: true
            spacing: 4
            readonly property int fits: Math.max(1, Math.floor((width + spacing) / 150))
            columns: root.fields.length ? Math.ceil(root.fields.length / Math.ceil(root.fields.length / fits)) : 1
            readonly property int cellWidth: Math.floor((width + spacing) / columns) - spacing

            Repeater {
                model: root.fields
                delegate: RippleButton {
                    id: option
                    required property var modelData
                    required property int index
                    readonly property bool chosen: root.field.key === modelData.key
                    readonly property color ink: chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                    width: Math.max(0, choices.cellWidth)
                    height: 82
                    padding: 6
                    buttonRadius: chosen ? Appearance.rounding.large : Appearance.rounding.small
                    colBackground: chosen ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2
                    colBackgroundHover: chosen ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer2Hover
                    colBackgroundActive: chosen ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer2Active
                    Accessible.name: modelData.label + " " + digits.text
                    onClicked: root.selectedIndex = index

                    contentItem: ColumnLayout {
                        spacing: 0
                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: option.modelData.label
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: option.ink
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            StyledToolTip { extraVisibleCondition: option.hovered && parent.truncated; text: option.modelData.label }
                        }
                        StyledText {
                            id: digits
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: root.format(option.modelData, root.read(option.modelData))
                            font.pixelSize: Appearance.font.pixelSize.huge + 4
                            font.variableAxes: ({ wght: option.chosen ? 760 : 560, wdth: 65, ROND: 100 })
                            color: option.ink
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Nudge { delta: -1 }
            StyledSlider {
                id: track
                Layout.fillWidth: true
                configuration: StyledSlider.Configuration.M
                from: root.field.min ?? 0
                to: root.field.max
                // Re-evaluate after the range changes, even if Qt clamped the old value.
                value: Math.max(from, Math.min(to, root.ticks))
                stepSize: 1
                snapMode: Slider.SnapAlways
                stopIndicatorValues: []
                tooltipContent: root.format(root.field, value)
                Accessible.name: root.field.label
                onMoved: root.write(value)
            }
            Nudge { delta: 1 }
        }

        StyledText {
            Layout.fillWidth: true
            visible: text.length > 0
            text: root.field.hint ?? ""
            color: Appearance.colors.colSubtext
            wrapMode: Text.WordWrap
            font.pixelSize: Appearance.font.pixelSize.smaller
        }
    }

    component Nudge: RippleButton {
        required property int delta
        implicitWidth: 40
        implicitHeight: 40
        buttonRadius: Appearance.rounding.full
        enabled: delta < 0 ? root.ticks > track.from : root.ticks < track.to
        opacity: enabled ? 1 : 0.4
        Accessible.name: root.field.label + (delta < 0 ? " −" : " +")
        colBackground: Appearance.colors.colSecondaryContainer
        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
        colBackgroundActive: Appearance.colors.colSecondaryContainerActive
        onClicked: root.write(root.ticks + delta)
        MaterialSymbol {
            anchors.centerIn: parent
            text: parent.delta < 0 ? "remove" : "add"
            iconSize: 20
            color: Appearance.colors.colOnSecondaryContainer
        }
    }
}
