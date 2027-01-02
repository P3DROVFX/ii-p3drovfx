import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Joining a Discord voice channel: its name and how many are in it, for the moment the
 * join holds the centre (see DiscordVoiceSource). The rest of the call is a glance beside
 * the clock or in a bubble, and its card is activities/discord/DiscordVoiceExpanded.qml.
 */
Item {
    id: root
    anchors.fill: parent

    /** Example data from the Settings preview (IslandPreviewStage); null on the island. */
    property var sample: null
    readonly property var channel: root.sample ? root.sample.channel : DiscordVoice.channel
    readonly property int count: (root.sample ? root.sample.participants : DiscordVoice.participants ?? []).length

    readonly property real inset: 6
    readonly property real markerSize: root.height - 2 * root.inset

    MaterialShapeWrappedMaterialSymbol {
        id: marker
        x: root.inset + 2
        anchors.verticalCenter: parent.verticalCenter
        implicitSize: root.markerSize
        iconSize: Math.round(root.markerSize * 0.62)
        padding: 2
        shape: MaterialShape.Shape.Cookie9Sided
        fill: 1
        text: "headset_mic"
        color: Appearance.colors.colPrimary
        colSymbol: Appearance.colors.colOnPrimary
    }
    StyledText {
        anchors.verticalCenter: parent.verticalCenter
        x: marker.x + root.markerSize + 9
        width: people.x - 10 - x
        text: root.channel?.name ?? Translation.tr("Voice channel")
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 1
        font.pixelSize: Appearance.font.pixelSize.small
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 660 })
        color: Appearance.colors.colOnLayer0
    }
    StyledText {
        id: people
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: 16
        text: root.count === 1 ? Translation.tr("1 in call") : Translation.tr("%1 in call").arg(root.count)
        font.pixelSize: Appearance.font.pixelSize.small
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 560 })
        color: Appearance.colors.colSubtext
    }
}
