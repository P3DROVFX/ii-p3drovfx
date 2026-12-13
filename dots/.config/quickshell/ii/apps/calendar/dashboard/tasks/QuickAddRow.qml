import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/** "Add a task for today": Enter creates, Shift+Enter creates and opens the sheet. */
Rectangle {
    id: root

    property string placeholder: Translation.tr("Add a task for today")
    signal submitted(string text, bool open)

    implicitHeight: 48
    radius: DashboardStyle.radiusGroupOuter
    color: input.activeFocus ? DashboardStyle.l2 : "transparent"

    DashedBorder {
        anchors.fill: parent
        visible: !input.activeFocus
        radius: root.radius
        borderWidth: 1.5
        color: DashboardStyle.ol
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        spacing: 12

        MaterialSymbol {
            text: "add"
            iconSize: 22
            color: DashboardStyle.sub
        }

        TextInput {

            HoverHandler {

                cursorShape: Qt.IBeamCursor

            }
            id: input
            Layout.fillWidth: true
            color: DashboardStyle.tx
            font.family: Appearance.font.family.main
            font.pixelSize: DashboardStyle.bodySize
            font.variableAxes: ({ "wght": DashboardStyle.weightSemi, "wdth": 100 })
            selectionColor: DashboardStyle.tint(DashboardStyle.p, 30)
            clip: true
            Accessible.role: Accessible.EditableText
            Accessible.name: root.placeholder
            function submit(event) {
                const text = input.text.trim();
                if (text.length > 0) {
                    root.submitted(text, (event.modifiers & Qt.ShiftModifier) !== 0);
                    input.text = "";
                }
                event.accepted = true;
            }
            Keys.onReturnPressed: event => input.submit(event)
            Keys.onEnterPressed: event => input.submit(event)
            Keys.onEscapePressed: event => {
                input.text = "";
                input.focus = false;
                event.accepted = true;
            }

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

        DText {
            visible: input.activeFocus
            text: Translation.tr("Shift+Enter opens it")
            size: DashboardStyle.smallSize
            color: DashboardStyle.sub
            elide: Text.ElideNone
        }
    }
}
