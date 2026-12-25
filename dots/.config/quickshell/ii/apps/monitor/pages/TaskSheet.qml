import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import qs.modules.common.widgets
import qs.services
import qs.monitor
import qs.monitor.components

/// New-task side sheet: command input, recent commands, run-as-administrator switch, run button.
SideSheet {
    id: root
    shape: MonitorStyle.shapes.burst
    icon: "terminal"
    title: Translation.tr("New task")
    subtitle: Translation.tr("Runs a command")

    property bool asAdmin: false
    readonly property var recentList: MonitorStore.settings.recent

    function run(): void {
        if (!cmdInput.text.trim().length)
            return;
        MonitorStore.runTask(cmdInput.text, root.asAdmin);
    }

    Component.onCompleted: cmdInput.forceActiveFocus()

    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: false
        Layout.topMargin: 26
        implicitHeight: fieldCol.implicitHeight + 28
        radius: 23
        color: MonitorStyle.hst

        ColumnLayout {
            id: fieldCol
            anchors.fill: parent
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            anchors.topMargin: 14
            anchors.bottomMargin: 14
            spacing: 4

            MText {
                Layout.fillWidth: true
                text: Translation.tr("Command")
                size: 13
                leading: 17
                axes: MonitorStyle.axesStrong
                color: MonitorStyle.sub
            }

            Item {
                Layout.fillWidth: true
                implicitHeight: 36

                MText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: cmdInput.text.length === 0
                    text: "btop"
                    size: 26
                    axes: MonitorStyle.axesValue
                    color: MonitorStyle.alpha(MonitorStyle.sub, 0.7)
                }

                TextInput {
                    id: cmdInput
                    anchors.fill: parent
                    verticalAlignment: TextInput.AlignVCenter
                    color: MonitorStyle.tx
                    selectionColor: MonitorStyle.p
                    selectedTextColor: MonitorStyle.onp
                    font.family: MonitorStyle.family
                    font.pixelSize: 26
                    font.variableAxes: MonitorStyle.axesValue
                    activeFocusOnTab: true
                    clip: true
                    onAccepted: root.run()
                }
                HoverHandler {
                    cursorShape: Qt.IBeamCursor
                }
            }
        }
    }

    MText {
        visible: root.recentList.length > 0
        Layout.topMargin: 22
        Layout.bottomMargin: 10
        Layout.leftMargin: 6
        text: Translation.tr("Recent commands")
        size: 14
        axes: MonitorStyle.axesStrong
        color: MonitorStyle.tx
    }

    Flow {
        visible: root.recentList.length > 0
        Layout.fillWidth: true
        spacing: 8

        Repeater {
            model: root.recentList.length
            DynCard {
                id: chip
                required property int index
                readonly property string cmd: root.recentList[index] ?? ""
                implicitWidth: chipText.implicitWidth + 32
                implicitHeight: 44
                radii: pressed ? 14 : 22
                base: "transparent"
                clickable: true
                label: chip.cmd
                onClicked: {
                    cmdInput.text = chip.cmd;
                    cmdInput.forceActiveFocus();
                }

                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: MonitorStyle.m3.m3outlineVariant
                        strokeWidth: 1.5
                        strokeStyle: ShapePath.DashLine
                        dashPattern: [3, 2.5]
                        PathSvg {
                            path: {
                                const w = chip.width, h = chip.height, r = Math.min(chip.topLeftRadius, h / 2);
                                const s = 0.75;
                                return `M${r},${s} H${w - r} A${r - s},${r - s} 0 0 1 ${w - s},${r} V${h - r} A${r - s},${r - s} 0 0 1 ${w - r},${h - s} H${r} A${r - s},${r - s} 0 0 1 ${s},${h - r} V${r} A${r - s},${r - s} 0 0 1 ${r},${s} Z`;
                            }
                        }
                    }
                }

                MText {
                    id: chipText
                    anchors.centerIn: parent
                    text: chip.cmd
                    size: 14
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.tx
                }
            }
        }
    }

    DynCard {
        id: adminRow
        Layout.fillWidth: true
        Layout.fillHeight: false
        Layout.topMargin: 26
        Layout.preferredHeight: 64
        radii: root.asAdmin ? 23 : 12
        base: root.asAdmin ? MonitorStyle.sc : MonitorStyle.hst
        clickable: true
        label: Translation.tr("As administrator")
        onClicked: root.asAdmin = !root.asAdmin

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            spacing: 14

            MText {
                Layout.fillWidth: true
                text: Translation.tr("As administrator")
                size: 16
                axes: MonitorStyle.axesStrong
                color: root.asAdmin ? MonitorStyle.onsc : MonitorStyle.tx
            }

            Rectangle {
                Layout.fillWidth: false
                Layout.preferredWidth: 52
                Layout.preferredHeight: 32
                radius: 16
                color: root.asAdmin ? MonitorStyle.onsc : MonitorStyle.l1

                Behavior on color { enabled: !MonitorStyle.still; ColorAnimation { duration: MonitorStyle.fast } }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: root.asAdmin ? 24 : 16
                    height: root.asAdmin ? 24 : 16
                    x: root.asAdmin ? 24 : 8
                    radius: width / 2
                    color: root.asAdmin ? MonitorStyle.sc : MonitorStyle.sub

                    Behavior on x { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
                    Behavior on width { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast } }
                    Behavior on height { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast } }
                    Behavior on color { enabled: !MonitorStyle.still; ColorAnimation { duration: MonitorStyle.fast } }
                }
            }
        }
    }

    footer: [
        DynCard {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: 52
            radii: pressed ? 14 : 26
            base: MonitorStyle.p
            clickable: true
            label: Translation.tr("Run")
            onClicked: root.run()

            RowLayout {
                anchors.centerIn: parent
                spacing: 8

                MaterialSymbol {
                    text: "play_arrow"
                    iconSize: 22
                    fill: 1
                    color: MonitorStyle.onp
                }
                MText {
                    text: Translation.tr("Run")
                    size: 15
                    axes: MonitorStyle.axesStrong
                    color: MonitorStyle.onp
                }
            }
        }
    ]
}
