import QtQuick
import qs.modules.common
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

    signal act(index: int)

    readonly property string who: root.game?.id ?? ""
    onWhoChanged: arrive.restart()

    ParallelAnimation {
        id: arrive
        HubMove {
            target: place
            property: "x"
            from: Math.round(28 * HubTheme.u)
            to: 0
            motion: Appearance.animation.elementMoveEnter
        }
        HubMove {
            target: words
            property: "opacity"
            from: 0
            to: 1
            motion: Appearance.animation.elementMoveEnter
        }
    }

    Column {
        id: words
        transform: Translate {
            id: place
        }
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
                weight: Font.DemiBold
            }
        }
        HubLabel {
            visible: !root.compact && root.summary === null
            text: HubText.source(root.game) + (root.game?.runner && root.game.runner !== HubText.source(root.game) ? `  ·  ${root.game.runner}` : "")
            color: HubTheme.m3onSurfaceVariant
            font.pixelSize: Math.round(20 * HubTheme.u)
            weight: Font.DemiBold
        }
        HubLabel {
            width: parent.width
            height: Math.round((root.compact ? 60 : 92) * HubTheme.u)
            text: root.game?.title ?? ""
            weight: Font.Bold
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
        HubProgress {
            visible: !root.compact && transfer !== null
            transfer: root.game ? HubDownloads.of(root.game.id) : null
            width: Math.round(480 * HubTheme.u)
        }
        Row {
            visible: !root.compact
            topPadding: Math.round(10 * HubTheme.u)
            spacing: Math.round(12 * HubTheme.u)

            Repeater {
                model: HubState.actions(root.game)

                HubButton {
                    required property string modelData
                    required property int index
                    readonly property bool main: modelData === "play"
                    face: main ? HubText.action(root.game).icon : ({
                            favorite: "favorite",
                            details: "info",
                            more: "more_horiz"
                        })[modelData]
                    label: main ? HubText.action(root.game).text : ""
                    filled: main || modelData === "favorite" && (root.game?.fav ?? false)
                    focused: root.focused === index
                    // The main thing to do, also while the focus is on a cover.
                    selected: main
                    onActivated: root.act(index)
                }
            }
        }
    }
}
