pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music
import "../mix/ui"

// Shared top bar and bottom transport chrome for the Mix full-page Now Playing screens
// (NowPlayingMixQueue, NowPlayingMixLyrics).
Item {
    id: root

    required property var np
    property string activeTab: ""          // "" | "lyrics" | "queue"
    signal tabPicked(string tab)

    property color deckColor: MusicStyle.colPrimaryContainer
    property color inkColor: MusicStyle.colOnPrimaryContainer
    property bool visualOnly: false
    property bool hideLeftChrome: false

    readonly property color pc: root.deckColor
    readonly property color onpc: root.inkColor
    readonly property color pillBg: MusicStyle.mixDark(root.pc, 0.82)
    readonly property color pillHover: MusicStyle.mixDark(root.pc, 0.74)
    readonly property color pillActive: MusicStyle.mixDark(root.pc, 0.66)
    readonly property bool compact: width < 700
    readonly property bool canLike: root.np?.canLike ?? false
    readonly property string volumeIcon: MusicPlayer.muted || MusicPlayer.volume <= 0.001
        ? "volume_off" : MusicPlayer.volume < 0.5 ? "volume_down" : "volume_up"

    readonly property string originTitle: {
        const pid = MusicMix.playback.activePlaylistId || "";
        if (pid) {
            const list = MusicStore.playlists || [];
            for (let i = 0; i < list.length; i++) {
                if (String(list[i]?.playlistId || list[i]?.id || "") === pid && list[i]?.title) {
                    return String(list[i].title);
                }
            }
        }
        return root.np?.originLabel || Translation.tr("Queue");
    }

    // ── Top bar ──────────────────────────────────────────────────────────────
    Item {
        id: topBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: root.compact ? 16 : 32
        anchors.rightMargin: root.compact ? 16 : 32
        anchors.topMargin: 20
        height: 48

        RowLayout {
            anchors.fill: parent
            spacing: 8

            // Collapse button
            RippleButton {
                id: closeBtn
                opacity: root.hideLeftChrome ? 0 : 1
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                buttonRadius: 24
                colBackground: root.pillBg
                colBackgroundHover: root.pillHover
                colRipple: root.pillActive
                Accessible.name: Translation.tr("Collapse")
                onClicked: MusicStore.nowPlayingOpen = false
                contentItem: MusicIcon {
                    anchors.centerIn: parent
                    symbol: "expand_more"
                    filled: MusicStyle.mixIconFilled
                    size: 24
                    color: root.onpc
                }
                MusicToolTip { text: Translation.tr("Collapse") }
                MusicFocusRing { target: closeBtn; radiusValue: 24; ringColor: root.onpc }
            }

            // Playing from label
            Item {
                Layout.leftMargin: 6
                visible: !root.compact
                opacity: root.hideLeftChrome ? 0 : 1
                implicitWidth: originCol.implicitWidth
                implicitHeight: originCol.implicitHeight
                Column {
                    id: originCol
                    spacing: 0
                    MusicText {
                        text: Translation.tr("Playing from")
                        font.pixelSize: 13
                        font.weight: 600
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 16
                        color: root.onpc
                    }
                    MusicText {
                        text: root.originTitle
                        font.pixelSize: 16
                        font.weight: 700
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 20
                        color: root.onpc
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, Math.max(80, topBar.width - 420))
                    }
                }
                MouseArea {
                    enabled: root.np?.canOpenOrigin ?? false
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const target = MusicNav.sourceTargetOf(root.np?.cur);
                        if (target) {
                            MusicStore.nowPlayingOpen = false;
                            MusicNav.go(target.page, target.params || {});
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Segmented tabs: Lyrics / Queue / Desk
            Row {
                spacing: MusicStyle.mixGroupGap

                Repeater {
                    model: [
                        { id: "lyrics", label: Translation.tr("Song lyrics"), icon: "lyrics", first: true, last: false },
                        { id: "queue", label: Translation.tr("Queue"), icon: "queue_music", first: false, last: false },
                        { id: "desk", label: Translation.tr("Desk"), icon: "instant_mix", first: false, last: true }
                    ]

                    delegate: RippleButton {
                        id: tabBtn
                        required property var modelData
                        readonly property bool selected: root.activeTab === modelData.id
                        readonly property real outerR: 24
                        readonly property real innerR: 8
                        width: tabRow.implicitWidth + (root.compact ? 24 : 36)
                        height: 48
                        topLeftRadius: selected || modelData.first ? outerR : innerR
                        bottomLeftRadius: selected || modelData.first ? outerR : innerR
                        topRightRadius: selected || modelData.last ? outerR : innerR
                        bottomRightRadius: selected || modelData.last ? outerR : innerR
                        colBackground: selected ? root.onpc : root.pillBg
                        colBackgroundHover: selected ? root.onpc : root.pillHover
                        colRipple: selected ? Qt.rgba(root.pc.r, root.pc.g, root.pc.b, 0.16) : root.pillActive
                        Accessible.name: modelData.label
                        Accessible.checkable: true
                        Accessible.checked: selected
                        onClicked: {
                            if (modelData.id === "desk") {
                                MusicMix.playback.npDeskOpen = true;
                                root.tabPicked("");
                            } else {
                                root.tabPicked(selected ? "" : modelData.id);
                            }
                        }

                        Behavior on topLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                        Behavior on bottomLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                        Behavior on topRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                        Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                        Behavior on colBackground { enabled: MusicStyle.animate; ColorAnimation { duration: MusicStyle.motionFast.duration } }

                        Row {
                            id: tabRow
                            anchors.centerIn: parent
                            spacing: 8
                            MusicIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                symbol: tabBtn.modelData.icon
                                filled: MusicStyle.mixIconFilled
                                size: 20
                                color: tabBtn.selected ? root.pc : root.onpc
                            }
                            MusicText {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !root.compact
                                text: tabBtn.modelData.label
                                font.pixelSize: 15
                                font.weight: 650
                                lineHeightMode: Text.FixedHeight
                                lineHeight: 20
                                color: tabBtn.selected ? root.pc : root.onpc
                            }
                        }
                        MusicFocusRing { target: tabBtn; radiusValue: 24; ringColor: root.onpc }
                    }
                }
            }
        }
    }

    // ── Bottom transport & actions ───────────────────────────────────────────
    Item {
        id: bottomBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: root.compact ? 16 : 32
        anchors.rightMargin: root.compact ? 16 : 32
        anchors.bottomMargin: 24
        height: 72

        // Left: Prev / Play-Pause / Next
        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            RippleButton {
                id: prevBtn
                width: root.compact ? 56 : 80
                height: 72
                topLeftRadius: 36
                bottomLeftRadius: 36
                topRightRadius: 14
                bottomRightRadius: 14
                colBackground: root.pillBg
                colBackgroundHover: root.pillHover
                colRipple: root.pillActive
                Accessible.name: Translation.tr("Previous")
                onClicked: MusicPlayer.previous()
                contentItem: MusicIcon {
                    anchors.centerIn: parent
                    symbol: "skip_previous"
                    filled: true
                    size: 32
                    color: root.onpc
                }
                MusicFocusRing { target: prevBtn; radiusValue: 24; ringColor: root.onpc }
            }

            RippleButton {
                id: playBtn
                width: root.compact ? 96 : 128
                height: 72
                buttonRadius: MusicPlayer.isPlaying ? 26 : 36
                colBackground: root.onpc
                colBackgroundHover: Qt.rgba(root.onpc.r, root.onpc.g, root.onpc.b, 0.92)
                colRipple: Qt.rgba(root.pc.r, root.pc.g, root.pc.b, 0.16)
                Accessible.name: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                onClicked: MusicPlayer.togglePlay()
                Behavior on buttonRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
                contentItem: MusicIcon {
                    anchors.centerIn: parent
                    symbol: MusicPlayer.isPlaying ? "pause" : "play_arrow"
                    filled: true
                    size: 38
                    color: root.pc
                }
                MusicFocusRing { target: playBtn; radiusValue: playBtn.buttonRadius; ringColor: root.onpc }
            }

            RippleButton {
                id: nextBtn
                width: root.compact ? 56 : 80
                height: 72
                topLeftRadius: 14
                bottomLeftRadius: 14
                topRightRadius: 36
                bottomRightRadius: 36
                colBackground: root.pillBg
                colBackgroundHover: root.pillHover
                colRipple: root.pillActive
                Accessible.name: Translation.tr("Next")
                onClicked: MusicPlayer.next()
                contentItem: MusicIcon {
                    anchors.centerIn: parent
                    symbol: "skip_next"
                    filled: true
                    size: 32
                    color: root.onpc
                }
                MusicFocusRing { target: nextBtn; radiusValue: 24; ringColor: root.onpc }
            }
        }

        // Right: Like / Shuffle / Repeat / Volume
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: MusicStyle.mixGroupGap

            RippleButton {
                id: likeBtn
                readonly property bool active: MusicStore.likeState(MusicPlayer.current) === "yes"
                width: root.compact ? 44 : 52
                height: 52
                topLeftRadius: 26
                bottomLeftRadius: 26
                topRightRadius: active ? 26 : 8
                bottomRightRadius: active ? 26 : 8
                colBackground: active ? root.onpc : root.pillBg
                colBackgroundHover: active ? root.onpc : root.pillHover
                colRipple: root.pillActive
                enabled: root.canLike
                opacity: enabled ? 1 : 0.45
                Accessible.name: active ? Translation.tr("Remove from liked") : Translation.tr("Like")
                onClicked: if (MusicPlayer.current) MusicStore.toggleLike(MusicPlayer.current)
                Behavior on topRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
                Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
                contentItem: MusicIcon {
                    anchors.centerIn: parent
                    symbol: "favorite"
                    filled: likeBtn.active ? true : MusicStyle.mixIconFilled
                    size: 24
                    color: likeBtn.active ? root.pc : root.onpc
                }
                MusicFocusRing { target: likeBtn; radiusValue: 24; ringColor: root.onpc }
            }

            RippleButton {
                id: shuffleBtn
                readonly property bool active: Boolean(MusicPlayer.shuffled)
                width: root.compact ? 44 : 52
                height: 52
                buttonRadius: active ? 26 : 8
                colBackground: active ? root.onpc : root.pillBg
                colBackgroundHover: active ? root.onpc : root.pillHover
                colRipple: root.pillActive
                Accessible.name: Translation.tr("Shuffle")
                Accessible.checkable: true
                Accessible.checked: active
                onClicked: MusicPlayer.toggleShuffle()
                Behavior on buttonRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
                contentItem: MusicIcon {
                    anchors.centerIn: parent
                    symbol: "shuffle"
                    filled: MusicStyle.mixIconFilled
                    size: 24
                    color: shuffleBtn.active ? root.pc : root.onpc
                }
                MusicFocusRing { target: shuffleBtn; radiusValue: 24; ringColor: root.onpc }
            }

            RippleButton {
                id: repeatBtn
                readonly property string mode: MusicPlayer.repeatMode || "off"
                readonly property bool active: mode !== "off"
                width: root.compact ? 44 : 52
                height: 52
                buttonRadius: active ? 26 : 8
                colBackground: active ? root.onpc : root.pillBg
                colBackgroundHover: active ? root.onpc : root.pillHover
                colRipple: root.pillActive
                Accessible.name: Translation.tr("Repeat")
                onClicked: MusicPlayer.cycleRepeat()
                Behavior on buttonRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
                contentItem: MusicIcon {
                    anchors.centerIn: parent
                    symbol: repeatBtn.mode === "one" ? "repeat_one" : "repeat"
                    filled: MusicStyle.mixIconFilled
                    size: 24
                    color: repeatBtn.active ? root.pc : root.onpc
                }
                MusicFocusRing { target: repeatBtn; radiusValue: 24; ringColor: root.onpc }
            }

            RippleButton {
                id: volBtn
                width: root.compact ? 44 : 52
                height: 52
                topLeftRadius: 8
                bottomLeftRadius: 8
                topRightRadius: 26
                bottomRightRadius: 26
                colBackground: volPop.opened ? root.onpc : root.pillBg
                colBackgroundHover: volPop.opened ? root.onpc : root.pillHover
                colRipple: root.pillActive
                Accessible.name: Translation.tr("Volume")
                onClicked: volPop.opened = !volPop.opened
                contentItem: MusicIcon {
                    anchors.centerIn: parent
                    symbol: root.volumeIcon
                    filled: MusicStyle.mixIconFilled
                    size: 24
                    color: volPop.opened ? root.pc : root.onpc
                }
                MusicFocusRing { target: volBtn; radiusValue: 24; ringColor: root.onpc }
            }
        }
    }

    MixPopover {
        id: volPop
        opened: false
        anchorItem: volBtn
        cardWidth: 240
        onClosed: opened = false

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            MusicIconButton {
                symbol: root.volumeIcon
                label: MusicPlayer.muted ? Translation.tr("Unmute") : Translation.tr("Mute")
                size: 32
                iconPx: 20
                onClicked: MusicPlayer.toggleMute()
            }
            Item {
                id: volTrack
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 6
                    radius: 3
                    color: MusicStyle.colSurfaceHighest
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width * (MusicPlayer.muted ? 0 : Math.max(0, Math.min(1, MusicPlayer.volume)))
                    height: 6
                    radius: 3
                    color: MusicStyle.colPrimary
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Math.max(0, Math.min(parent.width - 14,
                        parent.width * (MusicPlayer.muted ? 0 : Math.max(0, Math.min(1, MusicPlayer.volume))) - 7))
                    width: 14
                    height: 14
                    radius: 7
                    color: MusicStyle.colPrimary
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    function apply(mx): void {
                        const v = Math.max(0, Math.min(1, mx / Math.max(1, width)));
                        MusicPlayer.setVolume(v);
                    }
                    onPressed: mouse => apply(mouse.x)
                    onPositionChanged: mouse => { if (pressed) apply(mouse.x); }
                }
            }
            MusicText {
                text: Math.round((MusicPlayer.muted ? 0 : MusicPlayer.volume) * 100) + "%"
                font.pixelSize: 12
                font.weight: 650
                color: MusicStyle.colOnSurface
                Layout.preferredWidth: 34
                horizontalAlignment: Text.AlignRight
            }
        }
    }
}
