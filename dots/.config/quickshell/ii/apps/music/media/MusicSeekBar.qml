import QtQuick
import QtQuick.Controls.Material
import qs.modules.common.widgets
import qs.services
import qs.music

Item {
    id: root

    property real positionMs: 0
    property real durationMs: 0
    property bool playing: false
    property bool flat: false
    // Colours for surfaces with their own scheme (cover Now Playing). The wave leaves a gap
    // where the handle sits, so the handle is always drawn there.
    property color indicatorColor: MusicStyle.colPrimary
    property color trackColor: MusicStyle.colOutline
    property bool showHandle: true
    property real handleWidth: MusicStyle.playerHandleWidth
    property real handleHeight: MusicStyle.playerHandleHeight
    property real strokeWidth: root.flat ? MusicStyle.playerSeekFlatStroke : MusicStyle.playerSeekStroke
    property real wavelength: MusicStyle.playerSeekWavelength
    property real amplitude: root.flat ? 0 : MusicStyle.playerSeekAmplitude
    // Optional scheduled DJ mix start marker (in ms); -1 disables indicator cleanly.
    property real mixMarkerMs: -1
    property real mixDurationMs: 0

    property bool scrubbing: false
    property real scrubRatio: 0

    readonly property bool hasDuration: root.durationMs > 0
    readonly property bool hasMixMarker: root.hasDuration
        && root.mixMarkerMs >= 0
        && root.mixMarkerMs < root.durationMs - 100
    readonly property real mixStartRatio: root.hasMixMarker
        ? Math.max(0, Math.min(1, root.mixMarkerMs / root.durationMs)) : -1
    readonly property real mixEndRatio: root.hasMixMarker && root.mixDurationMs > 0
        ? Math.max(root.mixStartRatio, Math.min(1, (root.mixMarkerMs + root.mixDurationMs) / root.durationMs))
        : root.mixStartRatio
    readonly property real ratio: root.scrubbing
        ? root.scrubRatio
        : (root.hasDuration ? Math.max(0, Math.min(1, root.positionMs / root.durationMs)) : 0)
    readonly property real displayMs: root.scrubbing ? root.scrubRatio * root.durationMs : root.positionMs

    signal seeked(real ms)

    implicitWidth: MusicStyle.playerSeekWidth
    implicitHeight: root.flat ? MusicStyle.playerSeekFlatStroke : MusicStyle.playerSeekHeight
    activeFocusOnTab: root.hasDuration

    Accessible.role: Accessible.Slider
    Accessible.name: Translation.tr("Position")

    function ratioFromX(xPos: real): real {
        if (root.width <= 0) return 0;
        return Math.max(0, Math.min(1, xPos / root.width));
    }

    Keys.onLeftPressed: {
        if (!root.hasDuration) return;
        root.seeked(Math.max(0, root.positionMs - 5000));
    }
    Keys.onRightPressed: {
        if (!root.hasDuration) return;
        root.seeked(Math.min(root.durationMs, root.positionMs + 5000));
    }
    Keys.onPressed: event => {
        if (!root.hasDuration) return;
        if (event.key === Qt.Key_Home) {
            root.seeked(0);
            event.accepted = true;
        } else if (event.key === Qt.Key_End) {
            root.seeked(root.durationMs);
            event.accepted = true;
        } else if (event.key === Qt.Key_Escape && root.scrubbing) {
            root.scrubbing = false;
            event.accepted = true;
        }
    }

    // Sem duração conhecida: barra indeterminada (§7.4)
    StyledIndeterminateProgressBar {
        visible: !root.hasDuration
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        Material.accent: root.indicatorColor
    }

    // Modo ondulado (§7.4)
    M3EWavyProgressBar {
        visible: root.hasDuration && !root.flat
        anchors.fill: parent
        value: root.ratio
        running: root.playing && root.visible && MusicPlayer.windowVisible && MusicStyle.animate && !root.scrubbing
        strokeWidth: root.strokeWidth
        wavelength: root.wavelength
        amplitude: root.amplitude
        indicatorColor: root.indicatorColor
        trackColor: root.trackColor
    }

    // Alça vertical durante scrubbing no modo ondulado (4x20 pill p)
    Rectangle {
        visible: root.hasDuration && !root.flat && (root.showHandle || root.scrubbing || seekArea.containsMouse)
        x: Math.max(0, Math.min(root.width - width, root.width * root.ratio - width / 2))
        anchors.verticalCenter: parent.verticalCenter
        width: root.handleWidth
        height: Math.min(root.height, root.handleHeight)
        radius: MusicStyle.pill(width)
        color: root.indicatorColor
    }

    // Modo plano (MusicPlayerBarCompact, 3 px pill)
    Rectangle {
        visible: root.hasDuration && root.flat
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: root.strokeWidth
        radius: MusicStyle.pill(height)
        color: MusicStyle.colSeekFlatTrack

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: parent.width * root.ratio
            radius: parent.radius
            color: root.indicatorColor
        }
    }

    // Subtle scheduled DJ Mix zone + start cue tick (visible only when a non-bypass mix is armed)
    Rectangle {
        visible: root.hasMixMarker && (root.mixEndRatio - root.mixStartRatio) > 0.004
        x: root.width * root.mixStartRatio
        width: Math.max(2, root.width * (root.mixEndRatio - root.mixStartRatio))
        anchors.verticalCenter: parent.verticalCenter
        height: root.flat ? root.strokeWidth : Math.max(4, root.strokeWidth + 1)
        radius: height / 2
        color: Qt.rgba(root.indicatorColor.r, root.indicatorColor.g, root.indicatorColor.b, root.flat ? 0.34 : 0.24)
    }

    Rectangle {
        visible: root.hasMixMarker
        x: Math.max(0, Math.min(root.width - width, root.width * root.mixStartRatio - width / 2))
        anchors.verticalCenter: parent.verticalCenter
        width: 2
        height: root.flat ? Math.max(6, root.strokeWidth + 4) : Math.min(root.height - 2, 12)
        radius: 1
        color: root.indicatorColor
        opacity: 0.88
    }

    MouseArea {
        id: seekArea
        anchors.fill: parent
        anchors.topMargin: root.flat ? -MusicStyle.gapSmall : 0
        anchors.bottomMargin: root.flat ? -MusicStyle.gapSmall : 0
        enabled: root.hasDuration
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        onPressed: mouse => {
            root.scrubbing = true;
            root.scrubRatio = root.ratioFromX(mouse.x);
        }
        onPositionChanged: mouse => {
            if (root.scrubbing)
                root.scrubRatio = root.ratioFromX(mouse.x);
        }
        onReleased: mouse => {
            if (!root.scrubbing) return;
            const finalRatio = root.ratioFromX(mouse.x);
            root.scrubbing = false;
            root.seeked(finalRatio * root.durationMs);
        }
        onCanceled: root.scrubbing = false
    }

    MusicFocusRing {
        target: root
        radiusValue: MusicStyle.pill(root.height)
    }

    MusicToolTip {
        requireOverlay: false
        text: (root.hasMixMarker && root.displayMs >= root.mixMarkerMs)
            ? (MusicStyle.formatTime(root.displayMs) + " · Mix")
            : MusicStyle.formatTime(root.displayMs)
        alternativeVisibleCondition: root.scrubbing
        extraVisibleCondition: false
    }
}
