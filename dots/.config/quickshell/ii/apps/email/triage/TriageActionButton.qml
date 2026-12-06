import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

RippleButton {
    id: root

    property string label: ""
    property string iconName: ""
    property string style: "primary" // "primary" | "outlined" | "tonal" | "ghost" | "icon"
    property bool busy: false
    property real maximumLabelWidth: -1

    readonly property bool isIconOnly: style === "icon" || label === ""
    readonly property bool usesDashedOutline: style === "outlined" || style === "icon"

    enabled: !busy
    Accessible.name: label
    padding: 0
    topPadding: 0
    bottomPadding: 0
    leftPadding: 0
    rightPadding: 0

    implicitHeight: isIconOnly ? 40 : 40
    implicitWidth: isIconOnly ? 40 : Math.ceil(contentRow.implicitWidth + 32)
    Layout.fillWidth: false
    Layout.preferredWidth: implicitWidth
    Layout.preferredHeight: implicitHeight
    buttonRadius: Math.min(height / 2, Appearance.rounding.large)

    colBackground: {
        if (style === "primary") return Appearance.colors.colPrimary;
        if (style === "tonal") return Appearance.colors.colSecondaryContainer;
        if (style === "outlined") return Appearance.colors.colLayer2;
        return "transparent";
    }
    colBackgroundHover: {
        if (style === "primary") return Appearance.colors.colPrimaryHover;
        if (style === "tonal") return Appearance.colors.colSecondaryContainerHover;
        return Appearance.colors.colLayer2Hover;
    }
    colRipple: {
        if (style === "primary") return Appearance.colors.colPrimaryActive;
        if (style === "tonal") return Appearance.colors.colSecondaryContainerActive;
        return Appearance.colors.colLayer2Active;
    }

    scale: down ? 0.95 : 1.0
    Behavior on scale {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(root)
    }

    readonly property color fgColor: {
        if (style === "primary") return Appearance.colors.colOnPrimary;
        if (style === "tonal") return Appearance.colors.colOnSecondaryContainer;
        return Appearance.colors.colOnSurface;
    }

    // Only sanctioned outline in the shell (docs/design/material3-expressive.md §0)
    DashedBorder {
        anchors.fill: parent
        visible: root.usesDashedOutline
        radius: root.buttonRadius
        borderWidth: 1
        dashLength: 5
        gapLength: 4
        color: root.hovered ? Appearance.colors.colOutline : Appearance.colors.colOutlineVariant
    }

    contentItem: Item {
        anchors.fill: parent

        RowLayout {
            id: contentRow
            anchors.centerIn: parent
            spacing: 8

            MaterialSymbol {
                visible: root.iconName !== ""
                Layout.alignment: Qt.AlignVCenter
                text: root.iconName
                iconSize: 18
                color: root.fgColor
            }

            StyledText {
                visible: !root.isIconOnly
                Layout.alignment: Qt.AlignVCenter
                verticalAlignment: Text.AlignVCenter
                text: root.label
                textFormat: Text.PlainText
                Layout.maximumWidth: root.maximumLabelWidth >= 0 ? root.maximumLabelWidth : Infinity
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: root.style === "primary" ? Font.DemiBold : Font.Medium
                color: root.fgColor
            }
        }
    }
}
