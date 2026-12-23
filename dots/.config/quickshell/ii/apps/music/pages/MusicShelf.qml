pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.music
import qs.services

// Section head + horizontal shelf of MusicCard (§7.3). Vertical wheel scrolls the page;
// a sideways swipe, Shift+wheel and the arrows scroll the shelf (HomeStrip).
Column {
    id: root
    required property var section
    property string subtitle: ""
    property bool video: false
    property string shape: ""
    property string moreLabel: ""     // "See more" only when the section has a destination
    property int cardOverride: 0       // spotlight shelves use bigger covers
    property bool display: false       // section title in the display face
    property string avatar: ""         // round picture before the title (artist shelves)
    signal more()
    readonly property int card: video ? MusicStyle.videoCardWidth
        : root.cardOverride > 0 ? root.cardOverride
        : width < MusicStyle.narrowBreakpoint ? MusicStyle.cardWidthNarrow : MusicStyle.cardWidth
    // Deterministic height avoids ListView contentItem.childrenRect.height binding loops.
    readonly property real shelfHeight: (video ? MusicStyle.videoCardHeight : root.card)
        + MusicStyle.gapSmall
        + MusicStyle.textLabelLineHeight
        + MusicStyle.textSmallLineHeight
    spacing: MusicStyle.sectionHeadGap
    topPadding: MusicStyle.sectionTop - MusicStyle.gapLarge

    MusicSectionHead {
        width: parent.width
        title: root.section.title || ""
        subtitle: root.subtitle || root.section.subtitle || ""
        avatar: root.avatar
        titleSize: root.display ? MusicStyle.spotlightTitleSize : MusicStyle.textSectionSize
        titleAxes: root.display ? MusicStyle.axesDisplay : null
        HomePlayAll { section: root.section }
        HomeSeeAll { section: root.section }
        MusicButton {
            visible: root.moreLabel.length > 0
            kind: "text"
            label: root.moreLabel
            onClicked: root.more()
        }
        MusicIconButton {
            symbol: "chevron_left"
            label: Translation.tr("Previous")
            kind: "layer"
            size: MusicStyle.iconButtonSmall
            visible: cards.overflows
            isEnabled: !cards.atXBeginning
            onClicked: cards.shift(-1)
        }
        MusicIconButton {
            symbol: "chevron_right"
            label: Translation.tr("Next")
            kind: "layer"
            size: MusicStyle.iconButtonSmall
            visible: cards.overflows
            isEnabled: !cards.atXEnd
            onClicked: cards.shift(1)
        }
    }

    HomeStrip {
        id: cards
        width: parent.width
        height: root.shelfHeight
        step: root.card + spacing
        model: root.section.items
        delegate: MusicCard {
            required property var modelData
            required property int index
            item: modelData
            itemIndex: index
            list: root.section.items
            sourceName: root.section.title || ""
            cardWidth: root.card
            coverHeight: root.video ? MusicStyle.videoCardHeight : root.card
            shape: root.shape
        }
    }
}
