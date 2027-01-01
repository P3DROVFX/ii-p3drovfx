pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// Rows of ToolsOptions as controls, in the look every app's settings share (AppSettingRow).
ColumnLayout {
    id: root
    property var rows: []
    property color surface: MonitorStyle.l1
    spacing: 5

    // Each kind is a direct child of this column: that is how the rows know which one is first and
    // last, and why there is no Repeater of Loaders here.
    readonly property var kinds: ({ toggle: toggle, slider: slider, stepper: stepper, field: field, code: field, choice: choice, choices: choice, button: button, info: info })
    property var _made: []
    function build(): void {
        for (const row of root._made)
            row.destroy();
        root._made = root.rows.map(spec => root.kinds[spec.type].createObject(root, { spec: spec }));
    }
    onRowsChanged: root.build()
    Component.onCompleted: if (root._made.length === 0) root.build()

    function say(value: var): string {
        return typeof value === "function" ? value() : value ?? "";
    }
    function valueOf(spec: var): var {
        return spec.read ? spec.read() : ToolsOptions.read(spec);
    }

    Component {
        id: toggle
        AppToggleRow {
            id: row
            required property var spec
            readonly property var value: root.valueOf(spec)
            Layout.minimumHeight: 64
            colSurface: root.surface
            title: spec.title
            description: root.say(spec.description)
            help: spec.help ?? ""
            visible: spec.when?.() ?? true
            checked: spec.on !== undefined ? value === spec.on : value === true
            onToggled: on => ToolsOptions.write(spec, spec.on !== undefined ? (on ? spec.on : spec.off) : on)
            RoundButton {
                visible: row.spec.extra !== undefined
                size: 36
                icon: row.spec.extra?.icon ?? ""
                text: row.spec.extra?.label ?? ""
                onClicked: row.spec.extra.run()
            }
        }
    }
    Component {
        id: slider
        AppSettingRow {
            id: row
            required property var spec
            readonly property real value: Number(root.valueOf(spec) ?? spec.from)
            Layout.minimumHeight: 64
            colSurface: root.surface
            title: spec.title
            description: root.say(spec.description)
            visible: spec.when?.() ?? true
            MText {
                text: row.spec.show(bar.value)
                axes: MonitorStyle.axesStrong
                size: 14
                tabular: false
            }
            below: StyledSlider {
                id: bar
                Layout.fillWidth: true
                from: row.spec.from
                to: row.spec.to
                stepSize: row.spec.step
                snapMode: StyledSlider.SnapAlways
                value: row.value
                usePercentTooltip: false
                stopIndicatorValues: []
                onPressedChanged: if (!pressed) ToolsOptions.write(row.spec, Math.round(value))
            }
        }
    }
    Component {
        id: stepper
        AppStepperRow {
            required property var spec
            Layout.minimumHeight: 64
            colSurface: root.surface
            title: spec.title
            description: root.say(spec.description)
            help: spec.help ?? ""
            visible: spec.when?.() ?? true
            from: spec.from
            to: spec.to
            stepSize: spec.step
            value: Number(root.valueOf(spec) ?? spec.from)
            onMoved: value => ToolsOptions.write(spec, value)
        }
    }
    Component {
        id: field
        AppFieldRow {
            id: row
            required property var spec
            readonly property bool keeps: spec.type === "field"
            Layout.minimumHeight: 64
            colSurface: root.surface
            title: spec.title
            description: root.say(spec.description)
            help: spec.help ?? ""
            visible: spec.when?.() ?? true
            placeholder: spec.placeholder ?? ""
            value: keeps ? String(root.valueOf(spec) ?? "") : ""
            onEdited: if (keeps) typing.restart()
            onAccepted: {
                if (keeps) {
                    typing.stop();
                    save();
                } else if (row.field.text.trim() !== "") {
                    row.spec.run(row.field.text);
                }
            }
            function save(): void {
                ToolsOptions.write(row.spec, row.field.text.trim());
            }
            Timer { id: typing; interval: 700; onTriggered: row.save() }
        }
    }
    Component {
        id: choice
        AppChoiceRow {
            id: row
            required property var spec
            readonly property bool many: spec.type === "choices"
            readonly property var value: root.valueOf(spec)
            Layout.minimumHeight: 64
            colSurface: root.surface
            title: spec.title
            description: root.say(spec.description)
            help: spec.help ?? ""
            visible: spec.when?.() ?? true
            options: spec.options
            currentValue: value
            currentValues: many ? Array.from(value ?? []) : []
            onSelected: picked => {
                if (!many)
                    ToolsOptions.write(spec, picked);
                else
                    ToolsOptions.write(spec, currentValues.includes(picked) ? currentValues.filter(v => v !== picked) : [...currentValues, picked]);
            }
        }
    }
    Component {
        id: button
        AppSettingRow {
            id: row
            required property var spec
            property bool sure: false
            Layout.minimumHeight: 64
            colSurface: root.surface
            title: spec.title
            description: root.say(spec.description)
            help: spec.help ?? ""
            visible: spec.when?.() ?? true
            AppRowButton {
                symbol: row.spec.icon
                label: row.sure ? Translation.tr("%1?").arg(root.say(row.spec.button)) : root.say(row.spec.button)
                danger: row.spec.confirm === true
                filled: row.sure
                enabled: !(row.spec.disabled?.() ?? false)
                onClicked: {
                    if (row.spec.confirm && !row.sure) {
                        row.sure = true;
                        calm.restart();
                        return;
                    }
                    row.sure = false;
                    row.spec.run();
                }
                Timer { id: calm; interval: 4000; onTriggered: row.sure = false }
            }
        }
    }
    Component {
        id: info
        AppSettingRow {
            id: row
            required property var spec
            Layout.minimumHeight: 60
            colSurface: root.surface
            title: spec.title
            visible: spec.when?.() ?? true
            MText {
                Layout.maximumWidth: row.width * 0.6
                horizontalAlignment: Text.AlignRight
                text: root.say(row.spec.value)
                size: 14
                leading: 20
                wrapMode: Text.Wrap
                tabular: false
                axes: MonitorStyle.axesStrong
            }
        }
    }
}
