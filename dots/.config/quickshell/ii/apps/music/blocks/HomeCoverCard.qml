pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import Quickshell.Widgets
import qs.services
import qs.music

// Full-bleed cover with its text on a foot scrim: the picture is the card. The parent sets
// the size. Hover rounds the corners a step (shape is state) and shows ▶.
AbstractButton {
    id: root
    property var item: ({})
    property var list: []
    property int itemIndex: 0
    property string sourceName: ""
    property string caption: ""
    property int titleSize: MusicStyle.textLabelSize
    property int decode: 480
    property real radius: MusicStyle.cardCoverRadius
    property bool showText: true
    property bool showSubtitle: true
    readonly property bool current: !!item?.videoId && item.videoId === MusicPlayer.current?.videoId
    readonly property bool engaged: cardHover.hovered || visualFocus

    padding: 0
    Accessible.name: item?.title || ""
    onClicked: current ? MusicPlayer.togglePlay() : MusicStore.activate(item, list, itemIndex, sourceName)

    HoverHandler { id: cardHover; cursorShape: Qt.PointingHandCursor }
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: point => {
            const p = root.mapToItem(null, point.position.x, point.position.y);
            MusicStore.openMenu(root.item?.videoId ? "track" : "collection", root.item, null, p.x, p.y);
        }
    }

    background: ClippingRectangle {
        id: frame
        radius: root.engaged ? Math.min(MusicStyle.cardCoverRadiusHover, height / 2) : root.radius
        color: MusicStyle.colSurfaceHighest
        Behavior on radius {
            enabled: MusicStyle.animate
            NumberAnimation {
                duration: MusicStyle.motion.duration
                easing.type: MusicStyle.motion.type
                easing.bezierCurve: MusicStyle.motion.bezierCurve
            }
        }
        MusicIcon {
            anchors.centerIn: parent
            visible: art.status !== Image.Ready
            symbol: root.item?.type === "artist" ? "person" : "music_note"
            size: MusicStyle.iconHero
            color: MusicStyle.colSubtext
        }
        Image {
            id: art
            anchors.fill: parent
            source: MusicStyle.thumb(root.item?.thumbnail || "", root.decode)
            sourceSize.width: root.decode
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            scale: root.down ? 1 : root.engaged ? 1.04 : 1
            Behavior on scale {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: MusicStyle.motion.duration
                    easing.type: MusicStyle.motion.type
                    easing.bezierCurve: MusicStyle.motion.bezierCurve
                }
            }
        }
        // Any picture, any theme: fixed dark scrim under light text.
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Math.min(parent.height, texts.implicitHeight + MusicStyle.feedPad * 3)
            opacity: root.showText ? 1 : 0
            Behavior on opacity {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motionFast.duration }
            }
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.5; color: Qt.alpha(MusicStyle.colMediaScrim, 0.66) }
                GradientStop { position: 1; color: Qt.alpha(MusicStyle.colMediaScrim, 0.94) }
            }
        }
    }

    contentItem: Item {
        Column {
            id: texts
            anchors.left: parent.left
            anchors.right: playSlot.left
            anchors.bottom: parent.bottom
            anchors.margins: MusicStyle.gapLarge
            anchors.rightMargin: MusicStyle.gapSmall
            opacity: root.showText ? 1 : 0
            Behavior on opacity {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motionFast.duration }
            }
            MusicDockCaption {
                width: parent.width
                visible: text.length > 0
                text: root.caption
                tint: MusicStyle.colOnMedia
            }
            MusicText {
                width: parent.width
                text: root.item?.title || ""
                textFormat: Text.PlainText
                wrapMode: root.titleSize > MusicStyle.textTitleRowSize ? Text.Wrap : Text.NoWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: MusicStyle.colOnMedia
                font.pixelSize: root.titleSize
                font.weight: MusicStyle.textCardTitleWeight
            }
            MusicText {
                width: parent.width
                visible: root.showSubtitle && text.length > 0
                text: MusicStore.subtitle(root.item)
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: MusicStyle.colOnMedia
                opacity: 0.8
                font.pixelSize: MusicStyle.textSmallSize
                font.weight: MusicStyle.textSmallWeight
            }
        }
        Item {
            id: playSlot
            readonly property bool shown: (root.engaged || root.current) && root.item?.type !== "artist" && root.width >= MusicStyle.feedSceneCard - MusicStyle.gapHuge
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: MusicStyle.gap
            width: shown ? MusicStyle.iconButton : 0
            height: MusicStyle.iconButton
            Loader {
                active: playSlot.shown
                sourceComponent: MusicIconButton {
                    kind: "filled"
                    fillIcon: true
                    iconPx: MusicStyle.iconLarge
                    symbol: root.current && MusicPlayer.isPlaying ? "pause" : "play_arrow"
                    label: Translation.tr("Play")
                    onClicked: root.current ? MusicPlayer.togglePlay() : MusicStore.playContainer(root.item, root.sourceName)
                }
            }
        }
        MusicFocusRing {
            active: root.visualFocus
            radiusValue: frame.radius
        }
    }
}
