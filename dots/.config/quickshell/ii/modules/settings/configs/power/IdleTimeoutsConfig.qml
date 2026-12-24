pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.colors

ContentPage {
    id: root

    property bool showBackButton: false
    signal goBack()

    readonly property bool dirty: IdleTimeouts.ready
        && (lock.seconds !== IdleTimeouts.current.lock || sleep.seconds !== IdleTimeouts.current.suspend)

    Component.onCompleted: IdleTimeouts.run()

    ConfigSubPageHeader {
        visible: root.showBackButton
        title: Translation.tr("Lock & suspend")
        onBack: root.goBack()
    }

    GridLayout {
        Layout.fillWidth: true
        visible: IdleTimeouts.ready
        enabled: !IdleTimeouts.busy
        columns: width >= 740 ? 2 : 1
        columnSpacing: 12
        rowSpacing: 12
        uniformCellWidths: true

        TimerPane {
            id: lock
            title: Translation.tr("Lock screen")
            symbol: "lock"
            presets: [1, 5, 10, 15]
            initial: IdleTimeouts.current?.lock ?? 600
            range: 60
        }

        TimerPane {
            id: sleep
            title: Translation.tr("Suspend")
            symbol: "bedtime"
            presets: [15, 30, 60, 150]
            initial: IdleTimeouts.current?.suspend ?? 9000
            range: 240
        }
    }

    StyledText {
        Layout.fillWidth: true
        visible: IdleTimeouts.ready
        wrapMode: Text.Wrap
        color: Appearance.colors.colSubtext
        text: Translation.tr("Both timers start at your last input. Turning off idle lock leaves the lock before sleep unchanged.")
    }

    StyledText {
        Layout.fillWidth: true
        visible: sleep.seconds > 0 && lock.seconds >= sleep.seconds
        wrapMode: Text.Wrap
        color: Appearance.colors.colPrimary
        text: Translation.tr("Suspension is set to happen at or before the idle lock.")
    }

    StyledText {
        Layout.fillWidth: true
        visible: Idle.inhibit
        wrapMode: Text.Wrap
        color: Appearance.colors.colPrimary
        text: Translation.tr("Keep awake is on. Idle timers are paused.")
    }

    StyledText {
        Layout.fillWidth: true
        visible: text !== ""
        wrapMode: Text.Wrap
        color: Appearance.colors.colOnLayer0
        text: IdleTimeouts.busy ? Translation.tr("Loading…") : IdleTimeouts.message
    }

    RowLayout {
        Layout.fillWidth: true
        enabled: !IdleTimeouts.busy
        spacing: 8

        RippleButtonWithIcon {
            materialIcon: "refresh"
            mainText: Translation.tr("Reload")
            buttonRadius: Appearance.rounding.full
            onClicked: {
                lock.seconds = lock.initial;
                sleep.seconds = sleep.initial;
                IdleTimeouts.run();
            }
        }

        Item { Layout.fillWidth: true }

        RippleButtonWithIcon {
            materialIcon: "check"
            mainText: Translation.tr("Apply")
            buttonRadius: Appearance.rounding.full
            enabled: root.dirty
            opacity: enabled ? 1 : 0.45
            colBackground: Appearance.colors.colPrimary
            colBackgroundHover: Appearance.colors.colPrimaryHover
            colBackgroundActive: Appearance.colors.colPrimaryActive
            colText: Appearance.colors.colOnPrimary
            onClicked: IdleTimeouts.run({revision: IdleTimeouts.current.revision, lock: lock.seconds, suspend: sleep.seconds})
        }
    }

    component TimerPane: Rectangle {
        id: pane

        required property string title
        required property string symbol
        required property var presets
        required property int initial
        required property int range
        property int seconds: initial
        readonly property bool active: seconds > 0
        readonly property int minutes: Math.max(1, Math.round(Math.abs(seconds) / 60))
        onInitialChanged: seconds = initial

        Layout.fillWidth: true
        Layout.fillHeight: true
        implicitHeight: body.implicitHeight + 40
        radius: Appearance.rounding.verylarge
        color: Appearance.colors.colLayer1

        ColumnLayout {
            id: body
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: 20
            }
            spacing: 16

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                MaterialShapeWrappedMaterialSymbol {
                    text: pane.symbol
                    iconSize: 24
                    padding: 12
                    shape: !pane.active ? MaterialShape.Shape.Circle
                        : pane.symbol === "lock" ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Flower
                    color: pane.active ? Appearance.colors.colPrimaryContainer : Appearance.colors.colSecondaryContainer
                    colSymbol: pane.active ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSecondaryContainer
                }
                StyledText {
                    Layout.fillWidth: true
                    text: pane.title
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                    font.pixelSize: Appearance.font.pixelSize.huge
                    color: Appearance.colors.colOnLayer1
                    elide: Text.ElideRight
                }
                StyledSwitch {
                    Accessible.name: pane.title
                    checked: pane.active
                    onToggled: pane.seconds = -pane.seconds
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: IdleTimeouts.duration(pane.seconds)
                color: pane.active ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                font.family: Appearance.font.family.numbers
                font.variableAxes: Appearance.font.variableAxes.numbers
                font.pixelSize: Math.min(72, body.width / 7)
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Appearance.font.pixelSize.huge
            }

            StyledSlider {
                Layout.fillWidth: true
                Accessible.name: pane.title
                configuration: StyledSlider.Configuration.M
                enabled: pane.active
                opacity: enabled ? 1 : 0.4
                from: 1
                to: Math.max(pane.range, pane.minutes)
                stepSize: 1
                value: pane.minutes
                tooltipContent: Idle.formatMinutes(Math.round(value))
                onMoved: pane.seconds = Math.round(value) * 60
            }

            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: pane.presets
                    delegate: ColorsChip {
                        required property int modelData
                        label: Idle.formatMinutes(modelData)
                        chosen: pane.seconds === modelData * 60
                        onClicked: pane.seconds = modelData * 60
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Minutes")
                    color: Appearance.colors.colSubtext
                }
                StyledSpinBox {
                    id: spin
                    Layout.preferredWidth: 160
                    Accessible.name: pane.title + " " + Translation.tr("Minutes")
                    enabled: pane.active
                    from: 1
                    to: 71582
                    // StyledSpinBox writes value directly while typing, replacing a value binding.
                    Component.onCompleted: value = pane.minutes
                    Connections {
                        target: pane
                        function onMinutesChanged() {
                            spin.value = pane.minutes;
                        }
                    }
                    onValueChanged: {
                        if (value !== pane.minutes && (activeFocus || up.pressed || down.pressed))
                            pane.seconds = value * 60;
                    }
                    onValueModified: pane.seconds = value * 60
                }
            }
        }
    }
}
