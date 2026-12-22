pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// The user's own things (§9.2): their liked songs as one tertiary block (mosaic of the
// latest likes, the newest three named, play/shuffle) beside their playlists as tiles.
// Narrow windows stack the two.
GridLayout {
    id: root
    property bool narrow: false
    property var liked: MusicStore.taste.liked
    function likedContinuation() {
        if (!MusicSources.online || !MusicStore.tasteData.likedHasMore) return null;
        return {
            params: { op: "page", section: "liked", limit: 50 },
            cursor: MusicStore.tasteData.likedCursor || "",
            hasMore: true,
            filter: t => MusicStore.likeState(t) !== "no"
        };
    }
    // Library playlists minus the liked-songs one (it has its own block).
    readonly property var playlists: (MusicStore.playlists || []).filter(p => p.id && p.id !== "LM")
        .slice(0, MusicStyle.yoursPlaylists)
        .map(p => ({ type: "playlist", title: p.title, playlistId: p.id, thumbnail: p.coverUrl || "" }))

    columns: narrow || width < MusicStyle.yoursTwoColumnMin || playlists.length === 0 || liked.length === 0 ? 1 : 2
    columnSpacing: MusicStyle.gap
    rowSpacing: MusicStyle.gap

    // ── Liked songs ─────────────────────────────────────────────────────────
    Rectangle {
        id: likedBlock
        visible: root.liked.length > 0
        Layout.fillWidth: true
        Layout.preferredWidth: MusicStyle.yoursLikedRatio
        Layout.fillHeight: true
        implicitHeight: likedRow.implicitHeight + MusicStyle.tasteHeroPad * 2
        radius: MusicStyle.radiusHuge
        color: MusicStyle.colTertiaryContainer

        RowLayout {
            id: likedRow
            anchors.fill: parent
            anchors.margins: MusicStyle.tasteHeroPad
            spacing: MusicStyle.tasteHeroPad

            MusicCoverComposite {
                Layout.alignment: Qt.AlignVCenter
                size: MusicStyle.yoursMosaic
                urls: root.liked.slice(0, 4).map(t => t.thumbnail || "")
                scale: likedMosaicHover.hovered || likedTitleHover.hovered ? 1.025 : 1
                Behavior on scale {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }
                HoverHandler { id: likedMosaicHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: MusicNav.go("liked") }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.alignment: Qt.AlignVCenter
                spacing: MusicStyle.gapTiny

                MusicDockCaption {
                    Layout.fillWidth: true
                    text: Translation.tr("Your likes")
                    tint: MusicStyle.colOnTertiaryContainer
                }
                MusicText {
                    id: likedTitle
                    Layout.fillWidth: true
                    text: Translation.tr("Liked songs")
                    axes: MusicStyle.axesDisplay
                    color: MusicStyle.colOnTertiaryContainer
                    opacity: likedTitleHover.hovered || likedMosaicHover.hovered ? 0.88 : 1
                    Behavior on opacity {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    font.pixelSize: MusicStyle.spotlightTitleSize
                    elide: Text.ElideRight
                    HoverHandler { id: likedTitleHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: MusicNav.go("liked") }
                    MusicTapTarget { label: Translation.tr("Liked songs"); role: Accessible.Link; onActivated: MusicNav.go("liked") }

                    MusicLinkUnderline {
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        active: likedTitleHover.hovered || likedMosaicHover.hovered
                        activeOpacity: 0.85
                        lineWidth: Math.min(likedTitle.paintedWidth, likedTitle.width)
                        thickness: 2
                        color: MusicStyle.colOnTertiaryContainer
                    }
                }
                // The newest likes, by name: what this block is about at a glance.
                Repeater {
                    model: root.liked.slice(0, MusicStyle.yoursLikedNames)
                    MusicText {
                        id: likedName
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        // A sequence wrapper here, not an Array: test length, not isArray.
                        readonly property var firstArtist: modelData.artists?.length ? modelData.artists[0] : ""
                        readonly property string artistName: typeof firstArtist === "string" ? firstArtist : (firstArtist?.name || "")
                        text: modelData.title + (artistName ? " · " + artistName : "")
                        elide: Text.ElideRight
                        color: MusicStyle.colOnTertiaryContainer
                        opacity: likedNameHover.hovered ? 1 : 0.8
                        Behavior on opacity {
                            enabled: MusicStyle.animate
                            NumberAnimation { duration: MusicStyle.motionFast.duration }
                        }
                        font.pixelSize: MusicStyle.textBodySize
                        font.weight: likedName.index === 0 ? Font.DemiBold : Font.Normal
                        HoverHandler { id: likedNameHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: MusicPlayer.playCollection(root.liked, likedName.index, Translation.tr("Liked songs"), "liked", "LM", root.likedContinuation()) }
                        MusicTapTarget { label: likedName.text; onActivated: MusicPlayer.playCollection(root.liked, likedName.index, Translation.tr("Liked songs"), "liked", "LM", root.likedContinuation()) }

                        MusicLinkUnderline {
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            active: likedNameHover.hovered
                            activeOpacity: 0.8
                            lineWidth: Math.min(likedName.paintedWidth, likedName.width)
                            thickness: 1
                            color: MusicStyle.colOnTertiaryContainer
                        }
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: MusicStyle.gapSmall
                    spacing: MusicStyle.gapSmall
                    MusicButton {
                        kind: "filled"
                        symbol: "play_arrow"
                        label: Translation.tr("Play")
                        onClicked: MusicPlayer.playCollection(root.liked, 0, Translation.tr("Liked songs"), "liked", "LM", root.likedContinuation())
                    }
                    MusicIconButton {
                        symbol: "shuffle"
                        label: Translation.tr("Shuffle")
                        kind: "tonal"
                        onClicked: MusicPlayer.playShuffled(root.liked, Translation.tr("Liked songs"), "liked", "LM", root.likedContinuation())
                    }
                }
            }
        }
    }

    // ── Your playlists ──────────────────────────────────────────────────────
    ColumnLayout {
        visible: root.playlists.length > 0
        Layout.fillWidth: true
        Layout.preferredWidth: 1 - MusicStyle.yoursLikedRatio
        Layout.alignment: Qt.AlignTop
        spacing: MusicStyle.sectionHeadGap

        MusicSectionHead {
            Layout.fillWidth: true
            title: Translation.tr("Your playlists")
            MusicButton {
                kind: "text"
                label: Translation.tr("See all")
                onClicked: MusicNav.go("library")
            }
        }
        GridLayout {
            Layout.fillWidth: true
            columns: root.narrow || root.width < MusicStyle.yoursTilesTwoMin ? 1 : 2
            columnSpacing: MusicStyle.tileGap
            rowSpacing: MusicStyle.tileGap
            Repeater {
                model: root.playlists
                MusicTile {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    item: modelData
                    list: root.playlists
                    itemIndex: index
                    sourceName: Translation.tr("Your playlists")
                }
            }
        }
    }
}
