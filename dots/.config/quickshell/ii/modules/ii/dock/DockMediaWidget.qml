pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Widgets
import Quickshell.Io
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.common.models
import qs.modules.common.utils
import "./widgets"
import "utilities" as Utility

Item {
    id: root
    readonly property Utility.DockWidgetColors theme: Utility.DockWidgetColors { kind: "media" }
    readonly property string widgetShape: Config.options?.dock?.widgetShapes?.media ?? ""

    property bool isVertical: false
    // Draw one square slot (cover + play/pause badge) on a horizontal dock too.
    property bool squareMode: Config.options?.dock?.mediaSquare ?? false
    readonly property bool square: root.isVertical || root.squareMode
    readonly property bool bareCover: root.square && !(Config.options?.dock?.squareWidgetBackgrounds ?? true)
        && Appearance.dockGlassWidgets !== true
    property var dockContent: null
    property int delegateIndex: -1

    readonly property real buttonSize: Appearance.sizes.dockButtonSize
    readonly property real dotMargin: root.dockContent?.dotMargin ?? Math.max(1, Math.round((Config.options?.dock.height ?? 60) * 0.2) - 2)
    readonly property real dotMarginV: root.dockContent?.dotMarginV ?? root.dotMargin
    readonly property real slotSize: root.dockContent?.buttonSlotSize ?? (buttonSize + dotMargin * 2)
    readonly property real slotHeight: root.dockContent
        ? (root.isVertical ? root.dockContent.buttonSlotSize : root.dockContent.buttonSlotHeight)
        : (buttonSize + dotMarginV * 2)
    readonly property real fixedSlots: isVertical ? 2.5 : 3
    readonly property real fixedLength: fixedSlots * slotSize

    implicitWidth: root.square ? root.slotSize : root.fixedLength
    implicitHeight: root.isVertical ? root.slotSize : root.slotHeight
    // Magnified with the icons, at the muted share the dock keeps for a widget
    // body: the delegate wrapper grows the slot by exactly the room this scale
    // needs, so the neighbours slide instead of being drawn over.
    readonly property real contentMagnification: root.dockContent ? root.dockContent._getSlotMagScale(root) : 1.0
    scale: root.contentMagnification
    transformOrigin: root.dockContent?.magnificationTransformOrigin ?? Item.Bottom

    readonly property real widgetRadius: (Config.options?.dock?.widgetRadius ?? -1) >= 0
        ? Config.options.dock.widgetRadius
        : (Appearance.rounding.windowRounding + 12)

    // Radius for a child of `size` px sitting `inset` px inside the card:
    // concentric with the card corner, never past a circle.
    function innerRadius(size, inset) {
        return Math.max(0, Math.min(size / 2, root.widgetRadius - Math.max(0, inset)));
    }

    // ── Media Player State ────────────────────────────────────────────────
    readonly property MprisPlayer currentPlayer: MprisController.activePlayer
    readonly property bool hasPlayer: !!currentPlayer
    readonly property bool isPlaying: currentPlayer?.isPlaying ?? false
    readonly property string title: StringUtils.cleanMusicTitle(currentPlayer?.trackTitle) || Translation.tr("No media")
    readonly property string artist: currentPlayer?.trackArtist || Translation.tr("Unknown Artist")
    readonly property string artUrl: MprisController.artUrl || ""
    readonly property string identity: currentPlayer ? (currentPlayer.identity ?? "") : ""
    readonly property var activeTrackRef: MprisController.activeTrack
    readonly property bool hasTrack: hasPlayer && (currentPlayer?.trackTitle?.length ?? 0) > 0

    property string displayTitle: ""
    property string displayArtist: ""
    property real titleOpacity: 1.0
    property real titleYOffset: 0.0

    property bool mediaHovered: false
    property bool _initialized: false

    readonly property real _dpr: Math.max(1, Screen.devicePixelRatio || 1)
    readonly property bool anyMouseContained: dragOverlay.containsMouse || (horizontalViewLoader.item?.anyButtonHovered ?? false)

    onAnyMouseContainedChanged: {
        if (anyMouseContained) {
            hoverExitTimer.stop();
            if (!root.mediaHovered) {
                root.mediaHovered = true;
                if (root.dockContent) root.dockContent.onButtonEntered(root);
            }
        } else {
            hoverExitTimer.restart();
        }
    }

    Timer {
        id: hoverExitTimer
        interval: 80
        repeat: false
        onTriggered: {
            if (!root.anyMouseContained) {
                root.mediaHovered = false;
                if (root.dockContent) root.dockContent.onButtonExited(root);
            }
        }
    }

    // ── Cover Art Resolution & Caching ────────────────────────────────────
    readonly property string cachedArtSource: CoverArt.source(root.artUrl)
    readonly property string effectiveArtSource: root.cachedArtSource || root.artUrl

    // ── Dynamic Color Scheme & M3 Tokens ──────────────────────────────────
    readonly property bool dynamicColorsEnabled: Config.options?.media?.dynamicAlbumColors ?? false
    readonly property bool useDynamicColors: !root.theme.themed && root.dynamicColorsEnabled && root.cachedArtSource !== ""

    Loader {
        id: dynamicColorLoader
        active: root.useDynamicColors
        sourceComponent: QtObject {
            readonly property ColorQuantizer quantizer: ColorQuantizer {
                source: root.cachedArtSource
                depth: 0
                rescaleSize: 1
            }
            readonly property color dominantColor: ColorUtils.mix(
                (quantizer.colors[0] ?? Appearance.colors.colPrimary),
                Appearance.colors.colPrimaryContainer, 0.8
            ) || Appearance.m3colors.m3secondaryContainer
            readonly property AdaptedMaterialScheme scheme: AdaptedMaterialScheme {
                color: dominantColor
            }
        }
    }

    readonly property var colorQuantizer: dynamicColorLoader.item?.quantizer ?? null
    readonly property color artDominantColor: dynamicColorLoader.item?.dominantColor ?? (ColorUtils.mix(
        Appearance.colors.colPrimary,
        Appearance.colors.colPrimaryContainer, 0.8
    ) || Appearance.m3colors.m3secondaryContainer)
    readonly property QtObject blendedColors: dynamicColorLoader.item?.scheme ?? null

    // ── Semantic Material 3 Expressive Tokens with Guaranteed Contrast ────
    // Surface
    readonly property color cardBgColor: root.theme.card(root.originalCardColor)
    readonly property color originalCardColor: {
        const scheme = root.useDynamicColors ? root.blendedColors : null;
        if (scheme) {
            return root.mediaHovered
                ? ColorUtils.mix(scheme.colLayer1, scheme.colOnLayer1, 0.92)
                : scheme.colLayer1;
        }
        return root.mediaHovered ? Appearance.colors.colLayer1Hover : Appearance.colors.colLayer1Base;
    }

    // Typography
    readonly property color cardTextColor: root.theme.themed ? root.theme.text : (root.useDynamicColors && root.blendedColors)
        ? root.blendedColors.colOnLayer0
        : Appearance.colors.colOnSurface

    readonly property color cardSubtextColor: root.theme.themed ? root.theme.muted : (root.useDynamicColors && root.blendedColors)
        ? root.blendedColors.colSubtext
        : Appearance.colors.colOnSurfaceVariant

    // Play / Pause Button
    readonly property color btnPlayBg: root.theme.themed ? root.theme.accent : root.isPlaying
        ? ((root.useDynamicColors && root.blendedColors) ? root.blendedColors.colPrimary : Appearance.colors.colPrimary)
        : ((root.useDynamicColors && root.blendedColors) ? root.blendedColors.colPrimaryContainer : Appearance.colors.colPrimaryContainer)

    readonly property color btnPlayBgHover: root.theme.themed ? ColorUtils.mix(root.theme.accent, root.theme.accentText, 0.88) : root.isPlaying
        ? ((root.useDynamicColors && root.blendedColors) ? root.blendedColors.colPrimaryHover : Appearance.colors.colPrimaryHover)
        : ((root.useDynamicColors && root.blendedColors) ? root.blendedColors.colPrimaryContainerHover : Appearance.colors.colPrimaryContainerHover)

    readonly property color btnPlayIconColor: root.theme.themed ? root.theme.accentText : root.isPlaying
        ? ((root.useDynamicColors && root.blendedColors) ? root.blendedColors.colOnPrimary : Appearance.colors.colOnPrimary)
        : ((root.useDynamicColors && root.blendedColors) ? root.blendedColors.colOnPrimaryContainer : Appearance.colors.colOnPrimaryContainer)

    // Next Button
    readonly property color btnNextBg: root.theme.themed ? root.theme.accent : (root.useDynamicColors && root.blendedColors)
        ? root.blendedColors.colSecondaryContainer
        : Appearance.colors.colSecondaryContainer

    readonly property color btnNextBgHover: root.theme.themed ? ColorUtils.mix(root.theme.accent, root.theme.accentText, 0.88) : (root.useDynamicColors && root.blendedColors)
        ? root.blendedColors.colSecondaryContainerHover
        : Appearance.colors.colSecondaryContainerHover

    readonly property color btnNextIconColor: root.theme.themed ? root.theme.accentText : (root.useDynamicColors && root.blendedColors)
        ? root.blendedColors.colOnSecondaryContainer
        : Appearance.colors.colOnSecondaryContainer

    // ── Track Text Transition Animation ────────────────────────────────────
    Connections {
        target: MprisController
        function onTrackChanged(reverse) {
            root.displayTitle = root.title;
            root.displayArtist = root.artist;
        }
    }

    function syncDisplayedTrack() {
        root.displayTitle = root.title;
        root.displayArtist = root.artist;
    }

    // The artist often arrives after the title; outside the fade there is
    // nothing to animate, just keep the shown text current.
    onArtistChanged: {
        if (!songSwitchAnimation.running)
            root.displayArtist = root.artist;
    }

    onTitleChanged: {
        if (root.displayTitle === "") {
            root.displayTitle = root.title;
            root.displayArtist = root.artist;
        } else if (songSwitchAnimation) {
            songSwitchAnimation.stop();
            songSwitchAnimation.start();
        }
    }

    onIdentityChanged: {
        if (root.displayTitle !== "" && songSwitchAnimation) {
            songSwitchAnimation.stop();
            songSwitchAnimation.start();
        }
    }

    SequentialAnimation {
        id: songSwitchAnimation
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "titleOpacity"
                to: 0.0
                duration: Appearance.reducedMotion ? 0 : 120
                easing.type: Easing.OutQuad
            }
            NumberAnimation {
                target: root
                property: "titleYOffset"
                to: -8
                duration: Appearance.reducedMotion ? 0 : 120
                easing.type: Easing.OutQuad
            }
        }
        // Read title/artist when the swap happens: PropertyAction values are
        // frozen at start(), so a title that lands mid-fade (MPRIS sends an
        // empty/old title first, the artist later) left the previous song shown.
        ScriptAction { script: root.syncDisplayedTrack() }
        PropertyAction { target: root; property: "titleYOffset"; value: 8 }
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "titleOpacity"
                to: 1.0
                duration: Appearance.reducedMotion ? 0 : 180
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: root
                property: "titleYOffset"
                to: 0.0
                duration: Appearance.reducedMotion ? 0 : 180
                easing.type: Easing.OutCubic
            }
        }
    }

    // ── Android-Style Album Art Crossfade & Scale Morph Transition ──────────
    property bool imgAActive: true
    property real artScaleA: 1.0
    property real artScaleB: 1.0
    // 0..1 blur per art slot; the incoming cover zooms out of a blur.
    property real artBlurA: 0.0
    property real artBlurB: 0.0
    property string activeArtSource: ""

    onEffectiveArtSourceChanged: {
        root.applyArtTransition(root.effectiveArtSource);
    }

    function _adoptHorizontalArt(newSrc) {
        const imgA = horizontalViewLoader.item?.artImgA ?? null;
        const imgB = horizontalViewLoader.item?.artImgB ?? null;
        if (!imgA || !imgB) {
            root.activeArtSource = newSrc;
            return;
        }
        imgA.source = newSrc;
        imgA.opacity = newSrc !== "" ? 1.0 : 0.0;
        imgB.source = "";
        imgB.opacity = 0.0;
        root.imgAActive = true;
        root.artScaleA = 1.0;
        root.artScaleB = 1.0;
        root.artBlurA = 0.0;
        root.artBlurB = 0.0;
        root.activeArtSource = newSrc;
    }

    function applyArtTransition(newSrc) {
        const imgA = horizontalViewLoader.item?.artImgA ?? null;
        const imgB = horizontalViewLoader.item?.artImgB ?? null;
        if (!imgA || !imgB) {
            root.activeArtSource = newSrc;
            return;
        }

        if (!root._initialized) {
            root._adoptHorizontalArt(newSrc);
            return;
        }

        const currentActive = root.imgAActive ? imgA : imgB;
        const currentIncoming = root.imgAActive ? imgB : imgA;

        if (newSrc === root.activeArtSource && currentActive.source !== "") {
            return;
        }

        // Silent upgrade when the cover cache lands for the track showing the remote URL
        if (root.cachedArtSource !== "" && newSrc === root.cachedArtSource && currentActive.source === root.artUrl) {
            currentActive.source = newSrc;
            root.activeArtSource = newSrc;
            return;
        }

        root.activeArtSource = newSrc;

        if (newSrc === "") {
            artFadeOutAnim.target = currentActive;
            artFadeOutAnim.restart();
            return;
        }

        if (currentActive.source === "" || currentActive.opacity <= 0.01) {
            currentActive.source = newSrc;
            currentActive.opacity = 1.0;
            if (root.imgAActive) { root.artScaleA = 1.0; root.artBlurA = 0.0; }
            else { root.artScaleB = 1.0; root.artBlurB = 0.0; }
            return;
        }

        currentIncoming.source = newSrc;
        currentIncoming.opacity = 0.0;
        if (root.imgAActive) { root.artScaleB = 1.18; root.artBlurB = 1.0; }
        else { root.artScaleA = 1.18; root.artBlurA = 1.0; }

        if (currentIncoming.status === Image.Ready) {
            root.startCrossfade();
        } else {
            artPreloadTimer.restart();
        }
    }

    function startCrossfade() {
        artPreloadTimer.stop();
        if (artCrossfadeAnim.running) artCrossfadeAnim.stop();

        const imgA = horizontalViewLoader.item?.artImgA ?? null;
        const imgB = horizontalViewLoader.item?.artImgB ?? null;
        if (!imgA || !imgB)
            return;

        const active = root.imgAActive ? imgA : imgB;
        const incoming = root.imgAActive ? imgB : imgA;

        artIncomingFade.target = incoming;
        artIncomingScale.target = root;
        artIncomingScale.property = root.imgAActive ? "artScaleB" : "artScaleA";

        artIncomingBlur.target = root;
        artIncomingBlur.property = root.imgAActive ? "artBlurB" : "artBlurA";
        artOutgoingBlur.target = root;
        artOutgoingBlur.property = root.imgAActive ? "artBlurA" : "artBlurB";

        artOutgoingFade.target = active;
        artOutgoingScale.target = root;
        artOutgoingScale.property = root.imgAActive ? "artScaleA" : "artScaleB";

        artCrossfadeAnim.restart();
    }

    Timer {
        id: artPreloadTimer
        interval: 180
        repeat: false
        onTriggered: root.startCrossfade()
    }

    ParallelAnimation {
        id: artCrossfadeAnim
        onFinished: {
            const imgA = horizontalViewLoader.item?.artImgA ?? null;
            const imgB = horizontalViewLoader.item?.artImgB ?? null;
            if (!imgA || !imgB)
                return;
            const oldActive = root.imgAActive ? imgA : imgB;
            oldActive.source = "";
            oldActive.opacity = 0;
            if (root.imgAActive) { root.artScaleA = 1.0; root.artBlurA = 0.0; }
            else { root.artScaleB = 1.0; root.artBlurB = 0.0; }
            root.imgAActive = !root.imgAActive;
        }

        NumberAnimation {
            id: artIncomingFade
            property: "opacity"
            from: 0.0
            to: 1.0
            duration: Appearance.reducedMotion ? 0 : 280
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            id: artIncomingScale
            from: 1.18
            to: 1.0
            duration: Appearance.reducedMotion ? 0 : 420
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            id: artIncomingBlur
            from: 1.0
            to: 0.0
            duration: Appearance.reducedMotion ? 0 : 420
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            id: artOutgoingBlur
            from: 0.0
            to: 1.0
            duration: Appearance.reducedMotion ? 0 : 220
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            id: artOutgoingFade
            property: "opacity"
            from: 1.0
            to: 0.0
            duration: Appearance.reducedMotion ? 0 : 220
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            id: artOutgoingScale
            from: 1.0
            to: 0.92
            duration: Appearance.reducedMotion ? 0 : 220
            easing.type: Easing.OutQuad
        }
    }

    SequentialAnimation {
        id: artFadeOutAnim
        property Item target
        NumberAnimation {
            target: artFadeOutAnim.target
            property: "opacity"
            to: 0.0
            duration: Appearance.reducedMotion ? 0 : 200
            easing.type: Easing.OutQuad
        }
        ScriptAction {
            script: {
                if (artFadeOutAnim.target) artFadeOutAnim.target.source = "";
            }
        }
    }

    Component.onCompleted: {
        root.displayTitle = root.title;
        root.displayArtist = root.artist;
        root._initialized = true;
        if (root.effectiveArtSource !== "") {
            root.applyArtTransition(root.effectiveArtSource);
        }
    }

    // ── Content Structure ──────────────────────────────────────────────────
    Item {
        id: contentRoot
        anchors.fill: parent
        anchors.leftMargin: root.dotMargin
        anchors.rightMargin: root.dotMargin
        anchors.topMargin: root.dotMarginV
        anchors.bottomMargin: root.dotMarginV

        // Clean Material 3 Expressive Background Surface (No album art background!)
        Rectangle {
            id: cardBg
            anchors.fill: parent
            radius: root.widgetRadius
            color: root.bareCover ? "transparent" : root.cardBgColor

            Behavior on color {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(cardBg)
            }

            Utility.DockGlass {
                radius: cardBg.radius
                shown: !root.bareCover
            }

            // ── Drag & Reorder Overlay (behind interactive buttons) ─────────
            MouseArea {
                id: dragOverlay
                anchors.fill: parent
                z: 0
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton | Qt.BackButton | Qt.ForwardButton
                preventStealing: true
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: true
                property real pressCoord: 0
                property bool dragActive: false
                property bool longPressTriggered: false

                onPressed: (event) => {
                    longPressTriggered = false;
                    if (event.button === Qt.LeftButton) {
                        pressCoord = root.isVertical ? event.y : event.x;
                    }
                }
                onPressAndHold: (event) => {
                    if (dragActive || !(event.buttons & Qt.LeftButton)) return;
                    longPressTriggered = true;
                    if (root.dockContent) {
                        root.dockContent.buttonHovered = false;
                        root.dockContent.lastHoveredButton = null;
                    }
                    mediaContextMenu.open();
                }
                onPositionChanged: (event) => {
                    if (!pressed || !(event.buttons & Qt.LeftButton) || longPressTriggered) return;
                    var cur = root.isVertical ? event.y : event.x;
                    var dist = Math.abs(cur - pressCoord);
                    if (!dragActive && dist > 5 && root.delegateIndex >= 0) {
                        dragActive = true;
                        if (root.dockContent) root.dockContent.startItemDrag(root.delegateIndex, dragOverlay, event.x, event.y);
                    }
                    if (dragActive) {
                        if (root.dockContent) root.dockContent.moveItemDrag(dragOverlay, event.x, event.y);
                    }
                }
                onReleased: (event) => {
                    if (longPressTriggered) {
                        longPressTriggered = false;
                        return;
                    }
                    if (dragActive) {
                        dragActive = false;
                        if (root.dockContent) root.dockContent.endItemDrag();
                        return;
                    }
                    if (event.button === Qt.LeftButton) {
                        MprisController.togglePlaying();
                    } else if (event.button === Qt.MiddleButton) {
                        MprisController.togglePlaying();
                    } else if (event.button === Qt.RightButton) {
                        if (root.dockContent) {
                            root.dockContent.buttonHovered = false;
                            root.dockContent.lastHoveredButton = null;
                        }
                        mediaContextMenu.open();
                    } else if (event.button === Qt.ForwardButton) {
                        MprisController.next();
                    } else if (event.button === Qt.BackButton) {
                        MprisController.previous();
                    }
                }
                onCanceled: {
                    longPressTriggered = false;
                    if (dragActive) {
                        dragActive = false;
                        if (root.dockContent) root.dockContent.cancelDrag();
                    }
                }
            }

            // ── Horizontal Layout (3 slots: Artwork squircle, Track info, Transport buttons) ──
            Loader {
                id: horizontalViewLoader
                anchors.fill: parent
                active: !root.square
                onActiveChanged: {
                    if (!active) {
                        artPreloadTimer.stop();
                        if (artCrossfadeAnim.running) artCrossfadeAnim.stop();
                        if (artFadeOutAnim.running) artFadeOutAnim.stop();
                        artIncomingFade.target = null;
                        artOutgoingFade.target = null;
                        artFadeOutAnim.target = null;
                    }
                }
                onLoaded: root._adoptHorizontalArt(root.effectiveArtSource)
                sourceComponent: Item {
                    id: horizontalView
                    property alias artImgA: artImgA
                    property alias artImgB: artImgB
                    readonly property bool anyButtonHovered: playBtnMouseArea.containsMouse || nextBtnMouseArea.containsMouse || albumArtMouseArea.containsMouse

                    // Gap between the card edge and the album art (all four sides).
                    readonly property real artInset: Math.max(0, (cardBg.height - albumArtWrapper.Layout.preferredWidth) / 2)

                    RowLayout {
                        anchors.fill: parent
                        // Side insets match each edge item's vertical inset, so the
                        // gap around the art / transport buttons is even on all sides.
                        anchors.leftMargin: horizontalView.artInset
                        anchors.rightMargin: Math.max(4, (cardBg.height - playBtn.implicitWidth) / 2)
                        spacing: 8

                        // 1. Album Art with Android Transition & Squircle Shape
                        Rectangle {
                            id: albumArtWrapper
                            readonly property int artSourcePx: Math.max(1, Math.ceil((width > 0 ? width : Layout.preferredWidth) * root._dpr * 2))
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Math.max(28, Math.min(38, cardBg.height - 10))
                            Layout.preferredHeight: Layout.preferredWidth
                            // Card radius minus the visible gap, measured after the
                            // hover/pause scale, so the corner stays concentric.
                            readonly property real artSize: Layout.preferredWidth
                            readonly property real visibleInset: horizontalView.artInset + artSize * (1 - scale) / 2
                            radius: root.widgetShape ? 0 : Math.max(0, Math.min(artSize / 2, (root.widgetRadius - visibleInset) / Math.max(0.01, scale)))
                            color: root.btnNextBg

                            scale: albumArtMouseArea.pressed ? 0.94 : (albumArtMouseArea.containsMouse ? 1.04 : (root.isPlaying ? 1.0 : 0.96))
                            Behavior on scale {
                                enabled: !Appearance.reducedMotion
                                NumberAnimation {
                                    duration: Appearance.animation.elementMoveFast.duration
                                    easing.type: Easing.OutCubic
                                }
                            }

                            // Antialiased clipping mask
                            Utility.WidgetPlate {
                                id: artMaskShape
                                anchors.fill: parent
                                visible: false
                                shapeName: root.widgetShape
                                renderScale: root.dockContent?.magnificationRenderScale ?? 1
                            }
                            Rectangle {
                                id: artMask
                                anchors.fill: parent
                                radius: albumArtWrapper.radius
                                visible: false
                            }

                            // Not "=== Ready": a scale change reloads the image, and dropping the layer then segfaults Qt.
                            layer.enabled: !!root.widgetShape || (artImgA.visible && artImgA.status !== Image.Null)
                                || (artImgB.visible && artImgB.status === Image.Ready)
                            layer.effect: OpacityMask {
                                maskSource: root.widgetShape ? artMaskShape : artMask
                            }

                            // Fallback placeholder icon
                            MaterialSymbol {
                                renderType: Text.CurveRendering
                                anchors.centerIn: parent
                                text: "music_note"
                                iconSize: Math.round(albumArtWrapper.Layout.preferredWidth * 0.52)
                                fill: 1
                                color: root.btnNextIconColor
                                visible: (!artImgA.visible || artImgA.opacity < 0.05) && (!artImgB.visible || artImgB.opacity < 0.05)
                            }

                            // Dual-image crossfade & scale morph
                            Image {
                                id: artImgA
                                anchors.fill: parent
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: true
                                antialiasing: true
                                sourceSize: Qt.size(albumArtWrapper.artSourcePx, albumArtWrapper.artSourcePx)
                                scale: root.artScaleA
                                opacity: 0.0
                                visible: opacity > 0.001
                                layer.enabled: root.artBlurA > 0.001
                                layer.effect: MultiEffect {
                                    autoPaddingEnabled: false
                                    blurEnabled: true
                                    blurMax: 24
                                    blur: root.artBlurA
                                }
                                onStatusChanged: {
                                    if (!root.imgAActive && status === Image.Ready && artPreloadTimer.running) {
                                        root.startCrossfade();
                                    }
                                }
                            }

                            Image {
                                id: artImgB
                                anchors.fill: parent
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: true
                                antialiasing: true
                                sourceSize: Qt.size(albumArtWrapper.artSourcePx, albumArtWrapper.artSourcePx)
                                scale: root.artScaleB
                                opacity: 0.0
                                visible: opacity > 0.001
                                layer.enabled: root.artBlurB > 0.001
                                layer.effect: MultiEffect {
                                    autoPaddingEnabled: false
                                    blurEnabled: true
                                    blurMax: 24
                                    blur: root.artBlurB
                                }
                                onStatusChanged: {
                                    if (root.imgAActive && status === Image.Ready && artPreloadTimer.running) {
                                        root.startCrossfade();
                                    }
                                }
                            }

                            MouseArea {
                                id: albumArtMouseArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                preventStealing: true
                                onClicked: MprisController.togglePlaying()
                            }
                        }

                    // 2. Track Title & Artist Info (Flexibly shrinks and elides as Next button expands)
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 1
                        clip: true

                        StyledText {
                            Layout.fillWidth: true
                            font.pixelSize: Math.max(11, Math.min(13, Math.round(cardBg.height * 0.28)))
                            font.weight: Font.Bold
                            font.styleName: "Rounded"
                            color: root.cardTextColor
                            text: root.displayTitle
                            maximumLineCount: 1
                            elide: Text.ElideRight
                            opacity: root.titleOpacity
                            transform: Translate { y: root.titleYOffset }
                            verticalAlignment: Text.AlignVCenter
                        }

                        StyledText {
                            Layout.fillWidth: true
                            font.pixelSize: Math.max(9, Math.min(11, Math.round(cardBg.height * 0.23)))
                            font.weight: Font.Medium
                            color: root.cardSubtextColor
                            text: root.displayArtist
                            maximumLineCount: 1
                            elide: Text.ElideRight
                            opacity: root.titleOpacity
                            transform: Translate { y: root.titleYOffset }
                            verticalAlignment: Text.AlignVCenter
                        }
                    }

                    // 3. Transport Buttons (Play/Pause permanent, Next reveals on hover)
                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: Math.round(5 * Math.min(1.0, nextBtn.Layout.preferredWidth / Math.max(1, nextBtn.targetWidth)))
                        z: 5

                        // Play/Pause Button with M3 Shape Morphing
                        Rectangle {
                            id: playBtn
                            implicitWidth: Math.max(30, Math.min(34, cardBg.height - 10))
                            implicitHeight: implicitWidth
                            Layout.alignment: Qt.AlignVCenter

                            // Material 3 Shape as State: Circle when paused ↔ Squircle when playing
                            property real buttonRadius: root.isPlaying ? Math.min(Appearance.rounding.small, height / 2) : height / 2
                            radius: buttonRadius
                            Behavior on buttonRadius {
                                enabled: !Appearance.reducedMotion
                                NumberAnimation {
                                    duration: Appearance.animation.elementMoveFast.duration
                                    easing.type: Easing.OutQuint
                                }
                            }

                            color: playBtnMouseArea.containsMouse ? root.btnPlayBgHover : root.btnPlayBg
                            Behavior on color {
                                enabled: !Appearance.reducedMotion
                                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(playBtn)
                            }

                            scale: playBtnMouseArea.pressed ? 0.92 : (playBtnMouseArea.containsMouse ? 1.06 : 1.0)
                            Behavior on scale {
                                enabled: !Appearance.reducedMotion
                                NumberAnimation { duration: 120; easing.type: Easing.OutQuad }
                            }

                            // Interactive Ripple Flash
                            Rectangle {
                                id: playRipple
                                anchors.centerIn: parent
                                width: playBtn.width
                                height: playBtn.height
                                radius: playBtn.radius
                                color: root.btnPlayIconColor
                                opacity: 0
                                visible: opacity > 0.001
                            }
                            SequentialAnimation {
                                id: playRippleAnim
                                NumberAnimation { target: playRipple; property: "opacity"; from: 0.25; to: 0.0; duration: 250; easing.type: Easing.OutQuad }
                            }

                            // Icon micro-bounce on state toggle
                            property real iconBounceScale: 1.0
                            Connections {
                                target: root
                                function onIsPlayingChanged() {
                                    if (!Appearance.reducedMotion) {
                                        playBounceAnim.restart();
                                    }
                                }
                            }
                            SequentialAnimation {
                                id: playBounceAnim
                                NumberAnimation { target: playBtn; property: "iconBounceScale"; to: 0.74; duration: 80; easing.type: Easing.OutQuad }
                                NumberAnimation { target: playBtn; property: "iconBounceScale"; to: 1.0; duration: 180; easing.type: Easing.OutBack }
                            }

                            MaterialSymbol {
                                renderType: Text.CurveRendering
                                anchors.centerIn: parent
                                text: root.isPlaying ? "pause" : "play_arrow"
                                iconSize: Math.round(playBtn.height * 0.58)
                                fill: 1
                                color: root.btnPlayIconColor
                                scale: playBtn.iconBounceScale
                            }

                            MouseArea {
                                id: playBtnMouseArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                preventStealing: true

                                onClicked: {
                                    playRippleAnim.restart();
                                    MprisController.togglePlaying();
                                }
                            }
                        }

                        // Next Button (Reveals on Hover, slides in and pushes title/artist)
                        Rectangle {
                            id: nextBtn
                            readonly property real targetWidth: Math.max(26, Math.min(30, cardBg.height - 14))
                            implicitHeight: targetWidth
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: root.mediaHovered ? targetWidth : 0
                            radius: targetWidth / 2
                            clip: true
                            opacity: root.mediaHovered ? 1.0 : 0.0
                            visible: Layout.preferredWidth > 0.5 || opacity > 0.01

                            Behavior on Layout.preferredWidth {
                                enabled: !Appearance.reducedMotion
                                NumberAnimation {
                                    duration: Appearance.animation.elementMoveFast.duration
                                    easing.type: Easing.OutCubic
                                }
                            }

                            Behavior on opacity {
                                enabled: !Appearance.reducedMotion
                                NumberAnimation {
                                    duration: Appearance.animation.elementMoveFast.duration
                                    easing.type: Easing.OutCubic
                                }
                            }

                            color: nextBtnMouseArea.containsMouse ? root.btnNextBgHover : root.btnNextBg
                            Behavior on color {
                                enabled: !Appearance.reducedMotion
                                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(nextBtn)
                            }

                            scale: nextBtnMouseArea.pressed ? 0.90 : (nextBtnMouseArea.containsMouse ? 1.08 : 1.0)
                            Behavior on scale {
                                enabled: !Appearance.reducedMotion
                                NumberAnimation { duration: 120; easing.type: Easing.OutQuad }
                            }

                            // Interactive Ripple Flash
                            Rectangle {
                                id: nextRipple
                                anchors.centerIn: parent
                                width: nextBtn.targetWidth
                                height: nextBtn.targetWidth
                                radius: nextBtn.radius
                                color: root.btnNextIconColor
                                opacity: 0
                                visible: opacity > 0.001
                            }
                            SequentialAnimation {
                                id: nextRippleAnim
                                NumberAnimation { target: nextRipple; property: "opacity"; from: 0.25; to: 0.0; duration: 250; easing.type: Easing.OutQuad }
                            }

                            property real iconTranslateX: 0.0
                            SequentialAnimation {
                                id: nextNudgeAnim
                                NumberAnimation { target: nextBtn; property: "iconTranslateX"; to: 3.0; duration: 70; easing.type: Easing.OutQuad }
                                NumberAnimation { target: nextBtn; property: "iconTranslateX"; to: 0.0; duration: 150; easing.type: Easing.OutBack }
                            }

                            MaterialSymbol {
                                renderType: Text.CurveRendering
                                anchors.centerIn: parent
                                transform: Translate {
                                    x: nextBtn.iconTranslateX + (1.0 - nextBtn.opacity) * 8
                                }
                                text: "skip_next"
                                iconSize: Math.round(nextBtn.targetWidth * 0.60)
                                fill: 1
                                color: root.btnNextIconColor
                                opacity: nextBtn.opacity
                            }

                            MouseArea {
                                id: nextBtnMouseArea
                                anchors.fill: parent
                                enabled: nextBtn.Layout.preferredWidth > 10
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                preventStealing: true

                                onClicked: {
                                    nextRippleAnim.restart();
                                    if (!Appearance.reducedMotion) {
                                        nextNudgeAnim.restart();
                                    }
                                    MprisController.next();
                                }
                            }
                        }
                    }
                    }
                }
            }

            // ── Vertical Compact Layout ────────────────────────────────────
            Loader {
                id: verticalViewLoader
                anchors.fill: parent
                active: root.square
                sourceComponent: Item {
                    id: verticalView

                    Rectangle {
                        id: vertArtWrapper
                        readonly property int artSourcePx: Math.max(1, Math.ceil((width > 0 ? width : root.slotSize) * root._dpr * 2))
                        anchors.fill: parent
                        anchors.margins: root.bareCover ? 0 : 3
                        radius: root.widgetShape ? 0 : root.innerRadius(width, anchors.margins)
                        color: root.btnNextBg

                        Utility.WidgetPlate {
                            id: vertArtMaskShape
                            anchors.fill: parent
                            visible: false
                            shapeName: root.widgetShape
                            renderScale: root.dockContent?.magnificationRenderScale ?? 1
                        }
                        Rectangle {
                            id: vertArtMask
                            anchors.fill: parent
                            radius: vertArtWrapper.radius
                            visible: false
                        }

                        // Not "=== Ready": a scale change reloads the image, and dropping the layer then segfaults Qt.
                        layer.enabled: !!root.widgetShape || (vertArtImg.visible && vertArtImg.status !== Image.Null)
                        layer.effect: OpacityMask {
                            maskSource: root.widgetShape ? vertArtMaskShape : vertArtMask
                        }

                        MaterialSymbol {
                            renderType: Text.CurveRendering
                            anchors.centerIn: parent
                            text: "music_note"
                            iconSize: Math.round(parent.width * 0.55)
                            fill: 1
                            color: root.btnNextIconColor
                            visible: !vertArtImg.visible || vertArtImg.opacity < 0.05
                        }

                        Image {
                            id: vertArtImg
                            anchors.fill: parent
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            antialiasing: true
                            sourceSize: Qt.size(vertArtWrapper.artSourcePx, vertArtWrapper.artSourcePx)
                            source: root.effectiveArtSource
                            visible: status === Image.Ready && source !== ""
                        }
                    }

                    // Morphing Play/Pause Badge Overlay in Vertical Mode
                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width * 0.60
                        height: width
                        radius: root.isPlaying ? Math.min(Appearance.rounding.small, width / 2) : width / 2
                        color: ColorUtils.transparentize(root.btnPlayBg, root.mediaHovered ? 0.05 : 0.25)
                        scale: root.mediaHovered ? 1.08 : 0.95

                        Behavior on radius {
                            NumberAnimation { duration: 250; easing.type: Easing.OutQuint }
                        }
                        Behavior on scale {
                            NumberAnimation { duration: 150; easing.type: Easing.OutQuad }
                        }
                        Behavior on color {
                            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                        }

                        MaterialSymbol {
                            renderType: Text.CurveRendering
                            anchors.centerIn: parent
                            text: root.isPlaying ? "pause" : "play_arrow"
                            iconSize: Math.round(parent.height * 0.60)
                            fill: 1
                            color: root.btnPlayIconColor
                        }
                    }
                }
            }
        }
    }

    // ── Context menu ───────────────────────────────────────────────────────
    DockMediaContextMenu {
        id: mediaContextMenu
        anchorItem: root
    }

    Connections {
        target: mediaContextMenu
        function onActiveChanged() {
            if (!root.dockContent)
                return;
            if (mediaContextMenu.active)
                root.dockContent.registerContextMenuOpen();
            else
                root.dockContent.registerContextMenuClose();
        }
    }

    // If this widget goes away with its menu open, release the dock.
    Component.onDestruction: {
        if (root.dockContent && mediaContextMenu.active)
            root.dockContent.registerContextMenuClose();
    }

    // ── Tooltip ────────────────────────────────────────────────────────────
    DockTooltip {
        id: mediaTooltip
        parentItem: root
        text: root.hasTrack ? (root.displayTitle + " · " + root.displayArtist) : Translation.tr("No media")
        showTooltip: root.mediaHovered
        tooltipOffset: -root.dotMargin * 0.5
    }
}
