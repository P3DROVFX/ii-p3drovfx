pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * Expandable sidebar section with rotating chevron and spatial height reveal.
 * Flattens cleanly to an icon stack when `collapsed: true`.
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
ColumnLayout {
    id: root

    property string title: ""
    property bool collapsed: false
    property bool expanded: true
    default property alias content: bodyCol.data

    spacing: 0

    // Section header (hidden in collapsed icon-rail mode; text/icon color change only on hover, no background)
    Item {
        id: headerBtn
        visible: !root.collapsed && root.title.length > 0
        Layout.fillWidth: true
        Layout.topMargin: 10
        implicitHeight: 28

        HoverHandler {
            id: headerHover
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expanded = !root.expanded
        }

        readonly property color fgColor: headerHover.hovered
            ? Appearance.colors.colOnSurface
            : Appearance.colors.colSubtext

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 10

            StyledText {
                Layout.fillWidth: true
                text: root.title
                elide: Text.ElideRight
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: headerBtn.fgColor

                Behavior on color {
                    enabled: !Appearance.reducedMotion
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }
            }

            MaterialSymbol {
                text: "expand_more"
                iconSize: 18
                color: headerBtn.fgColor
                rotation: root.expanded ? 0 : -90

                Behavior on color {
                    enabled: !Appearance.reducedMotion
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }
                Behavior on rotation {
                    enabled: !Appearance.reducedMotion
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }
        }
    }

    // Animated collapsible body
    Item {
        id: bodyWrap
        property real reveal: (root.collapsed || root.expanded) ? 1.0 : 0.0

        Behavior on reveal {
            enabled: !Appearance.reducedMotion
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }

        readonly property real clampedReveal: Math.max(0, Math.min(1, reveal))

        Layout.fillWidth: true
        Layout.topMargin: root.collapsed ? 10 : (clampedReveal > 0.01 ? 2 : 0)
        Layout.preferredHeight: Math.round(bodyCol.implicitHeight * clampedReveal)
        implicitHeight: Layout.preferredHeight
        visible: Layout.preferredHeight > 0
        opacity: clampedReveal
        clip: true

        ColumnLayout {
            id: bodyCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 3
        }
    }
}
