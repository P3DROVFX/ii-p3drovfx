pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

// A self-contained switch so Settings search can also show it outside the grid.
RippleButton {
    id: tile

    required property string buttonIcon
    required property string description
    property string prefix: ""
    property string hint: ""
    readonly property string query: parent?.moduleQuery ?? ""
    readonly property bool matches: !query || SearchRegistry.normalize(prefix) === query
        || (!parent?.prefixOnly && SearchRegistry.normalize(text + " " + description + " " + hint).includes(query))
    readonly property color ink: checked ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1

    visible: matches
    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.minimumWidth: 0
    padding: 0
    implicitHeight: Math.max(132, body.item?.implicitHeight ?? 0)
    checkable: true
    toggled: checked
    Accessible.role: Accessible.CheckBox
    Accessible.name: text
    Accessible.description: description + " " + hint
    buttonRadius: Appearance.rounding.verylarge
    buttonRadiusPressed: Appearance.rounding.normal
    animationsEnabled: !Config.options.appearance.settingsPerformanceMode
    colBackground: visualFocus ? Appearance.colors.colLayer1Active : Appearance.colors.colLayer1
    colBackgroundToggled: visualFocus ? Appearance.colors.colPrimaryContainerActive : Appearance.colors.colPrimaryContainer
    colBackgroundToggledHover: Appearance.colors.colPrimaryContainerHover
    colBackgroundToggledActive: Appearance.colors.colPrimaryContainerActive
    colRippleToggled: Appearance.colors.colPrimaryContainerActive

    // Keep all bindings and counts live, but build only the visible category's icons.
    contentItem: Loader {
        id: body
        active: tile.visible
        sourceComponent: ColumnLayout {
            spacing: 4

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 16
                Layout.rightMargin: 16
                Layout.topMargin: 14
                Layout.bottomMargin: 4
                spacing: 8

                MaterialShapeWrappedMaterialSymbol {
                    text: tile.buttonIcon
                    iconSize: 20
                    padding: 8
                    shape: tile.checked ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Circle
                    color: tile.checked ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
                    colSymbol: tile.checked ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                    fill: tile.checked ? 1 : 0
                }

                Rectangle {
                    visible: tile.prefix.length > 0
                    implicitWidth: Math.max(26, shortcut.implicitWidth + 16)
                    Layout.maximumWidth: 78
                    implicitHeight: 26
                    radius: Appearance.rounding.full
                    color: tile.checked ? Appearance.colors.colPrimaryContainerActive : Appearance.colors.colLayer2
                    StyledText {
                        id: shortcut
                        anchors.centerIn: parent
                        width: parent.width - 8
                        text: tile.prefix
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        font.family: Appearance.font.family.monospace
                        font.weight: Font.Bold
                        color: tile.checked ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer2
                    }
                }

                Item { Layout.fillWidth: true }
                StyledSwitch {
                    checked: tile.checked
                    enabled: false
                    Accessible.ignored: true
                    isPressed: tile.down
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: 16
                Layout.rightMargin: 16
                text: tile.text
                font.family: Appearance.font.family.title
                font.variableAxes: Appearance.font.variableAxes.titleRounded
                font.pixelSize: Appearance.font.pixelSize.larger
                color: tile.ink
                wrapMode: Text.Wrap
            }

            StyledText {
                Layout.fillWidth: true
                Layout.fillHeight: true
                verticalAlignment: Text.AlignTop
                Layout.leftMargin: 16
                Layout.rightMargin: 16
                Layout.bottomMargin: 14
                text: tile.description
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: tile.ink
                opacity: 0.84
                wrapMode: Text.Wrap
            }
        }
    }

    StyledToolTip {
        extraVisibleCondition: tile.hint.length > 0
        delay: 450
        maxTextWidth: 320
        text: tile.hint
    }
}
