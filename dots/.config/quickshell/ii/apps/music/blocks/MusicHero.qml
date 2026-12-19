import QtQuick
import QtQuick.Layouts
import qs.music

// Expressive hero (§7.3, table §9): caption, display title, meta, actions on the left;
// `side` on the right. Below heroCompactWidth the side shrinks to 300; below
// heroNarrowWidth it disappears and `narrowSide` (the main cover, 150) sits left of the text.
Item {
    id: root
    // A row of MusicStyle.heroSpec; individual properties still override it.
    property var spec: null
    property string caption: ""
    property string title: ""
    property int titleSize: spec?.title ?? MusicStyle.heroTitleDefault
    property int titleMaxWidth: spec?.max ?? 0
    property string meta: ""
    property int metaLines: 3
    property Component side: null
    property Component narrowSide: null
    property int rightWidth: spec?.right ?? MusicStyle.heroRightWidth
    property int minHeight: spec?.min ?? MusicStyle.heroMinHeight
    default property alias actions: actionFlow.data

    readonly property bool narrow: width < MusicStyle.heroNarrowWidth
    readonly property bool compact: width < MusicStyle.heroCompactWidth
    readonly property int sideWidth: narrow || !side ? 0 : compact ? Math.min(rightWidth, MusicStyle.heroRightCompact) : rightWidth
    readonly property int effectiveSize: narrow ? MusicStyle.heroNarrowSize : titleSize

    implicitHeight: Math.max(narrow ? 0 : minHeight, row.implicitHeight) + MusicStyle.heroBottom

    RowLayout {
        id: row
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: MusicStyle.gapHuge

        Loader {
            Layout.alignment: Qt.AlignTop
            visible: root.narrow && !!root.narrowSide
            active: visible
            sourceComponent: root.narrowSide
        }

        ColumnLayout {
            id: left
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            Layout.minimumHeight: root.narrow ? 0 : root.minHeight - MusicStyle.heroBottom
            spacing: 0

            Item { Layout.fillHeight: true }
            MusicText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.caption
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: MusicStyle.colPrimary
                font.pixelSize: MusicStyle.heroCaptionSize
                font.weight: MusicStyle.textCaptionWeight
                font.letterSpacing: MusicStyle.heroCaptionTracking
                font.capitalization: Font.AllUppercase
            }
            MusicText {
                id: titleText
                Layout.fillWidth: true
                Layout.maximumWidth: root.titleMaxWidth > 0 ? root.titleMaxWidth : -1
                // FixedHeight lines shorter than the font push glyphs above the box.
                Layout.topMargin: -Math.round(root.effectiveSize * MusicStyle.heroTitleLift)
                // Service names can be long: shrink whole words (2 lines) before eliding.
                text: root.title
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Math.round(root.effectiveSize * MusicStyle.heroMinFit)
                axes: MusicStyle.axesHero
                color: MusicStyle.colOnSecondaryContainer
                font.pixelSize: root.effectiveSize
                font.letterSpacing: root.narrow ? MusicStyle.heroNarrowTracking : MusicStyle.heroTracking(root.effectiveSize)
                // Proportional: fontSizeMode may shrink the font, a fixed height would not follow.
                lineHeightMode: Text.ProportionalHeight
                lineHeight: MusicStyle.heroLineRatio
            }
            MusicText {
                Layout.fillWidth: true
                Layout.topMargin: MusicStyle.heroMetaTop
                visible: text.length > 0
                text: root.meta
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: root.metaLines
                elide: Text.ElideRight
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textHeroMetaSize
                font.weight: MusicStyle.textHeroMetaWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textHeroMetaLineHeight
            }
            Flow {
                id: actionFlow
                Layout.fillWidth: true
                Layout.topMargin: children.length ? MusicStyle.heroActionsTop : 0
                spacing: MusicStyle.gapSmall
            }
            Item { Layout.fillHeight: true }
        }

        Loader {
            Layout.preferredWidth: root.sideWidth
            Layout.fillWidth: false
            Layout.alignment: Qt.AlignVCenter
            visible: root.sideWidth > 0
            active: visible
            sourceComponent: root.side
        }
    }
}
