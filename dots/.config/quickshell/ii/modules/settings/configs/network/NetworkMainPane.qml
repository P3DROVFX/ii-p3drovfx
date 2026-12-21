import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * The hero of a Network tab: what the tab is about, its live state in the subtitle, and
 * the switch that governs it. The icon's shape is the state — a scalloped primary shape
 * while on, a plain circle while off. Everything else the tab knows about the radio
 * (notices, addressing, the connected network) goes in the default content.
 */
Rectangle {
    id: root

    property string symbol: ""
    property string offSymbol: root.symbol
    property string title: ""
    property string subtitle: ""
    property bool checked: false
    property bool switchVisible: true
    property bool switchEnabled: true
    property bool busy: false
    default property alias content: body.data

    signal toggled(bool value)

    implicitHeight: column.implicitHeight + 40
    radius: Appearance.rounding.verylarge
    color: Appearance.colors.colLayer1

    ColumnLayout {
        id: column
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 20
        }
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            MaterialShapeWrappedMaterialSymbol {
                text: root.checked ? root.symbol : root.offSymbol
                iconSize: 24
                padding: 12
                fill: root.checked ? 1 : 0
                shape: root.checked ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Circle
                color: root.checked ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
                colSymbol: root.checked ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: root.title
                    elide: Text.ElideRight
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                    font.pixelSize: Appearance.font.pixelSize.huge
                    color: Appearance.colors.colOnLayer1
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.subtitle
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }

            MaterialLoadingIndicator {
                visible: root.busy
                loading: root.busy
                implicitSize: 24
            }

            StyledSwitch {
                id: masterSwitch
                visible: root.switchVisible
                enabled: root.switchEnabled
                Layout.alignment: Qt.AlignVCenter
                checked: root.checked
                Accessible.name: root.title
                // The radio owns this state: the click only asks, and the switch
                // follows whatever the service then reports.
                onToggled: {
                    root.toggled(masterSwitch.checked);
                    masterSwitch.checked = Qt.binding(() => root.checked);
                }
            }
        }

        // Never hidden itself: visibleChildren (and a layout's implicit size)
        // only count children that are effectively visible, so a body hidden
        // for a moment with nothing to show could never come back. With no
        // content it is simply 0 high and drops its gap.
        ColumnLayout {
            id: body
            Layout.fillWidth: true
            Layout.topMargin: body.implicitHeight > 0 ? 18 : 0
            spacing: 10
        }
    }
}
