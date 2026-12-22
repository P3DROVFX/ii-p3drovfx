pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 14 Rádio (§9.15): seed card on the right, two explained actions (replace the queue /
// append to the current queue), list with the seed first ("Seed" badge).
MusicPage {
    id: root
    readonly property var seed: args.seed || null
    readonly property string origin: args.title || seed?.title || ""
    readonly property var tracks: seed?.videoId ? [seed].concat(query.items.filter(t => t.videoId !== seed.videoId)) : query.items
    MusicQuery {
        id: query
        params: root.args.id ? (root.args.radio ? { op: "radio", radioId: root.args.id, limit: MusicStyle.radioLimit }
            : { op: "radio", videoId: root.args.id, limit: MusicStyle.radioLimit }) : null
        useCache: false
    }
    listRows: query.ok ? root.tracks : []
    delegate: MusicTrackRow {
        readonly property var modelData: root.rowData[index] ?? ({})
        required property int index
        width: root.width
        item: modelData
        itemIndex: index
        count: root.tracks.length
        showAlbum: true
        badge: index === 0 && root.seed ? Translation.tr("Seed") : ""
        onActivated: MusicPlayer.playCollection(root.tracks, index, Translation.tr("Radio of %1").arg(root.origin))
    }

    component ExplainCard: Rectangle {
        id: card
        property string symbol: ""
        property string title: ""
        property string text: ""
        signal activated()
        readonly property bool focused: card.activeFocus && MusicStore.keyboardNav
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: col.implicitHeight + MusicStyle.explainCardPad * 2
        radius: MusicStyle.trackGroupRadius
        color: cardTap.pressed ? MusicStyle.colSurfaceHighest
            : hover.hovered || card.focused ? MusicStyle.colSurfaceHigh : MusicStyle.colLayer1
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: card.title
        Keys.onReturnPressed: card.activated()
        Keys.onSpacePressed: card.activated()
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        HoverHandler {
            id: hover
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            id: cardTap
            onTapped: card.activated()
        }
        MusicFocusRing {
            active: card.focused
            radiusValue: card.radius
        }
        ColumnLayout {
            id: col
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: MusicStyle.explainCardPad
            spacing: MusicStyle.gapTiny
            RowLayout {
                spacing: MusicStyle.gapSmall
                MusicIcon {
                    symbol: card.symbol
                    size: MusicStyle.iconSmall
                    color: MusicStyle.colPrimary
                }
                MusicText {
                    text: card.title
                    color: hover.hovered || card.focused ? MusicStyle.colPrimary : MusicStyle.colOnSurface
                    Behavior on color {
                        enabled: MusicStyle.animate
                        ColorAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    font.pixelSize: MusicStyle.textLabelSize
                    font.weight: MusicStyle.textSectionWeight
                }
            }
            MusicText {
                Layout.fillWidth: true
                text: card.text
                wrapMode: Text.Wrap
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gap
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.radio
            caption: Translation.tr("Radio")
            title: Translation.tr("Radio of %1").arg(root.origin)
            side: root.seed ? seedCard : null
        }
        Component {
            id: seedCard
            MusicFeatureCard {
                id: seedFeature
                readonly property var firstArtist: MusicNav.artistsOf(root.seed)[0] ?? null
                item: root.seed
                caption: Translation.tr("Seed")
                cover: MusicStyle.heroSeedCover
                color: MusicStyle.colPrimaryContainer
                foreground: MusicStyle.colOnPrimaryContainer
                subtitle: MusicNav.artistsOf(root.seed).map(a => a.name).join(", ")
                MusicButton {
                    visible: !!(seedFeature.firstArtist?.name)
                    kind: "onpc-soft"
                    symbol: "person"
                    label: seedFeature.firstArtist?.name || ""
                    onClicked: if (seedFeature.firstArtist) MusicNav.openArtist(seedFeature.firstArtist.name, seedFeature.firstArtist.id)
                }
            }
        }
        RowLayout {
            width: parent.width
            visible: root.tracks.length > 0
            spacing: MusicStyle.gap
            ExplainCard {
                symbol: "play_arrow"
                title: Translation.tr("Start radio")
                text: Translation.tr("Replaces the queue, starting from the seed.")
                onActivated: MusicPlayer.playCollection(root.tracks, 0, Translation.tr("Radio of %1").arg(root.origin))
            }
            ExplainCard {
                symbol: "queue_music"
                title: Translation.tr("Add to the current queue")
                text: Translation.tr("Adds the suggestions to the end of the queue without stopping what is playing.")
                onActivated: {
                    MusicPlayer.enqueueMany(root.tracks.slice(root.seed ? 1 : 0), false);
                }
            }
        }
        MusicQueryState {
            width: parent.width
            query: query
            emptyTitle: Translation.tr("No suggestions for this radio")
        }
    }
    footer: MusicListFooter {
        width: root.width
        query: query
        endText: ""
    }
}
