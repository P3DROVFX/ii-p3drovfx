import QtQuick
import qs.modules.common.widgets
import qs.music

RippleButton {
    id: root

    property string symbol: ""
    property string label: ""
    property string kind: "filled"
    property int size: MusicStyle.buttonHeight
    property bool fillIcon: false
    property bool stretch: false
    property string tooltip: ""
    property bool busy: false
    property bool isEnabled: true
    property int iconSize: -1      // Overrides the size-derived icon (dock items use 24).
    property int labelWeight: -1   // Overrides DemiBold (dock selection uses 650).
    property int padX: -1          // Overrides the size-derived side padding.

    readonly property bool isHero: root.size >= MusicStyle.buttonHeightHero
    readonly property bool isLarge: root.size >= MusicStyle.buttonHeightLarge
    readonly property real sidePad: root.padX >= 0 ? root.padX : root.isHero || root.isLarge ? MusicStyle.buttonPadLarge : MusicStyle.buttonPadSmall
    readonly property real iconPx: root.iconSize > 0 ? root.iconSize : root.isHero
        ? MusicStyle.iconXL
        : (root.isLarge ? MusicStyle.iconMedium : MusicStyle.iconSmall)
    readonly property real gapPx: root.isHero ? MusicStyle.buttonGapHero : MusicStyle.buttonGap

    padding: 0
    leftPadding: 0
    rightPadding: 0
    topPadding: 0
    bottomPadding: 0
    leftInset: 0
    rightInset: 0
    topInset: 0
    bottomInset: 0

    implicitHeight: root.size
    implicitWidth: Math.round(group.implicitWidth) + root.sidePad * 2

    Behavior on implicitWidth {
        enabled: MusicStyle.animate && !root.stretch && root.busy
        NumberAnimation {
            duration: MusicStyle.motionFast.duration
            easing.type: MusicStyle.motionFast.type
            easing.bezierCurve: MusicStyle.motionFast.bezierCurve
        }
    }

    buttonRadius: MusicStyle.pill(root.size)
    buttonRadiusPressed: MusicStyle.radiusSmall
    animationsEnabled: MusicStyle.animate
    enabled: !root.busy && root.isEnabled
    opacity: root.isEnabled ? 1 : MusicStyle.disabledOpacity

    colBackground: MusicStyle.btnBg(root.kind)
    colBackgroundHover: MusicStyle.btnBgHover(root.kind)
    colBackgroundActive: MusicStyle.btnRipple(root.kind)
    colRipple: MusicStyle.btnRipple(root.kind)
    // A surface with its own scheme (cover Now Playing) sets the content colour directly.
    property color customContentColor: "transparent"
    readonly property color colContent: root.customContentColor.a > 0 ? root.customContentColor : MusicStyle.btnFg(root.kind)

    Accessible.name: root.label.length > 0 ? root.label : root.tooltip

    contentItem: Item {
        Row {
            id: group
            objectName: "musicButtonGroup"
            x: (parent.width - width) / 2
            y: (parent.height - height) / 2
            spacing: (root.symbol.length > 0 || root.busy) && root.label.length > 0 ? root.gapPx : 0

            Item {
                visible: root.symbol.length > 0 || root.busy
                width: root.iconPx
                height: root.iconPx
                anchors.verticalCenter: parent.verticalCenter

                MusicIcon {
                    anchors.centerIn: parent
                    visible: !root.busy
                    symbol: root.symbol
                    size: root.iconPx
                    color: root.colContent
                }

                MaterialLoadingIndicator {
                    anchors.centerIn: parent
                    visible: root.busy
                    loading: root.busy
                    implicitSize: root.iconPx
                    color: "transparent"
                    shapeColor: root.colContent
                }
            }

            MusicText {
                visible: root.label.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: root.label
                font.family: MusicStyle.fontMain
                font.pixelSize: root.isHero ? MusicStyle.buttonHeroTextSize : MusicStyle.textLabelSize
                font.weight: root.labelWeight > 0 ? root.labelWeight : root.isHero ? Font.Bold : Font.DemiBold
                font.letterSpacing: root.isHero ? MusicStyle.buttonHeroTracking : 0
                lineHeightMode: Text.FixedHeight
                lineHeight: root.isHero ? MusicStyle.iconXL : MusicStyle.textLabelLineHeight
                color: root.colContent
                verticalAlignment: Text.AlignVCenter
            }
        }

        // Guias de depuração de centralização (§5.8)
        Rectangle {
            visible: MusicStyle.debugCentering
            x: Math.round(parent.width / 2)
            y: 0
            width: 1
            height: parent.height
            color: MusicStyle.colError
        }
        Rectangle {
            visible: MusicStyle.debugCentering
            x: Math.round(group.x + group.width / 2)
            y: 0
            width: 1
            height: parent.height
            color: MusicStyle.colPrimary
        }
    }

    MusicFocusRing {
        target: root
        radiusValue: root.buttonEffectiveRadius
    }

    Loader {
        anchors.fill: parent
        active: root.hovered && root.tooltip.length > 0
        sourceComponent: StyledToolTip {
            requireOverlay: false
            text: root.tooltip
        }
    }
}
