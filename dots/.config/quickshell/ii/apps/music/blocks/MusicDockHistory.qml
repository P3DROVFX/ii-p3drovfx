pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.music

// Shared "Listen again" / "Continue listening" horizontal strip of shaped covers.
RowLayout {
    id: root
    property string title: ""
    property string subtitle: ""
    property var items: []
    property bool narrow: false
    property bool linkArtists: false
    property var section: null         // with a page of its own: "See all" under the title
    signal itemActivated(var item, int index)

    readonly property int fit: Math.max(1, Math.min(MusicStyle.dockAgainMax,
        Math.floor((width - (narrow ? 0 : MusicStyle.dockAgainTitleWidth)) / MusicStyle.dockAgainStep)))

    spacing: 0

    ColumnLayout {
        visible: !root.narrow
        Layout.fillWidth: false
        Layout.preferredWidth: MusicStyle.dockAgainTitleWidth
        Layout.alignment: Qt.AlignTop
        Layout.topMargin: MusicStyle.gapHuge
        spacing: MusicStyle.gapTiny

        MusicText {
            Layout.fillWidth: true
            text: root.title
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            color: MusicStyle.colOnSurface
            font.pixelSize: MusicStyle.textSectionSize
            font.weight: MusicStyle.textSectionWeight
            lineHeightMode: Text.FixedHeight
            lineHeight: MusicStyle.textSectionLineHeight
        }
        MusicText {
            Layout.fillWidth: true
            visible: text.length > 0
            text: root.subtitle
            wrapMode: Text.Wrap
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textSmallSize
            font.weight: MusicStyle.textSmallWeight
        }
        HomeSeeAll {
            section: root.section
            kind: "tonal"
            Layout.topMargin: MusicStyle.gapTiny
        }
    }

    Repeater {
        model: (root.items || []).slice(0, root.fit)
        AbstractButton {
            id: tile
            required property var modelData
            required property int index
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            hoverEnabled: true
            Accessible.name: modelData?.title || ""
            onClicked: root.itemActivated(modelData, index)
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: null
            contentItem: ColumnLayout {
                spacing: MusicStyle.gapTiny
                MusicCover {
                    id: histCover
                    Layout.alignment: Qt.AlignHCenter
                    size: MusicStyle.dockAgainCover
                    shape: MusicStyle.dockAgainShapes[(tile.index + (tile.hovered || tile.visualFocus ? 1 : 0)) % MusicStyle.dockAgainShapes.length]
                    url: tile.modelData?.thumbnail || ""
                    scale: tile.down ? 0.97 : (tile.hovered || tile.visualFocus ? 1.05 : 1)
                    Behavior on scale {
                        enabled: MusicStyle.animate
                        MusicSpring { epsilon: 0.0005 }
                    }
                    MusicFocusRing {
                        active: tile.visualFocus
                        radiusValue: MusicStyle.cardCoverRadius
                    }
                }
                MusicText {
                    id: histTitle
                    Layout.fillWidth: true
                    Layout.topMargin: MusicStyle.gapTiny
                    text: tile.modelData?.title || ""
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    color: tile.hovered || tile.visualFocus ? MusicStyle.colPrimary : MusicStyle.colOnSurface
                    Behavior on color {
                        enabled: MusicStyle.animate
                        ColorAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    font.pixelSize: MusicStyle.dockAgainTitleSize
                    font.weight: MusicStyle.textLabelWeight

                    MusicLinkUnderline {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        active: tile.hovered || tile.visualFocus
                        activeOpacity: 0.85
                        lineWidth: Math.min(histTitle.paintedWidth, histTitle.width)
                        thickness: 1
                        color: histTitle.color
                    }
                }
                MusicArtistLinks {
                    visible: root.linkArtists && (hasLinks || fallbackText.length > 0)
                    Layout.alignment: Qt.AlignHCenter
                    Layout.maximumWidth: parent.width
                    artists: root.linkArtists && tile.modelData?.type !== "artist" ? MusicNav.artistsOf(tile.modelData) : []
                    fallbackText: root.linkArtists ? MusicStore.subtitle(tile.modelData) : ""
                    color: MusicStyle.colSubtext
                    hoverColor: MusicStyle.colPrimary
                    pixelSize: MusicStyle.dockAgainSubSize
                    weight: MusicStyle.textSmallWeight
                    lineHeightMode: Text.FixedHeight
                    lineHeight: MusicStyle.textSmallLineHeight
                }
                MusicText {
                    visible: !root.linkArtists && text.length > 0
                    Layout.fillWidth: true
                    text: tile.modelData?.artist || ""
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.dockAgainSubSize
                    font.weight: MusicStyle.textSmallWeight
                }
            }
        }
    }
}
