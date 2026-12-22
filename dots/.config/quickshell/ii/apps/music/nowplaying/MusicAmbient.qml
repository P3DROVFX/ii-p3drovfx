pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Ambient mode: the cover, the song and its lyrics on the whole screen, nothing else until
// the pointer moves. Escape, F11 or the button leave it.
Rectangle {
    id: root
    signal closeRequested()
    readonly property var cur: MusicPlayer.current
    readonly property bool withLyrics: lyrics.showSynced && width >= MusicStyle.wideBreakpoint
    readonly property real coverSide: Math.min(height * 0.5, (withLyrics ? width * 0.36 : width * 0.6))
    property bool controlsShown: true
    // Covers the page, which stays drawn underneath: always opaque.
    color: Qt.rgba(MusicStyle.colBackground.r, MusicStyle.colBackground.g, MusicStyle.colBackground.b, 1)

    Timer { id: hide; interval: 3000; running: true; onTriggered: if (!controlsHover.hovered) root.controlsShown = false }
    MouseArea {
        id: area
        property point last: Qt.point(-1, -1)
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: root.controlsShown ? Qt.ArrowCursor : Qt.BlankCursor
        // A window appearing under the pointer also reports a position: only real motion counts.
        onPositionChanged: mouse => {
            const moved = last.x >= 0 && Math.abs(mouse.x - last.x) + Math.abs(mouse.y - last.y) > 3;
            if (moved || last.x < 0) last = Qt.point(mouse.x, mouse.y);
            if (!moved) return;
            root.controlsShown = true;
            hide.restart();
        }
        onClicked: { root.controlsShown = true; hide.restart(); }
        onDoubleClicked: root.closeRequested()
        onWheel: wheel => wheel.accepted = true
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: MusicStyle.ambientMargin
        spacing: MusicStyle.ambientMargin
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.alignment: Qt.AlignVCenter
            spacing: MusicStyle.gapHuge
            MusicCover {
                Layout.alignment: root.withLyrics ? Qt.AlignLeft : Qt.AlignHCenter
                size: root.coverSide
                url: root.cur?.coverUrl || root.cur?.thumbnail || ""
                shape: MusicPlayer.isPlaying ? "Cookie12Sided" : "Cookie4Sided"
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gapSmall
                MusicText {
                    Layout.fillWidth: true
                    text: root.cur?.title || Translation.tr("Nothing playing")
                    textFormat: Text.PlainText
                    horizontalAlignment: root.withLyrics ? Text.AlignLeft : Text.AlignHCenter
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    axes: MusicStyle.axesDisplay
                    color: MusicStyle.colPrimary
                    font.pixelSize: Math.max(MusicStyle.spotlightTitleSize, Math.min(root.height * 0.075, MusicStyle.ambientTitleMax))
                }
                MusicText {
                    Layout.fillWidth: true
                    text: root.cur?.artistsText || ""
                    textFormat: Text.PlainText
                    horizontalAlignment: root.withLyrics ? Text.AlignLeft : Text.AlignHCenter
                    elide: Text.ElideRight
                    color: MusicStyle.colOnSurfaceVariant
                    font.pixelSize: MusicStyle.immersiveSectionTitle
                    font.weight: MusicStyle.textSectionWeight
                }
            }
        }
        NowPlayingLyrics {
            id: lyrics
            visible: root.withLyrics
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            cleanStyle: true
            fadeColor: root.color
        }
    }

    MusicText {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: MusicStyle.gapHuge
        text: DateTime.time
        color: MusicStyle.colSubtext
        font.pixelSize: MusicStyle.immersiveSectionTitle
        font.weight: MusicStyle.textSectionWeight
        font.features: MusicStyle.tabular
    }

    Rectangle {
        id: controls
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: MusicStyle.gapHuge
        width: Math.min(MusicStyle.ambientControls, parent.width - MusicStyle.gapHuge * 2)
        height: MusicStyle.iconButtonMedium + MusicStyle.gapSmall * 2
        radius: height / 2
        color: MusicStyle.colFloatingSurface
        opacity: root.controlsShown || controlsHover.hovered ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration }
        }
        HoverHandler { id: controlsHover; onHoveredChanged: hide.restart() }
        RowLayout {
            anchors.fill: parent
            anchors.margins: MusicStyle.gapSmall
            spacing: MusicStyle.gapTiny
            MusicIconButton {
                symbol: "skip_previous"
                label: Translation.tr("Previous")
                size: MusicStyle.iconButtonMedium
                isEnabled: MusicPlayer.canPrevious
                onClicked: MusicPlayer.previous()
            }
            MusicIconButton {
                kind: "filled"
                symbol: MusicPlayer.isPlaying ? "pause" : "play_arrow"
                label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                size: MusicStyle.iconButtonMedium
                isEnabled: !!root.cur
                onClicked: MusicPlayer.togglePlay()
            }
            MusicIconButton {
                symbol: "skip_next"
                label: Translation.tr("Next")
                size: MusicStyle.iconButtonMedium
                onClicked: MusicPlayer.next()
            }
            MusicSeekBar {
                Layout.fillWidth: true
                Layout.leftMargin: MusicStyle.gap
                Layout.rightMargin: MusicStyle.gap
                positionMs: MusicPlayer.positionMs
                durationMs: MusicPlayer.durationMs
                playing: MusicPlayer.isPlaying && root.controlsShown
                onSeeked: ms => MusicPlayer.seek(ms)
            }
            MusicIconButton {
                symbol: "close_fullscreen"
                label: Translation.tr("Leave ambient mode")
                size: MusicStyle.iconButtonMedium
                onClicked: root.closeRequested()
            }
        }
    }
}
