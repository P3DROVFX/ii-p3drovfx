pragma Singleton
import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.functions
import qs.services

Singleton {
    id: root

    readonly property color colBackground: Appearance.colors.colLayer0
    readonly property color colOnBackground: Appearance.colors.colOnLayer0
    readonly property color colLayer1: Appearance.colors.colLayer1
    readonly property color colLayer2: Appearance.colors.colLayer2
    readonly property color colSurfaceHigh: Appearance.m3colors.m3surfaceContainerHigh
    readonly property color colSurfaceHighHover: Appearance.colors.colSurfaceContainerHighHover ?? Appearance.colors.colLayer2Hover
    readonly property color colSurfaceHighActive: Appearance.colors.colSurfaceContainerHighActive ?? Appearance.colors.colLayer2Active
    readonly property color colSurfaceHighest: Appearance.m3colors.m3surfaceContainerHighest
    // Floating chrome over content: the theme's surface colours may carry alpha.
    readonly property color colFloatingPrimaryContainer: Qt.rgba(colPrimaryContainer.r, colPrimaryContainer.g, colPrimaryContainer.b, 1)
    readonly property color colFloatingSurface: Qt.rgba(colSurfaceHighest.r, colSurfaceHighest.g, colSurfaceHighest.b, 1)
    readonly property color colSurfaceHighestHover: Appearance.colors.colSurfaceContainerHighestHover
    readonly property color colSurfaceHighestActive: Appearance.colors.colSurfaceContainerHighestActive
    readonly property color colOnSurface: Appearance.colors.colOnSurface
    readonly property color colOnSurfaceVariant: Appearance.colors.colOnSurfaceVariant
    readonly property color colSubtext: Appearance.colors.colSubtext
    readonly property color colOutline: Appearance.colors.colOutlineVariant
    readonly property color colPrimary: Appearance.colors.colPrimary
    readonly property color colPrimaryHover: Appearance.colors.colPrimaryHover
    readonly property color colPrimaryActive: Appearance.colors.colPrimaryActive
    readonly property color colOnPrimary: Appearance.colors.colOnPrimary
    readonly property color colPrimaryContainer: Appearance.colors.colPrimaryContainer
    readonly property color colPrimaryContainerHover: Appearance.colors.colPrimaryContainerHover
    readonly property color colPrimaryContainerActive: Appearance.colors.colPrimaryContainerActive
    readonly property color colOnPrimaryContainer: Appearance.colors.colOnPrimaryContainer
    readonly property color colSecondaryContainer: Appearance.colors.colSecondaryContainer
    readonly property color colSecondaryContainerHover: Appearance.colors.colSecondaryContainerHover
    readonly property color colSecondaryContainerActive: Appearance.colors.colSecondaryContainerActive
    readonly property color colOnSecondaryContainer: Appearance.colors.colOnSecondaryContainer
    readonly property color colTertiary: Appearance.colors.colTertiary
    readonly property color colOnTertiary: Appearance.colors.colOnTertiary
    readonly property color colTertiaryContainer: Appearance.colors.colTertiaryContainer
    readonly property color colTertiaryContainerHover: Appearance.colors.colTertiaryContainerHover
    readonly property color colTertiaryContainerActive: Appearance.colors.colTertiaryContainerActive
    readonly property color colOnTertiaryContainer: Appearance.colors.colOnTertiaryContainer
    readonly property color colError: Appearance.colors.colError
    readonly property color colOnError: Appearance.colors.colOnError
    readonly property color colErrorContainer: Appearance.colors.colErrorContainer
    readonly property color colErrorContainerHover: Appearance.colors.colErrorContainerHover
    readonly property color colErrorContainerActive: Appearance.colors.colErrorContainerActive
    readonly property color colOnErrorContainer: Appearance.colors.colOnErrorContainer
    readonly property color colLayer2Hover: Appearance.colors.colLayer2Hover
    readonly property color colLayer2Active: Appearance.colors.colLayer2Active
    readonly property color colErrorHover: Appearance.colors.colErrorHover
    readonly property color colErrorActive: Appearance.colors.colErrorActive
    readonly property color colInverseSurface: Appearance.m3colors.m3inverseSurface
    readonly property color colInverseOnSurface: Appearance.m3colors.m3inverseOnSurface
    readonly property color colInversePrimary: Appearance.m3colors.m3inversePrimary
    readonly property color colScrim: Qt.alpha(Appearance.m3colors.m3scrim, 0.32)
    readonly property color colCoverScrim: Qt.alpha(Appearance.m3colors.m3scrim, 0.55)
    readonly property color colOnCoverScrim: "#ffffff"
    readonly property color colMediaScrim: Qt.rgba(0, 0, 0, 0.62)
    readonly property color colOnMedia: "#ffffff"
    readonly property color colOnPrimaryContainerSoft: ColorUtils.transparentize(colOnPrimaryContainer, 0.88)
    readonly property color colOnPrimaryContainerSoftHover: ColorUtils.transparentize(colOnPrimaryContainer, 0.82)
    readonly property color colOnPrimaryContainerSoftActive: ColorUtils.transparentize(colOnPrimaryContainer, 0.74)
    readonly property color colOnTertiaryContainerSoft: ColorUtils.transparentize(colOnTertiaryContainer, 0.88)
    readonly property color colOnTertiaryContainerSoftHover: ColorUtils.transparentize(colOnTertiaryContainer, 0.82)
    readonly property color colOnTertiaryContainerSoftActive: ColorUtils.transparentize(colOnTertiaryContainer, 0.74)
    readonly property color colPrimarySoftHover: ColorUtils.transparentize(colPrimary, 0.92)
    readonly property color colPrimarySoftActive: ColorUtils.transparentize(colPrimary, 0.84)
    readonly property color colSeekFlatTrack: ColorUtils.transparentize(colPrimary, 0.80)

    property bool debugCentering: false

    readonly property color colLayer2Transparent: ColorUtils.transparentize(colLayer2, 1)
    readonly property color colLayer2HoverTransparent: ColorUtils.transparentize(colLayer2Hover, 1)
    readonly property color colPrimarySoftHoverTransparent: ColorUtils.transparentize(colPrimarySoftHover, 1)

    function btnBg(kind: string): color {
        switch (kind) {
        case "filled": return colPrimary;
        case "tonal": return colSecondaryContainer;
        case "high": return colSurfaceHighest;
        case "layer": return colLayer2;
        case "onpc": return colOnPrimaryContainer;
        case "onpc-soft": return colOnPrimaryContainerSoft;
        case "ontc": return colOnTertiaryContainer;
        case "ontc-soft": return colOnTertiaryContainerSoft;
        case "tertiary-container": return colTertiaryContainer;
        case "error": return colErrorContainer;
        case "danger": return colError;
        case "text": return colPrimarySoftHoverTransparent;
        case "text-inverse": return ColorUtils.transparentize(colInversePrimary, 1);
        case "text-neutral":
        case "text-surface":
        case "dashed":
        default: return colLayer2HoverTransparent;
        }
    }

    function btnBgHover(kind: string): color {
        switch (kind) {
        case "filled": return colPrimaryHover;
        case "tonal": return colSecondaryContainerHover;
        case "high": return colSurfaceHighestHover;
        case "layer": return colLayer2Hover;
        case "onpc": return ColorUtils.transparentize(colOnPrimaryContainer, 0.10);
        case "onpc-soft": return colOnPrimaryContainerSoftHover;
        case "ontc": return ColorUtils.transparentize(colOnTertiaryContainer, 0.10);
        case "ontc-soft": return colOnTertiaryContainerSoftHover;
        case "tertiary-container": return colTertiaryContainerHover;
        case "error": return colErrorContainerHover;
        case "danger": return colErrorHover;
        case "text": return colPrimarySoftHover;
        case "text-inverse": return ColorUtils.transparentize(colInversePrimary, 0.88);
        case "text-neutral":
        case "text-surface":
        case "dashed":
        default: return colLayer2Hover;
        }
    }

    function btnRipple(kind: string): color {
        switch (kind) {
        case "filled": return colPrimaryActive;
        case "tonal": return colSecondaryContainerActive;
        case "high": return colSurfaceHighestActive;
        case "layer": return colLayer2Active;
        case "onpc": return ColorUtils.transparentize(colOnPrimaryContainer, 0.20);
        case "onpc-soft": return colOnPrimaryContainerSoftActive;
        case "ontc": return ColorUtils.transparentize(colOnTertiaryContainer, 0.20);
        case "ontc-soft": return colOnTertiaryContainerSoftActive;
        case "tertiary-container": return colTertiaryContainerActive;
        case "error": return colErrorContainerActive;
        case "danger": return colErrorActive;
        case "text": return colPrimarySoftActive;
        case "text-inverse": return ColorUtils.transparentize(colInversePrimary, 0.8);
        case "text-neutral":
        case "text-surface":
        case "dashed":
        default: return colLayer2Active;
        }
    }

    function btnFg(kind: string): color {
        switch (kind) {
        case "filled": return colOnPrimary;
        case "tonal": return colOnSecondaryContainer;
        case "high": return colOnSurface;
        case "layer": return colOnSurface;
        case "onpc": return colPrimaryContainer;
        case "onpc-soft": return colOnPrimaryContainer;
        case "ontc": return colTertiaryContainer;
        case "ontc-soft": return colOnTertiaryContainer;
        case "tertiary-container": return colOnTertiaryContainer;
        case "error": return colError;
        case "danger": return colOnError;
        case "text": return colPrimary;
        case "text-inverse": return colInversePrimary;
        case "text-neutral": return colSubtext;
        case "text-surface": return colOnSurface;
        case "dashed": return colOnSurface;
        default: return colOnSurface;
        }
    }

    readonly property real radiusTiny: Appearance.rounding.verysmall
    readonly property real radiusSmall: Appearance.rounding.small
    readonly property real radiusNormal: Appearance.rounding.normal
    readonly property real radiusLarge: Appearance.rounding.large
    readonly property real radiusHuge: Appearance.rounding.verylarge
    readonly property real radiusChip: 14 * Appearance.rounding.scale
    readonly property real radiusRow: 16 * Appearance.rounding.scale
    readonly property real radiusMenuGroup: 18 * Appearance.rounding.scale
    readonly property real radiusCoverSmall: 10 * Appearance.rounding.scale
    function pill(height: real): real {
        return Math.min(height / 2, Appearance.rounding.full);
    }

    // Standalone ClockStyle spacing. The slim Appearance has no gap properties.
    readonly property int gapTiny: 4
    readonly property int gapSmall: 8
    readonly property int gap: 12
    readonly property int gapLarge: 16
    readonly property int gapHuge: 24
    readonly property int windowPadding: 12
    readonly property int paneGap: 12
    readonly property int rowGap: 3
    readonly property int sectionTop: 28
    readonly property int shelfGap: 16
    readonly property int contentBottomRail: 112
    readonly property int contentBottomDock: 176
    readonly property int contentBottomNoPlayer: 24

    readonly property int narrowBreakpoint: 900
    readonly property int wideBreakpoint: 1100
    function initialWidth(screenWidth: real): int {
        return Math.round(Math.min(1500, Math.max(900, 0.92 * (screenWidth || 1920))) + 40);
    }
    function initialHeight(screenHeight: real): int {
        return Math.round(Math.min(700, Math.max(460, 0.62 * (screenHeight || 1080))) + 100);
    }
    readonly property int windowMinWidth: 720
    readonly property int windowMinHeight: 560
    readonly property int topBarHeight: 64
    readonly property int searchHeight: 48
    readonly property int searchMaxWidth: 520
    readonly property int railWidth: 232
    readonly property int railCompactWidth: 76
    readonly property int railPadding: 12
    readonly property int railNavRow: 56
    readonly property int railPlaylistRow: 52
    readonly property int railPlaylistCover: 36
    readonly property int playerBarHeight: 80
    readonly property int playerCover: 60
    readonly property int playerTitleWidth: 168
    readonly property int playerSeekWidth: 170
    readonly property int playerSeekHeight: 16
    readonly property int dockWidth: 740
    readonly property int dockMiniHeight: 72
    readonly property int dockNavHeight: 68
    readonly property int dockGap: 4
    readonly property int dockNavItemHeight: 52
    readonly property int dockCover: 52
    readonly property int sheetWidth: 400
    readonly property int sheetPadding: 18
    readonly property int sheetHeaderShape: 48
    readonly property int menuItemHeight: 48
    readonly property int menuMinWidth: 260
    readonly property int dialogWidth: 420
    readonly property int dialogPadding: 24
    readonly property int dialogShape: 52
    readonly property int trackRowHeight: 64
    readonly property int trackHeaderHeight: 32
    readonly property int trackCover: 44
    readonly property int trackLeadWidth: 28
    readonly property int trackDurationWidth: 44
    readonly property int trackHandle: 20
    readonly property int quickRowHeight: 64
    readonly property int quickRowCover: 48
    readonly property int cardWidth: 154
    readonly property int cardWidthNarrow: 140
    readonly property int chipHeight: 40
    readonly property int chipCheck: 18
    readonly property int formRowMinHeight: 76
    readonly property int statusRowHeight: 60
    readonly property int fieldHeight: 56
    readonly property int fieldMultilineHeight: 120
    readonly property int episodeRowMinHeight: 112
    readonly property int episodeCardCover: 96
    readonly property int toastMinHeight: 56
    readonly property int iconButtonTiny: 36
    readonly property int iconButtonSmall: 40
    readonly property int iconButton: 44
    readonly property int iconButtonMedium: 48
    readonly property int iconButtonLarge: 52
    readonly property int iconButtonPlay: 56
    readonly property int iconButtonWide: 88
    readonly property int iconButtonHero: 120
    readonly property int buttonHeightSmall: 40
    readonly property int buttonHeight: 44
    readonly property int buttonHeightMedium: 48
    readonly property int buttonHeightLarge: 52
    readonly property int buttonHeightHero: 88
    readonly property int buttonPadSmall: 20
    readonly property int buttonPadLarge: 24
    readonly property int buttonGap: 8
    readonly property int buttonGapHero: 12
    readonly property int buttonHeroTextSize: 22
    readonly property real buttonHeroTracking: 3
    readonly property int iconSmall: 20
    readonly property int iconNormal: 22
    readonly property int iconMedium: 24
    readonly property int iconLarge: 26
    readonly property int iconPlay: 28
    readonly property int iconXL: 30
    readonly property int iconHero: 56

    readonly property real dashedBorderWidth: 1.5
    readonly property int dashedDashLength: 6
    readonly property int dashedGapLength: 4
    readonly property int focusRingWidth: 2
    readonly property int focusRingOffset: 2
    readonly property real disabledOpacity: 0.38
    readonly property int chipPadX: 16
    readonly property int chipGap: 8
    readonly property int segmentedHeight: 40
    readonly property int segmentedGap: 3
    readonly property int segmentedPadX: 16
    readonly property int fieldPadX: 16
    readonly property int fieldPadY: 12
    readonly property int fieldErrorIcon: 18
    readonly property int fieldLabelGap: 6
    readonly property int keycapSearchHeight: 28
    readonly property int keycapTableHeight: 32
    readonly property int keycapPadX: 10
    readonly property int badgeHeight: 22
    readonly property int badgePadX: 8
    readonly property int badgeTextSize: 11
    readonly property int badgeExplicitSize: 18
    readonly property int badgeExplicitRadius: 4
    readonly property real coverFallbackRatio: 0.42

    readonly property int topBarTitleWidth: 190
    readonly property int topBarTitleNarrowSize: 24
    readonly property int topBarTitleNarrowLineHeight: 28
    readonly property int topBarNarrowGap: 6
    readonly property int searchPadLeft: 16
    readonly property int searchPadRight: 8
    readonly property int searchGap: 10
    readonly property int railNavPadX: 18
    readonly property int railNavGap: 14
    readonly property int railCompactPadding: 10
    readonly property int railSectionTop: 16
    readonly property int railSectionBottom: 6
    readonly property int railSectionPadLeft: 8
    readonly property int railSectionPadRight: 4
    readonly property int railPlaylistPadX: 8
    readonly property int railPlaylistCoverCompact: 40
    readonly property int railFooterHeight: 52
    readonly property int railGuestCardPad: 16
    readonly property int playerBarPadLeft: 10
    readonly property int playerBarPadRight: 14
    readonly property int playerBarCompactPad: 10
    readonly property int playerTimeWidth: 40
    readonly property int playerSeekMaxWidth: 320
    readonly property int playerSeekStroke: 4
    readonly property int playerSeekWavelength: 22
    readonly property int playerSeekAmplitude: 3
    readonly property int playerSeekFlatStroke: 3
    readonly property int playerSeekFlatInsetLeft: 80
    readonly property int playerSeekFlatInsetRight: 40
    readonly property int playerSeekFlatBottom: 6
    readonly property int playerHandleWidth: 4
    readonly property int playerHandleHeight: 20
    readonly property int playerVolumePopupPad: 12
    readonly property int playerVolumeSliderWidth: 40
    readonly property int playerVolumeSliderHeight: 140
    readonly property int playerHideOffset: 24
    // Player bar: each end holds a circle concentric with the pill's rounded end
    // (pad = (height - diameter) / 2), so cover and expand button follow its curve.
    readonly property int playerBarCover: 64
    readonly property int playerEndButton: 56
    readonly property int playerTransport: 44
    readonly property int playerInfoMaxWidth: 340
    readonly property int playerSeekMinWidth: 160
    readonly property int playerSeekFloor: 96
    readonly property int playerInfoMinText: 88
    readonly property int playerInfoPrefText: 200
    readonly property int playerSeekPrefWidth: 420
    readonly property int playerVolumeWidth: 104
    readonly property int playerZoneGap: 24

    // Fase 4-5: listas, blocos do Início A (quadro Main)
    readonly property int sectionHeadGap: 12
    readonly property int sectionSubSize: 13
    readonly property int cardCoverRadius: 23
    readonly property int cardPlayMargin: 10
    readonly property int quickRowRadius: 18
    readonly property int quickRowPadLeft: 8
    readonly property int quickRowPadRight: 6
    readonly property int quickRowCoverRadius: 12
    readonly property int quickGridGap: 4
    readonly property int quickGridMaxRows: 4
    readonly property int moodTileHeight: 84
    readonly property int moodTilePadX: 18
    readonly property int moodTileGap: 14
    readonly property int moodTileTextSize: 17
    readonly property int moodOrnament: 120
    readonly property int moodOrnamentRight: -24
    readonly property int moodOrnamentTop: -20
    readonly property int moodTilesMax: 6
    readonly property int episodeCardPad: 12
    readonly property int episodeCardGap: 14
    readonly property int episodeCardCoverRadius: 18
    readonly property int episodeCardTitleLineHeight: 20
    readonly property int bannerRadius: 32
    readonly property int bannerPadX: 20
    readonly property int bannerPadY: 18
    readonly property int bannerOrnament: 240
    readonly property int bannerOrnamentRight: -60
    readonly property int bannerOrnamentTop: -50
    readonly property real ornamentOpacity: 0.1
    readonly property int trackRowPadLeft: 14
    readonly property int trackRowPadRight: 4
    readonly property int trackGroupRadius: 23
    readonly property int trackInnerRadius: 6
    readonly property int trackAlbumMinWidth: 1000
    readonly property int menuWidth: 300
    readonly property int menuPad: 6
    readonly property int menuGroupGap: 4
    readonly property int menuGroupRadius: 18
    readonly property int menuItemPadLeft: 14
    readonly property int menuItemPadRight: 16
    readonly property int menuItemGap: 14
    readonly property int menuItemTextWeight: 550
    readonly property int toastWidth: 420
    readonly property int toastPadLeft: 18
    readonly property int toastPad: 8
    readonly property int toastRadius: 23
    readonly property int toastDuration: 4000
    readonly property int toastActionDuration: 8000
    readonly property int emptyShape: 96
    readonly property int emptyIcon: 40
    readonly property int emptyTitleSize: 20
    readonly property int skeletonDelay: 150
    readonly property int skeletonBar: 12
    readonly property int skeletonBarWide: 160
    readonly property int skeletonBarNarrow: 100

    // Fases 6-11: heros, páginas internas
    readonly property int heroMinHeight: 300
    // Hero table (§9): title px, rightWidth, minHeight, optional title max width.
    readonly property var heroSpec: ({
        search:     { title: 112, right: 440, min: 300 },
        explore:    { title: 112, right: 440, min: 312 },
        charts:     { title: 112, right: 360, min: 300 },
        releases:   { title: 80,  right: 420, min: 260 },
        moods:      { title: 96,  right: 320, min: 280 },
        mood:       { title: 136, right: 320, min: 280 },
        library:    { title: 92,  right: 440, min: 220 },
        liked:      { title: 96,  right: 340, min: 300, max: 560 },
        history:    { title: 112, right: 400, min: 280 },
        uploads:    { title: 112, right: 400, min: 260 },
        playlist:   { title: 96,  right: 410, min: 300 },
        album:      { title: 96,  right: 330, min: 300 },
        artist:     { title: 104, right: 400, min: 320 },
        radio:      { title: 112, right: 440, min: 280 },
        podcast:    { title: 104, right: 430, min: 300 },
        episode:    { title: 88,  right: 420, min: 320, max: 520 },
        recap:      { title: 88,  right: 440, min: 340, max: 520 },
        account:    { title: 104, right: 440, min: 280 },
        signin:     { title: 112, right: 420, min: 280 },
        preferences:{ title: 80,  right: 430, min: 240 }
    })
    readonly property int chartBannerTitle: 30
    readonly property int featureTitleSize: 28
    readonly property real videoRatio: 0.5625
    readonly property int textBodyLargeSize: 15
    readonly property int textBodyLargeLineHeight: 24
    readonly property int libraryLimit: 50
    readonly property int accessCardMin: 210
    readonly property int styleOptionPad: 14
    readonly property int styleMiniHeight: 112
    readonly property int styleMark: 32
    readonly property int playlistSuggestions: 5
    readonly property int artistSongs: 5
    readonly property int radioLimit: 25
    readonly property int emptyMargin: 40
    readonly property int emptyMaxWidth: 520
    readonly property int moodColumnsWide: 3
    readonly property int moodColumnsPage: 4
    readonly property int moodGridLimit: 6
    readonly property int heroRightWidth: 420
    readonly property int heroRightCompact: 300
    readonly property int heroCompactWidth: 880
    readonly property int heroNarrowWidth: 640
    readonly property int heroNarrowCover: 150
    readonly property int heroMetaTop: 4
    readonly property real heroTitleLift: 0.08
    readonly property int heroActionsTop: 22
    readonly property int heroBottom: 24
    readonly property real heroLineRatio: 0.88
    readonly property real heroMinFit: 0.5
    readonly property int heroTitleDefault: 104
    readonly property int heroTitleSearch: 112
    readonly property int heroTitleReleases: 80
    readonly property int heroTitleMoods: 96
    readonly property int heroTitleCategory: 136
    readonly property int heroTitleEpisode: 88
    readonly property int heroTitleMaxNarrow: 520
    readonly property int heroTitleMaxLiked: 560
    readonly property int heroActionSize: 52
    readonly property int heroSideCover: 260
    readonly property int heroSideCoverPlaylist: 208
    readonly property int heroArtistPhoto: 270
    readonly property int heroArtistCardWidth: 230
    readonly property int heroArtistCardCover: 64
    readonly property int heroPodcastCover: 200
    readonly property int heroEpisodeCover: 132
    readonly property real menuClosedScale: 0.4
    readonly property real photoHoverOpacity: 0.85
    readonly property int heroAccountPhoto: 190
    readonly property int heroShape: 240
    readonly property int heroShapeSmall: 96
    readonly property int heroCategoryShape: 260
    readonly property int heroSeedCover: 96
    readonly property int shortcutHeight: 150
    readonly property int shortcutPad: 18
    readonly property int shortcutShape: 48
    readonly property int shortcutTitleSize: 20
    readonly property int shortcutTitleLineHeight: 24
    readonly property int shortcutOrnament: 150
    readonly property int shortcutOrnamentRight: -40
    readonly property int shortcutOrnamentBottom: -50
    readonly property int sideCardPad: 20
    readonly property int sideCardGap: 18
    readonly property int sideCardTitleSize: 18
    readonly property int artistChipHeight: 56
    readonly property int artistChipAvatar: 44
    readonly property int endNoteMargin: 20
    readonly property int endNoteIcon: 18
    readonly property int listFooterSpinner: 32
    readonly property int paneRadius: 32
    readonly property int panePad: 20
    readonly property int paneTitleSize: 20
    readonly property int formRowShape: 40
    readonly property int formRowPad: 16
    readonly property int keycapRow: 44
    readonly property int genreTileHeight: 64
    readonly property int genreTileTextSize: 16
    readonly property int chartArtistPhoto: 96
    readonly property int chartTrendWidth: 24
    readonly property int chartArtistColumns: 5
    readonly property int videoCardWidth: 320
    readonly property int videoCardHeight: 180
    readonly property int videoBadgeHeight: 26
    readonly property int episodeRowCover: 80
    readonly property int episodeRowTitleSize: 17
    readonly property int episodeProgressWidth: 120
    readonly property int episodeProgressHeight: 6
    readonly property int explainCardPad: 16
    readonly property int searchSuggestionRow: 48
    readonly property int searchSuggestionsMax: 6
    readonly property int searchDirectMax: 3
    readonly property int searchDebounce: 200
    readonly property int recentSearchesMax: 8
    readonly property int bestResultCover: 120
    readonly property int dialogTitleSize: 24
    readonly property int dialogTitleLineHeight: 30
    readonly property int dialogBodySize: 15
    readonly property int dialogBodyLineHeight: 22
    readonly property int dialogIcon: 26
    readonly property int spinnerSmall: 22
    readonly property int sheetGap: 14
    readonly property int sheetPad: 18
    readonly property int sheetPushWidth: 1100
    readonly property int sheetTitleSize: 20
    readonly property int sheetTitleLineHeight: 26
    readonly property int sheetDiscardDelay: 4000
    readonly property int playlistTitleMax: 150
    readonly property int playlistDescriptionMax: 5000
    readonly property int likedCollageBig: 150
    readonly property int likedCollageSmall: 110
    readonly property int likedCollageShape: 190
    readonly property int momentTile4: 4
    readonly property int genreColumns: 6
    readonly property int gridColumnsMin: 2

    // Tocando agora (§9.18)
    readonly property int npHeaderHeight: 64
    readonly property int npArtWidth: 400
    readonly property int npArtCompact: 300
    readonly property int npArtNarrow: 240
    readonly property int npPanelWidth: 392
    readonly property int npPanelPad: 16
    readonly property int npColumnGap: 24
    readonly property int npTitleCompact: 72
    readonly property int npArtistsSize: 16
    readonly property real npArtistsTracking: 3
    readonly property int npNextPill: 48
    readonly property int npNextCover: 32
    readonly property int npNextPadLeft: 8
    readonly property int npNextPadRight: 18
    readonly property int npControlsTop: 30
    readonly property int npActionsTop: 22
    readonly property int npActionIcon: 26
    readonly property int npSaveSize: 56
    readonly property var npArtShapes: ["Sunny", "Cookie12Sided", "Clover8Leaf", "SoftBurst", "Flower", "Cookie9Sided", "Puffy", "VerySunny"]
    readonly property int npSeekWidth: 296
    readonly property int npSeekHeight: 24
    readonly property int npSeekStroke: 5
    readonly property int npCurrentRow: 68
    readonly property int npRotation: 60000
    readonly property int npLyricSize: 22
    readonly property int npLyricLineHeight: 32
    readonly property int npAutoplayRow: 60
    readonly property int npWide: 1100
    readonly property int npNarrow: 900
    readonly property real npLyricDim: 0.7
    readonly property int npInstrumentalGap: 8000
    readonly property int npHeaderTitle: 30
    readonly property int npTitleWide: 96
    readonly property real npTitleLineRatio: 0.9
    readonly property int npControl: 88
    readonly property int npPlayIcon: 30
    readonly property int npLyricWeight: 600
    readonly property int npLyricActiveWeight: 750
    readonly property int npLyricSkeletons: 6
    // Queue: played songs stay in the list, dimmed.
    readonly property real npPlayedOpacity: 0.62
    // Side panel share of the page when it sits beside the player.
    readonly property real npPanelRatio: 0.35
    readonly property int npPanelMinWidth: 360
    readonly property int npToolbarButton: 48
    readonly property int npMetaMaxWidth: 640
    // Lyrics (MediaModeLyrics): resting line size; the centred line is the same size, focus is colour and blur.
    readonly property int npLyricsFont: 30
    readonly property int npLyricsFontNarrow: 24

    // Fase 12: Início B (quadro HomeExpressiva)
    readonly property int dockBottom: 12
    readonly property int dockSideMargin: 48
    readonly property int dockMiniRadius: 36
    readonly property int dockJoinRadius: 8
    readonly property int dockNavRadius: 34
    readonly property int dockNavPad: 8
    readonly property int dockMiniPadX: 10
    readonly property int dockItemPad: 20
    readonly property int dockItemPadNarrow: 12
    readonly property int dockNarrowWidth: 760
    readonly property int dockSearchWidth: 380
    readonly property int dockLogo: 44
    readonly property int heroDockHeight: 372
    readonly property int heroDockPlayGap: 32
    readonly property int heroDockArtistsSize: 18
    readonly property int heroDockArtistsLineHeight: 24
    readonly property int heroDockCollage: 600
    readonly property int heroDockChips: 4
    // Collage frame positions inside the 600 px box (quadro HomeExpressiva).
    readonly property var heroDockCollageItems: [
        { x: 254, y: 16, w: 168, h: 340, radius: 84, rotation: -35, shape: "" },
        { x: 60, y: 8, w: 156, h: 156, radius: 0, rotation: 0, shape: "Circle" },
        { x: 457, y: 25, w: 112, h: 112, radius: 0, rotation: 0, shape: "Cookie9Sided" },
        { x: 432, y: 195, w: 150, h: 150, radius: 0, rotation: 0, shape: "Sunny" },
        { x: 114, y: 235, w: 104, h: 104, radius: 0, rotation: 0, shape: "Cookie7Sided" }
    ]
    readonly property int heroCaptionSize: 13
    readonly property real heroCaptionTracking: 1.6
    readonly property int dockRow2Height: 168
    readonly property int dockReleaseCover: 136
    readonly property int dockMoodShape: 72
    readonly property int dockMoodCount: 4
    readonly property int dockAgainTitleWidth: 190
    readonly property int dockAgainCover: 112
    readonly property int dockAgainStep: 136
    readonly property int dockAgainMax: 8
    readonly property int dockAgainTitleSize: 14
    readonly property int dockAgainSubSize: 12
    readonly property int dockFeatureWidth: 400
    readonly property int dockFeatureCover: 220
    readonly property int dockQuickRows: 6
    readonly property int dockChartWidth: 380
    readonly property int dockChartRows: 5
    readonly property int dockChartCover: 40
    readonly property int dockChartRankSize: 22
    readonly property int dockReleasesTitleSize: 34
    readonly property int dockReleasesTitleLineHeight: 38
    readonly property int dockReleasesTitleWeight: 780
    readonly property int dockReleasesCount: 5
    readonly property int dockCardPad: 24
    readonly property int dockCardTitleSize: 18
    readonly property int dockArrow: 36
    readonly property int dockEpisodes: 3
    readonly property var dockAgainShapes: ["Cookie12Sided", "Cookie7Sided", "Flower", "Cookie9Sided", "Sunny", "Clover4Leaf", "Cookie12Sided", "SoftBurst"]
    readonly property var dockReleaseShapes: ["", "Cookie12Sided", "Circle", "Flower", "Circle"]
    readonly property var moodShapes: ["Cookie9Sided", "Sunny", "Flower", "SoftBurst"]

    readonly property string fontMain: Appearance.font.family.main
    readonly property string fontTitle: Appearance.font.family.title
    readonly property var tabular: ({ "tnum": 1 })
    // Every distinct axes object opens a new ~4 MB font face: keep this table small
    // and constant. Weights snap to the nearest entry.
    readonly property int rond: Config.options.appearance.fonts.roundnessFull ? 100 : 0
    readonly property var axesWeights: [450, 500, 600, 650, 700, 750, 800]
    readonly property var axesTable: axesWeights.map(w => ({ "wght": w, "wdth": 100, "ROND": rond }))
    function axesFor(weight: int): var {
        let best = 0;
        for (let i = 1; i < axesWeights.length; i++) {
            if (Math.abs(axesWeights[i] - weight) < Math.abs(axesWeights[best] - weight))
                best = i;
        }
        return axesTable[best];
    }
    readonly property var axesHero: ({ "wght": 820, "wdth": 112, "ROND": 100 })
    readonly property var axesNowPlaying: ({ "wght": 800, "wdth": 118, "slnt": -10, "ROND": 40 })
    readonly property real textCaptionTracking: 1.2
    readonly property int textCaptionSize: 12
    readonly property int textCaptionLineHeight: 16
    readonly property int textCaptionWeight: 700
    readonly property int textSmallSize: 13
    readonly property int textSmallLineHeight: 18
    readonly property int textSmallWeight: 500
    readonly property int textBodySize: 14
    readonly property int textBodyLineHeight: 20
    readonly property int textBodyWeight: 500
    readonly property int textLabelSize: 15
    readonly property int textLabelLineHeight: 20
    readonly property int textLabelWeight: 600
    readonly property int textTitleRowSize: 16
    readonly property int textTitleRowLineHeight: 22
    readonly property int textTitleRowWeight: 650
    readonly property int textSectionSize: 24
    readonly property int textSectionLineHeight: 28
    readonly property int textSectionWeight: 650
    readonly property int textAppTitleSize: 30
    readonly property int textAppTitleLineHeight: 34
    readonly property int textAppTitleWeight: 650
    readonly property int textHeroMetaSize: 17
    readonly property int textHeroMetaLineHeight: 24
    readonly property int textHeroMetaWeight: 500
    readonly property int textCardTitleSize: 24
    readonly property int textCardTitleLineHeight: 30
    readonly property int textCardTitleWeight: 700
    readonly property int textCardTitleLargeSize: 28
    readonly property int textCardTitleLargeLineHeight: 32
    readonly property int textCardTitleLargeWeight: 750
    readonly property int heroHomeDockSize: 136
    readonly property int heroHomeDockLineHeight: 116
    readonly property int heroDetailSize: 104
    readonly property int heroDetailLineHeight: 92
    readonly property int heroPlaylistSize: 96
    readonly property int heroPlaylistLineHeight: 84
    readonly property int heroLibrarySize: 92
    readonly property int heroLibraryLineHeight: 81
    readonly property int heroPreferencesSize: 80
    readonly property int heroPreferencesLineHeight: 70
    readonly property int heroNarrowSize: 56
    readonly property int heroNarrowLineHeight: 52
    readonly property int heroNowPlayingSize: 96
    readonly property int heroNowPlayingLineHeight: 86

    readonly property real heroHomeDockTracking: -5
    readonly property real heroNarrowTracking: -1.6
    readonly property real heroNowPlayingTracking: -2
    function heroTracking(size: real): real { return -size / 28; }

    readonly property bool animate: !Appearance.reducedMotion
    readonly property QtObject motionFast: Appearance.animation.elementMoveFast
    readonly property QtObject motion: Appearance.animation.elementMove
    readonly property QtObject motionSmall: Appearance.animation.elementMoveSmall
    readonly property QtObject motionEnter: Appearance.animation.elementMoveEnter
    readonly property QtObject motionExit: Appearance.animation.elementMoveExit

    // Ask the image CDN for the displayed size (§11.5). Covers come at 54-120 px from
    // the service; googleusercontent accepts a size suffix, ytimg has fixed variants.
    function thumb(url: string, px: int): string {
        if (!url || px <= 0) return url || "";
        const step = Math.min(1200, Math.ceil(px / 60) * 60);
        if (/googleusercontent\.com|ggpht\.com/.test(url)) {
            const base = url.replace(/=[swh][0-9][^/?]*$/, "");
            return base + "=w" + step + "-h" + step + "-l90-rj";
        }
        if (/i\.ytimg\.com\/vi\//.test(url) && step <= 320)
            return url.replace(/\/(hq720|maxresdefault|sddefault|hqdefault)\.jpg.*$/, "/mqdefault.jpg");
        return url;
    }

    function plural(n: int, one: string, many: string): string {
        return n === 1 ? Translation.tr(one) : Translation.tr(many).arg(n);
    }

    // Service durations: seconds (tracks) or already-formatted text (episodes).
    function formatDuration(value): string {
        if (typeof value === "number") return value > 0 ? formatTime(value * 1000) : "";
        return value ? String(value) : "";
    }
    readonly property int restoreTimeout: 2000

    function formatTime(ms: real): string {
        const seconds = Math.max(0, Math.floor(ms / 1000));
        const hours = Math.floor(seconds / 3600);
        const minutes = Math.floor(seconds / 60) % 60;
        const prefix = hours ? hours + ":" + String(minutes).padStart(2, "0") : String(minutes);
        return prefix + ":" + String(seconds % 60).padStart(2, "0");
    }

    function longDuration(seconds: int): string {
        const hours = Math.floor(seconds / 3600);
        const minutes = Math.floor(seconds / 60) % 60;
        if (hours === 0)
            return Translation.tr("%1 min").arg(minutes);
        return Translation.tr("%1 h").arg(hours) + " " + Translation.tr("%1 min").arg(String(minutes).padStart(2, "0"));
    }
}
