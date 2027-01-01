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
    // Tree depth: 0 = top-level row, 1 = child (partition), 2 = grandchild (subvolume).
    property int indentLevel: 0
    // Quieter trailing text for metadata (a size or a path) rather than a value.
    property bool trailingSubtle: false
    /// 46 is the one of the design. Lower ones are for who wants more rows on the screen.
    property real rowHeight: 46
    readonly property int _badgeSize: Math.min(root.rowHeight - 8, root.indentLevel >= 2 ? 20 : (root.indentLevel === 1 ? 24 : 32))
    property string symbol: "folder"
    property string label: ""
    property string badgeText: ""
    property string badgeTone: "plain"      // "plain" | "tertiary"
    property string trailingText: ""        // e.g. "68%"
    property string trailingIcon: ""        // e.g. "eject" | "cloud_done" | "wifi"
    property bool trailingClickable: false
    property string trailingTooltip: ""
    /// Show the clickable trailing action only while the pointer is over the row
    /// (its space stays reserved, so the label never reflows).
    property bool trailingOnHover: false
    property real usageRatio: -1            // 0..1 when >= 0; hidden when < 0
    property color usageColor: Appearance.colors.colPrimary

    property bool current: false
    property bool dragOver: false
    property bool isFirst: false
    property bool isLast: false
    property bool prevHot: false
    property bool nextHot: false

    // Sidebar Edit Mode support (Sidebar.tsx)
    property bool editing: false
    property bool hiddenRow: false
    property bool isPinRow: false
    property bool canMoveUp: false
    property bool canMoveDown: false
    property string editIconTooltip: "Change icon"

    signal triggered()
    signal trailingClicked()
    signal editToggleHide()
    signal editUnpin()
    signal editMove(int delta)
    signal editIconClicked()
    signal contextMenuRequested(real x, real y)

    readonly property bool isHot: root.current || root.down || root.dragOver
    readonly property real rBig: Math.round(23 * Appearance.rounding.scale)
    readonly property real rSmall: Math.round(6 * Appearance.rounding.scale)

    implicitHeight: root.rowHeight
    padding: 0
    toggled: root.current
    opacity: (root.editing && root.hiddenRow) ? 0.45 : 1.0

    Behavior on opacity {
        enabled: !Appearance.reducedMotion
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }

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

    onClicked: {
        if (!root.editing)
            root.triggered();
    }

    TapHandler {
        acceptedButtons: Qt.RightButton
        enabled: !root.editing
        onTapped: ev => root.contextMenuRequested(ev.position.x, ev.position.y)
    }

    HoverHandler {
        id: rowHover
        enabled: root.trailingOnHover
    }

    readonly property color fgColor: root.current
        ? Appearance.colors.colOnPrimary
        : (root.dragOver
            ? Appearance.colors.colOnTertiaryContainer
            : Appearance.colors.colOnSurface)

    contentItem: Item {
        anchors.fill: parent

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: root.collapsed ? 0 : (7 + Math.max(0, root.indentLevel) * 12)
            anchors.rightMargin: root.collapsed ? 0 : (root.editing ? 114 : 12)
            spacing: root.editing ? 8 : (root.indentLevel > 0 ? 9 : 12)

            // Leading circular icon badge: 32 px, 24/20 px when nested
            Item {
                Layout.alignment: root.collapsed ? Qt.AlignHCenter : Qt.AlignVCenter
                Layout.fillWidth: root.collapsed
                implicitWidth: root._badgeSize
                implicitHeight: root._badgeSize

                Rectangle {
                    anchors.centerIn: parent
                    width: root._badgeSize
                    height: root._badgeSize
                    radius: root._badgeSize / 2
                    color: root.current
                        ? Qt.alpha(Appearance.colors.colOnPrimary, 0.14)
                        : (root.dragOver
                            ? Qt.alpha(Appearance.colors.colOnTertiaryContainer, 0.14)
                            : ((root.editing && root.isPinRow)
                                ? Appearance.colors.colSecondaryContainer
                                : Appearance.colors.colLayer1))

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: root.dragOver ? "download" : root.symbol
                        iconSize: Math.min(root._badgeSize * 0.7, root.indentLevel >= 2 ? 13 : (root.indentLevel === 1 ? 15 : 18))
                        fill: 1
                        color: (!root.current && !root.dragOver && root.editing && root.isPinRow)
                            ? Appearance.colors.colOnSecondaryContainer
                            : root.fgColor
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
                spacing: root.rowHeight < 40 ? 1 : 4

                StyledText {
                    Layout.fillWidth: true
                    text: root.label
                    elide: Text.ElideRight
                    font.pixelSize: root.indentLevel >= 2 ? 12 : (root.indentLevel === 1 ? 13 : 14)
                    font.weight: root.current ? Font.Bold : Font.Medium
                    font.strikeout: root.editing && root.hiddenRow
                    color: root.fgColor
                }

                // Thin storage usage bar (Drives / Devices)
                Rectangle {
                    visible: root.usageRatio >= 0 && !root.editing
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
                visible: !root.collapsed && !root.editing && root.badgeText.length > 0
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
                visible: !root.collapsed && !root.editing && root.trailingText.length > 0
                Layout.alignment: Qt.AlignVCenter
                text: root.trailingText
                font.pixelSize: root.trailingSubtle ? 11 : (root.indentLevel > 0 ? 12 : 14)
                font.weight: root.trailingSubtle ? Font.Medium : Font.Bold
                opacity: root.trailingSubtle ? 0.68 : 0.85
                color: root.fgColor
            }

            // Optional trailing icon or clickable eject action
            RippleButton {
                id: trailingBtn
                // A HoverHandler stays hovered over the button itself; the row's own
                // `hovered` drops as the pointer reaches it and would hide it mid-reach.
                readonly property bool revealed: !root.trailingOnHover || rowHover.hovered || trailingBtn.activeFocus
                visible: !root.collapsed && !root.editing && root.trailingIcon.length > 0 && root.trailingClickable
                opacity: revealed ? 1 : 0
                enabled: revealed
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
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
                visible: !root.collapsed && !root.editing && root.trailingIcon.length > 0 && !root.trailingClickable
                Layout.alignment: Qt.AlignVCenter
                text: root.trailingIcon
                iconSize: 16
                opacity: 0.65
                color: root.fgColor
            }
        }
    }

    // Clickable icon-change overlay for pinned folders in edit mode (z: 10 above RippleButton)
    RippleButton {
        visible: !root.collapsed && root.editing && root.isPinRow
        x: 7
        anchors.verticalCenter: parent.verticalCenter
        z: 10
        implicitWidth: 32
        implicitHeight: 32
        width: 32
        height: 32
        buttonRadius: 16
        padding: 0
        colBackground: "transparent"
        colBackgroundHover: Qt.alpha(root.current ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer, 0.16)
        onClicked: root.editIconClicked()

        StyledToolTip {
            text: root.editIconTooltip
        }
    }

    // Measured width of the edit controls (↑/↓/eye + ⋮⋮) and of the ⋮⋮ glyph, so
    // drag areas laid over the row can stop exactly where the buttons begin.
    readonly property real editControlsWidth: editControlsOverlay.visible ? editControlsOverlay.width + editControlsOverlay.anchors.rightMargin : 0
    readonly property real editHandleWidth: editDragGlyph.width + editControlsOverlay.anchors.rightMargin + editControlsOverlay.spacing

    // Edit-mode clickable controls placed ABOVE RippleButton's inner MouseArea (z: 10)
    Row {
        id: editControlsOverlay
        visible: !root.collapsed && root.editing
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        z: 10
        spacing: 2

        RippleButton {
            visible: root.canMoveUp
            implicitWidth: 24
            implicitHeight: 24
            width: 24
            height: 24
            anchors.verticalCenter: parent.verticalCenter
            buttonRadius: 12
            padding: 0
            colBackground: "transparent"
            colBackgroundHover: Qt.alpha(root.fgColor, 0.14)
            onClicked: root.editMove(-1)
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "keyboard_arrow_up"
                iconSize: 16
                color: root.fgColor
                opacity: 0.85
            }
        }

        RippleButton {
            visible: root.canMoveDown
            implicitWidth: 24
            implicitHeight: 24
            width: 24
            height: 24
            anchors.verticalCenter: parent.verticalCenter
            buttonRadius: 12
            padding: 0
            colBackground: "transparent"
            colBackgroundHover: Qt.alpha(root.fgColor, 0.14)
            onClicked: root.editMove(1)
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "keyboard_arrow_down"
                iconSize: 16
                color: root.fgColor
                opacity: 0.85
            }
        }

        RippleButton {
            implicitWidth: 28
            implicitHeight: 28
            width: 28
            height: 28
            anchors.verticalCenter: parent.verticalCenter
            buttonRadius: 14
            padding: 0
            colBackground: "transparent"
            colBackgroundHover: Qt.alpha(root.fgColor, 0.14)
            onClicked: root.isPinRow ? root.editUnpin() : root.editToggleHide()
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: root.isPinRow ? "keep_off" : (root.hiddenRow ? "visibility_off" : "visibility")
                iconSize: 17
                color: root.fgColor
                opacity: 0.9
            }
        }

        MaterialSymbol {
            id: editDragGlyph
            anchors.verticalCenter: parent.verticalCenter
            text: "drag_indicator"
            iconSize: 18
            color: root.fgColor
            opacity: 0.55
        }
    }

    StyledToolTip {
        text: root.label
        extraVisibleCondition: root.collapsed
    }
}
