pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common.widgets
import qs.music

Row {
    id: root

    // Array of { id, label, symbol? }
    property var items: []
    property string selectedId: ""
    signal selected(string itemId)

    spacing: MusicStyle.segmentedGap

    Repeater {
        model: root.items
        delegate: RippleButton {
            id: segBtn
            required property var modelData
            required property int index

            readonly property bool isSelected: (modelData.id ?? "") === root.selectedId
            readonly property bool isFirst: index === 0
            readonly property bool isLast: index === root.items.length - 1
            readonly property string effectiveSymbol: isSelected ? "check" : (modelData.symbol ?? "")
            readonly property color colContent: isSelected ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
            readonly property real outerRadius: MusicStyle.pill(MusicStyle.segmentedHeight)
            readonly property real innerRadius: MusicStyle.radiusTiny

            padding: 0
            leftPadding: 0
            rightPadding: 0
            topPadding: 0
            bottomPadding: 0
            leftInset: 0
            rightInset: 0
            topInset: 0
            bottomInset: 0

            implicitHeight: MusicStyle.segmentedHeight
            implicitWidth: segGroup.implicitWidth + MusicStyle.segmentedPadX * 2

            animationsEnabled: MusicStyle.animate
            topLeftRadius: segBtn.isFirst ? segBtn.outerRadius : segBtn.innerRadius
            bottomLeftRadius: segBtn.isFirst ? segBtn.outerRadius : segBtn.innerRadius
            topRightRadius: segBtn.isLast ? segBtn.outerRadius : segBtn.innerRadius
            bottomRightRadius: segBtn.isLast ? segBtn.outerRadius : segBtn.innerRadius

            colBackground: isSelected ? MusicStyle.colPrimary : MusicStyle.colSecondaryContainer
            colBackgroundHover: isSelected ? MusicStyle.colPrimaryHover : MusicStyle.colSecondaryContainerHover
            colBackgroundActive: isSelected ? MusicStyle.colPrimaryActive : MusicStyle.colSecondaryContainerActive
            colBackgroundToggled: MusicStyle.colPrimary
            colBackgroundToggledHover: MusicStyle.colPrimaryHover
            colBackgroundToggledActive: MusicStyle.colPrimaryActive
            colRipple: isSelected ? MusicStyle.colPrimaryActive : MusicStyle.colSecondaryContainerActive
            colRippleToggled: MusicStyle.colPrimaryActive
            borderColor: MusicStyle.colOutline

            Accessible.role: Accessible.RadioButton
            Accessible.name: modelData.label ?? ""
            Accessible.checkable: true
            Accessible.checked: isSelected

            onClicked: root.selected(modelData.id ?? "")

            contentItem: Item {
                Row {
                    id: segGroup
                    objectName: "musicSegmentedGroup"
                    anchors.centerIn: parent
                    spacing: segBtn.effectiveSymbol.length > 0 && (segBtn.modelData.label ?? "").length > 0 ? MusicStyle.chipGap : 0

                    MusicIcon {
                        visible: segBtn.effectiveSymbol.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: segBtn.effectiveSymbol
                        size: MusicStyle.chipCheck
                        color: segBtn.colContent
                    }

                    MusicText {
                        visible: (segBtn.modelData.label ?? "").length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: segBtn.modelData.label ?? ""
                        font.family: MusicStyle.fontMain
                        font.pixelSize: MusicStyle.textLabelSize
                        font.weight: segBtn.isSelected ? Font.DemiBold : Font.Medium
                        color: segBtn.colContent
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }

            MusicFocusRing {
                target: segBtn
                radiusValue: MusicStyle.radiusSmall
            }
        }
    }
}
