pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * Material 3 Expressive empty state: morphing MaterialShape badge, display title,
 * subtitle, and optional primary CTA button.
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
ColumnLayout {
    id: root

    property var shape: MaterialShape.Shape.Flower
    property string icon: "folder_open"
    property string title: ""
    property string subtitle: ""
    property string actionLabel: ""
    property string actionIcon: ""
    property color colBadge: Appearance.colors.colSecondaryContainer
    property color colIcon: Appearance.colors.colOnSecondaryContainer

    signal actionTriggered()

    spacing: 0

    MaterialShapeWrappedMaterialSymbol {
        Layout.alignment: Qt.AlignHCenter
        shape: root.shape
        text: root.icon
        iconSize: 52
        padding: 40
        color: root.colBadge
        colSymbol: root.colIcon
    }

    StyledText {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 22
        text: root.title
        font.family: Appearance.font.family.title
        font.pixelSize: 28
        font.weight: Font.Bold
        color: Appearance.colors.colOnSurface
    }

    StyledText {
        visible: root.subtitle.length > 0
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 8
        Layout.maximumWidth: 340
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: root.subtitle
        font.pixelSize: 14
        color: Appearance.colors.colSubtext
    }

    RippleButton {
        visible: root.actionLabel.length > 0
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 22
        implicitHeight: 42
        implicitWidth: ctaRow.implicitWidth + 36
        buttonRadius: 21
        padding: 0
        colBackground: Appearance.colors.colPrimary
        colBackgroundHover: Appearance.colors.colPrimaryHover
        onClicked: root.actionTriggered()

        contentItem: Item {
            anchors.fill: parent

            Row {
                id: ctaRow
                anchors.centerIn: parent
                spacing: 8

                MaterialSymbol {
                    visible: root.actionIcon.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.actionIcon
                    iconSize: 18
                    fill: 1
                    color: Appearance.colors.colOnPrimary
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.actionLabel
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnPrimary
                }
            }
        }
    }
}
