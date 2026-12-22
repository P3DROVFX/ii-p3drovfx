import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.music

// Like control with the four states of §10.6 (unknown, no, pending, yes). Behind caps.like.
Item {
    id: root
    property var item: null
    property int size: MusicStyle.iconButtonSmall
    property int iconPx: MusicStyle.iconSmall
    property color tint: MusicStyle.colPrimary
    // Toggle look (Now Playing): liked fills with primary and squares off, instead of only
    // tinting the heart, which reads as the same button on a busy page.
    property bool filledWhenLiked: false
    readonly property bool asToggle: filledWhenLiked && state === "yes"
    readonly property string state: MusicStore.likeState(item)
    readonly property bool canLike: !!item?.videoId && MusicSources.canRemoteMutate(MusicSources.sourceKindOf(item.videoId))
    visible: MusicStore.caps.like && !!item?.videoId
    implicitWidth: size
    implicitHeight: size

    MusicIconButton {
        anchors.fill: parent
        visible: root.state !== "pending"
        isEnabled: root.canLike
        symbol: "favorite"
        label: root.state === "unknown" ? Translation.tr("Like state unknown")
            : root.state === "yes" ? Translation.tr("Remove like") : Translation.tr("Like")
        size: root.size
        iconPx: root.iconPx
        fillIcon: root.state === "yes"
        kind: root.asToggle ? "filled" : "text-neutral"
        buttonRadius: root.asToggle ? Math.round(root.size * MusicStyle.npLikedRadius) : root.size / 2
        customIconColor: root.asToggle ? "transparent" : root.state === "yes" ? root.tint : "transparent"
        Accessible.checkable: true
        Accessible.checked: root.state === "yes"
        onClicked: MusicStore.toggleLike(root.item)
    }
    DashedBorder {
        anchors.fill: parent
        visible: root.state === "unknown"
        radius: width / 2
        color: MusicStyle.colOutline
        borderWidth: MusicStyle.dashedBorderWidth
        dashLength: MusicStyle.dashedDashLength
        gapLength: MusicStyle.dashedGapLength
    }
    MaterialLoadingIndicator {
        anchors.centerIn: parent
        visible: root.state === "pending"
        loading: visible
        implicitSize: root.iconPx
        color: "transparent"
        shapeColor: root.tint
    }
}
