import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * The page's main pane: the master switch with the live state in the header and, while
 * sounds are on, the volume on its own inner slab. Events and the theme have panes of
 * their own below, shown only while this switch is on.
 */
Rectangle {
    id: root

    readonly property var conf: Config.options.sounds
    readonly property bool soundsOn: root.conf.enable
    readonly property var currentTheme: SoundService.themes.find(theme => theme.id === root.conf.theme)
    readonly property string themeName: root.currentTheme?.name || root.conf.theme
    readonly property var eventKeys: ["notifications", "volumeChange", "battery", "screenshot", "devices", "lock", "session", "timer", "pomodoro"]
    readonly property int eventsOn: root.eventKeys.filter(key => root.conf[key]).length

    implicitHeight: column.implicitHeight + 40
    radius: Appearance.rounding.verylarge
    color: Appearance.colors.colLayer1

    ColumnLayout {
        id: column
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 20
        }
        spacing: 18

        // ── header: what this is, its live state, and the switch that governs the page ──
        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            MaterialShapeWrappedMaterialSymbol {
                text: root.soundsOn ? "volume_up" : "volume_off"
                iconSize: 24
                padding: 12
                fill: root.soundsOn ? 1 : 0
                shape: root.soundsOn ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Circle
                color: root.soundsOn ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
                colSymbol: root.soundsOn ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("System sounds")
                    elide: Text.ElideRight
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                    font.pixelSize: Appearance.font.pixelSize.huge
                    color: Appearance.colors.colOnLayer1
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.soundsOn ? Translation.tr("On · %1 of %2 events · %3").arg(root.eventsOn).arg(root.eventKeys.length).arg(root.themeName)
                        : Translation.tr("Off. The shell stays silent; alarms still ring.")
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }

            StyledSwitch {
                Layout.alignment: Qt.AlignVCenter
                checked: root.soundsOn
                Accessible.name: Translation.tr("System sounds")
                onToggled: Config.options.sounds.enable = checked
            }
        }

        // ── volume, on its own slab ──
        Rectangle {
            visible: root.soundsOn
            Layout.fillWidth: true
            implicitHeight: volumeRow.implicitHeight + 28
            radius: Appearance.rounding.large
            color: Appearance.colors.colLayer2

            RowLayout {
                id: volumeRow
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    leftMargin: 12
                    rightMargin: 16
                }
                spacing: 14

                Rectangle {
                    implicitWidth: 40
                    implicitHeight: 40
                    radius: width / 2
                    color: Appearance.colors.colLayer3

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: volumeSlider.value < 1 ? "volume_mute" : volumeSlider.value < 50 ? "volume_down" : "volume_up"
                        iconSize: 20
                        color: Appearance.colors.colOnLayer3
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        StyledText {
                            text: Translation.tr("Volume")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer2
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Plays a sample when you let go")
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                        StyledText {
                            text: Translation.tr("%1 %").arg(Math.round(volumeSlider.value))
                            font.family: Appearance.font.family.title
                            font.pixelSize: Appearance.font.pixelSize.larger
                            color: Appearance.colors.colOnLayer2
                        }
                    }

                    StyledSlider {
                        id: volumeSlider
                        Layout.fillWidth: true
                        configuration: StyledSlider.Configuration.S
                        topPadding: 0
                        bottomPadding: 0
                        from: 0
                        to: 100
                        stepSize: 1
                        value: root.conf.volume ?? 100
                        highlightColor: Appearance.colors.colPrimary
                        handleColor: Appearance.colors.colPrimary
                        trackColor: Appearance.colors.colLayer3
                        Accessible.name: Translation.tr("Sound volume")
                        onValueChanged: {
                            if (root.conf.volume !== Math.round(value))
                                Config.options.sounds.volume = Math.round(value);
                        }
                        // Sample the new loudness once the handle is let go.
                        onPressedChanged: {
                            if (!pressed)
                                SoundService.preview(root.conf.theme, ["audio-volume-change", "bell"]);
                        }
                    }
                }
            }
        }
    }
}
