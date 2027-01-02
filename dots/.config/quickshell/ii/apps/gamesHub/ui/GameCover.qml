import QtQuick
import Quickshell.Widgets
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
    property real coverWidth: 134
    property real coverHeight: 190
    readonly property bool playable: root.game.state === "installed" || root.game.state === "updating"

    signal clicked
    signal menu

    implicitWidth: Math.round((root.coverWidth + (root.focused ? 30 : 0)) * HubTheme.u)
    implicitHeight: Math.round((root.coverHeight + 46) * HubTheme.u)

    Behavior on implicitWidth {
        NumberAnimation {
            duration: HubTheme.fast
            easing.type: Easing.BezierSpline
            easing.bezierCurve: HubTheme.curve
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: Math.round(28 * HubTheme.u)
        color: HubTheme.m3primary
        visible: root.focused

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
                text: HubText.action(root.game).text
                font.weight: Font.DemiBold
                color: HubTheme.m3onPrimary
            }
        }
    }

    ClippingRectangle {
        id: cover

        readonly property int inset: root.focused ? Math.round(8 * HubTheme.u) : 0

        x: inset
        y: inset
        width: parent.width - 2 * inset
        height: Math.round((root.focused ? root.coverHeight - 4 : root.coverHeight) * HubTheme.u)
        radius: Math.round(20 * HubTheme.u)
        color: HubTheme.m3surfaceContainerHigh

        // Under the picture, for the ones that have none and while it is read.
        Column {
            visible: image.status !== Image.Ready
            anchors.centerIn: parent
            width: parent.width - Math.round(24 * HubTheme.u)
            spacing: Math.round(8 * HubTheme.u)

            HubIcon {
                width: parent.width
                text: root.game.source === "emu" ? "videogame_asset" : "stadia_controller"
                size: 36
                color: HubTheme.m3onSurfaceVariant
            }
            HubLabel {
                width: parent.width
                text: root.game.title
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 4
                font.pixelSize: Math.round(17 * HubTheme.u)
                font.weight: Font.DemiBold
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
            opacity: root.playable ? 1 : 0.45
        }
        Rectangle {
            visible: root.game.state !== "installed"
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
                text: ({
                        available: "cloud",
                        offline: "link_off",
                        missing: "error",
                        downloading: "downloading",
                        updating: "sync"
                    })[root.game.state] ?? ""
                color: root.game.state === "missing" ? HubTheme.m3onErrorContainer : HubTheme.m3onSurface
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
