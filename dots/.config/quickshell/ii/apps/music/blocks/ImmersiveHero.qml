pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import qs.music

// Section 1 of Home C · Immersive (Início C — mídia):
// Full-bleed 520 px spotlight carousel hero with art fading out into the window,
// Cookie9Sided trophy eyebrow, giant 2-line display title, action buttons,
// indicator dots, top-right glass arrows, and bottom-right card with the artist's songs.
ClippingRectangle {
    id: root
    property var slides: [] // [{ eyebrow, title, subtitle, artUrl, artistId, item, tracks: [{title, subtitle, coverUrl, item}] }]
    property bool narrow: false
    property int currentIndex: 0

    readonly property int count: Math.max(0, slides ? slides.length : 0)
    readonly property var slide: count > 0 ? slides[Math.min(currentIndex, count - 1)] : null
    readonly property var topTracks: slide?.tracks ? slide.tracks.slice(0, 3) : []
    readonly property bool showTopCard: !narrow && width >= 960 && topTracks.length > 0

    implicitHeight: narrow ? MusicStyle.immersiveHeroNarrow : MusicStyle.immersiveHeroHeight
    radius: MusicStyle.bannerRadius
    color: "transparent"

    function step(delta: int): void {
        if (count <= 1) return;
        currentIndex = (currentIndex + delta + count) % count;
    }

    MusicPageSwipe {
        enabled: root.count > 1
        onTurned: direction => root.step(direction)
    }

    // The artwork itself fades out, so the window shows through with its own transparency.
    component Melt: ShaderEffect {
        property var source
        property real startClear
        property real startSolid
        property real endSolid
        property real endClear
        property real vertical
        fragmentShader: Qt.resolvedUrl("../chrome/shaders/edgeFadeMask.frag.qsb")
    }

    // ── Full-bleed right artwork ────────────────────────────────────────────
    Item {
        id: artBox
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: root.narrow ? parent.width : Math.round(parent.width * 0.78)
        clip: true
        layer.enabled: heroPhoto.status === Image.Ready
        layer.effect: Melt {
            vertical: 1
            startClear: -0.01
            startSolid: 0
            endSolid: 0.55
            endClear: 1
        }

        Image {
            id: heroPhoto
            anchors.fill: parent
            layer.enabled: status === Image.Ready
            layer.effect: Melt {
                // Stops as fractions of the hero, on artwork that starts part-way across it.
                readonly property real artStart: 1 - artBox.width / root.width
                readonly property real artSpan: heroPhoto.width / root.width
                vertical: 0
                startClear: ((root.narrow ? 0.20 : 0.32) - artStart) / artSpan
                startSolid: (0.78 - artStart) / artSpan
                endSolid: 1
                endClear: 1.01
            }
            anchors.rightMargin: root.narrow ? 0 : -40
            source: root.slide?.artUrl ? MusicStyle.thumb(root.slide.artUrl, 1200) : ""
            fillMode: Image.PreserveAspectCrop
            verticalAlignment: Image.AlignTop
            asynchronous: true
            cache: true
            sourceSize.width: 1200
            opacity: status === Image.Ready ? (root.narrow ? 0.35 : 1.0) : 0
            Behavior on opacity {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motion.duration }
            }
        }
    }

    // ── Top-right carousel navigation arrows ────────────────────────────────
    Row {
        visible: root.count > 1
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: 24
        anchors.topMargin: 24
        spacing: MusicStyle.gapSmall

        MusicIconButton {
            symbol: "chevron_left"
            label: Translation.tr("Previous")
            size: MusicStyle.iconButtonMedium
            iconPx: MusicStyle.iconMedium
            colBackground: Qt.rgba(MusicStyle.colBackground.r, MusicStyle.colBackground.g, MusicStyle.colBackground.b, 0.62)
            colBackgroundHover: Qt.rgba(MusicStyle.colBackground.r, MusicStyle.colBackground.g, MusicStyle.colBackground.b, 0.82)
            customIconColor: MusicStyle.colOnSurface
            onClicked: root.step(-1)
        }
        MusicIconButton {
            symbol: "chevron_right"
            label: Translation.tr("Next")
            size: MusicStyle.iconButtonMedium
            iconPx: MusicStyle.iconMedium
            colBackground: Qt.rgba(MusicStyle.colBackground.r, MusicStyle.colBackground.g, MusicStyle.colBackground.b, 0.62)
            colBackgroundHover: Qt.rgba(MusicStyle.colBackground.r, MusicStyle.colBackground.g, MusicStyle.colBackground.b, 0.82)
            customIconColor: MusicStyle.colOnSurface
            onClicked: root.step(1)
        }
    }

    // ── Bottom-left editorial copy + actions + indicator dots ───────────────
    Column {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: root.narrow ? 24 : 40
        anchors.bottomMargin: root.narrow ? 24 : 36
        width: root.showTopCard
            ? Math.min(620, root.width - MusicStyle.immersiveHeroTopCard - 104)
            : Math.min(620, root.width - (root.narrow ? 48 : 80))
        spacing: 0

        // Eyebrow with Cookie9Sided trophy badge
        Row {
            spacing: 8
            MusicShapeIcon {
                anchors.verticalCenter: parent.verticalCenter
                size: 28
                shape: "Cookie9Sided"
                symbol: root.slide?.icon || "trophy"
                iconSize: 16
                backgroundColor: MusicStyle.colPrimary
                iconColor: MusicStyle.colOnPrimary
            }
            MusicText {
                anchors.verticalCenter: parent.verticalCenter
                text: root.slide?.eyebrow || Translation.tr("Featured for you")
                color: MusicStyle.colPrimary
                font.pixelSize: MusicStyle.heroCaptionSize
                font.weight: Font.ExtraBold
                font.letterSpacing: MusicStyle.heroCaptionTracking
                font.capitalization: Font.AllUppercase
            }
        }

        Item { width: 1; height: 10 }

        // Giant display title (up to 2 lines, 112 px -> fits cleanly)
        MusicText {
            id: heroTitle
            width: parent.width
            readonly property int maxPx: root.narrow ? 64 : MusicStyle.immersiveHeroTitle
            readonly property int fitPx: titleProbe.fontInfo.pixelSize > 0 ? titleProbe.fontInfo.pixelSize : maxPx
            text: root.slide?.title || ""
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
            axes: MusicStyle.axesHero
            color: MusicStyle.colOnSecondaryContainer
            font.pixelSize: fitPx
            font.letterSpacing: -Math.round(fitPx * 0.035)
            lineHeightMode: Text.ProportionalHeight
            lineHeight: 0.88

            MusicText {
                id: titleProbe
                visible: false
                width: heroTitle.width
                height: Math.ceil(heroTitle.maxPx * 0.88 * 2)
                text: heroTitle.text
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                fontSizeMode: Text.Fit
                minimumPixelSize: MusicStyle.immersiveHeroTitleMin
                axes: MusicStyle.axesHero
                font.pixelSize: heroTitle.maxPx
                lineHeightMode: Text.ProportionalHeight
                lineHeight: 0.88
            }
        }

        Item { width: 1; height: 14; visible: subtitleText.visible }
        MusicText {
            id: subtitleText
            width: parent.width
            visible: text.length > 0
            text: root.slide?.subtitle || ""
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textHeroMetaSize
            font.weight: MusicStyle.textHeroMetaWeight
            lineHeightMode: Text.FixedHeight
            lineHeight: MusicStyle.textHeroMetaLineHeight
            elide: Text.ElideRight
            maximumLineCount: 1
        }

        Item { width: 1; height: 22 }

        // Action row: Play mix · Open artist · Favorite
        Row {
            spacing: MusicStyle.gapSmall
            MusicButton {
                kind: "filled"
                size: 56
                iconSize: MusicStyle.iconMedium
                symbol: "play_arrow"
                label: root.slide?.playLabel || Translation.tr("Play mix")
                onClicked: {
                    const s = root.slide;
                    if (!s) return;
                    if (s.tracks && s.tracks.length > 0 && s.tracks[0].item) {
                        MusicPlayer.playCollection(s.tracks.map(t => t.item), 0, s.title || "");
                    } else if (s.item) {
                        MusicStore.activate(s.item, [s.item], 0, s.title || "");
                    }
                }
            }
            MusicButton {
                visible: Boolean(root.slide?.artistId || root.slide?.item)
                kind: "tonal"
                size: 56
                iconSize: MusicStyle.iconMedium
                symbol: "arrow_forward"
                label: root.slide?.openLabel || Translation.tr("Open artist")
                onClicked: {
                    const s = root.slide;
                    if (!s) return;
                    if (s.artistId) MusicNav.openArtist(s.title, s.artistId);
                    else if (s.item) MusicStore.activate(s.item, [s.item], 0, s.title || "");
                }
            }
            MusicIconButton {
                visible: Boolean(root.slide?.tracks?.length > 0 && root.slide.tracks[0].item?.videoId && MusicStore.caps.like)
                readonly property var leadItem: root.slide?.tracks?.[0]?.item || null
                readonly property bool liked: leadItem ? MusicStore.likeState(leadItem) === "yes" : false
                kind: "tonal"
                size: 56
                iconPx: MusicStyle.iconMedium
                symbol: "favorite"
                customIconColor: liked ? MusicStyle.colPrimary : MusicStyle.colOnSecondaryContainer
                label: liked ? Translation.tr("Remove like") : Translation.tr("Like")
                onClicked: if (leadItem) MusicStore.toggleLike(leadItem)
            }
        }

        // Carousel indicator pills
        Item { width: 1; height: 24; visible: root.count > 1 }
        Row {
            visible: root.count > 1
            spacing: 6
            Repeater {
                model: root.count
                Rectangle {
                    id: dot
                    required property int index
                    readonly property bool active: index === root.currentIndex
                    width: active ? 36 : (dotHover.hovered ? 14 : 10)
                    height: 10
                    radius: 5
                    color: active ? MusicStyle.colPrimary
                        : dotHover.hovered ? Qt.rgba(MusicStyle.colOnSurface.r, MusicStyle.colOnSurface.g, MusicStyle.colOnSurface.b, 0.55)
                        : Qt.rgba(MusicStyle.colOnSurface.r, MusicStyle.colOnSurface.g, MusicStyle.colOnSurface.b, 0.30)
                    Behavior on width {
                        enabled: MusicStyle.animate
                        NumberAnimation {
                            duration: MusicStyle.motionFast.duration
                            easing.type: MusicStyle.motionFast.type
                            easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                        }
                    }
                    Behavior on color {
                        enabled: MusicStyle.animate
                        ColorAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    HoverHandler { id: dotHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: root.currentIndex = dot.index }
                    MusicTapTarget { label: Translation.tr("Highlight %1 of %2").arg(dot.index + 1).arg(root.count); radiusValue: dot.radius; onActivated: root.currentIndex = dot.index }
                }
            }
        }
    }

    // ── Bottom-right frosted card: three of the artist's songs ────────────
    Rectangle {
        visible: root.showTopCard
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 24
        anchors.bottomMargin: 24
        width: MusicStyle.immersiveHeroTopCard
        height: topCardCol.implicitHeight + 22
        radius: 28
        color: Qt.rgba(MusicStyle.colBackground.r, MusicStyle.colBackground.g, MusicStyle.colBackground.b, 0.78)

        ColumnLayout {
            id: topCardCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 18
            anchors.rightMargin: 12
            anchors.topMargin: 14
            spacing: 0

            MusicText {
                Layout.fillWidth: true
                Layout.bottomMargin: 4
                text: root.slide?.tracksTitle || ""
                color: MusicStyle.colSubtext
                font.pixelSize: 11
                font.weight: Font.ExtraBold
                font.letterSpacing: 1.4
                font.capitalization: Font.AllUppercase
            }

            Repeater {
                model: root.topTracks
                Rectangle {
                    id: topTrackRow
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.preferredHeight: 52
                    radius: 14
                    color: rowHover.hovered
                        ? Qt.rgba(MusicStyle.colOnSurface.r, MusicStyle.colOnSurface.g, MusicStyle.colOnSurface.b, 0.08)
                        : "transparent"
                    Behavior on color {
                        enabled: MusicStyle.animate
                        ColorAnimation { duration: MusicStyle.motionFast.duration }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 4
                        spacing: MusicStyle.gap

                        MusicText {
                            visible: !!root.slide?.ranked
                            Layout.preferredWidth: 18
                            text: String(topTrackRow.index + 1)
                            color: rowHover.hovered ? MusicStyle.colPrimary : MusicStyle.colSubtext
                            font.pixelSize: MusicStyle.textLabelSize
                            font.weight: Font.ExtraBold
                            font.features: MusicStyle.tabular
                            Behavior on color {
                                enabled: MusicStyle.animate
                                ColorAnimation { duration: MusicStyle.motionFast.duration }
                            }
                        }
                        MusicCover {
                            size: 40
                            radius: MusicStyle.radiusCoverSmall
                            url: topTrackRow.modelData.coverUrl || ""
                            scale: rowHover.hovered ? 1.06 : 1.0
                            Behavior on scale {
                                enabled: MusicStyle.animate
                                NumberAnimation { duration: MusicStyle.motionFast.duration }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            MusicText {
                                Layout.fillWidth: true
                                text: topTrackRow.modelData.title || ""
                                elide: Text.ElideRight
                                color: rowHover.hovered ? MusicStyle.colPrimary : MusicStyle.colOnSurface
                                font.pixelSize: MusicStyle.textBodySize
                                font.weight: MusicStyle.textTitleRowWeight
                                Behavior on color {
                                    enabled: MusicStyle.animate
                                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                                }
                            }
                            MusicText {
                                Layout.fillWidth: true
                                visible: text.length > 0
                                text: topTrackRow.modelData.subtitle || ""
                                elide: Text.ElideRight
                                color: MusicStyle.colSubtext
                                font.pixelSize: MusicStyle.textCaptionSize
                            }
                        }
                        MusicIconButton {
                            symbol: "play_arrow"
                            label: Translation.tr("Play")
                            kind: "text-surface"
                            size: MusicStyle.iconButtonTiny
                            iconPx: MusicStyle.iconNormal
                            scale: rowHover.hovered ? 1.12 : 1.0
                            Behavior on scale {
                                enabled: MusicStyle.animate
                                NumberAnimation { duration: MusicStyle.motionFast.duration }
                            }
                            onClicked: {
                                const item = topTrackRow.modelData.item;
                                if (item) MusicPlayer.playRadio(item, root.slide?.title || "");
                            }
                        }
                    }

                    HoverHandler { id: rowHover; cursorShape: Qt.PointingHandCursor }
                    Accessible.role: Accessible.ListItem
                    Accessible.name: topTrackRow.modelData.title || ""
                    TapHandler {
                        onTapped: {
                            const item = topTrackRow.modelData.item;
                            if (item) MusicPlayer.playRadio(item, root.slide?.title || "");
                        }
                    }
                }
            }
        }
    }
}
