pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music
import "../mix/ui"

// Full-page Now Playing shown during a live mix (MixTocandoAgora).
// Two deck colours split by the big wavy GPU seam at the real transition progress.
Item {
    id: root

    required property var np
    property var fromTrack: null
    property var toTrack: null
    property real mixProgress: 0.0          // 0..1
    property bool running: true
    signal tabPicked(string tab)

    readonly property color pc: MusicStyle.colPrimaryContainer
    readonly property color onpc: MusicStyle.colOnPrimaryContainer
    readonly property color tc: MusicStyle.colTertiaryContainer
    readonly property color ontc: MusicStyle.colOnTertiaryContainer

    readonly property string fromId: String(root.fromTrack?.videoId || "")
    readonly property string toId: String(root.toTrack?.videoId || "")
    readonly property var analysisA: root.fromId ? MusicMix.analysis.analysisOf(root.fromId) : null
    readonly property var analysisB: root.toId ? MusicMix.analysis.analysisOf(root.toId) : null

    readonly property string titleA: String(root.fromTrack?.title || "")
    readonly property string artistA: String(root.fromTrack?.artistsText || "")
    readonly property string metaA: root._formatMeta(root.analysisA, root.fromTrack)
    readonly property string coverA: String(root.fromTrack?.coverUrl || root.fromTrack?.thumbnail || "")

    readonly property string titleB: String(root.toTrack?.title || "")
    readonly property string artistB: String(root.toTrack?.artistsText || "")
    readonly property string metaB: root._formatMeta(root.analysisB, root.toTrack)
    readonly property string coverB: String(root.toTrack?.coverUrl || root.toTrack?.thumbnail || "")

    readonly property real clampedProgress: Math.max(0, Math.min(1, root.mixProgress))
    readonly property int pct: Math.round(root.clampedProgress * 100)
    readonly property real scaleFactor: Math.max(0.42, Math.min(1.4, Math.min(width / 1280, height / 800)))
    readonly property bool compact: width < 700

    function _formatMeta(analysis, track): string {
        const bpm = Math.round(Number(analysis?.bpm || track?.bpm || 0));
        const key = String(analysis?.camelot || analysis?.key || track?.camelot || "");
        const parts = [];
        if (bpm > 0) parts.push(Translation.tr("%1 BPM").arg(bpm));
        if (key.length > 0) parts.push(key);
        return parts.join(" · ");
    }

    function _splitWordsForLines(text: string): string {
        const t = String(text || "").trim();
        if (!t) return "";
        const words = t.split(/\s+/);
        if (words.length <= 2) return t;
        // Prototype wraps short 3-word titles like "Luz de Neon" into 2 lines ("Luz de\nNeon")
        if (words.length === 3 && t.length <= 16) {
            return words[0] + " " + words[1] + "\n" + words[2];
        }
        return t;
    }

    // Hidden probes to pick the largest static pixel size (no per-frame re-shaping)
    Text {
        id: probeA
        visible: false
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        font.family: MusicStyle.fontTitle
        font.variableAxes: MusicStyle.axesMixStageA
        lineHeightMode: Text.FixedHeight
        lineHeight: Math.max(1, Math.round(font.pixelSize * 0.86))
    }

    Text {
        id: probeB
        visible: false
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        font.family: MusicStyle.fontTitle
        font.variableAxes: MusicStyle.axesMixStageB
        lineHeightMode: Text.ProportionalHeight
        lineHeight: 0.86
    }

    function _fitSize(probe, txt: string, maxW: real, maxH: real, startPx: real, maxLines: int): int {
        if (!txt || maxW <= 0 || maxH <= 0) return Math.round(startPx);
        probe.width = maxW;
        probe.text = txt;
        let sz = Math.round(startPx);
        const minPx = Math.max(36, Math.round(48 * root.scaleFactor));
        while (sz > minPx) {
            probe.font.pixelSize = sz;
            probe.font.letterSpacing = -0.035 * sz;
            if (probe.lineCount <= maxLines && probe.paintedHeight <= maxH) break;
            sz -= 6;
        }
        return sz;
    }

    readonly property string wrappedTitleA: root._splitWordsForLines(root.titleA)
    readonly property string wrappedTitleB: root.titleB
    property int fontSizeA: 236
    property int fontSizeB: 200

    function _recomputeFonts(): void {
        if (root.width <= 0 || root.height <= 0) return;
        const sf = Math.max(0.42, Math.min(1.4, Math.min(root.width / 1280, root.height / 800)));
        root.fontSizeA = root._fitSize(
            probeA,
            root.wrappedTitleA,
            Math.max(200, root.width - (root.compact ? 32 : 48)),
            Math.max(160, root.height * 0.65),
            Math.round(236 * sf),
            3
        );
        root.fontSizeB = root._fitSize(
            probeB,
            root.wrappedTitleB,
            Math.max(200, root.width - (root.compact ? 32 : 56)),
            Math.max(140, root.height * 0.50),
            Math.round(200 * sf),
            2
        );
    }

    onWidthChanged: root._recomputeFonts()
    onHeightChanged: root._recomputeFonts()
    onWrappedTitleAChanged: root._recomputeFonts()
    onTitleBChanged: root._recomputeFonts()
    Component.onCompleted: root._recomputeFonts()

    // GPU wavy split (uses MixSplit's shaders with layers always enabled while mounted,
    // avoiding the Qt 6 ShaderEffect blank-layer race when opening mid-transition).
    Item {
        id: split
        anchors.fill: parent
        readonly property real idlePosition: 1240 / 1280
        readonly property real _u: Math.max(0, Math.min(1, root.clampedProgress))
        readonly property real _eased: _u * _u * (3 - 2 * _u)
        readonly property real seamX: split.width * split.idlePosition - _eased * (split.width * split.idlePosition + MusicStyle.mixSplitAmplitude * 3)
        readonly property real activeAmp: (_u < 1 && MusicStyle.animate)
            ? MusicStyle.mixSplitAmplitude * Math.min(1, _u * 12, (1 - _u) * 12)
            : 0
        property real phase: 0

        FrameAnimation {
            running: root.running && MusicPlayer.isPlaying && root.visible && root.opacity > 0.01 && MusicStyle.animate
            onTriggered: split.phase += frameTime * MusicStyle.mixSplitWaveSpeed
        }

        ShaderEffect {
            anchors.fill: parent
            property vector2d size: Qt.vector2d(Math.max(1, width), Math.max(1, height))
            property real seamX: split.seamX
            property real amp: split.activeAmp
            property real waveLen: MusicStyle.mixSplitWaveLength
            property real phase: split.phase
            property real cornerRadius: 0
            property color deckAColor: root.pc
            property color deckBColor: root.tc
            fragmentShader: Qt.resolvedUrl("../mix/ui/shaders/mixSplit.frag.qsb")
        }

        Item {
            id: layerA
            anchors.fill: parent
            // Not `visible: false`: a cover that loads later would never reach the texture.
            opacity: 0
            layer.enabled: true
            layer.smooth: true

            // Deck A huge title (clipped by the wavy seam)
            Text {
                x: root.compact ? 16 : 19
                // The letters start a fifth of the size below the line's top; the buttons end at 68.
                y: root.compact ? 84 : Math.max(Math.round(57 * root.scaleFactor), Math.round(94 - 0.21 * root.fontSizeA))
                width: Math.max(180, parent.width - (root.compact ? 32 : 48))
                text: root.wrappedTitleA
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: root.onpc
                font.family: MusicStyle.fontTitle
                font.pixelSize: root.fontSizeA
                font.letterSpacing: -0.035 * root.fontSizeA
                font.variableAxes: MusicStyle.axesMixStageA
                lineHeightMode: Text.FixedHeight
                lineHeight: Math.round(root.fontSizeA * 0.86)
                renderType: Text.QtRendering
                renderTypeQuality: Text.VeryHighRenderTypeQuality
            }

            // Deck A artist + BPM · key + cover
            Row {
                anchors.left: parent.left
                anchors.leftMargin: root.compact ? 16 : 32
                anchors.bottom: parent.bottom
                anchors.bottomMargin: root.compact ? 120 : Math.round(176 * root.scaleFactor)
                spacing: 14

                MusicCover {
                    width: Math.round(76 * Math.max(0.7, root.scaleFactor))
                    height: width
                    radius: Math.round(22 * Math.max(0.7, root.scaleFactor))
                    url: root.coverA
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0
                    MusicText {
                        text: root.artistA
                        font.pixelSize: Math.round(22 * Math.max(0.75, root.scaleFactor))
                        font.weight: 750
                        lineHeightMode: Text.FixedHeight
                        lineHeight: Math.round(28 * Math.max(0.75, root.scaleFactor))
                        color: root.onpc
                    }
                    MusicText {
                        visible: root.metaA.length > 0
                        text: root.metaA
                        font.pixelSize: Math.round(15 * Math.max(0.8, root.scaleFactor))
                        font.weight: 600
                        lineHeightMode: Text.FixedHeight
                        lineHeight: Math.round(20 * Math.max(0.8, root.scaleFactor))
                        color: root.onpc
                    }
                }
            }

            // Left-side origin + collapse rendered in Deck A colours (sliced cleanly by the seam)
            Item {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.leftMargin: root.compact ? 16 : 32
                anchors.topMargin: 20
                height: 48
                Row {
                    spacing: 14
                    Rectangle {
                        width: 48; height: 48; radius: 24
                        color: MusicStyle.mixDark(root.pc, 0.82)
                        MusicIcon { anchors.centerIn: parent; symbol: "expand_more"; filled: MusicStyle.mixIconFilled; size: 24; color: root.onpc }
                    }
                    Column {
                        visible: !root.compact
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 0
                        MusicText { text: Translation.tr("Playing from"); font.pixelSize: 13; font.weight: 600; lineHeightMode: Text.FixedHeight; lineHeight: 16; color: root.onpc }
                        MusicText { text: topChrome.originTitle; font.pixelSize: 16; font.weight: 700; lineHeightMode: Text.FixedHeight; lineHeight: 20; color: root.onpc }
                    }
                }
            }
        }

        ShaderEffect {
            anchors.fill: parent
            property variant source: layerA
            property vector2d size: Qt.vector2d(Math.max(1, width), Math.max(1, height))
            property real seamX: split.seamX
            property real amp: split.activeAmp
            property real waveLen: MusicStyle.mixSplitWaveLength
            property real phase: split.phase
            property real side: 0.0
            fragmentShader: Qt.resolvedUrl("../mix/ui/shaders/mixSplitMask.frag.qsb")
        }

        Item {
            id: layerB
            anchors.fill: parent
            // Not `visible: false`: a cover that loads later would never reach the texture.
            opacity: 0
            layer.enabled: true
            layer.smooth: true

            // Deck B huge title (clipped by the wavy seam)
            Text {
                anchors.right: parent.right
                anchors.rightMargin: root.compact ? 16 : 28
                y: root.compact ? 170 : Math.round(175 * root.scaleFactor)
                width: Math.max(180, parent.width - (root.compact ? 32 : 56))
                horizontalAlignment: Text.AlignRight
                text: root.wrappedTitleB
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: root.ontc
                font.family: MusicStyle.fontTitle
                font.pixelSize: root.fontSizeB
                font.letterSpacing: -0.035 * root.fontSizeB
                font.variableAxes: MusicStyle.axesMixStageB
                lineHeightMode: Text.ProportionalHeight
                lineHeight: 0.86
                renderType: Text.QtRendering
                renderTypeQuality: Text.VeryHighRenderTypeQuality
            }

            // Deck B artist + BPM · key + cover (right-aligned)
            Row {
                anchors.right: parent.right
                anchors.rightMargin: root.compact ? 16 : 32
                y: root.compact ? 84 : Math.round(104 * root.scaleFactor)
                spacing: 14

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0
                    MusicText {
                        anchors.right: parent.right
                        text: root.artistB
                        font.pixelSize: Math.round(20 * Math.max(0.75, root.scaleFactor))
                        font.weight: 750
                        lineHeightMode: Text.FixedHeight
                        lineHeight: Math.round(26 * Math.max(0.75, root.scaleFactor))
                        color: root.ontc
                    }
                    MusicText {
                        anchors.right: parent.right
                        visible: root.metaB.length > 0
                        text: root.metaB
                        font.pixelSize: Math.round(15 * Math.max(0.8, root.scaleFactor))
                        font.weight: 600
                        lineHeightMode: Text.FixedHeight
                        lineHeight: Math.round(20 * Math.max(0.8, root.scaleFactor))
                        color: root.ontc
                    }
                }

                MusicCover {
                    width: Math.round(64 * Math.max(0.7, root.scaleFactor))
                    height: width
                    radius: Math.round(20 * Math.max(0.7, root.scaleFactor))
                    url: root.coverB
                }
            }

            // Left-side origin + collapse rendered in Deck B colours (readable once seam passes left)
            Item {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.leftMargin: root.compact ? 16 : 32
                anchors.topMargin: 20
                height: 48
                Row {
                    spacing: 14
                    Rectangle {
                        width: 48; height: 48; radius: 24
                        color: MusicStyle.mixDark(root.tc, 0.82)
                        MusicIcon { anchors.centerIn: parent; symbol: "expand_more"; filled: MusicStyle.mixIconFilled; size: 24; color: root.ontc }
                    }
                    Column {
                        visible: !root.compact
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 0
                        MusicText { text: Translation.tr("Playing from"); font.pixelSize: 13; font.weight: 600; lineHeightMode: Text.FixedHeight; lineHeight: 16; color: root.ontc }
                        MusicText { text: topChrome.originTitle; font.pixelSize: 16; font.weight: 700; lineHeightMode: Text.FixedHeight; lineHeight: 20; color: root.ontc }
                    }
                }
            }
        }

        ShaderEffect {
            anchors.fill: parent
            property variant source: layerB
            property vector2d size: Qt.vector2d(Math.max(1, width), Math.max(1, height))
            property real seamX: split.seamX
            property real amp: split.activeAmp
            property real waveLen: MusicStyle.mixSplitWaveLength
            property real phase: split.phase
            property real side: 1.0
            fragmentShader: Qt.resolvedUrl("../mix/ui/shaders/mixSplitMask.frag.qsb")
        }
    }

    // Percentage pill riding the seam — click opens the live Desk
    RippleButton {
        id: pctPill
        readonly property real minX: Math.min(root.width / 2, 130)
        readonly property real maxX: Math.max(root.width / 2, root.width - 130)
        readonly property real centerX: Math.max(minX, Math.min(maxX, split.seamX))
        x: centerX - width / 2
        y: root.height - (root.compact ? 250 : Math.round(196 * root.scaleFactor))
        width: 132
        height: 64
        buttonRadius: 24
        colBackground: MusicStyle.colBackground
        colBackgroundHover: MusicStyle.colLayer1
        colRipple: Qt.rgba(MusicStyle.colPrimary.r, MusicStyle.colPrimary.g, MusicStyle.colPrimary.b, 0.14)
        Accessible.name: Translation.tr("Mixing, %1%. Open live desk").arg(root.pct)
        onClicked: MusicMix.playback.djDeckOpen = true
        contentItem: Item {
            anchors.fill: parent
            MusicText {
                anchors.centerIn: parent
                text: root.pct + "%"
                font.pixelSize: 30
                axes: MusicStyle.axesMixNumber
                color: MusicStyle.colPrimary
            }
        }
        MusicToolTip { text: Translation.tr("Open live desk") }
        MusicFocusRing { target: pctPill; radiusValue: 24; ringColor: MusicStyle.colPrimary }
    }

    // Real interactive chrome matching MixTocandoAgora (blue pills on top, left origin masked by seam)
    NowPlayingMixChrome {
        id: topChrome
        anchors.fill: parent
        z: 10
        np: root.np
        activeTab: ""
        hideLeftChrome: true
        onTabPicked: tab => root.tabPicked(tab)
    }
}
