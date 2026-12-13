pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.links
import "../../../services/reminders/RemindersLogic.js" as Reminders

/**
 * Space › Emails and reminders: the emails linked to the space, then its
 * reminders. Emails come from links only: the app keeps no mail cache, so
 * the space's email rule is not matched here (see the README).
 */
DashboardCard {
    id: card

    required property var space
    required property var host
    property int limit: 4
    readonly property var dash: card.host.dash
    readonly property var emails: card.dash.spaceEmails(card.space)
    readonly property var reminders: card.dash.spaceReminders(card.space)
    readonly property int emailRows: Math.min(card.emails.length, Math.max(card.limit - card.reminders.length, Math.min(2, card.emails.length)))
    readonly property int reminderRows: Math.min(card.reminders.length, card.limit - card.emailRows)
    readonly property int rows: card.emailRows + card.reminderRows

    function reminderText(reminder): string {
        const due = Reminders.dueAt(reminder, "09:00");
        const parts = [];
        if (due)
            parts.push(DashboardFormat.capitalize(DashboardFormat.relativeDayTime(due, card.dash.now)));
        const task = StudyService.linksOfType({ type: "reminder", id: String(reminder.id) }, "task")[0];
        if (task)
            parts.push(Translation.tr("linked task"));
        return parts.join(" · ");
    }

    shape: DashboardStyle.shapeInbox
    icon: "mail"
    title: Translation.tr("Emails and reminders")
    subtitle: card.rows === 0 ? Translation.tr("Nothing linked")
        : [card.emails.length > 0 ? DashboardFormat.plural(card.emails.length, "%1 email", "%1 emails") : "",
           card.reminders.length > 0 ? DashboardFormat.plural(card.reminders.length, "%1 reminder", "%1 reminders") : ""].filter(part => part).join(" · ")
    showOpen: false

    ColumnLayout {
        width: parent.width
        spacing: 4

        Repeater {
            model: card.emails.slice(0, card.emailRows)

            SpaceListRow {
                id: mailRow
                required property var modelData
                required property int index
                readonly property string label: StudyService.linkLabel(mailRow.modelData)
                readonly property int dash_: mailRow.label.indexOf(" — ")
                position: mailRow.index
                count: card.rows
                symbol: "mail"
                shape: mailRow.index === 0 ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.Circle
                shapeColor: mailRow.index === 0 ? DashboardStyle.sc : DashboardStyle.hst
                iconColor: mailRow.index === 0 ? DashboardStyle.onsc : DashboardStyle.sub
                // Labels are "Sender — Subject" when the email app gave both.
                title: mailRow.dash_ > 0 ? mailRow.label.slice(0, mailRow.dash_) : (mailRow.label || Translation.tr("Email"))
                subtitle: mailRow.dash_ > 0 ? mailRow.label.slice(mailRow.dash_ + 3) : Translation.tr("Email")
                onClicked: LinkOpener.open(mailRow.modelData)
            }
        }

        Repeater {
            model: card.reminders.slice(0, card.reminderRows)

            SpaceListRow {
                id: reminderRow
                required property var modelData
                required property int index
                position: card.emailRows + reminderRow.index
                count: card.rows
                symbol: "alarm"
                shape: reminderRow.index === 0 ? MaterialShape.Shape.Flower : MaterialShape.Shape.Circle
                shapeColor: reminderRow.index === 0 ? DashboardStyle.tc : DashboardStyle.hst
                iconColor: reminderRow.index === 0 ? DashboardStyle.ontc : DashboardStyle.sub
                title: reminderRow.modelData.title || Translation.tr("Reminder")
                subtitle: card.reminderText(reminderRow.modelData)
                onClicked: LinkOpener.open({ type: "reminder", id: String(reminderRow.modelData.id) })
            }
        }

        CardEmpty {
            Layout.fillWidth: true
            visible: card.rows === 0
            shape: DashboardStyle.shapeInbox
            symbol: "mail"
            title: Translation.tr("No emails or reminders")
            body: Translation.tr("Link a professor's email or a reminder to keep them here.")
            actionLabel: Translation.tr("Link item")
            actionSymbol: "add_link"
            onActionTriggered: card.host.openLinkPicker({ source: { type: "space", id: card.space.id }, sourceTitle: card.space.name, typeFilter: "email" })
        }
    }
}
