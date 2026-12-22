pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.music

// Section 3 of Home C · Immersive: "Your most listened" — Top 4 artists with giant
// overlapping rank numerals (1..4) in colSecondaryContainer behind 3:4 portrait posters.
ColumnLayout {
    id: root
    property string title: Translation.tr("Your most listened")
    property string subtitle: Translation.tr("Artists by how much you listen")
    property var artists: [] // [{ title, subtitle, thumbnail, browseId, item }]
    property bool narrow: false
    property bool ranked: true          // numerals claim an order: only with real counts
    property bool canSeeAll: true
    signal seeAllClicked()

    readonly property var shown: (artists || []).slice(0, narrow ? 2 : 4)
    visible: shown.length > 0
    spacing: MusicStyle.gapLarge

    RowLayout {
        Layout.fillWidth: true
        spacing: MusicStyle.gapSmall

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            MusicText {
                Layout.fillWidth: true
                text: root.title
                color: MusicStyle.colOnSurface
                font.pixelSize: MusicStyle.immersiveSectionTitle
                font.weight: MusicStyle.textSectionWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: 32
                elide: Text.ElideRight
            }
            MusicText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.subtitle
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textSmallLineHeight
                elide: Text.ElideRight
            }
        }

        MusicButton {
            visible: root.canSeeAll
            kind: "text"
            size: MusicStyle.buttonHeightSmall
            label: Translation.tr("See all")
            onClicked: root.seeAllClicked()
        }
    }

    RowLayout {
        id: postersRow
        Layout.fillWidth: true
        spacing: 20

        Repeater {
            model: root.shown
            Item {
                id: slot
                required property var modelData
                required property int index
                readonly property real posterW: Math.min(186, Math.max(110, width * 0.64))
                readonly property real posterH: Math.round(posterW * 4 / 3)
                readonly property int numPx: Math.round(Math.min(MusicStyle.immersiveTopRankSize, posterH * 0.80))

                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: posterH + 48

                // Giant overlapping numeral sitting behind the left edge of the poster
                MusicText {
                    id: rankNum
                    anchors.right: posterCol.left
                    anchors.rightMargin: -14
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: -12
                    visible: root.ranked
                    text: String(slot.index + 1)
                    axes: MusicStyle.axesHero
                    color: slotHover.hovered ? MusicStyle.colPrimary : MusicStyle.colSecondaryContainer
                    font.pixelSize: slot.numPx
                    font.weight: Font.Black
                    font.letterSpacing: -10
                    lineHeightMode: Text.ProportionalHeight
                    lineHeight: 0.78
                    z: 0
                    Behavior on color {
                        enabled: MusicStyle.animate
                        ColorAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    transform: Translate {
                        x: slotHover.hovered ? -6 : 0
                        Behavior on x {
                            enabled: MusicStyle.animate
                            NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
                        }
                    }
                }

                Column {
                    id: posterCol
                    z: 1
                    anchors.right: parent.right
                    anchors.rightMargin: Math.max(0, (parent.width - width - (root.ranked ? slot.numPx * 0.36 : 0)) / 2)
                    anchors.bottom: parent.bottom
                    width: slot.posterW
                    spacing: MusicStyle.gapSmall
                    transform: Translate {
                        y: slotHover.hovered ? -5 : 0
                        Behavior on y {
                            enabled: MusicStyle.animate
                            NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
                        }
                    }

                    ClippingRectangle {
                        width: parent.width
                        height: slot.posterH
                        radius: slotHover.hovered ? 34 : 28
                        color: MusicStyle.colLayer2
                        Behavior on radius {
                            enabled: MusicStyle.animate
                            NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
                        }
                        Image {
                            anchors.fill: parent
                            source: slot.modelData.thumbnail ? MusicStyle.thumb(slot.modelData.thumbnail, 480) : ""
                            fillMode: Image.PreserveAspectCrop
                            verticalAlignment: Image.AlignTop
                            asynchronous: true
                            cache: true
                            sourceSize.width: 480
                            scale: slotHover.hovered ? 1.06 : 1.0
                            Behavior on scale {
                                enabled: MusicStyle.animate
                                NumberAnimation { duration: MusicStyle.motion.duration; easing.type: MusicStyle.motion.type; easing.bezierCurve: MusicStyle.motion.bezierCurve }
                            }
                        }
                        MusicIcon {
                            anchors.centerIn: parent
                            visible: !(slot.modelData.thumbnail || "").length
                            symbol: "person"
                            size: 48
                            color: MusicStyle.colSubtext
                        }
                    }

                    Column {
                        width: parent.width
                        leftPadding: 4
                        spacing: 0
                        MusicText {
                            width: parent.width - 4
                            text: slot.modelData.title || ""
                            elide: Text.ElideRight
                            color: slotHover.hovered ? MusicStyle.colPrimary : MusicStyle.colOnSurface
                            font.pixelSize: MusicStyle.textTitleRowSize
                            font.weight: Font.Bold
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 20
                            Behavior on color {
                                enabled: MusicStyle.animate
                                ColorAnimation { duration: MusicStyle.motionFast.duration }
                            }
                        }
                        MusicText {
                            width: parent.width - 4
                            visible: text.length > 0
                            text: slot.modelData.subtitle || ""
                            elide: Text.ElideRight
                            color: MusicStyle.colSubtext
                            font.pixelSize: MusicStyle.textSmallSize
                            lineHeightMode: Text.FixedHeight
                            lineHeight: MusicStyle.textSmallLineHeight
                        }
                    }
                }

                function open(): void {
                    MusicNav.openArtist(slot.modelData.title, slot.modelData.browseId || "");
                }
                HoverHandler { id: slotHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: slot.open() }
                MusicTapTarget {
                    label: slot.modelData.title || ""
                    description: slot.modelData.subtitle || ""
                    radiusValue: 28
                    onActivated: slot.open()
                }
            }
        }
    }
}
