pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// 19 Entrar (§9.20, quadro ContaAcesso): only the current access state replaces the
// login card on the right.
MusicPage {
    id: root
    readonly property string state: MusicStore.loginState
    model: []
    header: Column {
        width: root.width
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.signin
            caption: Translation.tr("Account")
            title: Translation.tr("Sign in")
            meta: Translation.tr("Connect your account to see playlists, likes and history. Without an account you listen as a guest.")
            side: root.state ? stateCard : loginCard
            MusicButton {
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "login"
                label: Translation.tr("Sign in")
                busy: root.state === "waiting" || root.state === "preparing"
                onClicked: MusicStore.signIn()
            }
            MusicDashedButton {
                size: MusicStyle.heroActionSize
                label: Translation.tr("Continue as guest")
                onClicked: MusicNav.reset("home")
            }
        }
    }
    Component {
        id: loginCard
        Rectangle {
            implicitHeight: col.implicitHeight + MusicStyle.sideCardPad * 2
            radius: MusicStyle.bannerRadius
            color: MusicStyle.colFloatingSurface
            ColumnLayout {
                id: col
                anchors.fill: parent
                anchors.margins: MusicStyle.sideCardPad
                spacing: MusicStyle.gap
                RowLayout {
                    spacing: MusicStyle.gap
                    MusicShapeIcon {
                        size: MusicStyle.shortcutShape
                        shape: "Cookie9Sided"
                        symbol: "account_circle"
                        backgroundColor: MusicStyle.colTertiaryContainer
                        iconColor: MusicStyle.colOnTertiaryContainer
                    }
                    ColumnLayout {
                        spacing: 0
                        MusicText {
                            text: Translation.tr("Connect account")
                            color: MusicStyle.colOnSurface
                            font.pixelSize: MusicStyle.sideCardTitleSize
                            font.weight: MusicStyle.textCardTitleWeight
                        }
                        MusicText {
                            text: Translation.tr("On Google's own page")
                            color: MusicStyle.colSubtext
                            font.pixelSize: MusicStyle.textSmallSize
                        }
                    }
                }
                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("A private window opens with Google's own sign-in, and shows its address at the top. ii Music does not read your password.\n\nWhy not your usual browser? YouTube Music has no official way for other apps to sign in, and taking the session from your browser would mean reading its private data. That is also why Google may list it as a new device.")
                    wrapMode: Text.Wrap
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.textBodySize
                }
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: MusicStyle.gapSmall
                    MusicButton {
                        kind: "filled"
                        size: MusicStyle.iconButtonMedium
                        symbol: "open_in_new"
                        label: Translation.tr("Connect")
                        onClicked: MusicStore.signIn()
                    }
                }
            }
        }
    }
    Component {
        id: stateCard
        Rectangle {
            id: card
            readonly property var look: ({
                preparing: { bg: MusicStyle.colLayer1, fg: MusicStyle.colOnSurface, icon: "", title: Translation.tr("Opening the sign-in window"), text: Translation.tr("The first time it downloads a small browser, about 200 MB. It can take a few minutes."), action: Translation.tr("Cancel"), kind: "dashed" },
                waiting: { bg: MusicStyle.colLayer1, fg: MusicStyle.colOnSurface, icon: "", title: Translation.tr("Finish signing in in the window that opened"), text: Translation.tr("This page updates when the login window closes."), action: Translation.tr("Cancel"), kind: "dashed" },
                success: { bg: MusicStyle.colPrimaryContainer, fg: MusicStyle.colOnPrimaryContainer, icon: "check", shape: "Cookie12Sided", title: Translation.tr("Connected as %1").arg(MusicStore.profile?.accountName || MusicStore.account?.name || ""), text: Translation.tr("Your playlists, likes and history are ready."), action: Translation.tr("Go back"), kind: "onpc" },
                cancelled: { bg: MusicStyle.colLayer1, fg: MusicStyle.colOnSurface, icon: "close", shape: "Circle", title: Translation.tr("Sign-in cancelled"), text: Translation.tr("Nothing changed. You can keep listening as a guest."), action: Translation.tr("Try again"), kind: "tonal" },
                timeout: { bg: MusicStyle.colLayer1, fg: MusicStyle.colOnSurface, icon: "timer_off", shape: "Circle", title: Translation.tr("The sign-in window timed out"), text: Translation.tr("It closes by itself after a few minutes. Nothing changed."), action: Translation.tr("Try again"), kind: "tonal" },
                failed: { bg: MusicStyle.colLayer1, fg: MusicStyle.colOnSurface, icon: "error", shape: "Circle", error: true, title: Translation.tr("Could not open the sign-in window"), text: Translation.tr("It needs uv and a connection to download it the first time."), action: Translation.tr("Try again"), kind: "error" },
                keyring: { bg: MusicStyle.colLayer1, fg: MusicStyle.colOnSurface, icon: "key_off", shape: "Circle", error: true, title: Translation.tr("The system keyring did not answer"), text: Translation.tr("Your session is kept there. Unlock it and try again."), action: Translation.tr("Try again"), kind: "error" },
                expired: { bg: MusicStyle.colTertiaryContainer, fg: MusicStyle.colOnTertiaryContainer, icon: "lock_clock", shape: "Sunny", title: Translation.tr("Your session expired"), text: Translation.tr("Sign in again to keep listening with your account."), action: Translation.tr("Reconnect"), kind: "ontc" },
                network: { bg: MusicStyle.colLayer1, fg: MusicStyle.colOnSurface, icon: "wifi_off", shape: "Circle", error: true, title: Translation.tr("Could not reach the service"), text: Translation.tr("Check your connection and try again."), action: Translation.tr("Try again"), kind: "error" },
                signedOut: { bg: MusicStyle.colLayer1, fg: MusicStyle.colOnSurface, icon: "logout", shape: "Circle", title: Translation.tr("You signed out"), text: Translation.tr("Library, likes, history and avatar were cleared from the screen."), action: Translation.tr("Sign in again"), kind: "tonal" }
            })[root.state] ?? ({})
            implicitHeight: Math.max(MusicStyle.accessCardMin, col2.implicitHeight + MusicStyle.sheetPad * 2)
            radius: MusicStyle.bannerRadius
            color: look.bg ?? MusicStyle.colLayer1
            ColumnLayout {
                id: col2
                anchors.fill: parent
                anchors.margins: MusicStyle.sheetPad
                spacing: MusicStyle.gapSmall
                Loader {
                    sourceComponent: card.look.icon ? iconShape : spinner
                    Component {
                        id: iconShape
                        MusicShapeIcon {
                            size: MusicStyle.iconButtonSmall
                            iconSize: MusicStyle.iconMedium
                            shape: card.look.shape || "Circle"
                            symbol: card.look.icon || ""
                            backgroundColor: card.look.error ? MusicStyle.colErrorContainer : MusicStyle.colSurfaceHighest
                            iconColor: card.look.error ? MusicStyle.colError : card.look.fg
                        }
                    }
                    Component {
                        id: spinner
                        MaterialLoadingIndicator {
                            loading: true
                            implicitSize: MusicStyle.iconButtonSmall
                            color: "transparent"
                            shapeColor: MusicStyle.colPrimary
                        }
                    }
                }
                MusicText {
                    Layout.fillWidth: true
                    text: card.look.title || ""
                    wrapMode: Text.Wrap
                    color: card.look.fg ?? MusicStyle.colOnSurface
                    font.pixelSize: MusicStyle.sideCardTitleSize
                    font.weight: MusicStyle.textCardTitleWeight
                }
                MusicText {
                    Layout.fillWidth: true
                    text: card.look.text || ""
                    wrapMode: Text.Wrap
                    color: card.look.fg ?? MusicStyle.colOnSurface
                    opacity: 0.85
                    font.pixelSize: MusicStyle.textBodySize
                }
                Item { Layout.fillHeight: true }
                MusicButton {
                    kind: card.look.kind === "dashed" ? "text" : card.look.kind || "tonal"
                    label: card.look.action || ""
                    onClicked: {
                        switch (root.state) {
                        case "preparing":
                        case "waiting": MusicStore.cancelSignIn(); break;
                        case "success":
                            MusicStore.loginState = "";
                            if (MusicStore.loginReturn) MusicNav.go(MusicStore.loginReturn.page, MusicStore.loginReturn.args);
                            else MusicNav.reset("home");
                            break;
                        default: MusicStore.signIn();
                        }
                    }
                }
            }
        }
    }
}
