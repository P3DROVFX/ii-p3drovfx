pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: root

    required property string label
    required property var menuHost
    required property var groups
    property string symbol: "add"
    property string menuTooltip: Translation.tr("More options")
    property int menuWidth: 250
    property bool menuOpen: false
    readonly property int spacing: 3
    signal clicked()

    implicitHeight: 44
    implicitWidth: main.implicitWidth + spacing + newChevBtn.implicitWidth

    function openMenu(): void {
        root.menuHost.openAtItem(newChevBtn, root.groups, {
            align: "right", width: root.menuWidth, onClose: () => root.menuOpen = false
        });
        root.menuOpen = true;
    }

    RippleButton {
        id: main
        implicitHeight: 44
        implicitWidth: newMainRow.implicitWidth + 30
        width: root.width - root.spacing - newChevBtn.width
        Accessible.name: root.label
        padding: 0
        topLeftRadius: 22
        bottomLeftRadius: 22
        topRightRadius: 6
        bottomRightRadius: 6
        colBackground: Appearance.colors.colPrimary
        colBackgroundHover: Appearance.colors.colPrimaryHover
        onClicked: root.clicked()

        contentItem: Item {
            anchors.fill: parent

            Row {
                id: newMainRow
                anchors.centerIn: parent
                spacing: 6

                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.symbol
                    iconSize: 20
                    color: Appearance.colors.colOnPrimary
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.label
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    font.variableAxes: Appearance.font.variableAxes.main
                    color: Appearance.colors.colOnPrimary
                }
            }
        }
    }

    RippleButton {
        id: newChevBtn
        anchors.right: parent.right
        Accessible.name: root.menuTooltip
        implicitHeight: 44
        implicitWidth: root.menuOpen ? 44 : 36
        padding: 0
        topLeftRadius: root.menuOpen ? 22 : 6
        bottomLeftRadius: topLeftRadius
        topRightRadius: 22
        bottomRightRadius: 22
        colBackground: Appearance.colors.colPrimary
        colBackgroundHover: Appearance.colors.colPrimaryHover

        Behavior on implicitWidth {
            enabled: !Appearance.reducedMotion
            animation: Appearance.animation.elementMoveSmall.numberAnimation.createObject(this)
        }
        Behavior on topLeftRadius {
            enabled: !Appearance.reducedMotion
            animation: Appearance.animation.elementMoveSmall.numberAnimation.createObject(this)
        }

        onClicked: root.openMenu()

        contentItem: MaterialSymbol {
            anchors.centerIn: parent
            text: "keyboard_arrow_down"
            iconSize: 20
            rotation: root.menuOpen ? 180 : 0
            color: Appearance.colors.colOnPrimary
            Behavior on rotation {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }

        StyledToolTip {
            text: root.menuTooltip
        }
    }
}
