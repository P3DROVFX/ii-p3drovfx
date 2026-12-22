import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Actions for the picked tracks. Floats over the page while something is selected.
Rectangle {
    id: root
    readonly property bool shown: MusicSelection.active && !MusicStore.nowPlayingOpen
    readonly property bool tight: parent.width < MusicStyle.narrowBreakpoint
    readonly property var picked: MusicSelection.playable
    readonly property bool canPlaylist: MusicSelection.source === MusicSources.current
        && (MusicSources.online ? MusicStore.signedIn : MusicSources.canRemoteMutate(MusicSources.current))
    readonly property bool removable: MusicSelection.active && MusicSelection.items.every(t => t.ownPlaylistId)
    property real progress: shown ? 1 : 0
    Behavior on progress {
        enabled: MusicStyle.animate
        NumberAnimation {
            duration: MusicStyle.motion.duration
            easing.type: MusicStyle.motion.type
            easing.bezierCurve: MusicStyle.motion.bezierCurve
        }
    }
    visible: progress > 0
    opacity: Math.min(1, progress)
    transform: Translate { y: (1 - root.progress) * MusicStyle.gapHuge }
    implicitWidth: row.implicitWidth + MusicStyle.gapSmall * 2
    implicitHeight: MusicStyle.iconButtonMedium + MusicStyle.gapSmall * 2
    radius: height / 2
    color: MusicStyle.colFloatingSurface
    Accessible.role: Accessible.ToolBar
    Accessible.name: Translation.tr("Selected songs")
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = true }

    function act(fn): void {
        fn();
        MusicSelection.clear();
    }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: MusicStyle.gapTiny
        MusicIconButton {
            symbol: "close"
            label: Translation.tr("Clear selection")
            size: MusicStyle.iconButtonMedium
            onClicked: MusicSelection.clear()
        }
        MusicText {
            Layout.rightMargin: MusicStyle.gapSmall
            text: root.tight ? String(MusicSelection.count)
                : MusicSelection.count === 1 ? Translation.tr("1 selected") : Translation.tr("%1 selected").arg(MusicSelection.count)
            color: MusicStyle.colOnSurface
            font.pixelSize: MusicStyle.textLabelSize
            font.weight: MusicStyle.textLabelWeight
            font.features: MusicStyle.tabular
        }
        MusicButton {
            kind: "filled"
            size: MusicStyle.iconButtonMedium
            symbol: "play_arrow"
            label: root.tight ? "" : Translation.tr("Play")
            tooltip: Translation.tr("Play")
            isEnabled: root.picked.length > 0
            onClicked: root.act(() => MusicPlayer.playCollection(root.picked, 0, Translation.tr("Selected songs")))
        }
        MusicIconButton {
            symbol: "queue_play_next"
            label: Translation.tr("Play next")
            size: MusicStyle.iconButtonMedium
            isEnabled: root.picked.length > 0
            onClicked: root.act(() => MusicPlayer.enqueueMany(root.picked, true))
        }
        MusicIconButton {
            symbol: "add_to_queue"
            label: Translation.tr("Add to queue")
            size: MusicStyle.iconButtonMedium
            isEnabled: root.picked.length > 0
            onClicked: root.act(() => MusicPlayer.enqueueMany(root.picked, false))
        }
        MusicIconButton {
            visible: root.canPlaylist
            symbol: "playlist_add"
            label: Translation.tr("Add to playlist")
            size: MusicStyle.iconButtonMedium
            onClicked: MusicStore.openSheet("addToPlaylist", { items: MusicSelection.items })
        }
        MusicIconButton {
            visible: MusicStore.caps.like && root.canPlaylist
            symbol: "favorite"
            label: Translation.tr("Like")
            size: MusicStyle.iconButtonMedium
            onClicked: root.act(() => MusicSelection.items.filter(t => MusicStore.likeState(t) !== "yes").forEach(t => MusicStore.toggleLike(t)))
        }
        MusicIconButton {
            visible: root.removable
            symbol: "playlist_remove"
            label: Translation.tr("Remove from this playlist")
            size: MusicStyle.iconButtonMedium
            onClicked: root.act(() => MusicStore.removeManyFromPlaylist(MusicSelection.items))
        }
    }
}
