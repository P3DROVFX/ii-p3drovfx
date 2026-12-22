pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 19 Conta (§9.20): identity from the backend, session panel (web logout / every local
// session), recap panel, and the sign-out note. Guests see the sign-in page instead.
MusicPage {
    id: root
    readonly property var p: MusicStore.profile || ({})
    readonly property string name: p.accountName || MusicStore.account?.name || ""
    readonly property string handle: p.channelHandle || ""
    readonly property bool localSessions: MusicStore.account?.mode === "oauth" || MusicStore.account?.mode === "both"
    Component.onCompleted: if (!MusicStore.signedIn) MusicNav.reset("signin")
    model: []
    header: Column {
        width: root.width
        spacing: MusicStyle.gap
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.account
            caption: Translation.tr("Your account")
            title: root.name
            meta: root.handle
            side: Item {
                implicitHeight: MusicStyle.heroAccountPhoto
                Loader {
                    anchors.right: parent.right
                    sourceComponent: root.p.accountPhotoUrl ? photo : initial
                }
                Component {
                    id: photo
                    MusicCover {
                        size: MusicStyle.heroAccountPhoto
                        shape: "Sunny"
                        url: root.p.accountPhotoUrl
                    }
                }
                Component {
                    id: initial
                    MusicShapeIcon {
                        size: MusicStyle.heroAccountPhoto
                        shape: "Sunny"
                        symbol: "person"
                        backgroundColor: MusicStyle.colPrimaryContainer
                        iconColor: MusicStyle.colOnPrimaryContainer
                    }
                }
            }
            MusicButton {
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "settings"
                label: Translation.tr("Preferences")
                onClicked: MusicNav.go("preferences")
            }
            MusicButton {
                kind: "error"
                size: MusicStyle.heroActionSize
                symbol: "logout"
                label: Translation.tr("Sign out")
                onClicked: MusicStore.confirmSignOut(true)
            }
        }
        GridLayout {
            width: parent.width
            columns: root.width < MusicStyle.narrowBreakpoint ? 1 : 2
            columnSpacing: MusicStyle.gap
            rowSpacing: MusicStyle.gap
            MusicPane {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                title: Translation.tr("Session")
                description: Translation.tr("What this app uses to talk to the service")
                MusicFormRow {
                    Layout.fillWidth: true
                    symbol: "language"
                    title: Translation.tr("This app's web session")
                    last: !root.localSessions
                    MusicDashedButton {
                        symbol: "link_off"
                        label: Translation.tr("Disconnect")
                        onClicked: MusicStore.confirmSignOut(true)
                    }
                }
                MusicFormRow {
                    Layout.fillWidth: true
                    visible: root.localSessions
                    first: false
                    symbol: "devices"
                    title: Translation.tr("Local sessions (OAuth)")
                    MusicButton {
                        kind: "error"
                        label: Translation.tr("Sign out of all")
                        onClicked: MusicStore.confirmSignOut(false)
                    }
                }
            }
            MusicPane {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                visible: MusicStore.caps.recap
                title: Translation.tr("Recap")
                MusicFormRow {
                    Layout.fillWidth: true
                    symbol: "auto_awesome"
                    title: Translation.tr("Your year in music")
                    MusicButton {
                        kind: "tonal"
                        label: Translation.tr("Open")
                        onClicked: MusicNav.go("recap")
                    }
                }
            }
        }
        MusicStatusRow {
            width: parent.width
            symbol: "info"
            text: Translation.tr("When you sign out, library, likes, history and avatar disappear from the screen right away. The current song stops.")
            actionLabel: ""
        }
    }
}
