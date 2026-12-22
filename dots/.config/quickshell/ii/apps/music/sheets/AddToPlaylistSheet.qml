pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Add a song to one of your playlists (§10.2, quadro AdicionarPlaylist). Local name filter,
// "New playlist" stacks the edit sheet and adds to the new one. Never removes occurrences.
MusicSideSheet {
    id: root
    property var args: ({})
    readonly property var songs: args.items?.length ? Array.from(args.items) : args.item ? [args.item] : []
    readonly property var song: songs[0] || ({})
    readonly property bool several: songs.length > 1
    property var states: ({})      // playlistId → sending | added | failed
    property string filter: ""
    signal done()
    signal createRequested(var callback)

    title: Translation.tr("Add to playlist")
    owner: several ? Translation.tr("%1 songs").arg(songs.length) : song.title || ""
    symbol: "playlist_add"
    onCloseRequested: done()
    Keys.onEscapePressed: done()

    readonly property var sourcePlaylists: MusicSources.online ? MusicStore.playlists : MusicSources.playlists
    readonly property var targets: sourcePlaylists
        .map(p => Object.assign({}, p, { playlistId: p.playlistId || p.id || "" }))
        .filter(p => p.playlistId && p.playlistId !== "LM" && p.playlistId !== "SE" && !String(p.playlistId).startsWith("m3u:") && p.editable !== false)
        .filter(p => !filter || (p.title || "").toLowerCase().includes(filter.toLowerCase()))

    function setState(id, value) {
        const copy = Object.assign({}, states);
        copy[id] = value;
        states = copy;
    }
    function add(p) {
        setState(p.playlistId, "sending");
        MusicStore.addManyToPlaylist(p.playlistId, p.title, songs, result => {
            setState(p.playlistId, result.ok ? "added" : "failed");
            if (result.ok) MusicSelection.clear();
            if (result.failed > 0 && several) MusicStore.toast(Translation.tr("%1 songs could not be added").arg(result.failed), "error", "error", "", null);
            if (result.ok) MusicStore.toast(Translation.tr("Added to %1").arg(p.title), "playlist_add_check", "info", Translation.tr("View"), () => MusicNav.openPlaylist(p.title, p.playlistId));
        });
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: MusicStyle.trackRowHeight
        radius: MusicStyle.trackGroupRadius
        color: MusicStyle.colLayer2
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: MusicStyle.gap
            anchors.rightMargin: MusicStyle.gap
            spacing: MusicStyle.gap
            MusicCover {
                size: MusicStyle.trackCover
                radius: MusicStyle.radiusSmall
                url: root.song.thumbnail || ""
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                MusicText {
                    Layout.fillWidth: true
                    text: root.several ? Translation.tr("%1 songs").arg(root.songs.length) : root.song.title || ""
                    elide: Text.ElideRight
                    color: MusicStyle.colOnSurface
                    font.pixelSize: MusicStyle.textLabelSize
                    font.weight: MusicStyle.textLabelWeight
                }
                MusicArtistLinks {
                    visible: !root.several
                    Layout.fillWidth: true
                    artists: MusicNav.artistsOf(root.song)
                    color: MusicStyle.colSubtext
                    hoverColor: MusicStyle.colPrimary
                    pixelSize: MusicStyle.textSmallSize
                    weight: MusicStyle.textSmallWeight
                    onNavigated: root.done()
                }
            }
        }
    }
    MusicField {
        fill: MusicStyle.colFieldOnSheet
        Layout.fillWidth: true
        leadingSymbol: "search"
        placeholder: Translation.tr("Filter your playlists")
        onTextEdited: value => root.filter = value
    }
    MusicDashedButton {
        Layout.fillWidth: true
        symbol: "add"
        label: Translation.tr("New playlist")
        onClicked: root.createRequested(created => {
            if (MusicSources.online) MusicStore.loadPlaylists();
            const pid = created.playlistId || created.id || "";
            if (pid) root.add({ playlistId: pid, title: created.title });
        })
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: MusicStyle.rowGap
        Repeater {
            model: root.targets
            Rectangle {
                id: target
                required property var modelData
                required property int index
                readonly property string state: root.states[modelData.playlistId] || ""
                Layout.fillWidth: true
                implicitHeight: MusicStyle.trackRowHeight
                topLeftRadius: index === 0 ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
                topRightRadius: topLeftRadius
                bottomLeftRadius: index === root.targets.length - 1 ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
                bottomRightRadius: bottomLeftRadius
                color: state === "added" ? MusicStyle.colSecondaryContainer : MusicStyle.colLayer2
                TapHandler {
                    enabled: target.state === "failed"
                    onTapped: root.add(target.modelData)
                }
                HoverHandler {
                    enabled: target.state === "failed"
                    cursorShape: Qt.PointingHandCursor
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: MusicStyle.gap
                    anchors.rightMargin: MusicStyle.gap
                    spacing: MusicStyle.gap
                    MusicCover {
                        size: MusicStyle.trackCover
                        radius: MusicStyle.radiusSmall
                        url: target.modelData.thumbnail || ""
                        fallbackSymbol: "queue_music"
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        MusicText {
                            Layout.fillWidth: true
                            text: target.modelData.title || ""
                            elide: Text.ElideRight
                            color: target.state === "added" ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                            font.pixelSize: MusicStyle.textLabelSize
                            font.weight: MusicStyle.textLabelWeight
                        }
                        MusicText {
                            visible: text.length > 0
                            text: target.state === "added" ? Translation.tr("Added") : target.state === "failed" ? Translation.tr("Failed. Tap to try again.") : ""
                            color: target.state === "failed" ? MusicStyle.colError : MusicStyle.colOnSecondaryContainer
                            font.pixelSize: MusicStyle.textSmallSize
                        }
                    }
                    MusicIconButton {
                        visible: target.state === "" || target.state === "failed"
                        kind: target.state === "failed" ? "error" : "tonal"
                        symbol: target.state === "failed" ? "error" : "add"
                        label: Translation.tr("Add to %1").arg(target.modelData.title || "")
                        size: MusicStyle.buttonHeightSmall
                        onClicked: root.add(target.modelData)
                    }
                    MaterialLoadingIndicator {
                        visible: target.state === "sending"
                        loading: visible
                        implicitSize: MusicStyle.spinnerSmall
                        color: "transparent"
                        shapeColor: MusicStyle.colPrimary
                    }
                    MusicIcon {
                        visible: target.state === "added"
                        symbol: "check"
                        size: MusicStyle.iconSmall
                        color: MusicStyle.colPrimary
                    }
                }
            }
        }
    }

    footer: MusicButton {
        Layout.fillWidth: true
        kind: "filled"
        size: MusicStyle.heroActionSize
        label: Translation.tr("Done")
        onClicked: root.done()
    }
}
