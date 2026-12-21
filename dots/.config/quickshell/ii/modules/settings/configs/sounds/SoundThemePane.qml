import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * The sound theme: one card per installed theme (name, how many sounds it ships, its
 * description), the chosen one on the secondary container with a check. Choosing a
 * theme plays a sample. Install and Rescan sit in the header.
 */
Rectangle {
    id: root

    signal installRequested()

    readonly property var conf: Config.options.sounds
    property string installStatus: ""

    implicitHeight: column.implicitHeight + 40
    radius: Appearance.rounding.verylarge
    color: Appearance.colors.colLayer1

    Connections {
        target: SoundService
        function onInstallFinished(success, message) {
            root.installStatus = message;
            statusClear.restart();
        }
    }
    Timer {
        id: statusClear
        interval: 8000
        onTriggered: root.installStatus = ""
    }

    ColumnLayout {
        id: column
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 20
        }
        spacing: 16

        SoundPaneHeader {
            symbol: "library_music"
            title: Translation.tr("Sound theme")
            subtitle: root.installStatus !== "" ? root.installStatus
                : Translation.tr("Choosing one plays a sample · missing sounds fall back to FreeDesktop")

            SoundPaneAction {
                symbol: "add"
                label: Translation.tr("Install")
                compact: root.width < 520
                onClicked: root.installRequested()
            }
            SoundPaneAction {
                symbol: "refresh"
                label: Translation.tr("Rescan")
                compact: root.width < 520
                onClicked: SoundService.rescan()
            }
        }

        StyledText {
            visible: SoundService.themes.length === 0
            Layout.fillWidth: true
            text: Translation.tr("No sound themes found")
            color: Appearance.colors.colSubtext
        }

        // Balanced columns, so no theme ends alone on a row.
        Grid {
            id: themeGrid
            Layout.fillWidth: true
            spacing: 8
            readonly property int count: Math.max(1, SoundService.themes.length)
            readonly property int maxCols: Math.max(1, Math.floor((width + spacing) / (220 + spacing)))
            readonly property int rowCount: Math.ceil(count / maxCols)
            // Two columns cannot balance an odd count: stack instead of leaving one alone.
            columns: themeGrid.maxCols < 3 && count > themeGrid.maxCols ? 1 : Math.ceil(count / rowCount)
            readonly property real cellWidth: (width - spacing * (columns - 1)) / columns

            Repeater {
                model: SoundService.themes

                RippleButton {
                    id: card
                    required property var modelData
                    readonly property bool chosen: root.conf.theme === modelData.id

                    width: themeGrid.cellWidth
                    implicitHeight: 64
                    buttonRadius: card.chosen ? Appearance.rounding.normal : Appearance.rounding.large
                    buttonRadiusPressed: Appearance.rounding.small
                    toggled: card.chosen
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colBackgroundActive: Appearance.colors.colLayer2Active
                    colRipple: Appearance.colors.colLayer2Active
                    colBackgroundToggled: Appearance.colors.colSecondaryContainer
                    colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                    colBackgroundToggledActive: Appearance.colors.colSecondaryContainerActive
                    colRippleToggled: Appearance.colors.colSecondaryContainerActive
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: card.modelData.name
                    Accessible.checked: card.chosen
                    onClicked: {
                        Config.options.sounds.theme = card.modelData.id;
                        SoundService.preview(card.modelData.id, ["message-new-instant", "bell"]);
                    }

                    contentItem: Item {
                        RowLayout {
                            anchors {
                                fill: parent
                                leftMargin: 12
                                rightMargin: 14
                            }
                            spacing: 12

                            Rectangle {
                                implicitWidth: 40
                                implicitHeight: 40
                                radius: width / 2
                                color: card.chosen ? Appearance.colors.colPrimary : Appearance.colors.colLayer3

                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: card.chosen ? "check" : "music_note"
                                    iconSize: 20
                                    color: card.chosen ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer3
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                StyledText {
                                    Layout.fillWidth: true
                                    text: card.modelData.name
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: card.chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: card.modelData.comment
                                        ? Translation.tr("%1 sounds · %2").arg(SoundService.soundCount(card.modelData.id)).arg(card.modelData.comment)
                                        : Translation.tr("%1 sounds").arg(SoundService.soundCount(card.modelData.id))
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: card.chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
                                    opacity: card.chosen ? 0.8 : 1
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
