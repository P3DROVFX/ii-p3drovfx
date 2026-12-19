import QtQuick
import qs.modules.common.widgets
import qs.music

RippleButton {
    id: root

    property string label: ""
    property string symbol: ""
    property bool selected: false
    property bool exclusiveRole: false
    property bool isEnabled: true

    readonly property string effectiveSymbol: root.selected
        ? (root.symbol.length > 0 ? root.symbol : "check")
        : root.symbol
    readonly property color colContent: root.selected ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface

    padding: 0
    leftPadding: 0
    rightPadding: 0
    topPadding: 0
    bottomPadding: 0
    leftInset: 0
    rightInset: 0
    topInset: 0
    bottomInset: 0

    implicitHeight: MusicStyle.chipHeight
    implicitWidth: group.implicitWidth + MusicStyle.chipPadX * 2

    buttonRadius: MusicStyle.radiusChip
    buttonRadiusPressed: MusicStyle.radiusSmall
    animationsEnabled: MusicStyle.animate
    enabled: root.isEnabled
    opacity: root.isEnabled ? 1 : MusicStyle.disabledOpacity

    colBackground: root.selected ? MusicStyle.colSecondaryContainer : MusicStyle.colLayer2HoverTransparent
    colBackgroundHover: root.selected ? MusicStyle.colSecondaryContainerHover : MusicStyle.colLayer2Hover
    colBackgroundActive: root.selected ? MusicStyle.colSecondaryContainerActive : MusicStyle.colLayer2Active
    colRipple: root.selected ? MusicStyle.colSecondaryContainerActive : MusicStyle.colLayer2Active

    Accessible.role: root.exclusiveRole ? Accessible.RadioButton : Accessible.CheckBox
    Accessible.name: root.label
    Accessible.checkable: true
    Accessible.checked: root.selected

    DashedBorder {
        visible: !root.selected
        anchors.fill: parent
        color: MusicStyle.colOutline
        borderWidth: MusicStyle.dashedBorderWidth
        dashLength: MusicStyle.dashedDashLength
        gapLength: MusicStyle.dashedGapLength
        radius: root.buttonEffectiveRadius
    }

    contentItem: Item {
        Row {
            id: group
            objectName: "musicChipGroup"
            anchors.centerIn: parent
            spacing: root.effectiveSymbol.length > 0 && root.label.length > 0 ? MusicStyle.chipGap : 0

            MusicIcon {
                visible: root.effectiveSymbol.length > 0
                anchors.verticalCenter: parent.verticalCenter
                symbol: root.effectiveSymbol
                size: MusicStyle.chipCheck
                color: root.colContent
            }

            MusicText {
                visible: root.label.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: root.label
                font.family: MusicStyle.fontMain
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: root.selected ? Font.DemiBold : Font.Medium
                color: root.colContent
                verticalAlignment: Text.AlignVCenter
            }
        }
    }

    MusicFocusRing {
        target: root
        radiusValue: root.buttonEffectiveRadius
    }
}
