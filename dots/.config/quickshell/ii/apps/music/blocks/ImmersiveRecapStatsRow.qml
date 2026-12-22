pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common.widgets
import qs.services
import qs.music

// Section 6 of Home C · Immersive: 2-column row (1.1fr : 1fr)
// Left: Recap card (colPrimaryContainer, SoftBurst watermark, "Open Recap" CTA).
// Right: Listening stats card (colSecondaryContainer, 3 giant tabular numbers,
//        artist avatar highlight row at the bottom).
GridLayout {
    id: root
    property bool narrow: false
    property string listenedText: ""   // empty hides it
    property string periodText: ""
    property int trackCount: 0
    property int artistCount: 0
    property string highlightArtist: ""
    property string highlightAvatar: ""
    property string highlightArtistId: ""

    columns: narrow || !MusicStore.caps.recap ? 1 : 2
    columnSpacing: MusicStyle.gap
    rowSpacing: MusicStyle.gap

    // ── Left: Recap Card, only when the service offers an edition ──────────
    ClippingRectangle {
        visible: MusicStore.caps.recap
        Layout.fillWidth: true
        Layout.preferredWidth: 11
        Layout.minimumHeight: MusicStyle.immersiveRecapMinHeight
        Layout.fillHeight: true
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colPrimaryContainer
        transform: Translate {
            y: recapHover.hovered ? -3 : 0
            Behavior on y {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
            }
        }
        HoverHandler { id: recapHover }

        MaterialShape {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.rightMargin: -60
            anchors.topMargin: -50
            implicitSize: 240
            shape: getShape("SoftBurst")
            color: MusicStyle.colOnPrimaryContainer
            opacity: 0.10
            rotation: recapHover.hovered ? 20 : 0
            scale: recapHover.hovered ? 1.06 : 1.0
            Behavior on rotation {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motion.duration * 2; easing.type: MusicStyle.motion.type; easing.bezierCurve: MusicStyle.motion.bezierCurve }
            }
            Behavior on scale {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motion.duration; easing.type: MusicStyle.motion.type; easing.bezierCurve: MusicStyle.motion.bezierCurve }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            anchors.topMargin: 18
            anchors.bottomMargin: 18
            spacing: 6

            MusicText {
                Layout.fillWidth: true
                text: "RECAP " + new Date().getFullYear()
                color: MusicStyle.colOnPrimaryContainer
                opacity: 0.8
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: Font.Bold
                font.letterSpacing: MusicStyle.textCaptionTracking
            }
            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Your year in music")
                color: MusicStyle.colOnPrimaryContainer
                font.pixelSize: 34
                font.weight: Font.Bold
                font.letterSpacing: -0.4
                lineHeightMode: Text.FixedHeight
                lineHeight: 40
                wrapMode: Text.WordWrap
            }
            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("The artists, tracks and moments that shaped your year, in a story to play from start to finish.")
                color: MusicStyle.colOnPrimaryContainer
                opacity: 0.85
                font.pixelSize: MusicStyle.textBodySize
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textBodyLineHeight
                wrapMode: Text.WordWrap
            }
            Item { Layout.fillHeight: true }
            MusicButton {
                Layout.topMargin: 8
                kind: "onpc"
                size: MusicStyle.buttonHeightMedium
                iconSize: MusicStyle.iconSmall
                symbol: "auto_awesome"
                label: Translation.tr("Open Recap")
                onClicked: MusicNav.go("recap")
            }
        }
    }

    // ── Right: Listening Stats Card ─────────────────────────────────────────
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredWidth: 10
        Layout.minimumHeight: MusicStyle.immersiveRecapMinHeight
        Layout.fillHeight: true
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colSecondaryContainer
        transform: Translate {
            y: statsHover.hovered ? -3 : 0
            Behavior on y {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
            }
        }
        HoverHandler { id: statsHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: MusicNav.go("stats") }
        MusicTapTarget { label: Translation.tr("Your listening"); radiusValue: MusicStyle.bannerRadius; onActivated: MusicNav.go("stats") }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 24
            anchors.rightMargin: 24
            anchors.topMargin: 20
            anchors.bottomMargin: 20
            spacing: 18

            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Your listening")
                color: MusicStyle.colOnSecondaryContainer
                opacity: 0.8
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: Font.Bold
                font.letterSpacing: MusicStyle.textCaptionTracking
                font.capitalization: Font.AllUppercase
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gapLarge

                Column {
                    visible: root.listenedText.length > 0
                    Layout.fillWidth: true
                    spacing: 4
                    MusicText {
                        text: root.listenedText
                        color: MusicStyle.colOnSecondaryContainer
                        axes: MusicStyle.axesHero
                        font.pixelSize: 44
                        font.weight: Font.ExtraBold
                        font.letterSpacing: -1.4
                        font.features: MusicStyle.tabular
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 44
                    }
                    MusicText {
                        text: root.periodText
                        color: MusicStyle.colOnSecondaryContainer
                        opacity: 0.85
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                }

                Column {
                    Layout.fillWidth: true
                    spacing: 4
                    MusicText {
                        text: String(root.trackCount)
                        color: MusicStyle.colOnSecondaryContainer
                        axes: MusicStyle.axesHero
                        font.pixelSize: 44
                        font.weight: Font.ExtraBold
                        font.letterSpacing: -1.4
                        font.features: MusicStyle.tabular
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 44
                    }
                    MusicText {
                        text: Translation.tr("tracks")
                        color: MusicStyle.colOnSecondaryContainer
                        opacity: 0.85
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                }

                Column {
                    Layout.fillWidth: true
                    spacing: 4
                    MusicText {
                        text: String(root.artistCount)
                        color: MusicStyle.colOnSecondaryContainer
                        axes: MusicStyle.axesHero
                        font.pixelSize: 44
                        font.weight: Font.ExtraBold
                        font.letterSpacing: -1.4
                        font.features: MusicStyle.tabular
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 44
                    }
                    MusicText {
                        text: Translation.tr("artists")
                        color: MusicStyle.colOnSecondaryContainer
                        opacity: 0.85
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                }
            }

            Item { Layout.fillHeight: true }

            Rectangle {
                Layout.fillWidth: true
                visible: root.highlightArtist.length > 0
                implicitHeight: 46
                radius: height / 2
                color: highlightHover.hovered && root.highlightArtistId
                    ? Qt.rgba(MusicStyle.colOnSecondaryContainer.r, MusicStyle.colOnSecondaryContainer.g, MusicStyle.colOnSecondaryContainer.b, 0.10)
                    : "transparent"
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 4
                    anchors.rightMargin: 10
                    spacing: 10
                    MusicCover {
                        size: 36
                        radius: 18
                        url: root.highlightAvatar
                        fallbackSymbol: "person"
                        scale: highlightHover.hovered ? 1.08 : 1.0
                        Behavior on scale {
                            enabled: MusicStyle.animate
                            NumberAnimation { duration: MusicStyle.motionFast.duration }
                        }
                    }
                    MusicText {
                        Layout.fillWidth: true
                        text: Translation.tr("%1 is your most played artist").arg(root.highlightArtist)
                        color: MusicStyle.colOnSecondaryContainer
                        font.pixelSize: MusicStyle.textBodySize
                        font.weight: Font.DemiBold
                        lineHeightMode: Text.FixedHeight
                        lineHeight: MusicStyle.textBodyLineHeight
                        elide: Text.ElideRight
                    }
                }
                HoverHandler { id: highlightHover; cursorShape: root.highlightArtistId ? Qt.PointingHandCursor : Qt.ArrowCursor }
                TapHandler {
                    onTapped: if (root.highlightArtistId) MusicNav.openArtist(root.highlightArtist, root.highlightArtistId)
                }
                MusicTapTarget {
                    label: root.highlightArtist
                    focusable: root.highlightArtistId.length > 0
                    radiusValue: parent.radius
                    onActivated: MusicNav.openArtist(root.highlightArtist, root.highlightArtistId)
                }
            }
        }
    }
}
