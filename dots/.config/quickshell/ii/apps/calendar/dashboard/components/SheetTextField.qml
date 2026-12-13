import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/** An editable "CAPTION / value" field on hst (radius 12, padding 10 14). */
Rectangle {
    id: root

    property string caption: ""
    property alias text: input.text
    property string placeholder: ""
    property alias input: input
    signal edited(string text)
    signal submitted()

    implicitHeight: column.implicitHeight + 20
    radius: DashboardStyle.radiusField
    color: input.activeFocus ? DashboardStyle.hstHover : DashboardStyle.hst

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.IBeamCursor
        onClicked: input.forceActiveFocus()
    }

    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        anchors.topMargin: 10
        anchors.bottomMargin: 10
        spacing: 2

        DText {
            Layout.fillWidth: true
            text: root.caption.toUpperCase()
            size: DashboardStyle.captionSize
            lineHeightPx: 16
            weight: DashboardStyle.weightBold
            tracking: 0.2
            color: DashboardStyle.sub
        }

        TextInput {
            id: input
            Layout.fillWidth: true
            color: DashboardStyle.tx
            font.family: Appearance.font.family.main
            font.pixelSize: DashboardStyle.bodySize
            font.variableAxes: ({ "wght": DashboardStyle.weightBold, "wdth": 100 })
            selectionColor: DashboardStyle.tint(DashboardStyle.p, 30)
            clip: true
            Accessible.role: Accessible.EditableText
            Accessible.name: root.caption
            onTextEdited: root.edited(text)
            Keys.onReturnPressed: root.submitted()

            DText {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: input.text.length === 0
                text: root.placeholder
                size: DashboardStyle.bodySize
                weight: DashboardStyle.weightMedium
                color: DashboardStyle.sub
            }
        }
    }
}
