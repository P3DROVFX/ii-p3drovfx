import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/// The search box at the top of the hub's lists, and any other one-line pill to type in.
Rectangle {
    id: root

    property string symbol: "search"
    property string placeholderText: ""
    property alias text: field.text
    readonly property bool editing: field.activeFocus

    signal accepted

    Layout.fillWidth: true
    implicitHeight: 56
    radius: height / 2
    color: field.activeFocus || hover.hovered ? Appearance.colors.colLayer1Hover : Appearance.colors.colLayer1

    Behavior on color {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
    }

    HoverHandler {
        id: hover
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 20
        anchors.rightMargin: 10
        spacing: 12

        MaterialSymbol {
            text: root.symbol
            iconSize: 22
            color: Appearance.colors.colOnSurfaceVariant
        }

        TextField {
            id: field
            Layout.fillWidth: true
            Layout.fillHeight: true
            background: null
            padding: 0
            verticalAlignment: TextInput.AlignVCenter
            placeholderText: root.placeholderText
            placeholderTextColor: Appearance.colors.colSubtext
            color: Appearance.colors.colOnLayer1
            selectionColor: Appearance.colors.colSecondaryContainer
            selectedTextColor: Appearance.colors.colOnSecondaryContainer
            renderType: Text.NativeRendering
            font {
                family: Appearance.font.family.main
                variableAxes: Appearance.font.variableAxes.main
                pixelSize: Appearance.font.pixelSize.normal
            }
            onAccepted: root.accepted()
            Keys.onEscapePressed: event => {
                event.accepted = field.text !== "";
                field.clear();
            }
        }

        RippleButton {
            visible: field.text !== ""
            implicitWidth: 36
            implicitHeight: 36
            buttonRadius: Appearance.rounding.full
            Accessible.name: Translation.tr("Clear")
            onClicked: field.clear()

            contentItem: MaterialSymbol {
                horizontalAlignment: Text.AlignHCenter
                text: "close"
                iconSize: 20
                color: Appearance.colors.colOnSurfaceVariant
            }
        }
    }
}
