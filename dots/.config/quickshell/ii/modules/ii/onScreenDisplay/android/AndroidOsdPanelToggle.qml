import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/** A toggle of the panel: the button carries the state, the name stays whole underneath. */
ColumnLayout {
    id: root

    required property string icon
    required property string label
    property bool toggled: false

    signal clicked()

    spacing: 6
    Layout.fillWidth: true
    Layout.preferredWidth: 1
    Layout.alignment: Qt.AlignTop

    RippleButton {
        id: button
        Layout.fillWidth: true
        implicitHeight: 48
        toggled: root.toggled
        buttonRadius: toggled ? Appearance.rounding.normal : AndroidOsdStyle.pill(height)
        colBackground: AndroidOsdStyle.track
        colBackgroundHover: AndroidOsdStyle.hover
        colBackgroundActive: AndroidOsdStyle.press
        colRipple: AndroidOsdStyle.press
        colBackgroundToggled: Appearance.colors.colPrimary
        colBackgroundToggledHover: Appearance.colors.colPrimaryHover
        colBackgroundToggledActive: Appearance.colors.colPrimaryActive
        onClicked: root.clicked()

        contentItem: Item {
            MaterialSymbol {
                anchors.centerIn: parent
                text: root.icon
                iconSize: 22
                fill: root.toggled ? 1 : 0
                color: root.toggled ? Appearance.colors.colOnPrimary : AndroidOsdStyle.trackContent
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        text: root.label
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colOnSurfaceVariant
    }
}
