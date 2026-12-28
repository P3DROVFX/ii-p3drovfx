pragma Singleton
import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.functions
import qs.services

Singleton {
    id: root

    // Album-art scheme (cover Now Playing style): set by the shell to a palette's `m3`
    // (m3colors names), null for the shell theme. Every col* below follows it.
    // Read inline, never through a `var` property: that is still undefined while the
    // singleton's colours first evaluate.
    property var dynamic: null
    readonly property color dynHover: ColorUtils.mix((root.dynamic ?? Appearance.m3colors).m3surfaceContainer, (root.dynamic ?? Appearance.m3colors).m3onSurface, 0.9)
    readonly property color dynActive: ColorUtils.mix((root.dynamic ?? Appearance.m3colors).m3surfaceContainer, (root.dynamic ?? Appearance.m3colors).m3onSurface, 0.8)
    readonly property color colBackground: root.dynamic ? Qt.rgba(root.dynamic.m3background.r, root.dynamic.m3background.g, root.dynamic.m3background.b, Appearance.colors.colLayer0.a) : Appearance.colors.colLayer0
    // For full pages over the app: with shell transparency on, the page below must not show.
    readonly property color colPage: Qt.rgba(root.colBackground.r, root.colBackground.g, root.colBackground.b, 1)
    readonly property color colOnBackground: root.dynamic ? root.dynamic.m3onBackground : Appearance.colors.colOnLayer0
    readonly property color colLayer1: root.dynamic ? Qt.rgba(root.dynamic.m3surfaceContainerLow.r, root.dynamic.m3surfaceContainerLow.g, root.dynamic.m3surfaceContainerLow.b, Appearance.colors.colLayer1.a) : Appearance.colors.colLayer1
    readonly property color colLayer2: root.dynamic ? Qt.rgba(root.dynamic.m3surfaceContainer.r, root.dynamic.m3surfaceContainer.g, root.dynamic.m3surfaceContainer.b, Appearance.colors.colLayer2.a) : Appearance.colors.colLayer2
    readonly property color colSurfaceHigh: root.dynamic ? root.dynamic.m3surfaceContainerHigh : Appearance.m3colors.m3surfaceContainerHigh
    readonly property color colSurfaceHighHover: root.dynamic ? ColorUtils.mix(root.dynamic.m3surfaceContainerHigh, root.dynamic.m3onSurface, 0.92) : Appearance.colors.colSurfaceContainerHighHover ?? Appearance.colors.colLayer2Hover
    readonly property color colSurfaceHighActive: root.dynamic ? ColorUtils.mix(root.dynamic.m3surfaceContainerHigh, root.dynamic.m3onSurface, 0.84) : Appearance.colors.colSurfaceContainerHighActive ?? Appearance.colors.colLayer2Active
    readonly property color colSurfaceHighest: root.dynamic ? root.dynamic.m3surfaceContainerHighest : Appearance.m3colors.m3surfaceContainerHighest
    // Floating chrome over content: the theme's surface colours may carry alpha.
    readonly property color colFloatingPrimaryContainer: Qt.rgba(colPrimaryContainer.r, colPrimaryContainer.g, colPrimaryContainer.b, 1)
    // Inset tab track inside the ring capsule (D): the low container, opaque.
    readonly property color colDockInset: Qt.rgba((root.dynamic ?? Appearance.m3colors).m3surfaceContainerLow.r, (root.dynamic ?? Appearance.m3colors).m3surfaceContainerLow.g, (root.dynamic ?? Appearance.m3colors).m3surfaceContainerLow.b, 1)
    readonly property color colFloatingSurface: Qt.rgba(colSurfaceHighest.r, colSurfaceHighest.g, colSurfaceHighest.b, 1)
    // A field inside a sheet/dialog (colFloatingSurface): the low container, opaque, so it
    // reads as an inset well in dark and light themes alike.
    readonly property color colFieldOnSheet: Qt.rgba((root.dynamic ?? Appearance.m3colors).m3surfaceContainerLow.r, (root.dynamic ?? Appearance.m3colors).m3surfaceContainerLow.g, (root.dynamic ?? Appearance.m3colors).m3surfaceContainerLow.b, 1)
    readonly property color colSurfaceHighestHover: root.dynamic ? ColorUtils.mix(root.dynamic.m3surfaceContainerHighest, root.dynamic.m3onSurface, 0.95) : Appearance.colors.colSurfaceContainerHighestHover
    readonly property color colSurfaceHighestActive: root.dynamic ? ColorUtils.mix(root.dynamic.m3surfaceContainerHighest, root.dynamic.m3onSurface, 0.85) : Appearance.colors.colSurfaceContainerHighestActive
    readonly property color colOnSurface: root.dynamic ? root.dynamic.m3onSurface : Appearance.colors.colOnSurface
    readonly property color colOnSurfaceVariant: root.dynamic ? root.dynamic.m3onSurfaceVariant : Appearance.colors.colOnSurfaceVariant
    readonly property color colSubtext: root.dynamic ? root.dynamic.m3outline : Appearance.colors.colSubtext
    readonly property color colOutline: root.dynamic ? root.dynamic.m3outlineVariant : Appearance.colors.colOutlineVariant
    readonly property color colPrimary: root.dynamic ? root.dynamic.m3primary : Appearance.colors.colPrimary
    readonly property color colPrimaryHover: root.dynamic ? ColorUtils.mix(root.dynamic.m3primary, root.dynamic.m3surfaceContainerHigh, 0.87) : Appearance.colors.colPrimaryHover
    readonly property color colPrimaryActive: root.dynamic ? ColorUtils.mix(root.dynamic.m3primary, root.dynamic.m3surfaceContainerHigh, 0.7) : Appearance.colors.colPrimaryActive
    readonly property color colOnPrimary: root.dynamic ? root.dynamic.m3onPrimary : Appearance.colors.colOnPrimary
    readonly property color colPrimaryContainer: root.dynamic ? root.dynamic.m3primaryContainer : Appearance.colors.colPrimaryContainer
    readonly property color colPrimaryContainerHover: root.dynamic ? ColorUtils.mix(root.dynamic.m3primaryContainer, root.dynamic.m3onPrimaryContainer, 0.9) : Appearance.colors.colPrimaryContainerHover
    readonly property color colPrimaryContainerActive: root.dynamic ? ColorUtils.mix(root.dynamic.m3primaryContainer, root.dynamic.m3onPrimaryContainer, 0.8) : Appearance.colors.colPrimaryContainerActive
    readonly property color colOnPrimaryContainer: root.dynamic ? root.dynamic.m3onPrimaryContainer : Appearance.colors.colOnPrimaryContainer
    readonly property color colSecondaryContainer: root.dynamic ? root.dynamic.m3secondaryContainer : Appearance.colors.colSecondaryContainer
    readonly property color colSecondaryContainerHover: root.dynamic ? ColorUtils.mix(root.dynamic.m3secondaryContainer, root.dynamic.m3onSecondaryContainer, 0.9) : Appearance.colors.colSecondaryContainerHover
    readonly property color colSecondaryContainerActive: root.dynamic ? ColorUtils.mix(root.dynamic.m3secondaryContainer, root.dynamic.m3onSecondaryContainer, 0.54) : Appearance.colors.colSecondaryContainerActive
    readonly property color colOnSecondaryContainer: root.dynamic ? root.dynamic.m3onSecondaryContainer : Appearance.colors.colOnSecondaryContainer
    readonly property color colTertiary: root.dynamic ? root.dynamic.m3tertiary : Appearance.colors.colTertiary
    readonly property color colOnTertiary: root.dynamic ? root.dynamic.m3onTertiary : Appearance.colors.colOnTertiary
    readonly property color colTertiaryContainer: root.dynamic ? root.dynamic.m3tertiaryContainer : Appearance.colors.colTertiaryContainer
    readonly property color colTertiaryContainerHover: root.dynamic ? ColorUtils.mix(root.dynamic.m3tertiaryContainer, root.dynamic.m3onTertiaryContainer, 0.9) : Appearance.colors.colTertiaryContainerHover
    readonly property color colTertiaryContainerActive: root.dynamic ? ColorUtils.mix(root.dynamic.m3tertiaryContainer, root.dynamic.m3onTertiaryContainer, 0.8) : Appearance.colors.colTertiaryContainerActive
    readonly property color colOnTertiaryContainer: root.dynamic ? root.dynamic.m3onTertiaryContainer : Appearance.colors.colOnTertiaryContainer
    readonly property color colError: root.dynamic?.m3error !== undefined ? root.dynamic.m3error : Appearance.colors.colError
    readonly property color colOnError: root.dynamic?.m3onError !== undefined ? root.dynamic.m3onError : Appearance.colors.colOnError
    readonly property color colErrorContainer: root.dynamic?.m3errorContainer !== undefined ? root.dynamic.m3errorContainer : Appearance.colors.colErrorContainer
    readonly property color colErrorContainerHover: root.dynamic?.m3errorContainer !== undefined && root.dynamic?.m3onErrorContainer !== undefined ? ColorUtils.mix(root.dynamic.m3errorContainer, root.dynamic.m3onErrorContainer, 0.90) : Appearance.colors.colErrorContainerHover
    readonly property color colErrorContainerActive: root.dynamic?.m3errorContainer !== undefined && root.dynamic?.m3onErrorContainer !== undefined ? ColorUtils.mix(root.dynamic.m3errorContainer, root.dynamic.m3onErrorContainer, 0.70) : Appearance.colors.colErrorContainerActive
    readonly property color colOnErrorContainer: root.dynamic?.m3onErrorContainer !== undefined ? root.dynamic.m3onErrorContainer : Appearance.colors.colOnErrorContainer
    readonly property color colLayer2Hover: root.dynamic ? Qt.rgba(root.dynHover.r, root.dynHover.g, root.dynHover.b, Appearance.colors.colLayer2.a) : Appearance.colors.colLayer2Hover
    readonly property color colLayer2Active: root.dynamic ? Qt.rgba(root.dynActive.r, root.dynActive.g, root.dynActive.b, Appearance.colors.colLayer2.a) : Appearance.colors.colLayer2Active
    readonly property color colErrorHover: root.dynamic?.m3error !== undefined ? ColorUtils.mix(root.dynamic.m3error, root.dynamic.m3surfaceContainerHigh, 0.85) : Appearance.colors.colErrorHover
    readonly property color colErrorActive: root.dynamic?.m3error !== undefined ? ColorUtils.mix(root.dynamic.m3error, root.dynamic.m3surfaceContainerHigh, 0.70) : Appearance.colors.colErrorActive
    readonly property color colInverseSurface: root.dynamic ? root.dynamic.m3inverseSurface : Appearance.m3colors.m3inverseSurface
    readonly property color colInverseOnSurface: root.dynamic ? root.dynamic.m3inverseOnSurface : Appearance.m3colors.m3inverseOnSurface
    readonly property color colInversePrimary: root.dynamic ? root.dynamic.m3inversePrimary : Appearance.m3colors.m3inversePrimary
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
        case "onpc-ghost": return ColorUtils.transparentize(colPrimaryContainer, 1);
        case "pc-glass": return ColorUtils.transparentize(colPrimaryContainer, 0.45);
        case "ontc": return colOnTertiaryContainer;
        case "ontc-soft": return colOnTertiaryContainerSoft;
        case "tertiary-container": return colTertiaryContainer;
        case "error": return colErrorContainer;
        case "danger": return colError;
        case "text": return colPrimarySoftHoverTransparent;
        case "text-inverse": return ColorUtils.transparentize(colInverseOnSurface, 1);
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
        case "onpc-ghost": return ColorUtils.transparentize(colOnPrimaryContainer, 0.90);
        case "pc-glass": return ColorUtils.transparentize(colPrimaryContainer, 0.25);
        case "ontc": return ColorUtils.transparentize(colOnTertiaryContainer, 0.10);
        case "ontc-soft": return colOnTertiaryContainerSoftHover;
        case "tertiary-container": return colTertiaryContainerHover;
        case "error": return colErrorContainerHover;
        case "danger": return colErrorHover;
        case "text": return colPrimarySoftHover;
        case "text-inverse": return ColorUtils.transparentize(colInverseOnSurface, 0.88);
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
        case "onpc-ghost":
        case "pc-glass": return ColorUtils.transparentize(colOnPrimaryContainer, 0.80);
        case "ontc": return ColorUtils.transparentize(colOnTertiaryContainer, 0.20);
        case "ontc-soft": return colOnTertiaryContainerSoftActive;
        case "tertiary-container": return colTertiaryContainerActive;
        case "error": return colErrorContainerActive;
        case "danger": return colErrorActive;
        case "text": return colPrimarySoftActive;
        case "text-inverse": return ColorUtils.transparentize(colInverseOnSurface, 0.8);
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
        case "onpc-ghost":
        case "pc-glass": return colOnPrimaryContainer;
        case "ontc": return colTertiaryContainer;
        case "ontc-soft": return colOnTertiaryContainer;
        case "tertiary-container": return colOnTertiaryContainer;
        case "error": return colError;
        case "danger": return colOnError;
        case "text": return colPrimary;
        case "text-inverse": return colInverseOnSurface;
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
    // A colour from an optional scheme (same names as here), else ours. Lets a subtree take
    // another scheme — the cover Now Playing's side panel — without forking components.
    function sc(scheme, name: string): color {
        return scheme && scheme[name] !== undefined ? scheme[name] : root[name];
    }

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
    // Progressive blur under the floating chrome (MusicEdgeBlur).
    readonly property int edgeBlurFeather: 40       // transition past the chrome
    readonly property int edgeBlurMargin: 64        // extra page sampled by the blur
    readonly property real edgeBlurSolid: 0.45      // share of the covered band fully blurred
    readonly property real edgeBlurScrim: 0.62

    readonly property int narrowBreakpoint: 900
    readonly property int wideBreakpoint: 1100
    function initialWidth(screenWidth: real): int {
        return Math.round(Math.min(1500, Math.max(900, 0.92 * (screenWidth || 1920))) + 40);
    }
    function initialHeight(screenHeight: real): int {
        return Math.round(Math.min(700, Math.max(460, 0.62 * (screenHeight || 1080))) + 100);
    }
    readonly property int windowMinWidth: 400
    readonly property int windowMinHeight: 560
    readonly property int topBarHeight: 64
    readonly property int searchHeight: 48
    readonly property int searchMaxWidth: 520
    readonly property int topBarCompactWidth: 520   // narrow header: search folds into a button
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
    // Expressive song rows (every list but the queue).
    readonly property int listRowHeight: 68
    readonly property real listRowRadius: 14 * Appearance.rounding.scale
    readonly property int listRowCover: 48
    readonly property int listLeadWidth: 60
    readonly property int listNumberSize: 26
    readonly property int listTitleSize: 15
    readonly property int listTitleGap: 2
    readonly property int listSubtitleWeight: 600
    readonly property int listRowPadRight: 8
    readonly property int listRowGap: 5
    // Album/playlist sidebar (wide windows).
    readonly property int collectionSideMin: 900
    readonly property int collectionSideWidthMin: 300
    readonly property int collectionSideWidthMax: 400
    readonly property real collectionSideRatio: 0.3
    readonly property int collectionSidePad: 20
    readonly property int collectionCoverMin: 160
    readonly property int collectionCoverHide: 72
    readonly property int collectionTitleSize: 56
    readonly property int collectionTitleMin: 40
    readonly property int collectionTitleLong: 22
    readonly property real collectionTitleLine: 0.92
    readonly property int collectionPlaySize: 64
    readonly property int collectionActionSize: 48
    readonly property int collectionChipHeight: 40
    readonly property int collectionChipAvatar: 28
    // Home variety: dense tiles, card shelf, spotlight band.
    readonly property int tileHeight: 72
    readonly property int tileCover: 56
    readonly property int tileMinWidth: 260
    readonly property int tileMaxColumns: 4
    readonly property int tileGap: 8
    readonly property int tileRows: 2
    readonly property int tileRowsOpen: 4
    readonly property int cardWidthLarge: 200
    readonly property int spotlightPad: 24
    readonly property int spotlightTitleSize: 40
    // Artist hero: photo fills the card, name in the display face.
    readonly property int artistHeroNarrow: 720
    readonly property int artistHeroMin: 340
    readonly property int artistHeroMax: 480
    readonly property real artistHeroRatio: 0.34
    readonly property int artistHeroPad: 40
    readonly property int artistHeroTopRoom: 48
    readonly property int artistHeroTextMax: 640
    readonly property int artistHeroDecode: 1800
    readonly property int artistNameSize: 128
    readonly property int artistNameNarrow: 72
    readonly property int artistDescLines: 2
    readonly property int artistDescLinesOpen: 8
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
    readonly property int railSourceHeight: 44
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
    // Cards that keep their rectangle (text on the picture, 16:9): corners open this much on hover.
    readonly property int hoverRadiusStep: 4
    // Square covers turn into a shape on hover, one per kind of item.
    function hoverShape(type: string): string {
        switch (type) {
        case "artist": return "Cookie7Sided";
        case "album": return "Cookie12Sided";
        case "playlist": return "Clover4Leaf";
        case "podcast":
        case "episode": return "Sunny";
        default: return "Cookie9Sided";
        }
    }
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
    readonly property int toastRadius: 28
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
        listenagain:{ title: 104, right: 320, min: 280 },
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
        preferences:{ title: 80,  right: 580, min: 240 }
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
    readonly property real styleMiniAspect: 1.8
    readonly property int styleMark: 32
    readonly property int playlistSuggestions: 5
    readonly property int artistSongs: 5
    readonly property int radioLimit: 25
    readonly property int homeSongsShown: 12       // songs of a section that fit on screen
    readonly property int homeRenewAfter: 120000   // ms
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
    readonly property real menuClosedScale: 0.92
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
    readonly property int sheetSectionGap: 22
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
    readonly property int npArtMin: 140              // phone layout: the cover shrinks to fit the height
    readonly property int npSheetTabs: 52             // phone layout: queue/lyrics/related strip at the foot
    readonly property int npSheetGrabber: 28          // phone layout: the sheet's drag handle band
    readonly property real npSheetDismiss: 0.22       // … a drag past this share of its height closes it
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
    readonly property int npTitleLines: 3
    readonly property real npTitleMinFit: 0.4
    readonly property int listRowRadiusPicked: 30
    readonly property int listPickMark: 28
    readonly property int listFilterWidth: 300
    readonly property int dragGhostText: 220
    readonly property int miniWidth: 400
    readonly property int miniPad: 10
    readonly property int miniCover: 80
    readonly property int miniHeight: miniCover + miniPad * 2
    readonly property int miniRadius: 30
    readonly property int miniFlick: 60
    readonly property int ambientMargin: 88
    readonly property int ambientTitleMax: 96
    readonly property int ambientControls: 620
    readonly property int searchGroupMax: 5         // rows per kind in the "All" search
    readonly property int npControl: 88
    readonly property int npControlCompact: 64      // phone layout transport
    readonly property real npLikedRadius: 0.3        // liked toggle: circle → rounded square (share of its size)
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
    // Transport: the pressed button takes width from its neighbour (no radius morph).
    readonly property int npPressGrow: 18
    // Open/close: content starts after the surface has grown this far, rising this much.
    readonly property real npContentDelay: 0.35
    readonly property int npContentRise: 48
    readonly property int pageEnterRise: 24
    readonly property int npTransportGap: 6
    readonly property int playerPressGrow: 10
    // Queue drag: the lifted row and the edge band that scrolls the list.
    readonly property real queueLiftScale: 1.02
    readonly property int queueAutoScrollBand: 48
    readonly property int queueAutoScrollStep: 10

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
    // Dock styles (Início B · dock variações). Shared: tab items with labels, onpc pause.
    readonly property int dockReserveGap: 20
    readonly property int dockTitle: 16
    readonly property int dockTitleLine: 22
    readonly property int dockTitleSmall: 15
    readonly property int dockTitleSmallLine: 21
    readonly property int dockSub: 13
    readonly property int dockSubLine: 18
    readonly property int dockTitleWeight: 650
    readonly property int dockPlayIcon: 28
    readonly property int dockPlayIconLarge: 30
    readonly property int dockBarHeight: 72          // A, B, E: one 72 bar, r36
    readonly property int dockBarItem: 56
    readonly property int dockBarItemPad: 18
    readonly property int dockBarItemPadTight: 16
    readonly property int dockBarPad: 8
    // A · split pill: player 380 (36 8 8 36) beside the tabs (8 36 36 8).
    readonly property int dockSplitPlayer: 380
    readonly property int dockSplitPlay: 52
    readonly property int dockSplitPlayIcon: 28
    readonly property int dockSplitLike: 44
    readonly property int dockSplitGap: 12
    // B · tabs + cover widget: 440 x 200 r32, art fills, fades up into the container colour.
    readonly property int dockWidgetWidth: 440
    readonly property int dockWidgetHeight: 200
    readonly property int dockWidgetRadius: 32
    readonly property int dockWidgetPadL: 20
    readonly property int dockWidgetPadR: 16
    readonly property int dockWidgetExpand: 40
    readonly property int dockWidgetCtl: 44
    readonly property int dockWidgetPlay: 56
    readonly property int dockWidgetGap: 16
    readonly property int dockWidgetInset: 12
    // C · vertical pill with cover: 680 wide, player 92 (40 40 8 8), art fades left.
    readonly property int dockCoverWidth: 680
    readonly property int dockCoverHeight: 92
    readonly property int dockCoverRadius: 40
    readonly property int dockCoverPadL: 28
    readonly property int dockCoverPadR: 14
    readonly property int dockCoverPlay: 60
    readonly property int dockCoverCtl: 44
    readonly property int dockCoverChip: 26
    // B and C display titles.
    readonly property int dockDisplayTitle: 28
    readonly property int dockDisplayTitleLine: 30
    // D · single capsule with ring: 84 tall, ring 68 (stroke 4), cover 54, inset tabs 64.
    readonly property int dockRingHeight: 84
    readonly property int dockRing: 68
    readonly property int dockRingStroke: 4
    readonly property int dockRingCover: 54
    readonly property int dockRingText: 170
    readonly property int dockRingPlay: 56
    readonly property int dockRingInset: 64
    readonly property int dockRingInsetPad: 4
    readonly property int dockRingItemGap: 2
    // E · player inside the tab bar, right after the current tab.
    readonly property int dockTabsPlayer: 360
    readonly property int dockTabsCover: 44
    readonly property int dockTabsCtl: 40
    readonly property int dockTabsPlay: 44
    readonly property int dockTabsPad: 6
    // Preferences previews: each dock drawn on a stage this wide, then scaled.
    readonly property int dockPreviewStage: 1240
    readonly property int dockPreviewHeight: 96
    // Cover Now Playing (Tocando agora — capa): the cover fills the page behind a fade into
    // a scheme made from it; giant title, wavy seek, a grid of large controls and volume.
    readonly property int npPaletteSample: 120
    readonly property int npPaletteGrid: 24
    readonly property int npPaletteFade: 600
    readonly property real npCoverArtScale: 1.156     // art square vs page width (1480 / 1280)
    readonly property real npCoverArtMinH: 1.4        // … and vs page height
    readonly property real npCoverArtX: 0.135        // offset left, share of the square
    readonly property real npCoverArtY: 0.203        // offset up, share of the square
    readonly property int npCoverPad: 28
    readonly property real npCoverTopShade: 0.5
    readonly property int npPanelBlur: 64
    readonly property int npCoverTop: 48
    readonly property int npCoverGlassGap: 8
    readonly property int npCoverSegGap: 3
    readonly property int npCoverSegPad: 20
    readonly property int npCoverSegInner: 6
    readonly property int npCoverTitle: 104
    readonly property int npCoverTitleLine: 96
    readonly property int npCoverTitleMin: 52
    readonly property int npCoverArtist: 22
    readonly property int npCoverArtistLine: 28
    readonly property int npCoverLike: 64
    readonly property int npCoverBlockGap: 22
    readonly property int npCoverTime: 44
    readonly property int npCoverWaveHeight: 24
    readonly property int npCoverWaveStroke: 5
    readonly property int npCoverWaveLength: 24
    readonly property int npCoverWaveAmp: 4
    readonly property int npCoverHandleW: 6
    readonly property int npCoverGridGap: 10
    readonly property int npCoverPlay: 140
    readonly property int npCoverPlayRadius: 40
    readonly property int npCoverPlayIcon: 56
    readonly property int npCoverRow1: 72
    readonly property int npCoverRow2: 58
    readonly property int npCoverBtnRadius: 24
    readonly property int npCoverBtnRadiusPressed: 14
    readonly property int npCoverSkipIcon: 30
    readonly property int npCoverVolume: 216
    readonly property int npCoverVolumeRadius: 28
    readonly property int npCoverVolumeBar: 36
    readonly property int npCoverVolumeMin: 780       // stage width under which the volume card hides
    readonly property int npCoverLabelsMin: 600       // … and the action labels
    readonly property int npCoverCompactTop: 440      // … and the Music/Video labels
    // Clean Now Playing (Tocando agora — limpo): centered Cookie12Sided cover with progress ring,
    // display title, artist + time, connected transport bar, and clean lyrics panel.
    readonly property int npCleanRingMax: 440
    readonly property int npCleanRingMin: 220
    readonly property real npCleanCoverRatio: 364 / 440
    readonly property real npCleanGlowOpacity: 0.35
    readonly property real npCleanGlowScale: 1.25
    readonly property int npCleanRingStroke: 6
    readonly property int npCleanKnobRadius: 11
    readonly property int npCleanKnobStroke: 4
    readonly property int npCleanChipHeight: 44
    readonly property int npCleanTopButton: 48
    readonly property int npCleanCaptionTop: 18
    readonly property int npCleanCaptionSize: 12
    readonly property real npCleanCaptionTracking: 1.6
    readonly property int npCleanTitleSize: 60
    readonly property int npCleanTitleLine: 62
    readonly property int npCleanTitleMin: 28
    readonly property real npCleanTitleTracking: -1.8
    readonly property int npCleanArtistSize: 18
    readonly property int npCleanArtistLine: 24
    readonly property int npCleanTimeSize: 15
    readonly property int npCleanSideBtn: 52
    readonly property int npCleanTransportHeight: 64
    readonly property int npCleanSkipWidth: 72
    readonly property int npCleanPlayWidth: 104
    readonly property int npCleanPlayRadius: 22
    readonly property int npCleanSkipInnerRadius: 12
    readonly property int npCleanPlayIcon: 34
    readonly property int npCleanSkipIcon: 30
    readonly property int npCleanControlsGap: 14
    readonly property int npCleanControlsBottom: 20
    readonly property int npCleanPanelWidth: 400
    readonly property int npCleanPanelPadLeft: 24
    readonly property int npCleanPanelPad: 18
    readonly property int npCleanLyricSize: 22
    readonly property int npCleanLyricLine: 28
    readonly property int npCleanLyricActiveSize: 34
    readonly property int npCleanLyricActiveLine: 38
    readonly property int npCleanLyricGap: 18
    // Immersive Home (Início C — mídia): top pill nav, 520 hero, continue cards, top-4
    // overlap posters, release banner, made-for-you mixes, recap + stats, 5-col shelves.
    readonly property int immersiveHeaderHeight: 76
    readonly property int immersiveNavHeight: 60
    readonly property int immersiveNavItemHeight: 48
    readonly property int immersiveNavItemPad: 18
    readonly property int immersiveHeroHeight: 520
    readonly property int immersiveHeroNarrow: 430
    readonly property int immersiveHeroTitle: 112
    readonly property int immersiveHeroTitleMin: 48
    readonly property int immersiveHeroTopCard: 320
    readonly property int immersiveSectionTop: 36
    readonly property int immersiveSectionTitle: 28
    readonly property int immersiveContinueHeight: 200
    readonly property int immersiveTopRankSize: 200
    readonly property int immersiveReleaseHeight: 360
    readonly property int immersiveReleaseCover: 312
    readonly property int immersiveMixHeight: 260
    readonly property int immersiveMixMosaic: 128
    readonly property int immersiveRecapMinHeight: 220
    readonly property int immersivePlayerMaxWidth: 1000
    readonly property int dockSearchWidth: 380
    readonly property int dockLogo: 44
    readonly property int heroDockHeight: 372
    readonly property int heroDockPlayGap: 32
    readonly property int heroDockArtistsSize: 18
    readonly property int heroDockArtistsLineHeight: 24
    readonly property int heroDockCollage: 600
    readonly property int heroDockChips: 4
    // Taste-ranked home: artists kept, artists matched against sections, minimum share of a
    // section's items that must be "yours" to rank above Discover, and the artists row floor.
    readonly property int tasteTopArtists: 12
    readonly property int tasteMatchArtists: 40
    readonly property real tasteSectionMin: 0.1
    readonly property int tasteArtistsMin: 4
    // Taste hero: lead artist full bleed on the right (share of the width), fading into the
    // banner colour; the name on the photo; the next artists as a pill row at the foot.
    readonly property int tasteHeroHeight: 440
    readonly property int tasteHeroHeightNarrow: 380
    readonly property int tasteHeroPad: 32
    readonly property int tasteHeroTitle: 128
    readonly property int tasteHeroTitleNarrow: 72
    readonly property int tasteHeroNameSize: 140
    readonly property real tasteHeroArtShare: 0.58
    readonly property int tasteHeroArtMin: 760
    readonly property real tasteHeroBackdropOpacity: 0.3
    readonly property int tasteHeroPhotoPx: 1200
    readonly property real tasteHeroPhotoHover: 1.02
    readonly property real tasteHeroFadeMid: 0.22
    readonly property real tasteHeroFadeEnd: 0.5
    readonly property real tasteHeroFootScrim: 0.5
    readonly property int tasteHeroPillRow: 52
    readonly property int tasteHeroFaces: 6
    readonly property int tasteHeroFace: 40
    readonly property int tasteHeroFaceRing: 6
    readonly property int tasteHeroFaceName: 160
    // "Yours" row: liked block share, mosaic size, names listed, playlists shown.
    readonly property real yoursLikedRatio: 0.45
    readonly property int yoursMosaic: 168
    readonly property int yoursLikedNames: 3
    readonly property int yoursPlaylists: 8
    readonly property int yoursTwoColumnMin: 1100
    readonly property int yoursTilesTwoMin: 560
    // Collage frame positions inside the 600 px box (quadro HomeExpressiva).
    readonly property var heroDockCollageItems: [
        { x: 254, y: 16, w: 168, h: 340, radius: 84, rotation: -35, shape: "" },
        { x: 60, y: 8, w: 156, h: 156, radius: 0, rotation: 0, shape: "Circle" },
        { x: 457, y: 25, w: 112, h: 112, radius: 0, rotation: 0, shape: "Cookie9Sided" },
        { x: 432, y: 195, w: 150, h: 150, radius: 0, rotation: 0, shape: "Sunny" },
        { x: 114, y: 235, w: 104, h: 104, radius: 0, rotation: 0, shape: "Cookie7Sided" }
    ]
    // Endless home feed: loading, then the blocks shared by the three layouts.
    readonly property int feedMaxBlocks: 160
    readonly property int feedBatch: 3
    readonly property int feedMaxMisses: 10
    readonly property int feedItems: 20
    readonly property int feedMinItems: 4
    readonly property int feedChartItems: 12
    readonly property real feedAhead: 2.5        // screens left before the next batch loads
    readonly property int feedTopButtonAfter: 3   // screens scrolled before "Back to top"
    readonly property int pullDistance: 64        // overshoot that refreshes the home when let go
    readonly property int pullIndicator: 48
    readonly property int feedPad: 24
    readonly property int feedTitleSize: 40
    readonly property int feedTitleMin: 26
    readonly property real feedDisplayRatio: 0.52   // average glyph width of axesDisplay, in ems
    readonly property int feedSideWidth: 300
    readonly property int feedSeedCover: 168
    readonly property int feedSceneHeight: 460
    readonly property int feedSceneTitle: 128
    readonly property int feedSceneCard: 148
    readonly property int feedArtistWidth: 340
    readonly property int feedGenreHeight: 208
    readonly property int feedGenreTitle: 88
    readonly property int feedGenreCard: 148
    readonly property int feedGenreShape: 260
    readonly property int feedBentoCell: 188
    readonly property int feedPosterWidth: 168
    readonly property int feedPosterNumber: 170
    readonly property int feedPodiumHeight: 236
    readonly property int feedPodiumCover: 132
    readonly property int feedPodiumNumber: 120
    readonly property int feedWideWidth: 340
    readonly property int feedWideHeight: 200
    readonly property int feedArtistShape: 168
    readonly property var feedShapes: ["Cookie9Sided", "Sunny", "Clover4Leaf", "Cookie12Sided", "Flower", "Cookie7Sided", "SoftBurst", "Circle"]
    readonly property int heroCaptionSize: 13
    readonly property real heroCaptionTracking: 1.6
    readonly property int dockRow2Height: 168
    readonly property int dockReleaseCover: 136
    readonly property int dockReleaseCoverMax: 240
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
    // Constant faces for the expressive lists: condensed heavy numbers, the playing row
    // set wider and bolder (swapped, never interpolated: each axes object is one face).
    readonly property var axesNumber: ({ "wght": 800, "wdth": 40, "ROND": rond })
    readonly property var axesRowTitle: ({ "wght": 700, "wdth": 100, "ROND": rond })
    readonly property var axesRowCurrent: ({ "wght": 800, "wdth": 125, "ROND": rond })
    readonly property var axesDisplay: ({ "wght": 900, "wdth": 45, "ROND": 100 })
    // Marquee Now Playing: the widths a line can be set in before the last small stretch.
    // One face each, so a handful of constant steps (MarqueeLayout.js picks one per line).
    readonly property var axesMarquee: [88, 100, 112, 130, 151].map(w => ({ "wght": 900, "wdth": w, "ROND": 100, "opsz": 144 }))
    // The same letters at list and heading sizes (112 wide).
    readonly property var axesMarqueeText: axesMarquee[2]
    readonly property real marqueeTracking: -0.02      // em
    // The marquee page is one vivid colour with its ink on top. Light schemes keep the vivid
    // tone in the container (intense, fidelity) or, when that is a pastel, in the primary.
    readonly property bool marqueeOnContainer: Appearance.m3colors.darkmode
        || ColorUtils.relativeLuminance(root.colPrimaryContainer) < 0.3
    readonly property color marqueeBg: { const c = root.marqueeOnContainer ? root.colPrimaryContainer : root.colPrimary; return Qt.rgba(c.r, c.g, c.b, 1); }
    readonly property color marqueeInk: ColorUtils.mostReadable(root.marqueeBg,
        [root.marqueeOnContainer ? root.colOnPrimaryContainer : root.colOnPrimary, "#ffffff", "#000000"], 4.5)
    readonly property color marqueeDim: ColorUtils.mix(root.marqueeInk, root.marqueeBg, 0.34)
    readonly property color marqueeWell: ColorUtils.mix(root.marqueeBg, "#000000", 0.8)
    readonly property color marqueeWellHover: ColorUtils.mix(root.marqueeBg, "#000000", 0.7)
    readonly property color marqueeWellActive: ColorUtils.mix(root.marqueeBg, "#000000", 0.6)
    // The curves of the mix editor, one hue per tool, light or dark enough for what `ink` is written on.
    function mixCurveColor(kind: string, ink: color): color {
        const hue = { volume: 0.56, eq: 0.12, filter: 0.9, fx: 0.4 }[kind] ?? 0.56;
        return ink.hslLightness > 0.5 ? Qt.hsla(hue, 0.95, 0.7, 1) : Qt.hsla(hue, 0.9, 0.3, 1);
    }

    // Relief Now Playing: one pair of colours from the cover, dark glass over the map, three font faces.
    // Between two songs the pair is halfway between their covers (ReliefTurn, while the page exists).
    property var reliefTurn: null
    property string leadCover: ""      // the cover that colours the app while the Now Playing changes songs
    readonly property color reliefBase: root.reliefTurn ? root.reliefTurn.base : Qt.rgba(root.colPrimaryContainer.r, root.colPrimaryContainer.g, root.colPrimaryContainer.b, 1)
    readonly property color reliefInk: root.reliefTurn ? root.reliefTurn.ink : Qt.rgba(root.colOnPrimaryContainer.r, root.colOnPrimaryContainer.g, root.colOnPrimaryContainer.b, 1)
    readonly property color reliefGlass: { const c = ColorUtils.mix(root.reliefBase, "#000000", 0.72); return Qt.rgba(c.r, c.g, c.b, 0.8); }
    // Without the blur behind it (the recommendations under the queue) the glass is denser.
    readonly property color reliefGlassFlat: Qt.rgba(root.reliefGlass.r, root.reliefGlass.g, root.reliefGlass.b, 0.9)
    readonly property color reliefHover: Qt.rgba(root.reliefInk.r, root.reliefInk.g, root.reliefInk.b, 0.1)
    readonly property color reliefPress: Qt.rgba(root.reliefInk.r, root.reliefInk.g, root.reliefInk.b, 0.18)
    readonly property color reliefRail: ColorUtils.mix(root.reliefInk, root.reliefBase, 0.42)
    readonly property var axesReliefTitle: ({ "wght": 880, "wdth": 108, "ROND": 100, "opsz": 144 })
    readonly property var axesReliefVerse: ({ "wght": 880, "wdth": 112, "ROND": 100, "opsz": 144 })
    readonly property var axesReliefText: ({ "wght": 720, "wdth": 104, "ROND": 100, "opsz": 144 })
    readonly property int reliefMove: 600              // the island slides, a panel opens
    readonly property int reliefTick: 33               // 30 frames a second
    readonly property real reliefMapScale: 0.75        // resolution of the map: whole, it took 5 ms of GPU a frame at 1080p
    readonly property int reliefPanel: 644
    // How the map hears: the pulse is the weight of the bass and moves slowly; a hit is a sudden
    // rise, measured against the song's own hits, so a quiet song beats as much as a loud one.
    readonly property real reliefSpeed: 0.08
    readonly property real reliefLevelBoost: 3
    readonly property real reliefBeatBoost: 14
    readonly property int reliefBassBands: 6
    readonly property real reliefAttack: 0.35
    readonly property real reliefRelease: 0.07
    readonly property real reliefHitAttack: 0.75       // of the way to the hit in one step
    readonly property real reliefHitDecay: 0.82        // a step, about 0.12 s to half
    readonly property real reliefSwellSpeed: 0.1       // cover radii a step, the swell a hit sends out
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

    // ── Mixer ────────────────────────────────────────────────────────────────
    readonly property bool mixIconFilled: false
    readonly property int mixGroupGap: 3
    readonly property int mixRowPitch: 110     // row 64 + transition 40 + two gaps
    readonly property int mixToolbarHeight: 48
    readonly property int mixToolbarLarge: 52
    readonly property int mixControlSmall: 32
    readonly property int mixControlHeight: 40
    readonly property int mixControlLarge: 52
    readonly property real mixInnerRadius: 6 * Appearance.rounding.scale
    readonly property real mixInnerRadiusWide: 8 * Appearance.rounding.scale
    readonly property int mixSeamRowW: 72
    readonly property int mixSeamRowH: 28
    readonly property int mixSeamChipW: 57
    readonly property int mixSeamChipH: 34
    readonly property int mixSeamBarW: 84
    readonly property int mixSeamBarH: 34
    readonly property int mixSeamHeroW: 348
    readonly property int mixSeamHeroH: 76
    readonly property int mixPopoverWidth: 320
    readonly property int mixPopoverPadding: 14
    readonly property int mixBpmCardWidth: 268
    readonly property int mixBpmValueSize: 44
    readonly property int mixSwitchWidth: 44
    readonly property int mixSwitchHeight: 26
    readonly property int mixSwitchThumb: 20
    readonly property int mixWaveHeight: 20
    readonly property real mixWaveAmplitude: 3.0
    readonly property real mixWaveLength: 24.0
    readonly property real mixSplitAmplitude: 9.0
    readonly property real mixSplitWaveLength: 13.0
    readonly property real mixSplitWaveSpeed: 3.0
    readonly property int mixHeroTitleSize: 56
    readonly property int mixDisplaySize: 40
    readonly property int mixDeckTitleSize: 104
    readonly property int mixDeckTitleMed: 88
    readonly property int mixDeckTitleSm: 76
    readonly property int mixNumberSize: 28
    readonly property int mixBadgeHeight: 28
    readonly property int mixRowGap: 6
    // Constant font axes tokens (reuse existing faces where identical to save memory).
    readonly property var axesMixHeading: ({ "wght": 640, "wdth": 112, "ROND": 100, "opsz": 144 })
    readonly property var axesMixEditorial: ({ "wght": 650, "wdth": 118, "ROND": 60, "slnt": -10, "opsz": 144 })
    readonly property var axesMixHero: axesReliefVerse
    readonly property var axesMixTitle: axesReliefTitle
    readonly property var axesMixText: axesReliefText
    readonly property var axesMixDeck: ({ "wght": 860, "wdth": 74, "ROND": 100, "opsz": 144 })
    readonly property var axesMixDeckA: ({ "wght": 860, "wdth": 100, "ROND": 100, "opsz": 144 })
    readonly property var axesMixNumber: ({ "wght": 800, "wdth": 110, "ROND": 100, "opsz": 144 })
    readonly property var axesMixDisplayWide: ({ "wght": 900, "wdth": 122, "ROND": 100, "opsz": 144 })
    readonly property var axesMixStageA: ({ "wght": 880, "wdth": 122, "ROND": 100, "opsz": 144 })
    readonly property var axesMixStageB: ({ "wght": 880, "wdth": 112, "ROND": 100, "opsz": 144 })
    readonly property var axesMixQueueTitle: ({ "wght": 830, "wdth": 114, "ROND": 100, "opsz": 144 })
    readonly property var axesMixLyricsLine: ({ "wght": 820, "wdth": 95, "ROND": 100, "opsz": 144 })
    readonly property var axesMixEditorTitle: ({ "wght": 820, "wdth": 110, "ROND": 100, "opsz": 144 })
    readonly property var axesMixEditorHelpTitle: ({ "wght": 820, "wdth": 108, "ROND": 100, "opsz": 144 })
    readonly property var axesMixCueValue: ({ "wght": 800, "wdth": 100, "ROND": 100, "opsz": 144 })
    readonly property var axesMixStyleLabel: ({ "wght": 650, "wdth": 70, "ROND": 100 })
    readonly property var axesMixStyleLabelTight: ({ "wght": 650, "wdth": 52, "ROND": 100 })
    readonly property var axesMixOrganizeTitle: ({ "wght": 820, "wdth": 112, "ROND": 100, "opsz": 144 })
    function mixDark(c: color, factor: real): color {
        return Qt.rgba(c.r * factor, c.g * factor, c.b * factor, c.a);
    }

    readonly property bool animate: !Appearance.reducedMotion
    readonly property bool scrollBounce: animate && !(Config.options?.appearance?.settingsPerformanceMode ?? false)
    readonly property QtObject motionFast: Appearance.animation.elementMoveFast
    readonly property QtObject motion: Appearance.animation.elementMove
    readonly property QtObject motionSmall: Appearance.animation.elementMoveSmall
    readonly property QtObject motionEnter: Appearance.animation.elementMoveEnter
    readonly property QtObject motionExit: Appearance.animation.elementMoveExit
    // Side panel of Now playing: the page makes room for it, so it eases at both ends.
    readonly property QtObject motionResize: Appearance.animation.elementResize
    readonly property int panelDuration: Math.round(motionResize.duration * 1.4)

    function normalizeImageUrl(url: string): string {
        const u = (url || "").trim();
        if (!u) return "";
        if (u.startsWith("//")) return "https:" + u;
        return u;
    }

    // Ask the image CDN for the displayed size (§11.5). Covers come at 54-120 px from
    // the service; googleusercontent accepts a size suffix, ytimg has fixed variants.
    function thumb(url: string, px: int): string {
        const u = normalizeImageUrl(url);
        if (!u || px <= 0) return u;
        const step = Math.min(1200, Math.max(60, Math.ceil(px / 60) * 60));
        if (/googleusercontent\.com|ggpht\.com/.test(u)) {
            const m = u.match(/^([^?#]+?)(\?[^#]*)?(#.*)?$/);
            if (!m) return u;
            const path = m[1];
            const query = m[2] || "";
            const hash = m[3] || "";
            if (/=w\d+-h\d+/.test(path))
                return path.replace(/=w\d+-h\d+(?=[^/]*$)/, "=w" + step + "-h" + step) + query + hash;
            if (/=s\d+/.test(path))
                return path.replace(/=s\d+(?=[^/]*$)/, "=s" + step) + query + hash;
            if (/=[wh]\d+/.test(path))
                return path.replace(/=([wh])\d+(?=[^/]*$)/, "=$1" + step) + query + hash;
            return u;
        }
        if (/(i\d*\.ytimg\.com|img\.youtube\.com)\/vi\//.test(u) && u.indexOf("?") === -1 && step <= 320)
            return u.replace(/\/(hq720|maxresdefault|sddefault|hqdefault)\.jpg$/, "/mqdefault.jpg");
        return u;
    }

    // Numbers in the mixer follow the interface language, not the system locale.
    // Style names (Blend, Wave…) are names: only "By hand" and the kinds are translated.
    function mixStyleName(disp): string {
        const name = String(disp?.name || "Auto");
        return disp?.kind === "mix" && name !== "By hand" ? name : Translation.tr(name);
    }

    // Text on a container is light in dark themes: as a shadow it would glow.
    readonly property bool mixDarkTheme: root.colOnSecondaryContainer.hslLightness > 0.5
    readonly property color mixShadow: root.mixDarkTheme ? Qt.rgba(0, 0, 0, 0.45) : Qt.alpha(root.colOnSecondaryContainer, 0.22)
    // Thin lines of deck A on a dark card: its container colour would be lost there.
    readonly property color mixThreadA: root.mixDarkTheme ? root.colPrimary : root.colPrimaryContainer

    readonly property bool decimalComma: !/^(en|zh|ja|ko|he|hi|th)/i.test(String(Translation.languageCode || "en"))
    function decimal(value): string {
        const s = String(value);
        return root.decimalComma ? s.replace(".", ",") : s;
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
