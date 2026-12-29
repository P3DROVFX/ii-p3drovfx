pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Lyrics sync offset card matching MixLetra (296px wide, radius 32).
// Left click nudges ±0.1 s, right click nudges ±0.5 s.
Rectangle {
    id: root

    property string videoId: MusicPlayer.current?.videoId || ""
    property bool primaryPage: true      // true on MixLetra solid colPrimaryContainer page
    property var scheme: null
    property bool compact: false           // tighter layout for side panels

    readonly property real offsetSec: root.videoId ? MusicMix.lyricsOffsetOf(root.videoId) : 0.0
    readonly property bool hasOffset: Math.abs(root.offsetSec) >= 0.05
    readonly property string offsetText: {
        if (!root.hasOffset) return "0 s";
        const sign = root.offsetSec > 0 ? "+" : "−";
        const lang = String(Translation.languageCode || "").toLowerCase();
        const comma = /^(pt|es|fr|de|it|nl|pl|ru|tr|sv|da|no|fi|cs)/.test(lang);
        const sep = comma ? "," : (Qt.locale().decimalPoint || ".");
        const val = Math.abs(root.offsetSec).toFixed(1).replace(".", sep);
        return sign + val + " s";
    }
    readonly property string statusText: !root.hasOffset
        ? Translation.tr("Original timing")
        : root.offsetSec > 0 ? Translation.tr("Lyrics ahead") : Translation.tr("Lyrics behind")

    readonly property color pc: MusicStyle.colPrimaryContainer
    readonly property color onpc: MusicStyle.colOnPrimaryContainer
    readonly property color bg: root.primaryPage
        ? MusicStyle.mixDark(root.pc, 0.82)
        : MusicStyle.sc(root.scheme, "colLayer2")
    readonly property color ink: root.primaryPage ? root.onpc : MusicStyle.sc(root.scheme, "colOnSurface")
    readonly property color subInk: root.primaryPage ? root.onpc : MusicStyle.sc(root.scheme, "colSubtext")
    readonly property color btnBg: root.primaryPage ? root.onpc : MusicStyle.sc(root.scheme, "colPrimary")
    readonly property color btnFg: root.primaryPage ? root.pc : MusicStyle.sc(root.scheme, "colOnPrimary")
    readonly property color resetBg: root.primaryPage
        ? Qt.rgba(root.onpc.r, root.onpc.g, root.onpc.b, 0.18)
        : MusicStyle.sc(root.scheme, "colSurfaceHighest")

    implicitWidth: root.compact ? 260 : 296
    implicitHeight: col.implicitHeight + (root.compact ? 28 : 40)
    radius: root.compact ? MusicStyle.radiusLarge : MusicStyle.radiusHuge
    color: root.bg

    ColumnLayout {
        id: col
        anchors.fill: parent
        anchors.margins: root.compact ? 14 : 20
        spacing: root.compact ? 10 : 14

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            MusicText {
                text: Translation.tr("Lyrics sync")
                font.pixelSize: root.compact ? 14 : 16
                font.weight: 700
                lineHeightMode: Text.FixedHeight
                lineHeight: root.compact ? 18 : 22
                color: root.ink
            }

            MusicText {
                Layout.topMargin: root.compact ? 4 : 0   // The number sits low in its line.
                text: root.offsetText
                font.pixelSize: root.compact ? 36 : 64
                axes: MusicStyle.axesMixNumber
                lineHeightMode: Text.FixedHeight
                lineHeight: root.compact ? 40 : 64
                font.letterSpacing: root.compact ? -1.0 : -1.92
                color: root.ink
            }

            MusicText {
                Layout.topMargin: root.compact ? 0 : -10
                text: root.statusText
                font.pixelSize: root.compact ? 13 : 15
                font.weight: 450
                lineHeightMode: Text.FixedHeight
                lineHeight: root.compact ? 18 : 20
                color: root.subInk
            }
        }

        // −0.1 / Reset / +0.1
        RowLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.mixGroupGap

            RippleButton {
                id: minusBtn
                Layout.preferredWidth: root.compact ? 48 : 64
                Layout.preferredHeight: root.compact ? 48 : 64
                topLeftRadius: root.compact ? 24 : 32
                bottomLeftRadius: root.compact ? 24 : 32
                topRightRadius: 10
                bottomRightRadius: 10
                colBackground: root.btnBg
                colBackgroundHover: Qt.rgba(root.btnBg.r, root.btnBg.g, root.btnBg.b, 0.92)
                colRipple: Qt.rgba(root.btnFg.r, root.btnFg.g, root.btnFg.b, 0.16)
                Accessible.name: Translation.tr("Delay 0.1 s. Right-click: 0.5 s")
                onClicked: if (root.videoId) MusicMix.nudgeLyricsOffset(root.videoId, -0.1)
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    onClicked: if (root.videoId) MusicMix.nudgeLyricsOffset(root.videoId, -0.5)
                }
                contentItem: MusicIcon {
                    anchors.centerIn: parent
                    symbol: "remove"
                    filled: MusicStyle.mixIconFilled
                    size: root.compact ? 22 : 28
                    color: root.btnFg
                }
                MusicFocusRing { target: minusBtn; radiusValue: 24; ringColor: root.ink }
            }

            RippleButton {
                id: resetBtn
                Layout.fillWidth: true
                Layout.preferredHeight: root.compact ? 48 : 64
                buttonRadius: 10
                colBackground: root.resetBg
                colBackgroundHover: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.24)
                enabled: root.hasOffset
                opacity: root.hasOffset ? 1.0 : 0.38
                Accessible.name: Translation.tr("Reset sync")
                onClicked: if (root.videoId) MusicMix.setLyricsOffset(root.videoId, 0.0)
                Behavior on opacity { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration } }
                contentItem: Item {
                    anchors.fill: parent
                    MusicText {
                        anchors.centerIn: parent
                        text: Translation.tr("Reset sync")
                        font.pixelSize: root.compact ? 14 : 16
                        font.weight: 650
                        color: root.ink
                    }
                }
                MusicFocusRing { target: resetBtn; radiusValue: 10; ringColor: root.ink }
            }

            RippleButton {
                id: plusBtn
                Layout.preferredWidth: root.compact ? 48 : 64
                Layout.preferredHeight: root.compact ? 48 : 64
                topLeftRadius: 10
                bottomLeftRadius: 10
                topRightRadius: root.compact ? 24 : 32
                bottomRightRadius: root.compact ? 24 : 32
                colBackground: root.btnBg
                colBackgroundHover: Qt.rgba(root.btnBg.r, root.btnBg.g, root.btnBg.b, 0.92)
                colRipple: Qt.rgba(root.btnFg.r, root.btnFg.g, root.btnFg.b, 0.16)
                Accessible.name: Translation.tr("Advance 0.1 s. Right-click: 0.5 s")
                onClicked: if (root.videoId) MusicMix.nudgeLyricsOffset(root.videoId, 0.1)
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    onClicked: if (root.videoId) MusicMix.nudgeLyricsOffset(root.videoId, 0.5)
                }
                contentItem: MusicIcon {
                    anchors.centerIn: parent
                    symbol: "add"
                    filled: MusicStyle.mixIconFilled
                    size: root.compact ? 22 : 28
                    color: root.btnFg
                }
                MusicFocusRing { target: plusBtn; radiusValue: 24; ringColor: root.ink }
            }
        }

        MusicText {
            Layout.fillWidth: true
            text: Translation.tr("Each tap shifts 0.1 s. Right-click for 0.5 s.")
            font.pixelSize: root.compact ? 12 : 14
            font.weight: 450
            lineHeightMode: Text.FixedHeight
            lineHeight: root.compact ? 16 : 20
            wrapMode: Text.WordWrap
            color: root.subInk
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: root.compact ? 0 : 5
            Layout.bottomMargin: root.compact ? 0 : 5
            spacing: 6
            MusicIcon {
                symbol: "music_note"
                filled: MusicStyle.mixIconFilled
                size: 18
                color: root.ink
            }
            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Always applies to this song")
                font.pixelSize: 13
                font.weight: 600
                lineHeightMode: Text.FixedHeight
                lineHeight: 18
                color: root.ink
                elide: Text.ElideRight
            }
        }
    }
}
