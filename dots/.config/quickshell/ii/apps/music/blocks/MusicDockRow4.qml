pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Shared dock row 4: large vertical feature card + quick picks track list.
GridLayout {
    id: root
    property bool narrow: false
    property string featureCaption: ""
    property var feature: null
    property string featureSubtitle: ""
    property bool linkArtists: false
    property string playLabel: Translation.tr("Play")
    property string secondaryLabel: ""
    property string secondarySymbol: "radio"

    property string listTitle: ""
    property string listSubtitle: ""
    property string playAllLabel: Translation.tr("Play all")
    property var tracks: []

    signal featureActivated()
    signal featurePlayed()
    signal secondaryActivated()
    signal playAllActivated()
    signal trackActivated(var item, int index)

    columns: narrow ? 1 : 2
    columnSpacing: MusicStyle.gap
    rowSpacing: MusicStyle.gap

    MusicDockCard {
        Layout.preferredWidth: root.narrow ? -1 : MusicStyle.dockFeatureWidth
        Layout.fillWidth: root.narrow
        Layout.fillHeight: true
        implicitHeight: featureCol.implicitHeight + MusicStyle.dockCardPad * 2

        ColumnLayout {
            id: featureCol
            anchors.fill: parent
            anchors.margins: MusicStyle.dockCardPad
            spacing: MusicStyle.gapTiny

            MusicDockCaption {
                Layout.fillWidth: true
                text: root.featureCaption
            }
            MusicCover {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: root.secondaryLabel.length > 0 ? MusicStyle.gapLarge : MusicStyle.gap
                Layout.bottomMargin: root.secondaryLabel.length > 0 ? MusicStyle.gapLarge : MusicStyle.gap
                size: MusicStyle.dockFeatureCover
                shape: "Sunny"
                url: root.feature?.thumbnail || ""
            }
            Item { Layout.fillHeight: true }
            MusicText {
                Layout.fillWidth: true
                text: root.feature?.title || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: MusicStyle.colOnSurface
                font.pixelSize: MusicStyle.textCardTitleLargeSize
                font.weight: MusicStyle.textCardTitleLargeWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textCardTitleLargeLineHeight
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: root.featureActivated() }
            }
            MusicArtistLinks {
                visible: root.linkArtists && (hasLinks || fallbackText.length > 0)
                Layout.fillWidth: true
                artists: root.linkArtists && root.feature?.type !== "artist" ? MusicNav.artistsOf(root.feature) : []
                fallbackText: root.linkArtists ? MusicStore.subtitle(root.feature) : ""
                color: MusicStyle.colSubtext
                hoverColor: MusicStyle.colPrimary
                pixelSize: MusicStyle.textBodySize
                weight: MusicStyle.textBodyWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textBodyLineHeight
            }
            MusicText {
                visible: !root.linkArtists && text.length > 0
                Layout.fillWidth: true
                text: root.featureSubtitle
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textBodySize
                font.weight: MusicStyle.textBodyWeight
            }
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: MusicStyle.gapLarge
                spacing: MusicStyle.gapSmall
                MusicButton {
                    symbol: "play_arrow"
                    fillIcon: true
                    label: root.playLabel
                    onClicked: root.featurePlayed()
                }
                MusicButton {
                    visible: root.secondaryLabel.length > 0
                    kind: "tonal"
                    symbol: root.secondarySymbol
                    label: root.secondaryLabel
                    onClicked: root.secondaryActivated()
                }
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        spacing: MusicStyle.rowGap

        MusicSectionHead {
            Layout.fillWidth: true
            Layout.bottomMargin: MusicStyle.gap - MusicStyle.rowGap
            title: root.listTitle
            subtitle: root.listSubtitle
            MusicButton {
                symbol: "play_arrow"
                fillIcon: true
                label: root.playAllLabel
                kind: "tonal"
                size: MusicStyle.buttonHeightSmall
                onClicked: root.playAllActivated()
            }
        }
        Repeater {
            model: root.tracks || []
            MusicTrackRow {
                required property var modelData
                required property int index
                Layout.fillWidth: true
                item: modelData
                itemIndex: index
                count: (root.tracks || []).length
                onActivated: root.trackActivated(modelData, index)
            }
        }
    }
}
