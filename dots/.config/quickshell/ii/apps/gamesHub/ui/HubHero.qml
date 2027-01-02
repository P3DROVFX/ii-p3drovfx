import QtQuick
import qs.services

/**
 * The game that is chosen: what it is, when it was played, and what can be done with it.
 */
Item {
    id: root

    property var game: null
    property var summary: null
    /// -1 when the focus is not here.
    property int focused: -1
    /// Only the title and the buttons, for when the lists come first.
    property bool compact: false
    readonly property int count: 3

    signal act(index: int)

    Column {
        visible: root.game !== null
        anchors {
            left: parent.left
            leftMargin: Math.round(56 * HubTheme.u)
            bottom: parent.bottom
            bottomMargin: Math.round(28 * HubTheme.u)
        }
        width: Math.round(1100 * HubTheme.u)
        spacing: Math.round(14 * HubTheme.u)

        Rectangle {
            visible: root.summary !== null
            width: news.width + Math.round(32 * HubTheme.u)
            height: Math.round(40 * HubTheme.u)
            radius: height / 2
            color: HubTheme.m3tertiaryContainer

            HubLabel {
                id: news
                anchors.centerIn: parent
                text: root.summary ? HubText.fill("You played for %1", HubText.duration((root.summary.end - root.summary.start) / 60000)) : ""
                color: HubTheme.m3onTertiaryContainer
                font.weight: Font.DemiBold
            }
        }
        HubLabel {
            visible: !root.compact && root.summary === null
            text: HubText.source(root.game) + (root.game?.runner && root.game.runner !== HubText.source(root.game) ? `  ·  ${root.game.runner}` : "")
            color: HubTheme.m3onSurfaceVariant
            font.pixelSize: Math.round(20 * HubTheme.u)
            font.weight: Font.DemiBold
        }
        HubLabel {
            width: parent.width
            height: Math.round((root.compact ? 60 : 92) * HubTheme.u)
            text: root.game?.title ?? ""
            font.weight: Font.Bold
            font.pixelSize: Math.round((root.compact ? 48 : 80) * HubTheme.u)
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: Math.round(40 * HubTheme.u)
        }
        HubLabel {
            visible: !root.compact
            text: root.game ? HubText.line(root.game) : ""
            color: HubTheme.m3onSurfaceVariant
            font.pixelSize: Math.round(20 * HubTheme.u)
        }
        Row {
            visible: !root.compact
            topPadding: Math.round(10 * HubTheme.u)
            spacing: Math.round(12 * HubTheme.u)

            HubButton {
                icon: HubText.action(root.game).icon
                text: HubText.action(root.game).text
                filled: true
                focused: root.focused === 0
                // The main thing to do, also while the focus is on a cover.
                selected: true
                onPressed: root.act(0)
            }
            HubButton {
                icon: "favorite"
                filled: root.game?.fav ?? false
                focused: root.focused === 1
                onPressed: root.act(1)
            }
            HubButton {
                icon: "more_horiz"
                focused: root.focused === 2
                onPressed: root.act(2)
            }
        }
    }
}
