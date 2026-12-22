pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import qs.music

// Home hero built from the user's taste (§9.2). The artist they play most fills the right
// side edge to edge and melts into the banner colour; their name sits on the photo, huge.
// Left: caption, "Your mix", who it is made of, play/radio. Foot: the next artists as one
// row of pills. Every image is someone the user listens to.
ClippingRectangle {
    id: root
    property var artists: MusicStore.taste.topArtists
    property var liked: MusicStore.taste.liked
    property bool narrow: false
    // The photo needs room beside the text; narrow windows keep it as a backdrop.
    readonly property bool sideArt: !narrow && width >= MusicStyle.tasteHeroArtMin

    // A real artist photo wins over song covers standing in for one.
    readonly property var lead: artists.find(a => !a.fromCover && a.thumbnail) || artists[0] || null
    readonly property var others: artists.filter(a => a !== lead && a.thumbnail).slice(0, MusicStyle.tasteHeroFaces)
    readonly property var pool: liked.length ? liked : MusicStore.taste.history
    readonly property var leadSong: lead ? liked.concat(MusicStore.taste.history).find(it => MusicStore.artistKeys(it).includes(lead.key)) : null
    readonly property string namesLine: {
        const names = artists.slice(0, 3).map(a => a.title);
        if (!names.length) return "";
        const more = Math.max(0, artists.length - names.length);
        return more > 0 ? Translation.tr("%1 and %2 more you play").arg(names.join(", ")).arg(more)
            : names.join(", ");
    }
    readonly property color base: MusicStyle.colPrimaryContainer
    readonly property color ink: MusicStyle.colOnPrimaryContainer

    // Grows when the text wraps (narrow columns), so the pill row never covers the actions.
    implicitHeight: Math.max(narrow ? MusicStyle.tasteHeroHeightNarrow : MusicStyle.tasteHeroHeight,
        textCol.implicitHeight + MusicStyle.tasteHeroPad * 2 + MusicStyle.tasteHeroPillRow + MusicStyle.gap)
    radius: MusicStyle.radiusHuge
    color: base

    // ── The lead artist, full bleed on the right ─────────────────────────────
    Item {
        id: art
        visible: !!root.lead
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: root.sideArt ? root.width * MusicStyle.tasteHeroArtShare : root.width
        opacity: root.sideArt ? 1 : MusicStyle.tasteHeroBackdropOpacity
        // The hover zoom stays inside the art box, under the fade, never past its left edge.
        clip: true

        Image {
            id: photo
            anchors.fill: parent
            source: root.lead ? MusicStyle.thumb(root.lead.thumbnail, MusicStyle.tasteHeroPhotoPx) : ""
            fillMode: Image.PreserveAspectCrop
            verticalAlignment: Image.AlignTop
            asynchronous: true
            cache: true
            sourceSize.width: MusicStyle.tasteHeroPhotoPx
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motion.duration }
            }
            scale: artHover.hovered ? MusicStyle.tasteHeroPhotoHover : 1
            Behavior on scale {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: MusicStyle.motion.duration
                    easing.type: MusicStyle.motion.type
                    easing.bezierCurve: MusicStyle.motion.bezierCurve
                }
            }
        }
        // Melt into the banner: from its colour at the photo's left edge to clear.
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: root.base }
                GradientStop { position: MusicStyle.tasteHeroFadeMid; color: ColorUtils.transparentize(root.base, 0.45) }
                GradientStop { position: MusicStyle.tasteHeroFadeEnd; color: ColorUtils.transparentize(root.base, 1) }
            }
        }
        // Foot scrim: the name and the pills read on any photo.
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: parent.height * MusicStyle.tasteHeroFootScrim
            gradient: Gradient {
                GradientStop { position: 0; color: ColorUtils.transparentize(root.base, 1) }
                GradientStop { position: 1; color: ColorUtils.transparentize(root.base, 0.1) }
            }
        }
        HoverHandler { id: artHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: root.openArtist(root.lead) }
        MusicTapTarget { label: root.lead?.title || ""; radiusValue: MusicStyle.bannerRadius; onActivated: root.openArtist(root.lead) }

        // The lead's name, huge, on the photo.
        MusicText {
            visible: root.sideArt
            anchors.right: parent.right
            anchors.rightMargin: MusicStyle.tasteHeroPad
            anchors.bottom: parent.bottom
            anchors.bottomMargin: MusicStyle.tasteHeroPad + MusicStyle.tasteHeroPillRow
            width: parent.width - MusicStyle.tasteHeroPad * 3
            horizontalAlignment: Text.AlignRight
            text: root.lead?.title || ""
            textFormat: Text.PlainText
            axes: MusicStyle.axesDisplay
            color: root.ink
            font.pixelSize: MusicStyle.tasteHeroNameSize
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: MusicStyle.tasteHeroTitleNarrow
            lineHeightMode: Text.ProportionalHeight
            lineHeight: MusicStyle.collectionTitleLine
            style: Text.Normal
        }
    }

    // ── Text and actions ─────────────────────────────────────────────────────
    ColumnLayout {
        id: textCol
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.leftMargin: MusicStyle.tasteHeroPad
        anchors.topMargin: MusicStyle.tasteHeroPad
        width: (root.sideArt ? root.width * (1 - MusicStyle.tasteHeroArtShare) + MusicStyle.tasteHeroPad : root.width) - MusicStyle.tasteHeroPad * 2
        spacing: MusicStyle.gapSmall

        MusicDockCaption {
            Layout.fillWidth: true
            text: Translation.tr("Made from what you play")
            tint: root.ink
        }
        MusicText {
            Layout.fillWidth: true
            text: Translation.tr("Your mix")
            textFormat: Text.PlainText
            axes: MusicStyle.axesDisplay
            color: root.ink
            font.pixelSize: root.narrow ? MusicStyle.tasteHeroTitleNarrow : MusicStyle.tasteHeroTitle
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: MusicStyle.tasteHeroTitleNarrow
            lineHeightMode: Text.ProportionalHeight
            lineHeight: MusicStyle.collectionTitleLine
        }
        MusicText {
            Layout.fillWidth: true
            visible: text.length > 0
            text: root.namesLine
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            color: root.ink
            opacity: 0.85
            font.pixelSize: MusicStyle.heroDockArtistsSize
            font.weight: MusicStyle.listSubtitleWeight
        }
        Flow {
            Layout.fillWidth: true
            Layout.topMargin: MusicStyle.gap
            spacing: MusicStyle.gapSmall
            MusicButton {
                visible: root.pool.length > 0
                kind: "filled"
                symbol: "shuffle"
                label: Translation.tr("Play your mix")
                onClicked: MusicPlayer.playShuffled(root.pool, Translation.tr("Your mix"), root.liked.length ? "liked" : "", root.liked.length ? "LM" : "")
            }
            MusicButton {
                visible: !!root.leadSong
                kind: "tonal"
                symbol: "sensors"
                label: Translation.tr("%1 radio").arg(root.lead?.title || "")
                onClicked: MusicStore.startRadio(root.leadSong)
            }
        }
    }

    // ── Foot: the next artists, one row of pills ─────────────────────────────
    Row {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: MusicStyle.tasteHeroPad
        spacing: MusicStyle.gapSmall
        clip: true
        Repeater {
            model: root.others
            Rectangle {
                id: pill
                required property var modelData
                width: pillRow.implicitWidth + MusicStyle.tasteHeroFaceRing * 2 + MusicStyle.chipPadX
                height: MusicStyle.tasteHeroPillRow
                radius: height / 2
                color: ColorUtils.mix(root.ink, root.base, pillHover.hovered ? 0.24 : 0.14)
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
                Row {
                    id: pillRow
                    x: MusicStyle.tasteHeroFaceRing
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: MusicStyle.gapSmall
                    MusicCover {
                        width: MusicStyle.tasteHeroFace
                        height: width
                        size: width
                        radius: width / 2
                        url: pill.modelData.thumbnail
                        fallbackSymbol: "person"
                    }
                    MusicText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, MusicStyle.tasteHeroFaceName)
                        text: pill.modelData.title
                        elide: Text.ElideRight
                        color: root.ink
                        font.pixelSize: MusicStyle.textBodySize
                        font.weight: Font.DemiBold
                    }
                }
                HoverHandler { id: pillHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: root.openArtist(pill.modelData) }
                MusicTapTarget { label: pill.modelData.title || ""; radiusValue: pill.radius; onActivated: root.openArtist(pill.modelData) }
            }
        }
    }

    function openArtist(artist): void {
        if (artist) MusicNav.openArtist(artist.title, artist.browseId || "");
    }
}
