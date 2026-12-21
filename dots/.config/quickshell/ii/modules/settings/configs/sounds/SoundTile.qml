import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * The compact feature tile of Sound & Alerts: one row, so four of them cost two rows of
 * a list instead of a screenful. On = primary container and a rounded-square icon; off =
 * the pane colour and a circle. A switch toggles, a chevron means the tile opens a page;
 * the summary states the live value.
 */
Rectangle {
    id: root

    property string symbol: ""
    property string title: ""
    property string summary: ""
    property bool checked: false
    property bool switchable: true
    property bool configurable: false

    signal toggled(bool value)
    signal configureRequested()

    readonly property color colContent: root.checked ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1

    implicitHeight: 76
    radius: Appearance.rounding.large
    opacity: root.enabled ? 1 : 0.4
    color: root.checked
        ? (tileHover.hovered ? Appearance.colors.colPrimaryContainerHover : Appearance.colors.colPrimaryContainer)
        : (tileHover.hovered ? Appearance.colors.colLayer1Hover : Appearance.colors.colLayer1)
    Behavior on color {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
    }

    HoverHandler {
        id: tileHover
        cursorShape: Qt.PointingHandCursor
    }
    // Under the content, so the switch keeps its own clicks.
    MouseArea {
        anchors.fill: parent
        onClicked: root.configurable ? root.configureRequested() : root.toggled(!root.checked)
    }

    RowLayout {
        anchors {
            fill: parent
            leftMargin: 14
            rightMargin: 16
        }
        spacing: 12

        Rectangle {
            implicitWidth: 44
            implicitHeight: 44
            radius: root.checked ? Appearance.rounding.small : width / 2
            color: root.checked ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
            Behavior on radius {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }

            MaterialSymbol {
                anchors.centerIn: parent
                text: root.symbol
                iconSize: 22
                fill: root.checked ? 1 : 0
                color: root.checked ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            StyledText {
                Layout.fillWidth: true
                text: root.title
                elide: Text.ElideRight
                font.family: Appearance.font.family.title
                font.variableAxes: Appearance.font.variableAxes.titleRounded
                font.pixelSize: Appearance.font.pixelSize.normal
                color: root.colContent
            }

            StyledText {
                Layout.fillWidth: true
                text: root.summary
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.colContent
                opacity: 0.8
            }
        }

        StyledSwitch {
            visible: root.switchable
            Layout.alignment: Qt.AlignVCenter
            sizeScale: 0.8
            checked: root.checked
            activeColor: Appearance.colors.colPrimary
            activeThumbColor: Appearance.colors.colOnPrimary
            inactiveColor: Appearance.colors.colSurfaceContainerHighest
            onToggled: root.toggled(checked)
        }

        MaterialSymbol {
            visible: root.configurable
            text: "chevron_right"
            iconSize: Appearance.font.pixelSize.larger
            color: root.colContent
            opacity: 0.8
        }
    }
}
