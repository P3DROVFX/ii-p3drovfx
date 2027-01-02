import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.modules.common
import qs.services

/**
 * A game in a list. With the focus it grows over a plate that says what Enter does.
 */
Item {
    id: root

    required property var game
    property bool focused: false
    /// The one its list remembers, while the focus is somewhere else.
    property bool current: false
    readonly property bool launcher: root.game.source === "launcher"
    /// A launcher is a banner, and a game its cover.
    property real coverWidth: root.launcher ? 300 : 134
    property real coverHeight: 190
    readonly property var transfer: root.launcher ? null : HubDownloads.of(root.game.id)
    readonly property bool playable: ["installed", "updating"].includes(root.game.state)

    readonly property string iconPath: root.game.art?.cover || !root.game.icon ? "" : root.game.icon.startsWith("/") ? `file://${root.game.icon}` : Quickshell.iconPath(root.game.icon, true)

    signal clicked
    signal menu

    /// From 0 to 1, how much of the focus it has: everything about it goes by this.
    property real lit: root.focused ? 1 : 0
    Behavior on lit {
        HubMove {
            motion: root.focused ? Appearance.animation.elementMoveSmall : Appearance.animation.elementMoveFast
        }
    }

    implicitWidth: Math.round((root.coverWidth + 30 * root.lit) * HubTheme.u)
    implicitHeight: Math.round((root.coverHeight + 46) * HubTheme.u)

    Rectangle {
        anchors.fill: parent
        radius: Math.round(28 * HubTheme.u)
        color: HubTheme.m3primary
        visible: opacity > 0
        opacity: Math.min(1, root.lit)

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            height: Math.round(42 * HubTheme.u)
            spacing: Math.round(6 * HubTheme.u)

            HubIcon {
                anchors.verticalCenter: parent.verticalCenter
                text: HubText.action(root.game).icon
                filled: true
                size: 22
                color: HubTheme.m3onPrimary
            }
            HubLabel {
                anchors.verticalCenter: parent.verticalCenter
                text: HubText.action(root.game).small ?? HubText.action(root.game).text
                weight: Font.DemiBold
                color: HubTheme.m3onPrimary
            }
        }
    }

    ClippingRectangle {
        id: cover

        readonly property real inset: 8 * HubTheme.u * root.lit

        x: inset
        y: inset
        width: parent.width - 2 * inset
        height: Math.round((root.coverHeight - 4 * root.lit) * HubTheme.u)
        radius: Math.round(20 * HubTheme.u)
        color: HubTheme.m3surfaceContainerHigh

        Loader {
            anchors.fill: parent
            active: root.launcher
            sourceComponent: LauncherArt {
                launcher: root.game

                HubLabel {
                    anchors {
                        left: parent.left
                        right: parent.right
                        bottom: parent.bottom
                        margins: Math.round(14 * HubTheme.u)
                    }
                    text: root.game.title
                    color: "white"
                    font.pixelSize: Math.round(20 * HubTheme.u)
                    weight: Font.Bold
                }
            }
        }

        // Under the picture, for the ones that have none and while it is read.
        Column {
            visible: !root.launcher && image.status !== Image.Ready
            anchors.centerIn: parent
            width: parent.width - Math.round(24 * HubTheme.u)
            spacing: Math.round(8 * HubTheme.u)

            HubIcon {
                visible: root.iconPath === ""
                width: parent.width
                text: root.game.source === "emu" ? "videogame_asset" : "stadia_controller"
                size: 36
                color: HubTheme.m3onSurfaceVariant
            }
            // Its own icon says more than one for all of them.
            Image {
                visible: root.iconPath !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                source: root.iconPath
                width: Math.round(72 * HubTheme.u)
                height: width
                sourceSize: Qt.size(width, height)
                asynchronous: true
            }
            HubLabel {
                width: parent.width
                text: root.game.title
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 4
                font.pixelSize: Math.round(17 * HubTheme.u)
                weight: Font.DemiBold
            }
        }
        Image {
            id: image
            anchors.fill: parent
            source: root.game.art?.cover ? `file://${root.game.art.cover}` : ""
            // The size with the focus, so that getting it does not read the file again.
            sourceSize.width: Math.round((root.coverWidth + 30) * HubTheme.u)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            opacity: status !== Image.Ready ? 0 : root.playable ? 1 : 0.45
            Behavior on opacity {
                HubMove {}
            }
        }
        Rectangle {
            visible: !root.launcher && (root.game.state !== "installed" || root.game.needsUpdate === true)
            anchors {
                left: parent.left
                bottom: parent.bottom
                margins: Math.round(8 * HubTheme.u)
            }
            width: Math.round(36 * HubTheme.u)
            height: width
            radius: width / 2
            color: root.game.state === "missing" ? HubTheme.m3errorContainer : HubTheme.m3surfaceContainerHighest

            HubIcon {
                anchors.centerIn: parent
                size: 20
                text: root.transfer ? "downloading" : ({
                        installed: "update",
                        available: "cloud",
                        offline: "link_off",
                        missing: "error",
                        downloading: "downloading",
                        updating: "sync"
                    })[root.game.state] ?? ""
                color: root.game.state === "missing" ? HubTheme.m3onErrorContainer : HubTheme.m3onSurface
            }
        }
        HubProgress {
            visible: root.transfer !== null
            transfer: root.transfer
            anchors {
                left: parent.left
                leftMargin: Math.round(52 * HubTheme.u)
                right: parent.right
                rightMargin: Math.round(14 * HubTheme.u)
                bottom: parent.bottom
                bottomMargin: Math.round(21 * HubTheme.u)
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: event => event.button === Qt.RightButton ? root.menu() : root.clicked()
    }
}
