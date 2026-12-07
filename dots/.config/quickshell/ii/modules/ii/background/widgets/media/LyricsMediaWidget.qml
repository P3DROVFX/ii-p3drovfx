pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.background
import qs.modules.ii.background.widgets

/*
 * Lyrics (2x1, card-less). Mirrors the regular Media Mode Immersive lyrics
 * presentation — chain ripple with soft bounce, cubic parallax, distance blur,
 * edge fade, and word-by-word karaoke — directly over the wallpaper without a
 * background card. Colors follow WidgetColorScheme across three variants
 * (surface, onSurface, primary).
 */
ExpressiveCardWidget {
    id: root

    configEntryName: "media_lyrics"
    showCard: false
    designWidth: 492
    designHeight: 240
    resizeMaxScale: 3

    readonly property MprisPlayer player: MprisController.activePlayer
    readonly property bool hasMedia: MprisController.hasRecognizedTrack(player)
        || Boolean(player?.trackTitle?.trim().length > 0)

    readonly property bool providerAllowsSynced: Config.options.lyricsService.lyricsProvider === "auto"
        || Config.options.lyricsService.lyricsProvider === "betterlyrics"
        || Config.options.lyricsService.lyricsProvider === "lrclib"
        || Config.options.lyricsService.lyricsProvider === "lrcmux"
        || Config.options.lyricsService.lyricsProvider === "netease"
    readonly property bool anySyncedProviderEnabled: (Config.options.lyricsService.enableBetterlyrics ?? true)
        || Config.options.lyricsService.enableLrclib
        || (Config.options.lyricsService.enableLrcmux ?? true)
        || (Config.options.lyricsService.enableNetease ?? true)

    readonly property bool hasSyncedLines: root.hasMedia
        && LyricsService.syncedLines.length > 0
        && (LyricsService.usingLocalLyrics || LyricsService.usingCustomLyrics || root.providerAllowsSynced)
    readonly property bool searching: !root.hasSyncedLines
        && root.hasMedia
        && (LyricsService.localLyricsLoading
            || (root.providerAllowsSynced && root.anySyncedProviderEnabled && LyricsService.searching))
    readonly property bool showEmptyState: !root.hasSyncedLines && !root.searching

    // ── Color variant mapped to WidgetColorScheme ──
    readonly property string colorVariant: root.options?.colorVariant ?? "onSurface"
    readonly property color targetLyricColor: {
        if (root.colorVariant === "surface")
            return WidgetColorScheme.cardBgColor;
        if (root.colorVariant === "primary")
            return WidgetColorScheme.accentColor;
        return WidgetColorScheme.textColorOnBg;
    }
    property color lyricColor: targetLyricColor
    Behavior on lyricColor {
        enabled: root.effectiveLive
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
    }
    readonly property color lyricDimColor: Qt.rgba(root.lyricColor.r, root.lyricColor.g, root.lyricColor.b, 0.52)

    // Tertiary tint for background/second vocals ("(...)"), contrasting with
    // primary when the active WidgetColorScheme already uses tertiary as accent.
    readonly property color targetBgVoiceColor: (root.colorVariant === "primary"
            && Qt.colorEqual(WidgetColorScheme.accentColor, Appearance.colors.colTertiary))
        ? Appearance.colors.colPrimary
        : Appearance.colors.colTertiary
    property color bgVoiceColor: targetBgVoiceColor
    Behavior on bgVoiceColor {
        enabled: root.effectiveLive
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
    }

    // `root.live` comes from BackgroundWidgetsWindow's per-monitor pause state,
    // so windows on another monitor never freeze this widget. Previews stay live.
    readonly property bool effectiveLive: root.isPreview || root.live

    // Disable blur on the outer verses when shell transparency is enabled, so
    // Hyprland's layer-shell backdrop blur never creates artifacts around text.
    readonly property bool shellTransparencyActive: !root.isPreview
        && (Appearance.shellTransparent || Appearance.backgroundWidgetsTranslucent)
    readonly property real effectiveBlurRadius: root.shellTransparencyActive ? 0 : 15

    onCardTapped: at => {
        if (lyricsLoader.item)
            lyricsLoader.item.seekAt(at.y);
    }

    Component.onCompleted: {
        if (LyricsService.localSessionActive || root.anySyncedProviderEnabled)
            LyricsService.initiliazeLyrics();
    }

    // ── Synced lyrics (same engine & animations as Media Mode Immersive) ──
    FadeLoader {
        id: lyricsLoader
        anchors.fill: parent
        shown: root.hasSyncedLines
        sourceComponent: MediaModeLyrics {
            anchors.fill: parent
            player: root.player
            live: root.effectiveLive
            // Dragging on the desktop relies on AbstractBackgroundWidget receiving
            // pointer presses; seek-on-click is routed through ExpressiveCardWidget.cardTapped.
            interactiveSeek: false
            useShaderBlur: true
            shaderBlurMaxRadius: root.effectiveBlurRadius
            shaderBlurSharpZone: 0.20
            shaderBlurMaxAlpha: 1.0
            largeFontSize: 23
            rowHeightOverride: 62
            maximumLyricLines: 2
            parallaxMaximum: 22
            edgeFadeFraction: 0.22
            activeColor: root.lyricColor
            textColor: root.lyricColor
            dimTextColor: root.lyricDimColor
            backgroundVoiceColor: root.bgVoiceColor
        }
    }

    // ── Loading shimmer matching the lyrics column rhythm ──
    FadeLoader {
        anchors.fill: parent
        shown: root.searching
        sourceComponent: MediaModeLyricsSkeleton {
            anchors.fill: parent
            live: root.effectiveLive
            useShaderBlur: true
            shaderBlurMaxRadius: root.effectiveBlurRadius
            shaderBlurSharpZone: 0.20
            shaderBlurMaxAlpha: 1.0
            largeFontSize: 23
            rowHeightOverride: 62
            edgeFadeFraction: 0.22
            activeColor: root.lyricColor
            textColor: root.lyricColor
            dimTextColor: root.lyricDimColor
        }
    }

    // ── Minimal card-less empty state (no lyrics or unsynced plain text) ──
    FadeLoader {
        anchors.fill: parent
        shown: root.showEmptyState
        sourceComponent: Item {
            anchors.fill: parent

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(parent.width - 32, 360)
                spacing: 8

                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: "lyrics"
                    iconSize: 28
                    color: root.lyricDimColor
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignHCenter
                    text: Translation.tr("No lyrics found")
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    color: Qt.rgba(root.lyricColor.r, root.lyricColor.g, root.lyricColor.b, 0.84)
                    font.family: Appearance.font.family.main
                    font.pixelSize: 18
                    font.variableAxes: ({
                        "wght": 650,
                        "wdth": 100,
                        "opsz": 18,
                        "ROND": Config.options.appearance.fonts.roundnessFull ? 100 : 0
                    })
                }
            }
        }
    }
}
