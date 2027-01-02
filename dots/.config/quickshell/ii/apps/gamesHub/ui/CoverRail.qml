import QtQuick
import qs.modules.common
import qs.services

/**
 * One list of the home: its name, and covers that go sideways.
 */
Item {
    id: root

    required property string name
    required property var games
    property int total: root.games.length
    property int index: 0
    property bool focused: false
    property string caption: ""
    /// What a list that is empty says instead.
    readonly property string why: root.games[0]?.why ? HubText.why(root.games[0].why) : ""

    signal clicked(index: int)
    signal menu(index: int)

    implicitHeight: Math.round(274 * HubTheme.u)

    onIndexChanged: root.sync()
    onGamesChanged: root.sync()

    // ListView writes to its own currentIndex when the games change, so it is not bound.
    function sync(): void {
        rail.currentIndex = root.index;
    }

    Row {
        x: Math.round(56 * HubTheme.u)
        height: Math.round(30 * HubTheme.u)
        spacing: Math.round(12 * HubTheme.u)

        HubLabel {
            anchors.verticalCenter: parent.verticalCenter
            text: HubText.listName(root.name)
            font.pixelSize: Math.round(22 * HubTheme.u)
            weight: Font.DemiBold
        }
        HubLabel {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.why === ""
            text: root.total
            color: HubTheme.m3onSurfaceVariant
        }
        HubLabel {
            opacity: root.caption !== "" || root.why !== "" ? 1 : 0
            Behavior on opacity {
                HubMove {}
            }
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: Math.round(12 * HubTheme.u)
            text: root.caption || root.why
        }
    }

    ListView {
        id: rail
        y: Math.round(38 * HubTheme.u)
        width: parent.width
        height: Math.round(236 * HubTheme.u)
        orientation: ListView.Horizontal
        spacing: Math.round(16 * HubTheme.u)
        leftMargin: Math.round(56 * HubTheme.u)
        rightMargin: leftMargin
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 0
        model: root.games
        highlightFollowsCurrentItem: true
        highlightRangeMode: ListView.ApplyRange
        preferredHighlightBegin: leftMargin
        preferredHighlightEnd: width - Math.round(320 * HubTheme.u)
        highlightMoveDuration: Appearance.animation.elementMoveEnter.duration
        highlightMoveVelocity: -1
        Component.onCompleted: {
            root.sync();
            rail.positionViewAtIndex(root.index, ListView.Contain);
        }

        delegate: GameCover {
            required property var modelData
            required property int index
            game: modelData
            focused: root.focused && index === root.index
            current: index === root.index
            onClicked: root.clicked(index)
            onMenu: root.menu(index)
        }
    }
}
