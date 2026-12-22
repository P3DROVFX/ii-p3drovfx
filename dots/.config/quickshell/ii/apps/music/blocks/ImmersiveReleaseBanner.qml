pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common.widgets
import qs.services
import qs.music

// Section 4 of Home C · Immersive: 360 px tertiary-container new-release feature banner
// with Sunny watermark, 312 px rounded cover, 64 px display title, Play/Open actions,
// and right-hand "START WITH" 3-track grouped list.
ClippingRectangle {
    id: root
    property string eyebrow: Translation.tr("New from who you listen to")
    property string title: ""
    property string subtitle: ""
    property string coverUrl: ""
    property var item: null
    property var tracks: [] // [{ title, duration, item }]
    property bool narrow: false

    readonly property var shownTracks: (tracks || []).slice(0, 3)
    readonly property bool showTrackList: !narrow && width >= 980 && shownTracks.length > 0

    visible: title.length > 0
    implicitHeight: narrow ? Math.max(300, mainRow.implicitHeight + 48) : MusicStyle.immersiveReleaseHeight
    radius: MusicStyle.bannerRadius
    color: MusicStyle.colTertiaryContainer

    HoverHandler { id: bannerHover }

    // Decorative Sunny watermark in top-right
    MaterialShape {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: -80
        anchors.topMargin: -90
        implicitSize: 320
        shape: getShape("Sunny")
        color: MusicStyle.colOnTertiaryContainer
        opacity: 0.08
        rotation: bannerHover.hovered ? 18 : 0
        Behavior on rotation {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motion.duration * 2; easing.type: MusicStyle.motion.type; easing.bezierCurve: MusicStyle.motion.bezierCurve }
        }
    }

    RowLayout {
        id: mainRow
        anchors.fill: parent
        anchors.margins: 24
        spacing: 28

        // Left cover (312x312, r28 -> r36 on hover)
        MusicCover {
            Layout.alignment: Qt.AlignVCenter
            size: root.narrow ? 180 : MusicStyle.immersiveReleaseCover
            radius: relCoverHover.hovered ? 36 : 28
            url: root.coverUrl
            scale: relCoverHover.hovered ? 1.03 : 1.0
            Behavior on radius {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
            }
            Behavior on scale {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motion.duration; easing.type: MusicStyle.motion.type; easing.bezierCurve: MusicStyle.motion.bezierCurve }
            }
            HoverHandler { id: relCoverHover; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                onTapped: if (root.item) MusicStore.activate(root.item, [root.item], 0, root.title)
            }
            MusicTapTarget { label: root.title; radiusValue: 28; onActivated: if (root.item) MusicStore.activate(root.item, [root.item], 0, root.title) }
        }

        // Middle copy + action buttons
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            MusicText {
                Layout.fillWidth: true
                text: root.eyebrow
                color: MusicStyle.colOnTertiaryContainer
                opacity: 0.85
                font.pixelSize: MusicStyle.heroCaptionSize
                font.weight: Font.Bold
                font.letterSpacing: MusicStyle.heroCaptionTracking
                font.capitalization: Font.AllUppercase
                elide: Text.ElideRight
            }

            MusicText {
                id: relTitle
                Layout.fillWidth: true
                Layout.topMargin: 8
                readonly property int maxPx: root.narrow ? 40 : 64
                readonly property int fitPx: relProbe.fontInfo.pixelSize > 0 ? relProbe.fontInfo.pixelSize : maxPx
                text: root.title
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                axes: MusicStyle.axesHero
                color: MusicStyle.colOnTertiaryContainer
                font.pixelSize: fitPx
                font.letterSpacing: -Math.round(fitPx * 0.03)
                lineHeightMode: Text.ProportionalHeight
                lineHeight: 0.94

                MusicText {
                    id: relProbe
                    visible: false
                    width: relTitle.width
                    height: Math.ceil(relTitle.maxPx * 0.94 * 2)
                    text: relTitle.text
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    fontSizeMode: Text.Fit
                    minimumPixelSize: 28
                    axes: MusicStyle.axesHero
                    font.pixelSize: relTitle.maxPx
                    lineHeightMode: Text.ProportionalHeight
                    lineHeight: 0.94
                }
            }

            MusicText {
                Layout.fillWidth: true
                Layout.topMargin: 8
                visible: text.length > 0
                text: root.subtitle
                color: MusicStyle.colOnTertiaryContainer
                opacity: 0.85
                font.pixelSize: MusicStyle.textTitleRowSize
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textTitleRowLineHeight
                elide: Text.ElideRight
            }

            Row {
                Layout.topMargin: 18
                spacing: MusicStyle.gapSmall
                MusicButton {
                    kind: "ontc"
                    size: MusicStyle.buttonHeightLarge
                    iconSize: MusicStyle.iconMedium
                    symbol: "play_arrow"
                    label: Translation.tr("Play album")
                    onClicked: {
                        if (root.shownTracks.length > 0 && root.shownTracks[0].item) {
                            MusicPlayer.playCollection(root.shownTracks.map(t => t.item).filter(Boolean), 0, root.title);
                        } else if (root.item) {
                            MusicStore.activate(root.item, [root.item], 0, root.title);
                        }
                    }
                }
                MusicButton {
                    visible: !!root.item
                    kind: "ontc-soft"
                    size: MusicStyle.buttonHeightLarge
                    iconSize: MusicStyle.iconMedium
                    symbol: "library_add"
                    label: Translation.tr("Open")
                    onClicked: if (root.item) MusicStore.activate(root.item, [root.item], 0, root.title)
                }
            }

            Item { Layout.fillHeight: true }
        }

        // Right: "START WITH" 3-track grouped list (360 px)
        ColumnLayout {
            visible: root.showTrackList
            Layout.preferredWidth: 360
            Layout.fillHeight: true
            spacing: 3

            Item { Layout.fillHeight: true }

            MusicText {
                Layout.fillWidth: true
                Layout.leftMargin: 4
                Layout.bottomMargin: 6
                text: Translation.tr("Start with")
                color: MusicStyle.colOnTertiaryContainer
                opacity: 0.85
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: Font.Bold
                font.letterSpacing: MusicStyle.textCaptionTracking
                font.capitalization: Font.AllUppercase
            }

            Repeater {
                model: root.shownTracks
                Rectangle {
                    id: tRow
                    required property var modelData
                    required property int index
                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === root.shownTracks.length - 1
                    Layout.fillWidth: true
                    Layout.preferredHeight: 52
                    topLeftRadius: isFirst ? 18 : 6
                    topRightRadius: isFirst ? 18 : 6
                    bottomLeftRadius: isLast ? 18 : 6
                    bottomRightRadius: isLast ? 18 : 6
                    color: tHover.hovered
                        ? Qt.rgba(MusicStyle.colOnTertiaryContainer.r, MusicStyle.colOnTertiaryContainer.g, MusicStyle.colOnTertiaryContainer.b, 0.18)
                        : Qt.rgba(MusicStyle.colOnTertiaryContainer.r, MusicStyle.colOnTertiaryContainer.g, MusicStyle.colOnTertiaryContainer.b, 0.10)
                    Behavior on color {
                        enabled: MusicStyle.animate
                        ColorAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    transform: Translate {
                        x: tHover.hovered ? 3 : 0
                        Behavior on x {
                            enabled: MusicStyle.animate
                            NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 8
                        spacing: MusicStyle.gap

                        MusicText {
                            Layout.preferredWidth: 20
                            text: String(tRow.index + 1)
                            color: MusicStyle.colOnTertiaryContainer
                            opacity: 0.8
                            font.pixelSize: MusicStyle.textBodySize
                            font.weight: Font.ExtraBold
                            font.features: MusicStyle.tabular
                        }
                        MusicText {
                            Layout.fillWidth: true
                            text: tRow.modelData.title || ""
                            elide: Text.ElideRight
                            color: MusicStyle.colOnTertiaryContainer
                            font.pixelSize: MusicStyle.textLabelSize
                            font.weight: MusicStyle.textTitleRowWeight
                        }
                        MusicText {
                            visible: text.length > 0
                            text: tRow.modelData.duration || ""
                            color: MusicStyle.colOnTertiaryContainer
                            opacity: 0.8
                            font.pixelSize: MusicStyle.textSmallSize
                            font.features: MusicStyle.tabular
                        }
                        MusicIconButton {
                            symbol: "play_arrow"
                            label: Translation.tr("Play")
                            kind: "text-neutral"
                            size: MusicStyle.iconButtonTiny
                            iconPx: MusicStyle.iconNormal
                            customIconColor: MusicStyle.colOnTertiaryContainer
                            onClicked: {
                                const items = root.shownTracks.map(t => t.item).filter(Boolean);
                                if (items.length > 0) MusicPlayer.playCollection(items, tRow.index, root.title);
                            }
                        }
                    }

                    HoverHandler { id: tHover; cursorShape: Qt.PointingHandCursor }
                    Accessible.role: Accessible.ListItem
                    Accessible.name: tRow.modelData.title || ""
                    TapHandler {
                        onTapped: {
                            const items = root.shownTracks.map(t => t.item).filter(Boolean);
                            if (items.length > 0) MusicPlayer.playCollection(items, tRow.index, root.title);
                        }
                    }
                }
            }
        }
    }
}
