pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common.functions
import qs.services
import qs.music

// Artist hero: the photo fills the card, a scrim in the page colour runs from the left
// and the bottom so the text reads on any image, and the name is set huge in the
// condensed display face. Actions sit under the description.
ClippingRectangle {
    id: root
    property string name: ""
    property string photo: ""
    property string subscribers: ""
    property string description: ""
    default property alias actions: actionRow.data
    property bool expanded: false

    readonly property bool narrow: width < MusicStyle.artistHeroNarrow
    readonly property int nameSize: {
        const n = root.name.length;
        const base = root.narrow ? MusicStyle.artistNameNarrow : MusicStyle.artistNameSize;
        return n <= 10 ? base : n <= 18 ? Math.round(base * 0.78) : Math.round(base * 0.6);
    }
    readonly property color scrim: MusicStyle.colBackground

    readonly property real pad: root.narrow ? MusicStyle.gapHuge : MusicStyle.artistHeroPad
    // Photo proportion, or taller when the open description needs the room.
    implicitHeight: Math.max(Math.round(Math.max(MusicStyle.artistHeroMin, Math.min(MusicStyle.artistHeroMax, width * MusicStyle.artistHeroRatio))),
        Math.ceil(textColumn.implicitHeight + root.pad * 2 + MusicStyle.artistHeroTopRoom))
    radius: MusicStyle.radiusHuge
    color: MusicStyle.colLayer1

    Image {
        id: photoImage
        anchors.fill: parent
        source: MusicStyle.normalizeImageUrl(root.photo)
        fillMode: Image.PreserveAspectCrop
        horizontalAlignment: Image.AlignRight
        asynchronous: true
        cache: true
        sourceSize.width: Math.min(MusicStyle.artistHeroDecode, Math.round(root.width * (Screen.devicePixelRatio || 1)))
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motion.duration }
        }
    }
    // No photo: a big person shape stands in, parked right like the photo's subject.
    MusicShapeIcon {
        visible: photoImage.status !== Image.Ready
        anchors.right: parent.right
        anchors.rightMargin: MusicStyle.gapHuge * 2
        anchors.verticalCenter: parent.verticalCenter
        size: Math.min(parent.height * 0.7, MusicStyle.heroArtistPhoto)
        shape: "Flower"
        symbol: "person"
        backgroundColor: MusicStyle.colSecondaryContainer
        iconColor: MusicStyle.colOnSecondaryContainer
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: ColorUtils.transparentize(root.scrim, 0.1) }
            GradientStop { position: root.narrow ? 0.75 : 0.5; color: ColorUtils.transparentize(root.scrim, 0.55) }
            GradientStop { position: 1; color: ColorUtils.transparentize(root.scrim, 0.92) }
        }
    }
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: parent.height * 0.55
        gradient: Gradient {
            GradientStop { position: 0; color: ColorUtils.transparentize(root.scrim, 1) }
            GradientStop { position: 1; color: ColorUtils.transparentize(root.scrim, 0.25) }
        }
    }

    ColumnLayout {
        id: textColumn
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: root.pad
        width: Math.min(parent.width - anchors.margins * 2, MusicStyle.artistHeroTextMax)
        spacing: MusicStyle.gapSmall

        MusicText {
            Layout.fillWidth: true
            text: root.name
            textFormat: Text.PlainText
            elide: Text.ElideRight
            axes: MusicStyle.axesDisplay
            color: MusicStyle.colOnSurface
            font.pixelSize: root.nameSize
            lineHeightMode: Text.ProportionalHeight
            lineHeight: MusicStyle.collectionTitleLine
        }
        MusicText {
            visible: text.length > 0
            Layout.topMargin: MusicStyle.gapSmall
            text: root.subscribers ? Translation.tr("%1 subscribers").arg(root.subscribers) : ""
            axes: MusicStyle.axesRowTitle
            color: MusicStyle.colOnSurface
            font.pixelSize: MusicStyle.textTitleRowSize
        }
        MusicText {
            id: descText
            visible: root.description.length > 0
            Layout.fillWidth: true
            text: root.description
            wrapMode: Text.WordWrap
            maximumLineCount: root.expanded ? MusicStyle.artistDescLinesOpen : MusicStyle.artistDescLines
            elide: Text.ElideRight
            color: MusicStyle.colOnSurfaceVariant
            font.pixelSize: MusicStyle.textBodySize
        }
        MusicButton {
            visible: root.description.length > 0 && (descText.truncated || root.expanded)
            kind: "tonal"
            size: MusicStyle.buttonHeightSmall
            label: root.expanded ? Translation.tr("Less") : Translation.tr("More")
            onClicked: root.expanded = !root.expanded
        }
        Flow {
            id: actionRow
            Layout.fillWidth: true
            Layout.topMargin: MusicStyle.gapSmall
            spacing: MusicStyle.gapSmall
        }
    }
}
