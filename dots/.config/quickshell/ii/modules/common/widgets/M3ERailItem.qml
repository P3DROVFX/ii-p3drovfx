pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * Material 3 Expressive collapsible rail destination row (ClockRailItem + Sidebar.tsx).
 *
 * Features dynamic notch corner radii (23px outer / active / pressed / dragOver / adjacent,
 * 6px inner joins), leading 32x32 circular icon container, optional usage bar, count badge,
 * trailing value/action, collapsed icon-only mode with tooltip, and hover/press scale feedback.
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
RippleButton {
    id: root

    property bool collapsed: false
    property string symbol: "folder"
    property string label: ""
    property string badgeText: ""
    property string badgeTone: "plain"      // "plain" | "tertiary"
    property string trailingText: ""        // e.g. "68%"
    property string trailingIcon: ""        // e.g. "eject" | "cloud_done" | "wifi"
    property bool trailingClickable: false
    property string trailingTooltip: ""
    property real usageRatio: -1            // 0..1 when >= 0; hidden when < 0
    property color usageColor: Appearance.colors.colPrimary

    property bool current: false
    property bool dragOver: false
    property bool isFirst: false
    property bool isLast: false
    property bool prevHot: false
    property bool nextHot: false

    signal triggered()
    signal trailingClicked()

    readonly property bool isHot: root.current || root.down || root.dragOver
    readonly property real rBig: Math.round(23 * Appearance.rounding.scale)
    readonly property real rSmall: Math.round(6 * Appearance.rounding.scale)

    implicitHeight: 46
    padding: 0
    toggled: root.current

    colBackground: root.dragOver
        ? Appearance.colors.colTertiaryContainer
        : Appearance.colors.colLayer2
    colBackgroundHover: root.dragOver
        ? Appearance.colors.colTertiaryContainer
        : Appearance.colors.colLayer2Hover
    colBackgroundActive: Appearance.colors.colLayer2Active
    colBackgroundToggled: Appearance.colors.colPrimary
    colBackgroundToggledHover: Appearance.colors.colPrimaryHover
    colBackgroundToggledActive: Appearance.colors.colPrimaryActive

    topLeftRadius: (root.isFirst || root.isHot || root.prevHot) ? root.rBig : root.rSmall
    topRightRadius: topLeftRadius
    bottomLeftRadius: (root.isLast || root.isHot || root.nextHot) ? root.rBig : root.rSmall
    bottomRightRadius: bottomLeftRadius

    Behavior on topLeftRadius {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
    }
    Behavior on bottomLeftRadius {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
    }

    onClicked: root.triggered()

    readonly property color fgColor: root.current
        ? Appearance.colors.colOnPrimary
        : (root.dragOver
            ? Appearance.colors.colOnTertiaryContainer
            : Appearance.colors.colOnSurface)

    contentItem: Item {
        anchors.fill: parent

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: root.collapsed ? 0 : 7
            anchors.rightMargin: root.collapsed ? 0 : 12
            spacing: 12

            // Leading 32x32 circular icon badge
            Item {
                Layout.alignment: root.collapsed ? Qt.AlignHCenter : Qt.AlignVCenter
                Layout.fillWidth: root.collapsed
                implicitWidth: 32
                implicitHeight: 32

                Rectangle {
                    anchors.centerIn: parent
                    width: 32
                    height: 32
                    radius: 16
                    color: root.current
                        ? Qt.alpha(Appearance.colors.colOnPrimary, 0.14)
                        : (root.dragOver
                            ? Qt.alpha(Appearance.colors.colOnTertiaryContainer, 0.14)
                            : Appearance.colors.colLayer1)

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: root.dragOver ? "download" : root.symbol
                        iconSize: 18
                        fill: 1
                        color: root.fgColor
                    }
                }

                // Collapsed corner dot when badge is non-empty
                Rectangle {
                    visible: root.collapsed && root.badgeText.length > 0 && root.badgeText !== "0"
                    width: 8
                    height: 8
                    radius: 4
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.rightMargin: root.collapsed ? Math.max(0, (parent.width - 32) / 2 - 1) : 0
                    color: root.current ? Appearance.colors.colOnPrimary : Appearance.colors.colTertiary
                }
            }

            // Label + optional usage bar
            ColumnLayout {
                visible: !root.collapsed
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 4

                StyledText {
                    Layout.fillWidth: true
                    text: root.label
                    elide: Text.ElideRight
                    font.pixelSize: 14
                    font.weight: root.current ? Font.Bold : Font.Medium
                    color: root.fgColor
                }

                // Thin storage usage bar (Drives / Devices)
                Rectangle {
                    visible: root.usageRatio >= 0
                    Layout.fillWidth: true
                    implicitHeight: 4
                    radius: 2
                    clip: true
                    color: root.current
                        ? Qt.alpha(Appearance.colors.colOnPrimary, 0.22)
                        : Qt.alpha(Appearance.colors.colOnSurface, 0.10)

                    Rectangle {
                        height: parent.height
                        width: Math.max(4, parent.width * Math.max(0, Math.min(1, root.usageRatio)))
                        radius: 2
                        color: root.current ? Appearance.colors.colOnPrimary : root.usageColor
                    }
                }
            }

            // Optional count badge
            Rectangle {
                visible: !root.collapsed && root.badgeText.length > 0
                Layout.alignment: Qt.AlignVCenter
                implicitHeight: 20
                implicitWidth: Math.max(20, badgeLbl.implicitWidth + 12)
                radius: 10
                color: root.badgeTone === "tertiary"
                    ? (root.current ? Appearance.colors.colOnPrimary : Appearance.colors.colTertiaryContainer)
                    : "transparent"

                StyledText {
                    id: badgeLbl
                    anchors.centerIn: parent
                    text: root.badgeText
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: root.badgeTone === "tertiary"
                        ? (root.current ? Appearance.colors.colPrimary : Appearance.colors.colOnTertiaryContainer)
                        : (root.current ? Qt.alpha(Appearance.colors.colOnPrimary, 0.85) : Appearance.colors.colSubtext)
                }
            }

            // Optional trailing percentage / value text
            StyledText {
                visible: !root.collapsed && root.trailingText.length > 0
                Layout.alignment: Qt.AlignVCenter
                text: root.trailingText
                font.pixelSize: 14
                font.weight: Font.Bold
                opacity: 0.85
                color: root.fgColor
            }

            // Optional trailing icon or clickable eject action
            RippleButton {
                visible: !root.collapsed && root.trailingIcon.length > 0 && root.trailingClickable
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 28
                implicitHeight: 28
                buttonRadius: 14
                padding: 0
                colBackground: "transparent"
                colBackgroundHover: Qt.alpha(root.fgColor, 0.12)
                onClicked: root.trailingClicked()

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.trailingIcon
                    iconSize: 18
                    color: root.fgColor
                    opacity: 0.8
                }

                StyledToolTip {
                    text: root.trailingTooltip
                    extraVisibleCondition: root.trailingTooltip.length > 0
                }
            }

            MaterialSymbol {
                visible: !root.collapsed && root.trailingIcon.length > 0 && !root.trailingClickable
                Layout.alignment: Qt.AlignVCenter
                text: root.trailingIcon
                iconSize: 16
                opacity: 0.65
                color: root.fgColor
            }
        }
    }

    StyledToolTip {
        text: root.label
        extraVisibleCondition: root.collapsed
    }
}
