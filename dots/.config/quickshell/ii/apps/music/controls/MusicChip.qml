import QtQuick
import qs.modules.common.widgets
import qs.music

// Filter chip: a quiet tonal fill, stronger when chosen. Dashes stay for "empty" and "add".
RippleButton {
    id: root
    // Optional colour scheme (MusicStyle names); the cover Now Playing passes its palette.
    property var scheme: null

    property string label: ""
    property string symbol: ""
    property bool selected: false
    property bool exclusiveRole: false
    property bool isEnabled: true

    readonly property string effectiveSymbol: root.selected
        ? (root.symbol.length > 0 ? root.symbol : "check")
        : root.symbol
    readonly property color colContent: root.selected ? MusicStyle.sc(root.scheme, "colOnSecondaryContainer") : MusicStyle.sc(root.scheme, "colOnSurface")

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

    colBackground: root.selected ? MusicStyle.sc(root.scheme, "colSecondaryContainer") : MusicStyle.sc(root.scheme, "colSurfaceHigh")
    colBackgroundHover: root.selected ? MusicStyle.sc(root.scheme, "colSecondaryContainerHover") : MusicStyle.sc(root.scheme, "colSurfaceHighest")
    colBackgroundActive: root.selected ? MusicStyle.sc(root.scheme, "colSecondaryContainerActive") : MusicStyle.sc(root.scheme, "colLayer2Active")
    colBackgroundToggled: MusicStyle.sc(root.scheme, "colPrimary")
    colBackgroundToggledHover: MusicStyle.sc(root.scheme, "colPrimaryHover")
    colBackgroundToggledActive: MusicStyle.sc(root.scheme, "colPrimaryActive")
    colRipple: root.selected ? MusicStyle.sc(root.scheme, "colSecondaryContainerActive") : MusicStyle.sc(root.scheme, "colLayer2Active")
    colRippleToggled: MusicStyle.sc(root.scheme, "colPrimaryActive")

    Accessible.role: root.exclusiveRole ? Accessible.RadioButton : Accessible.CheckBox
    Accessible.name: root.label
    Accessible.checkable: true
    Accessible.checked: root.selected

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
