pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Narrow Now Playing (phone layout): the queue, lyrics and related tabs as one connected
// group along the foot of the page. A tab slides its sheet up over the player; the sheet
// carries its own tab row, so this strip has no selected state.
RowLayout {
    id: root
    required property var np      // MusicNowPlaying
    // Glass on the cover design, the tonal container on the others.
    property color colBackground: MusicStyle.colSecondaryContainer
    property color colBackgroundHover: MusicStyle.colSecondaryContainerHover
    property color colBackgroundActive: MusicStyle.colSecondaryContainerActive
    property color colContent: MusicStyle.colOnSecondaryContainer

    readonly property var tabs: [
        { id: "queue", label: Translation.tr("Up next"), symbol: "queue_music" },
        { id: "lyrics", label: Translation.tr("Lyrics"), symbol: "lyrics" },
        { id: "related", label: Translation.tr("Related"), symbol: "auto_awesome_motion" }
    ].concat(root.np.deskTab)
    spacing: MusicStyle.segmentedGap

    Repeater {
        model: root.tabs
        delegate: RippleButton {
            id: tab
            required property var modelData
            required property int index
            readonly property real outer: height / 2
            readonly property real inner: MusicStyle.npCoverSegInner

            Layout.fillWidth: true
            Layout.preferredWidth: 1      // equal thirds, whatever the label length
            Layout.preferredHeight: MusicStyle.npSheetTabs
            padding: 0
            leftInset: 0
            rightInset: 0
            topInset: 0
            bottomInset: 0
            animationsEnabled: MusicStyle.animate
            topLeftRadius: index === 0 ? outer : inner
            bottomLeftRadius: topLeftRadius
            topRightRadius: index === root.tabs.length - 1 ? outer : inner
            bottomRightRadius: topRightRadius
            colBackground: root.colBackground
            colBackgroundHover: root.colBackgroundHover
            colBackgroundActive: root.colBackgroundActive
            colRipple: root.colBackgroundActive
            Accessible.role: Accessible.Button
            Accessible.name: modelData.label
            onClicked: root.np.showTab(modelData.id)

            // Icon and label as one centred group: the button's horizontal centre is the group's.
            contentItem: Item {
                Row {
                    anchors.centerIn: parent
                    spacing: MusicStyle.gapSmall
                    MusicIcon {
                        id: tabIcon
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: tab.modelData.symbol
                        size: MusicStyle.iconSmall
                        color: root.colContent
                    }
                    MusicText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, tab.width - MusicStyle.gap * 2 - tabIcon.width - MusicStyle.gapSmall)
                        text: tab.modelData.label
                        elide: Text.ElideRight
                        color: root.colContent
                        font.pixelSize: MusicStyle.textBodySize + 1
                        font.weight: Font.DemiBold
                    }
                }
            }

            MusicFocusRing {
                target: tab
                radiusValue: MusicStyle.radiusSmall
            }
        }
    }
}
