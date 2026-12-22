import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.music
import qs.services

// Hero side card (Lançamentos "Em destaque", Busca "Melhor resultado", Rádio "Semente"):
// r32, pad 20, shaped cover, caption + title + subtitle, actions below.
Rectangle {
    id: root
    property var item: null
    property string caption: ""
    property string title: item?.title || ""
    property string subtitle: item ? MusicStore.cardSubtitle(item) : ""
    readonly property var artistLinks: item && item.type !== "artist" ? MusicNav.artistsOf(item) : []
    readonly property string typePrefix: item?.type === "album" ? Translation.tr("Album")
        : item?.type === "playlist" ? Translation.tr("Playlist") : ""
    readonly property bool hasEntityNav: !!item && (item.type === "artist" || item.type === "album" || !!item.playlistId)
    property int cover: MusicStyle.bestResultCover
    property string coverShape: ""
    property int titleSize: MusicStyle.featureTitleSize
    property color foreground: MusicStyle.colOnSecondaryContainer
    property color captionColor: foreground
    default property alias actions: actionRow.data
    radius: MusicStyle.bannerRadius
    color: MusicStyle.colSecondaryContainer
    implicitHeight: row.implicitHeight + MusicStyle.sideCardPad * 2

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.margins: MusicStyle.sideCardPad
        spacing: MusicStyle.sideCardGap
        MusicCover {
            size: root.cover
            url: root.item?.thumbnail || ""
            shape: root.coverShape
            radius: root.item?.type === "artist" ? MusicStyle.pill(root.cover) : MusicStyle.cardCoverRadius
            scale: root.hasEntityNav && (titleBtn.hovered || titleBtn.visualFocus) ? (titleBtn.down ? 0.985 : 1.02) : 1
            Behavior on scale {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: MusicStyle.motionFast.duration
                    easing.type: MusicStyle.motionFast.type
                    easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 0
            MusicText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.caption
                elide: Text.ElideRight
                color: root.captionColor
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: MusicStyle.textCaptionWeight
                font.letterSpacing: MusicStyle.heroCaptionTracking
                font.capitalization: Font.AllUppercase
            }
            AbstractButton {
                id: titleBtn
                Layout.fillWidth: true
                padding: 0
                enabled: root.hasEntityNav
                hoverEnabled: true
                focusPolicy: root.hasEntityNav ? Qt.TabFocus : Qt.NoFocus
                activeFocusOnTab: root.hasEntityNav
                implicitWidth: featureTitle.implicitWidth
                implicitHeight: featureTitle.implicitHeight
                Accessible.role: root.hasEntityNav ? Accessible.Link : Accessible.StaticText
                Accessible.name: root.title
                onClicked: {
                    if (root.item?.type === "artist")
                        MusicNav.openArtist(root.item.title, root.item.browseId);
                    else if (root.item?.type === "album")
                        MusicNav.openAlbum(root.item.title, root.item.browseId);
                    else if (root.item?.playlistId)
                        MusicNav.openPlaylist(root.item.title, root.item.playlistId);
                }

                HoverHandler {
                    enabled: root.hasEntityNav
                    cursorShape: Qt.PointingHandCursor
                }

                background: MusicFocusRing {
                    active: titleBtn.visualFocus
                    radiusValue: MusicStyle.radiusTiny
                }

                contentItem: MusicText {
                    id: featureTitle
                    text: root.title
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: root.foreground
                    opacity: !root.hasEntityNav ? 1
                        : titleBtn.down ? 0.72
                        : (titleBtn.hovered || titleBtn.visualFocus) ? 0.92 : 1
                    Behavior on opacity {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    font.pixelSize: root.titleSize
                    font.weight: MusicStyle.textCardTitleWeight

                    MusicLinkUnderline {
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        active: root.hasEntityNav && (titleBtn.hovered || titleBtn.visualFocus)
                        activeOpacity: 0.85
                        lineWidth: Math.min(featureTitle.paintedWidth, featureTitle.width)
                        thickness: 2
                        color: root.foreground
                    }
                }
            }
            MusicArtistLinks {
                Layout.fillWidth: true
                visible: hasLinks || fallbackText.length > 0
                artists: root.artistLinks
                prefixText: root.typePrefix.length > 0 ? root.typePrefix + " · " : ""
                fallbackText: root.subtitle
                color: root.foreground
                hoverColor: root.foreground
                baseOpacity: 0.85
                hoverOpacity: 1.0
                pixelSize: MusicStyle.textBodySize
                weight: MusicStyle.textBodyWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textBodyLineHeight
            }
            RowLayout {
                id: actionRow
                Layout.topMargin: children.length ? MusicStyle.gap : 0
                spacing: MusicStyle.gapSmall
            }
        }
    }
}
