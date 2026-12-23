import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets

/// One thing to choose from a list: an app icon or a symbol, its name, a line under it, and
/// either a word or a tick at the end.
RippleButton {
    id: root

    property string title: ""
    property string detail: ""
    property string symbol: ""
    /// Name of an app icon; takes the symbol's place.
    property string appIcon: ""
    property string trailing: ""
    property bool current: false

    readonly property color ink: root.current ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
    readonly property color softInk: root.current ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext

    implicitHeight: 56
    buttonRadius: Appearance.rounding.verysmall
    colBackground: root.current ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer1
    colBackgroundHover: root.current ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer1Hover
    colRipple: root.current ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer1Active

    contentItem: RowLayout {
        spacing: 14

        IconImage {
            Layout.leftMargin: 8
            visible: root.appIcon !== ""
            implicitSize: 32
            source: root.appIcon === "" ? "" : Quickshell.iconPath(root.appIcon, "application-x-executable")
        }

        MaterialSymbol {
            Layout.leftMargin: 8
            visible: root.appIcon === "" && root.symbol !== ""
            text: root.symbol
            iconSize: Appearance.font.pixelSize.larger
            color: root.softInk
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: root.appIcon === "" && root.symbol === "" ? 8 : 0
            spacing: 0

            StyledText {
                Layout.fillWidth: true
                text: root.title
                // A name in a right-to-left script still starts where the others do.
                horizontalAlignment: Text.AlignLeft
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.small
                color: root.ink
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.detail !== ""
                text: root.detail
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.softInk
            }
        }

        StyledText {
            Layout.rightMargin: 8
            visible: root.trailing !== ""
            text: root.trailing
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: root.softInk
        }

        MaterialSymbol {
            Layout.rightMargin: 8
            visible: root.current
            text: "check"
            iconSize: Appearance.font.pixelSize.larger
            color: root.ink
        }
    }
}
