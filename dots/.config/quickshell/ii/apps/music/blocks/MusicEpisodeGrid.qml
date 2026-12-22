pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Section of episode cards: 2 columns (1 when narrow), two rows.
Column {
    id: root
    property var section: ({})
    property string moreLabel: Translation.tr("See more")
    signal more()
    readonly property int columns: width < MusicStyle.narrowBreakpoint ? 1 : MusicStyle.gridColumnsMin
    spacing: MusicStyle.sectionHeadGap
    topPadding: MusicStyle.sectionTop - MusicStyle.gapLarge
    MusicSectionHead {
        width: parent.width
        title: root.section?.title || ""
        MusicButton {
            kind: "text"
            label: root.moreLabel
            visible: root.moreLabel.length > 0
            onClicked: root.more()
        }
    }
    GridLayout {
        width: parent.width
        columns: root.columns
        columnSpacing: MusicStyle.gap
        rowSpacing: MusicStyle.gap
        Repeater {
            model: (root.section?.items || []).slice(0, root.columns * MusicStyle.gridColumnsMin)
            MusicEpisodeCard {
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                item: modelData
            }
        }
    }
}
