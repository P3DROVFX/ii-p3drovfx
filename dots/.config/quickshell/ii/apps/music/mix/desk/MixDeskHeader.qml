pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.functions
import qs.services
import qs.music
import "../ui"

// Two-colour split live desk header using MixSplit (62.5% idle, wavy seam while mixing).
Item {
    id: root

    property var curTrack: null
    property var nextTrack: null
    property var metaA: null
    property var metaB: null
    property string selectedPreset: "club_overlap"
    property bool compact: false
    signal closeRequested()

    readonly property bool mixing: MusicMix.playback.active && MusicMix.playback.inTransition
    readonly property real progress: root.mixing ? Math.max(0, Math.min(1, MusicMix.playback.transitionProgress)) : -1
    readonly property int pct: Math.round(Math.max(0, Math.min(1, MusicMix.playback.transitionProgress)) * 100)
    readonly property real baseBpmA: Number(root.metaA?.bpm || 0)
    readonly property int liveBpmA: root.baseBpmA > 0 ? Math.round(root.baseBpmA * MusicMix.playback.liveTempoScale) : 0
    readonly property int bpmB: Math.round(Number(root.metaB?.bpm || 0))
    property bool showMusicalKey: false
    readonly property string keyA: String(root.metaA?.camelot || "")
    readonly property string keyB: String(root.metaB?.camelot || "")
    readonly property string musicalKeyA: String(root.metaA?.musicalKey || "")
    readonly property string musicalKeyB: String(root.metaB?.musicalKey || "")
    readonly property string keyLabelA: root.showMusicalKey && root.musicalKeyA.length > 0 ? root.musicalKeyA : root.keyA
    readonly property string keyLabelB: root.showMusicalKey && root.musicalKeyB.length > 0 ? root.musicalKeyB : root.keyB
    readonly property string titleA: String(root.curTrack?.title || Translation.tr("Nothing playing"))
    readonly property string titleB: String(root.nextTrack?.title || Translation.tr("No next song"))
    readonly property string artistA: String(root.curTrack?.artistsText || "")
    readonly property string artistB: String(root.nextTrack?.artistsText || "")

    readonly property color chipBg: ColorUtils.mix(MusicStyle.colPrimaryContainer, Qt.rgba(0, 0, 0, 1), 0.82)
    readonly property color pillBgA: Qt.rgba(MusicStyle.colOnPrimaryContainer.r, MusicStyle.colOnPrimaryContainer.g, MusicStyle.colOnPrimaryContainer.b, 0.18)
    readonly property color pillBgB: Qt.rgba(MusicStyle.colOnTertiaryContainer.r, MusicStyle.colOnTertiaryContainer.g, MusicStyle.colOnTertiaryContainer.b, 0.14)

    // With Mix off the same button turns it on for the queue that is playing.
    readonly property string nowLabel: MusicMix.playback.active || !root.nextTrack ? Translation.tr("Mix now") : Translation.tr("Turn Mix on")
    readonly property string countdownText: {
        if (!MusicMix.playback.active) return Translation.tr("Mix is off");
        if (root.mixing) return Translation.tr("Mixing now");
        if (!root.nextTrack) return Translation.tr("No next song");
        if (MusicMix.playback.nextMixBypass) return Translation.tr("Mix skipped");
        const startMs = MusicMix.playback.nextMixStartMs;
        if (startMs >= 0) {
            const rem = Math.max(0, startMs - MusicPlayer.positionMs);
            return Translation.tr("Next mix in %1").arg(MusicStyle.formatTime(rem));
        }
        return Translation.tr("Mix ready");
    }

    // A low window makes the header shorter, down to 270: everything in it closes up, and the
    // title takes the room left between the top chips and the cover.
    readonly property real tight: root.compact ? 0 : Math.max(0, Math.min(1, (336 - root.height) / 66))
    readonly property int titlesTop: root.compact ? 72 : Math.round(84 - 16 * root.tight)
    readonly property int coverSize: root.compact ? 64 : Math.round(88 - 16 * root.tight)
    readonly property int rowBottom: Math.round(24 - 8 * root.tight)
    readonly property int rowGap: Math.round(8 - 4 * root.tight)
    readonly property int titleRoom: root.height - root.rowBottom - root.coverSize - 8 - root.titlesTop - 24

    function deckTitleSize(t: string): int {
        const base = root.compact ? 42 : (t.length > 11 ? MusicStyle.mixDeckTitleSm : (t.length > 9 ? MusicStyle.mixDeckTitleMed : MusicStyle.mixDeckTitleSize));
        return root.compact ? base : Math.min(base, Math.max(40, root.titleRoom / 0.98));
    }

    implicitHeight: root.compact ? 290 : 336

    MixSplit {
        id: split
        anchors.fill: parent
        idlePosition: root.compact ? 0.5 : 0.625
        cornerRadius: 0
        progress: root.progress
        running: root.mixing && MusicPlayer.isPlaying
        deckAColor: MusicStyle.colPrimaryContainer
        deckBColor: MusicStyle.colTertiaryContainer

        // ── Deck A titles (clipped by wavy seam) ────────────────────────────
        Item {
            anchors.fill: parent

            Column {
                anchors.left: parent.left
                anchors.leftMargin: 28
                anchors.top: parent.top
                anchors.topMargin: root.titlesTop
                width: root.compact ? Math.max(120, root.width / 2 - 40) : 680
                spacing: 0

                MusicText {
                    width: parent.width
                    text: root.artistA
                    visible: text.length > 0
                    font.pixelSize: root.compact ? 14 : 18
                    font.weight: 650
                    lineHeightMode: Text.FixedHeight
                    lineHeight: root.compact ? 20 : 24
                    color: MusicStyle.colOnPrimaryContainer
                    elide: Text.ElideRight
                }

                MusicText {
                    id: deckATitle
                    readonly property int pxSize: root.deckTitleSize(root.titleA)
                    x: -4
                    width: parent.width + 4
                    text: root.titleA
                    font.pixelSize: pxSize
                    axes: MusicStyle.axesMixDeckA
                    lineHeightMode: Text.FixedHeight
                    lineHeight: Math.round(pxSize * 0.98)
                    transform: Translate { y: -Math.round(deckATitle.pxSize * 0.1) }   // The font sits low in its line.
                    font.letterSpacing: -0.03 * pxSize
                    color: MusicStyle.colOnPrimaryContainer
                    elide: Text.ElideRight
                }
            }
        }

        // ── Deck B titles (clipped by wavy seam) ────────────────────────────
        deckBContent: Item {
            anchors.fill: parent

            Column {
                anchors.right: parent.right
                anchors.rightMargin: 28
                anchors.top: parent.top
                anchors.topMargin: root.titlesTop
                width: root.compact ? Math.max(120, root.width / 2 - 40) : 440
                spacing: 0

                MusicText {
                    width: parent.width
                    horizontalAlignment: Text.AlignRight
                    text: root.artistB
                    visible: text.length > 0
                    font.pixelSize: root.compact ? 14 : 18
                    font.weight: 650
                    lineHeightMode: Text.FixedHeight
                    lineHeight: root.compact ? 20 : 24
                    color: MusicStyle.colOnTertiaryContainer
                    elide: Text.ElideRight
                }

                MusicText {
                    id: deckBTitle
                    readonly property int pxSize: root.deckTitleSize(root.titleB)
                    width: parent.width
                    horizontalAlignment: Text.AlignRight
                    text: root.titleB
                    font.pixelSize: pxSize
                    axes: MusicStyle.axesMixDeck
                    lineHeightMode: Text.FixedHeight
                    lineHeight: Math.round(pxSize * 0.98)
                    transform: Translate { y: -Math.round(deckBTitle.pxSize * 0.1) }   // The font sits low in its line.
                    font.letterSpacing: -0.03 * pxSize
                    color: MusicStyle.colOnTertiaryContainer
                    elide: Text.ElideRight
                }
            }
        }
    }

    // ── Deck A bottom row (outside hidden shader layer so cover always paints) ─
    Item {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Math.max(0, Math.min(root.width, split.seamX))
        clip: true

        Row {
            anchors.left: parent.left
            anchors.leftMargin: 28
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.rowBottom
            spacing: 10

            MusicCover {
                size: root.coverSize
                radius: root.compact ? 18 : 26
                url: root.curTrack?.coverUrl || root.curTrack?.thumbnail || ""
                fallbackBackground: MusicStyle.colOnPrimaryContainerSoft
                fallbackColor: MusicStyle.colOnPrimaryContainer
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: root.rowGap

                Row {
                    spacing: 4

                    Rectangle {
                        visible: root.liveBpmA > 0
                        height: 40
                        radius: 20
                        width: bpmALbl.implicitWidth + 32
                        color: root.pillBgA
                        MusicText {
                            id: bpmALbl
                            anchors.centerIn: parent
                            text: Translation.tr("%1 BPM").arg(root.liveBpmA)
                            font.pixelSize: 15
                            font.weight: 700
                            font.features: MusicStyle.tabular
                            color: MusicStyle.colOnPrimaryContainer
                        }
                    }

                    AbstractButton {
                        id: keyAPill
                        visible: root.width >= 540 && root.keyA.length > 0
                        height: 40
                        width: keyALbl.implicitWidth + 32
                        padding: 0
                        hoverEnabled: true
                        enabled: root.musicalKeyA.length > 0
                        focusPolicy: Qt.TabFocus
                        activeFocusOnTab: enabled
                        Accessible.name: root.musicalKeyA.length > 0
                            ? (root.keyA + " (" + root.musicalKeyA + ")")
                            : root.keyA
                        onClicked: root.showMusicalKey = !root.showMusicalKey

                        HoverHandler { cursorShape: keyAPill.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }

                        background: Rectangle {
                            radius: 20
                            color: keyAPill.hovered && keyAPill.enabled
                                ? Qt.alpha(MusicStyle.colOnPrimaryContainer, 0.28)
                                : root.pillBgA
                            Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: MusicStyle.motionFast.duration } }
                        }

                        contentItem: Item {
                            MusicText {
                                id: keyALbl
                                anchors.centerIn: parent
                                text: root.keyLabelA
                                font.pixelSize: 15
                                font.weight: 700
                                font.features: MusicStyle.tabular
                                color: MusicStyle.colOnPrimaryContainer
                            }
                        }

                        Loader {
                            anchors.fill: parent
                            active: keyAPill.hovered && root.musicalKeyA.length > 0
                            sourceComponent: MusicToolTip {
                                requireOverlay: false
                                text: root.showMusicalKey
                                    ? (root.keyA + " · " + Translation.tr("Click to switch"))
                                    : (root.musicalKeyA + " · " + Translation.tr("Click to switch"))
                            }
                        }
                    }
                }

                MixDeskVuBars {
                    visible: !root.compact
                    width: 176
                    height: root.coverSize - 40 - root.rowGap
                    seed: 1
                    barColor: MusicStyle.colOnPrimaryContainer
                    level: MusicMix.playback.vuA
                    active: MusicMix.playback.active && MusicPlayer.isPlaying && (!root.mixing || MusicMix.playback.transitionProgress < 0.96)
                }
            }
        }
    }

    // ── Deck B bottom row (outside hidden shader layer so cover always paints) ─
    Item {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Math.max(0, Math.min(root.width, root.width - split.seamX))
        clip: true

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 28
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.rowBottom
            spacing: 10

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: root.rowGap

                Row {
                    anchors.right: parent.right
                    spacing: 4

                    Rectangle {
                        visible: root.bpmB > 0
                        height: 40
                        radius: 20
                        width: bpmBLbl.implicitWidth + 32
                        color: root.pillBgB
                        MusicText {
                            id: bpmBLbl
                            anchors.centerIn: parent
                            text: Translation.tr("%1 BPM").arg(root.bpmB)
                            font.pixelSize: 15
                            font.weight: 700
                            font.features: MusicStyle.tabular
                            color: MusicStyle.colOnTertiaryContainer
                        }
                    }

                    AbstractButton {
                        id: keyBPill
                        visible: root.width >= 540 && root.keyB.length > 0
                        height: 40
                        width: keyBLbl.implicitWidth + 32
                        padding: 0
                        hoverEnabled: true
                        enabled: root.musicalKeyB.length > 0
                        focusPolicy: Qt.TabFocus
                        activeFocusOnTab: enabled
                        Accessible.name: root.musicalKeyB.length > 0
                            ? (root.keyB + " (" + root.musicalKeyB + ")")
                            : root.keyB
                        onClicked: root.showMusicalKey = !root.showMusicalKey

                        HoverHandler { cursorShape: keyBPill.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }

                        background: Rectangle {
                            radius: 20
                            color: keyBPill.hovered && keyBPill.enabled
                                ? Qt.alpha(MusicStyle.colOnTertiaryContainer, 0.24)
                                : root.pillBgB
                            Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: MusicStyle.motionFast.duration } }
                        }

                        contentItem: Item {
                            MusicText {
                                id: keyBLbl
                                anchors.centerIn: parent
                                text: root.keyLabelB
                                font.pixelSize: 15
                                font.weight: 700
                                font.features: MusicStyle.tabular
                                color: MusicStyle.colOnTertiaryContainer
                            }
                        }

                        Loader {
                            anchors.fill: parent
                            active: keyBPill.hovered && root.musicalKeyB.length > 0
                            sourceComponent: MusicToolTip {
                                requireOverlay: false
                                text: root.showMusicalKey
                                    ? (root.keyB + " · " + Translation.tr("Click to switch"))
                                    : (root.musicalKeyB + " · " + Translation.tr("Click to switch"))
                            }
                        }
                    }
                }

                MixDeskVuBars {
                    visible: !root.compact
                    anchors.right: parent.right
                    width: 176
                    height: root.coverSize - 40 - root.rowGap
                    seed: 4
                    barColor: MusicStyle.colOnTertiaryContainer
                    level: MusicMix.playback.vuB
                    active: root.mixing && MusicPlayer.isPlaying && MusicMix.playback.transitionProgress > 0.04
                }
            }

            MusicCover {
                size: root.coverSize
                radius: root.compact ? 18 : 26
                url: root.nextTrack?.coverUrl || root.nextTrack?.thumbnail || ""
                fallbackBackground: ColorUtils.mix(MusicStyle.colTertiaryContainer, MusicStyle.colOnTertiaryContainer, 0.85)
                fallbackColor: MusicStyle.colOnTertiaryContainer
            }
        }
    }

    // ── Floating Mix Now / Percentage pill on the seam ──────────────────────
    AbstractButton {
        id: seamBtn
        y: root.compact ? 142 : root.height - height - Math.round(42 - 28 * root.tight)
        x: root.compact
            ? Math.round((root.width - width) / 2)
            : Math.max(16, Math.min(root.width - width - 16, Math.max(130, Math.min(root.width - 130, split.seamX)) - width / 2))
        width: root.mixing ? (root.compact ? 104 : 132) : (root.compact ? 176 : 224)
        height: root.compact ? 52 : Math.round(76 - 16 * root.tight)
        padding: 0
        hoverEnabled: true
        enabled: root.mixing || root.nextTrack !== null
        opacity: enabled ? 1.0 : 0.72
        focusPolicy: Qt.TabFocus
        activeFocusOnTab: true
        Accessible.name: root.mixing
            ? Translation.tr("Mixing, %1%").arg(root.pct)
            : root.nowLabel
        onClicked: {
            if (!root.mixing) {
                if (!MusicMix.playback.active) {
                    MusicPlayer.toggleQueueMix();
                    return;
                }
                MusicMix.playback.triggerMixNow(root.selectedPreset === "auto" ? "" : root.selectedPreset);
            }
        }

        Behavior on width { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motion.duration; easing.type: MusicStyle.motion.type; easing.bezierCurve: MusicStyle.motion.bezierCurve } }
        Behavior on x { enabled: MusicStyle.animate && !root.mixing; NumberAnimation { duration: MusicStyle.motionFast.duration } }

        HoverHandler { cursorShape: seamBtn.enabled && !root.mixing ? Qt.PointingHandCursor : Qt.ArrowCursor }

        background: Rectangle {
            radius: root.mixing ? 26 : 38
            color: seamBtn.hovered && seamBtn.enabled && !root.mixing
                ? MusicStyle.colLayer1
                : MusicStyle.colBackground
            Behavior on radius { enabled: MusicStyle.animate; NumberAnimation { duration: 180 } }
            Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: 150 } }
            MusicFocusRing { active: seamBtn.visualFocus; radiusValue: root.mixing ? 26 : 38 }
        }

        contentItem: Item {
            Row {
                anchors.centerIn: parent
                spacing: 10
                visible: !root.mixing

                MusicIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: "join_inner"
                    size: 28
                    filled: MusicStyle.mixIconFilled
                    color: MusicStyle.colPrimary
                }

                MusicText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.nowLabel
                    font.pixelSize: 20
                    font.weight: 750
                    color: MusicStyle.colPrimary
                }
            }

            MusicText {
                anchors.centerIn: parent
                visible: root.mixing
                text: root.pct + "%"
                font.pixelSize: 32
                axes: MusicStyle.axesMixTitle
                font.features: MusicStyle.tabular
                color: MusicStyle.colPrimary
            }
        }
    }

    // ── Top bar chips (close, Live desk, countdown) ─────────────────────────
    Row {
        anchors.left: parent.left
        anchors.leftMargin: 18
        anchors.top: parent.top
        anchors.topMargin: 16
        spacing: 8

        AbstractButton {
            id: closeBtn
            width: 48
            height: 48
            padding: 0
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            activeFocusOnTab: true
            Accessible.name: Translation.tr("Close live desk")
            onClicked: root.closeRequested()
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: Rectangle {
                radius: 24
                color: closeBtn.hovered ? ColorUtils.mix(root.chipBg, MusicStyle.colOnPrimaryContainer, 0.88) : root.chipBg
                Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: 150 } }
                MusicFocusRing { active: closeBtn.visualFocus; radiusValue: 24 }
            }
            contentItem: Item {
                MusicIcon {
                    anchors.centerIn: parent
                    symbol: "expand_more"
                    size: 24
                    filled: MusicStyle.mixIconFilled
                    color: MusicStyle.colOnPrimaryContainer
                }
            }
            MusicToolTip { text: Translation.tr("Close live desk") }
        }

        Rectangle {
            height: 48
            radius: 24
            width: liveRow.implicitWidth + 36
            color: root.chipBg

            Row {
                id: liveRow
                anchors.centerIn: parent
                spacing: 8
                MusicIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: "sensors"
                    size: 22
                    filled: MusicStyle.mixIconFilled
                    color: MusicStyle.colOnPrimaryContainer
                }
                MusicText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr("Live desk")
                    font.pixelSize: 15
                    font.weight: 700
                    color: MusicStyle.colOnPrimaryContainer
                }
            }
        }

        Rectangle {
            height: 48
            radius: 24
            width: countLbl.implicitWidth + 36
            color: root.chipBg
            MusicText {
                id: countLbl
                anchors.centerIn: parent
                text: root.countdownText
                font.pixelSize: 15
                font.weight: 600
                font.features: MusicStyle.tabular
                color: MusicStyle.colOnPrimaryContainer
            }
        }
    }
}
