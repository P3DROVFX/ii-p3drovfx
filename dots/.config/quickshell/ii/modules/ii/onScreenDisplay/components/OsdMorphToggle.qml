import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

/**
 * M3E morphing toggle button for the expanded Android-style OSD rows.
 * Expands slightly on press while its direct neighbors contract, and morphs
 * shared group corners based on toggle state and OSD side (left/right).
 */
RippleButton {
    id: root

    property string iconName: ""
    property string label: ""
    property string tooltipText: label
    property bool toggledState: false
    property bool iconOnly: false
    property bool useTertiary: false
    property bool isLeftPosition: false
    property bool isFirstInGroup: false
    property bool isLastInGroup: false
    property var leftNeighbor: null
    property var rightNeighbor: null
    property real baseWidth: 200

    readonly property bool isSelfToggled: toggledState
    readonly property bool prevIsPressed: leftNeighbor ? (leftNeighbor.isPressed || leftNeighbor.down) : false
    readonly property bool nextIsPressed: rightNeighbor ? (rightNeighbor.isPressed || rightNeighbor.down) : false
    readonly property bool prevIsToggled: leftNeighbor ? (leftNeighbor.isSelfToggled === true) : false
    readonly property bool nextIsToggled: rightNeighbor ? (rightNeighbor.isSelfToggled === true) : false

    readonly property real rFull: Appearance?.rounding?.scale === 0 ? 0 : height / 2
    readonly property real rSmall: Appearance?.rounding?.small ?? 8

    // In RightToLeft layout, leftNeighbor is physically to the right and rightNeighbor to the left.
    readonly property real leftRadiusCalc: isLeftPosition
        ? ((isFirstInGroup || isSelfToggled || prevIsToggled) ? rFull : rSmall)
        : ((isLastInGroup || isSelfToggled || nextIsToggled) ? rFull : rSmall)
    readonly property real rightRadiusCalc: isLeftPosition
        ? ((isLastInGroup || isSelfToggled || nextIsToggled) ? rFull : rSmall)
        : ((isFirstInGroup || isSelfToggled || prevIsToggled) ? rFull : rSmall)

    readonly property color contentColor: {
        if (useTertiary)
            return toggledState ? Appearance.colors.colOnTertiary : Appearance.colors.colOnTertiaryContainer;
        return toggledState ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer;
    }

    Layout.fillHeight: true
    Layout.fillWidth: !iconOnly
    Layout.preferredWidth: {
        if (iconOnly)
            return baseWidth;
        if (isPressed || down)
            return baseWidth + 16;
        if (prevIsPressed || nextIsPressed)
            return Math.max(40, baseWidth - 16);
        return baseWidth;
    }

    Behavior on Layout.preferredWidth {
        enabled: !root.iconOnly
        animation: Appearance.animation.clickBounce.numberAnimation.createObject(this)
    }

    topLeftRadius: leftRadiusCalc
    bottomLeftRadius: leftRadiusCalc
    topRightRadius: rightRadiusCalc
    bottomRightRadius: rightRadiusCalc

    Behavior on topLeftRadius { animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }
    Behavior on bottomLeftRadius { animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }
    Behavior on topRightRadius { animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }
    Behavior on bottomRightRadius { animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }

    colBackground: useTertiary
        ? (toggledState ? Appearance.colors.colTertiary : Appearance.colors.colTertiaryContainer)
        : (toggledState ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer)
    colBackgroundHover: useTertiary
        ? (toggledState ? Appearance.colors.colTertiaryHover : Appearance.colors.colTertiaryContainerHover)
        : (toggledState ? Appearance.colors.colPrimaryHover : Appearance.colors.colSecondaryContainerHover)
    colRipple: useTertiary
        ? (toggledState ? Appearance.colors.colTertiaryActive : Appearance.colors.colTertiaryContainerActive)
        : (toggledState ? Appearance.colors.colPrimaryActive : Appearance.colors.colSecondaryContainerActive)

    contentItem: RowLayout {
        anchors.fill: parent
        anchors.leftMargin: root.iconOnly ? 0 : 12
        anchors.rightMargin: root.iconOnly ? 0 : 12
        spacing: (!root.iconOnly && labelText.visible) ? 8 : 0

        Item { Layout.fillWidth: true }

        MaterialSymbol {
            text: root.iconName
            iconSize: 20
            color: root.contentColor
            Layout.alignment: Qt.AlignVCenter
            fill: root.toggledState ? 1.0 : 0.0
        }

        StyledText {
            id: labelText
            text: root.label
            font.pixelSize: Appearance.font.pixelSize.small
            color: root.contentColor
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            visible: !root.iconOnly && root.label !== "" && parent.width > 60
        }

        Item { Layout.fillWidth: true }
    }

    StyledToolTip {
        text: root.tooltipText
        extraVisibleCondition: root.tooltipText !== "" && (root.iconOnly || !labelText.visible || labelText.truncated)
    }
}
