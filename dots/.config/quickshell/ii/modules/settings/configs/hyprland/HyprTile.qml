import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/// A switch bound to one Hyprland option, as a tile inside a pane: the tile takes the primary
/// container while it is on. The line under the name is what HyprToggle's would be.
Rectangle {
    id: root

    required property string optionKey
    property bool defaultValue: false
    property string symbol: ""
    property string text: ""
    property string textOn: ""
    property string textOff: ""

    readonly property bool switchOn: {
        const value = HyprlandGui.displayValue(root.optionKey, root.defaultValue);
        return value === true || value === 1;
    }
    readonly property string detail: Config.options.hyprland.advancedSettings
        ? (root.switchOn ? root.textOn : root.textOff) : HyprOrigin.label(root.optionKey)
    readonly property color foreground: root.switchOn
        ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer2

    function flip() {
        HyprlandGui.setKey(root.optionKey, !root.switchOn);
    }

    Layout.fillWidth: true
    implicitHeight: Math.max(60, row.implicitHeight + 20)
    radius: Appearance.rounding.large
    enabled: HyprlandGui.shellOwned(root.optionKey) === ""
    opacity: root.enabled ? 1 : 0.45
    color: root.switchOn
        ? (hover.hovered ? Appearance.colors.colPrimaryContainerHover : Appearance.colors.colPrimaryContainer)
        : (hover.hovered ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2)

    Behavior on color {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
    }

    Component.onCompleted: HyprlandGui.watch([root.optionKey])

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        onTapped: root.flip()
    }

    RowLayout {
        id: row
        anchors {
            left: parent.left
            right: parent.right
            verticalCenter: parent.verticalCenter
            leftMargin: 12
            rightMargin: 14
        }
        spacing: 12

        MaterialShapeWrappedMaterialSymbol {
            text: root.symbol
            iconSize: 20
            padding: 8
            fill: root.switchOn ? 1 : 0
            shape: root.switchOn ? MaterialShape.Shape.Cookie4Sided : MaterialShape.Shape.Circle
            color: root.switchOn ? Appearance.colors.colPrimary : Appearance.colors.colLayer3
            colSymbol: root.switchOn ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer3
            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1

            StyledText {
                Layout.fillWidth: true
                text: root.text
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.DemiBold
                color: root.foreground
            }
            StyledText {
                Layout.fillWidth: true
                visible: root.detail !== ""
                text: root.detail
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.foreground
                opacity: 0.8
            }
        }

        StyledSwitch {
            id: control
            checked: root.switchOn
            activeColor: Appearance.colors.colPrimary
            activeThumbColor: Appearance.colors.colOnPrimary
            Accessible.name: root.text
            onToggled: {
                root.flip();
                control.checked = Qt.binding(() => root.switchOn);
            }
        }
    }
}
