pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.services
import qs.music
import "../ui"

// Two-colour animated mixing overlay for player bars, compact bars, mini player and docks.
// MixSplit paints the wavy GPU seam background; interactive controls sit directly on top
// so they always render crisply and receive real clicks/focus.
Item {
    id: root

    property var curTrack: MusicPlayer.current
    property var nextTrack: null
    property real cornerRadius: height / 2
    property bool showTransport: false
    property bool showArtists: true
    property bool showPercent: true
    property bool showExpand: false
    property real coverSize: Math.max(36, Math.min(60, height - 16))
    property real coverRadius: Math.round(coverSize / 3)
    property real padL: 10
    property real padR: 14
    property real textSize: height >= 72 ? 16 : 15
    signal expandRequested()

    readonly property bool mixing: MusicMix.playback.active && MusicMix.playback.inTransition
    readonly property real progress: root.mixing ? Math.max(0, Math.min(1, MusicMix.playback.transitionProgress)) : 0
    readonly property int pct: Math.round(root.progress * 100)
    readonly property string titleA: String(root.curTrack?.title || "")
    readonly property string artistA: String(root.curTrack?.artistsText || "")
    readonly property string titleB: String(root.nextTrack?.title || "")
    readonly property string artistB: String(root.nextTrack?.artistsText || "")
    readonly property color expandBg: Qt.rgba(MusicStyle.colOnTertiaryContainer.r, MusicStyle.colOnTertiaryContainer.g, MusicStyle.colOnTertiaryContainer.b, 0.14)

    function refreshNext(): void {
        const nxt = MusicPlayer.currentIndex + 1;
        if (nxt < 0 || nxt >= MusicPlayer.queue.count) {
            root.nextTrack = null;
            return;
        }
        const row = MusicPlayer.queue.get(nxt);
        root.nextTrack = row ? {
            videoId: row.videoId,
            title: row.title,
            artistsText: row.artistsText || "",
            coverUrl: row.coverUrl || row.thumbnail || ""
        } : null;
    }

    Component.onCompleted: root.refreshNext()
    Connections {
        target: MusicPlayer
        function onCurrentIndexChanged() { Qt.callLater(root.refreshNext); }
        function onQueueVersionChanged() { Qt.callLater(root.refreshNext); }
    }
    Connections {
        target: MusicPlayer.queue
        function onCountChanged() { Qt.callLater(root.refreshNext); }
        function onRowsMoved() { Qt.callLater(root.refreshNext); }
        function onDataChanged() { Qt.callLater(root.refreshNext); }
    }

    visible: opacity > 0.01
    opacity: root.mixing ? 1.0 : 0.0
    Behavior on opacity {
        enabled: MusicStyle.animate
        NumberAnimation { duration: MusicStyle.motionFast.duration }
    }

    // Intercept clicks on background so underlying bar controls do not fire during mixing.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onWheel: wheel => wheel.accepted = true
        onClicked: mouse => {
            if (mouse.button === Qt.LeftButton)
                MusicMix.playback.djDeckOpen = true;
        }
    }

    MixSplit {
        id: split
        anchors.fill: parent
        cornerRadius: root.cornerRadius
        idlePosition: root.showTransport ? 0.92 : 0.88
        progress: root.mixing ? root.progress : 0.43
        running: root.mixing && MusicPlayer.isPlaying
        waveAmplitude: height >= 72 ? 6.0 : 5.0
        waveLength: 10.0
        deckAColor: MusicStyle.colPrimaryContainer
        deckBColor: MusicStyle.colTertiaryContainer
    }

    // Deck A content (left side of seam)
    Item {
        id: deckAItem
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Math.max(0, Math.min(root.width, split.seamX - (root.showPercent ? 52 : 6)))
        clip: true

        Row {
            anchors.left: parent.left
            anchors.leftMargin: root.padL
            anchors.verticalCenter: parent.verticalCenter
            spacing: root.height >= 72 ? 12 : 10

            MusicCover {
                anchors.verticalCenter: parent.verticalCenter
                size: root.coverSize
                radius: root.coverRadius
                url: root.curTrack?.coverUrl || root.curTrack?.thumbnail || ""
                fallbackBackground: MusicStyle.colOnPrimaryContainerSoft
                fallbackColor: MusicStyle.colOnPrimaryContainer
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: root.showTransport
                    ? Math.max(60, Math.min(180, deckAItem.width - root.padL - root.coverSize - 190))
                    : Math.max(40, deckAItem.width - root.padL - root.coverSize - 26)
                spacing: 0

                MusicText {
                    width: parent.width
                    text: root.titleA
                    font.pixelSize: root.textSize
                    font.weight: 700
                    lineHeightMode: Text.FixedHeight
                    lineHeight: root.height >= 72 ? 22 : 18
                    color: MusicStyle.colOnPrimaryContainer
                    elide: Text.ElideRight
                }

                MusicText {
                    width: parent.width
                    visible: root.showArtists && text.length > 0
                    text: root.artistA
                    font.pixelSize: 13
                    font.weight: 450
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 18
                    color: MusicStyle.colOnPrimaryContainer
                    elide: Text.ElideRight
                }
            }

            Row {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.showTransport
                spacing: 4

                AbstractButton {
                    id: ovPrevBtn
                    width: 44; height: 44; padding: 0
                    anchors.verticalCenter: parent.verticalCenter
                    enabled: MusicPlayer.canPrevious
                    Accessible.name: Translation.tr("Previous")
                    onClicked: MusicPlayer.previous()
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 22
                        color: ovPrevBtn.hovered ? MusicStyle.colOnPrimaryContainerSoft : "transparent"
                    }
                    contentItem: Item {
                        MusicIcon {
                            anchors.centerIn: parent
                            symbol: "skip_previous"
                            size: 26
                            filled: true
                            color: MusicStyle.colOnPrimaryContainer
                        }
                    }
                }

                AbstractButton {
                    id: ovPlayBtn
                    width: 56; height: 56; padding: 0
                    anchors.verticalCenter: parent.verticalCenter
                    Accessible.name: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                    onClicked: MusicPlayer.togglePlay()
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 18
                        color: MusicStyle.colOnPrimaryContainer
                    }
                    contentItem: Item {
                        MusicIcon {
                            anchors.centerIn: parent
                            symbol: MusicPlayer.isPlaying ? "pause" : "play_arrow"
                            size: 30
                            filled: true
                            color: MusicStyle.colPrimaryContainer
                        }
                    }
                }

                AbstractButton {
                    id: ovNextBtn
                    width: 44; height: 44; padding: 0
                    anchors.verticalCenter: parent.verticalCenter
                    enabled: MusicPlayer.canNext
                    Accessible.name: Translation.tr("Next")
                    onClicked: MusicPlayer.next()
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 22
                        color: ovNextBtn.hovered ? MusicStyle.colOnPrimaryContainerSoft : "transparent"
                    }
                    contentItem: Item {
                        MusicIcon {
                            anchors.centerIn: parent
                            symbol: "skip_next"
                            size: 26
                            filled: true
                            color: MusicStyle.colOnPrimaryContainer
                        }
                    }
                }
            }
        }
    }

    // Deck B content (right side of seam)
    Item {
        id: deckBItem
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Math.max(0, Math.min(root.width, root.width - split.seamX - (root.showPercent ? 52 : 6)))
        clip: true

        Row {
            anchors.right: parent.right
            anchors.rightMargin: root.padR
            anchors.verticalCenter: parent.verticalCenter
            spacing: root.height >= 72 ? 12 : 10

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(40, Math.min(200, deckBItem.width - root.padR - root.coverSize - (root.showExpand ? 64 : 26)))
                spacing: 0

                MusicText {
                    width: parent.width
                    horizontalAlignment: Text.AlignRight
                    text: root.titleB
                    font.pixelSize: root.textSize
                    font.weight: 700
                    lineHeightMode: Text.FixedHeight
                    lineHeight: root.height >= 72 ? 22 : 18
                    color: MusicStyle.colOnTertiaryContainer
                    elide: Text.ElideRight
                }

                MusicText {
                    width: parent.width
                    visible: root.showArtists && text.length > 0
                    horizontalAlignment: Text.AlignRight
                    text: root.artistB
                    font.pixelSize: 13
                    font.weight: 450
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 18
                    color: MusicStyle.colOnTertiaryContainer
                    elide: Text.ElideRight
                }
            }

            MusicCover {
                anchors.verticalCenter: parent.verticalCenter
                size: root.coverSize
                radius: root.coverRadius
                url: root.nextTrack?.coverUrl || root.nextTrack?.thumbnail || ""
                fallbackBackground: root.expandBg
                fallbackColor: MusicStyle.colOnTertiaryContainer
            }

            AbstractButton {
                id: ovExpandBtn
                visible: root.showExpand
                width: 44; height: 44; padding: 0
                anchors.verticalCenter: parent.verticalCenter
                Accessible.name: Translation.tr("Expand")
                onClicked: root.expandRequested()
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle {
                    radius: 22
                    color: ovExpandBtn.hovered ? MusicStyle.colTertiaryContainerHover : root.expandBg
                }
                contentItem: Item {
                    MusicIcon {
                        anchors.centerIn: parent
                        symbol: "expand_less"
                        size: 22
                        filled: MusicStyle.mixIconFilled
                        color: MusicStyle.colOnTertiaryContainer
                    }
                }
            }
        }
    }

    // Center floating percentage pill (opens Live Desk)
    AbstractButton {
        id: pctBtn
        visible: root.showPercent
        width: 96
        height: 48
        padding: 0
        anchors.verticalCenter: parent.verticalCenter
        x: Math.max(8, Math.min(root.width - width - 8, split.seamX - width / 2))
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        activeFocusOnTab: visible
        Accessible.name: Translation.tr("Mixing, %1%. Open live desk").arg(root.pct)
        onClicked: MusicMix.playback.djDeckOpen = true
        HoverHandler { cursorShape: Qt.PointingHandCursor }

        background: Rectangle {
            radius: 18
            color: pctBtn.hovered ? MusicStyle.colLayer1 : MusicStyle.colBackground
            Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: 150 } }
            MusicFocusRing { active: pctBtn.visualFocus; radiusValue: 18 }
        }

        contentItem: Item {
            MusicText {
                anchors.centerIn: parent
                text: root.pct + "%"
                font.pixelSize: 22
                axes: MusicStyle.axesMixTitle
                font.features: MusicStyle.tabular
                color: MusicStyle.colPrimary
            }
        }
    }
}
