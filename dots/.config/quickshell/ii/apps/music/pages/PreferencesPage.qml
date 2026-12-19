pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 20 Preferências (§9.21): home style selector (applies and saves homeStyle at once),
// playback and history switches, session, keyboard shortcuts, colours note.
MusicPage {
    id: root
    model: []
    readonly property var shortcuts: [
        { keys: ["Space"], text: Translation.tr("Play or pause") },
        { keys: ["Ctrl", "→"], text: Translation.tr("Next track") },
        { keys: ["Ctrl", "←"], text: Translation.tr("Previous track") },
        { keys: ["Ctrl", "↑"], text: Translation.tr("Volume up") },
        { keys: ["Ctrl", "↓"], text: Translation.tr("Volume down") },
        { keys: ["M"], text: Translation.tr("Mute") },
        { keys: ["Ctrl", "F"], text: Translation.tr("Search") },
        { keys: ["Ctrl", "P"], text: Translation.tr("Now playing") },
        { keys: ["Alt", "←"], text: Translation.tr("Back") },
        { keys: ["Alt", "→"], text: Translation.tr("Forward") }
    ]
    header: Column {
        width: root.width
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.preferences
            caption: Translation.tr("App settings")
            title: Translation.tr("Preferences")
            meta: Translation.tr("Choose the Home style. The style only changes Home and navigation; the other pages stay the same.")
            side: RowLayout {
                spacing: MusicStyle.gap
                Keys.onLeftPressed: MusicStore.homeStyle = "rail"
                Keys.onRightPressed: MusicStore.homeStyle = "dock"
                MusicStyleOption {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    styleId: "rail"
                    name: Translation.tr("A · Classic")
                    description: Translation.tr("Side rail and shelves")
                    selected: MusicStore.homeStyle === "rail"
                    onClicked: MusicStore.homeStyle = "rail"
                }
                MusicStyleOption {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    styleId: "dock"
                    name: Translation.tr("B · Expressive")
                    description: Translation.tr("Banners and floating bar")
                    selected: MusicStore.homeStyle === "dock"
                    onClicked: MusicStore.homeStyle = "dock"
                }
            }
        }
        GridLayout {
            width: parent.width
            columns: root.width < MusicStyle.narrowBreakpoint ? 1 : 2
            columnSpacing: MusicStyle.gap
            rowSpacing: MusicStyle.gap
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 5
                Layout.alignment: Qt.AlignTop
                spacing: MusicStyle.gap
                MusicPane {
                    Layout.fillWidth: true
                    title: Translation.tr("Playback")
                    MusicSwitchRow {
                        Layout.fillWidth: true
                        symbol: "autoplay"
                        title: Translation.tr("Autoplay")
                        description: Translation.tr("When the queue ends, continues with similar songs. Only for this session and starts off. The same control is in the Queue.")
                        checked: MusicPlayer.autoplay
                        onToggled: value => MusicPlayer.setAutoplay(value)
                    }
                }
                MusicPane {
                    Layout.fillWidth: true
                    visible: MusicStore.caps.historySync && MusicStore.signedIn
                    title: Translation.tr("History")
                    MusicSwitchRow {
                        Layout.fillWidth: true
                        symbol: "sync"
                        title: Translation.tr("Send what this app plays to your history")
                        description: Translation.tr("Off. It only applies to this session and does not change your Google Account history setting.")
                        checked: MusicStore.historySync
                        onToggled: value => MusicStore.setHistorySync(value)
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 4
                Layout.alignment: Qt.AlignTop
                spacing: MusicStyle.gap
                MusicPane {
                    Layout.fillWidth: true
                    title: Translation.tr("Session")
                    MusicFormRow {
                        Layout.fillWidth: true
                        symbol: "account_circle"
                        title: MusicStore.signedIn ? (MusicStore.profile?.accountName || Translation.tr("Connected")) : Translation.tr("Guest")
                        description: MusicStore.signedIn ? Translation.tr("%1 · web session connected").arg(MusicStore.profile?.channelHandle || "") : Translation.tr("Sign in to see your library")
                        last: !MusicStore.signedIn
                        MusicButton {
                            kind: "tonal"
                            size: MusicStyle.iconButtonMedium
                            label: MusicStore.signedIn ? Translation.tr("View account") : Translation.tr("Sign in")
                            onClicked: MusicStore.signedIn ? MusicNav.go("account") : MusicStore.signIn()
                        }
                    }
                    MusicFormRow {
                        Layout.fillWidth: true
                        visible: MusicStore.signedIn
                        first: false
                        symbol: "logout"
                        title: Translation.tr("Sign out")
                        MusicButton {
                            kind: "error"
                            size: MusicStyle.iconButtonMedium
                            label: Translation.tr("Sign out")
                            onClicked: MusicStore.confirmSignOut(true)
                        }
                    }
                }
                MusicPane {
                    Layout.fillWidth: true
                    title: Translation.tr("Keyboard shortcuts")
                    Repeater {
                        model: root.shortcuts
                        RowLayout {
                            id: shortcutRow
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: MusicStyle.keycapRow
                            spacing: MusicStyle.gapTiny
                            Repeater {
                                model: shortcutRow.modelData.keys
                                RowLayout {
                                    required property var modelData
                                    required property int index
                                    spacing: MusicStyle.gapTiny
                                    MusicText {
                                        visible: parent.index > 0
                                        text: "+"
                                        color: MusicStyle.colSubtext
                                    }
                                    MusicKeycap {
                                        variant: "table"
                                        text: parent.modelData
                                    }
                                }
                            }
                            MusicText {
                                Layout.fillWidth: true
                                Layout.leftMargin: MusicStyle.gap
                                text: shortcutRow.modelData.text
                                elide: Text.ElideRight
                                color: MusicStyle.colSubtext
                                font.pixelSize: MusicStyle.textBodySize
                            }
                        }
                    }
                }
                MusicPane {
                    Layout.fillWidth: true
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: MusicStyle.gap
                        MusicShapeIcon {
                            size: MusicStyle.iconButtonMedium
                            shape: "Flower"
                            symbol: "palette"
                            backgroundColor: MusicStyle.colTertiaryContainer
                            iconColor: MusicStyle.colOnTertiaryContainer
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            MusicText {
                                text: Translation.tr("Colors and font")
                                color: MusicStyle.colOnSurface
                                font.pixelSize: MusicStyle.genreTileTextSize
                                font.weight: MusicStyle.textSectionWeight
                            }
                            MusicText {
                                Layout.fillWidth: true
                                text: Translation.tr("They follow the ii theme. Change the wallpaper or the scheme in the shell.")
                                wrapMode: Text.Wrap
                                color: MusicStyle.colSubtext
                                font.pixelSize: MusicStyle.textSmallSize
                            }
                        }
                    }
                }
            }
        }
        Item { width: 1; height: MusicStyle.gapLarge }
    }
}
