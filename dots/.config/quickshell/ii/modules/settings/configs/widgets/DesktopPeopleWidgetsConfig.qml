pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets.people
import qs.modules.settings.configs.widgets

/*
 * One page for the People & dates widgets. Birthdays, photos and favorites
 * come from the phone's contacts, holidays from Calendar; the editor below
 * edits the same dates as the Calendar app (services/SpecialDates).
 */
ContentPage {
    id: root
    forceWidth: false

    signal goBack

    readonly property var widgets: Config.options.background.widgets
    readonly property var events: SpecialDates.dates.filter(entry => entry.kind !== "birthday")

    function editEvent(entry, changes) {
        return SpecialDates.save(Object.assign({}, entry, changes)) !== "";
    }

    WidgetPageHeader {
        title: Translation.tr("People & Dates Options")
        onBack: root.goBack()
    }

    // [ Favorites ][ Birthdays      ][ Next    ]
    // [           ][ Countdowns     ][ Holiday ]
    WidgetPreviewStage {
        columns: 4
        rows: 2

        WidgetPreviewSlot {
            rowSpan: 2
            FavoritePeopleWidget {
                anchors.centerIn: parent
                isPreview: true
                scale: parent.height / Math.max(1, implicitHeight)
            }
        }
        WidgetPreviewSlot {
            column: 1
            columnSpan: 2
            BirthdayTimelineWidget {
                anchors.centerIn: parent
                isPreview: true
                scale: parent.width / Math.max(1, implicitWidth)
            }
        }
        WidgetPreviewSlot {
            column: 3
            NextBirthdayWidget {
                anchors.centerIn: parent
                isPreview: true
                scale: parent.width / Math.max(1, implicitWidth)
            }
        }
        WidgetPreviewSlot {
            column: 1
            row: 1
            columnSpan: 2
            CountdownsWidget {
                anchors.centerIn: parent
                isPreview: true
                scale: parent.width / Math.max(1, implicitWidth)
            }
        }
        WidgetPreviewSlot {
            column: 3
            row: 1
            HolidayWidget {
                anchors.centerIn: parent
                isPreview: true
                scale: parent.width / Math.max(1, implicitWidth)
            }
        }
    }

    ContentSection {
        title: Translation.tr("Countdowns")
        icon: "event_upcoming"

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Dates as YYYY-MM-DD. The Calendar app shows them too; there you can also set birthdays, link contacts and choose reminders.")
            color: Appearance.colors.colOnSurfaceVariant
            font.pixelSize: Appearance.font.pixelSize.small
            wrapMode: Text.Wrap
        }

        Repeater {
            model: root.events

            delegate: RowLayout {
                id: eventRow
                required property var modelData
                Layout.fillWidth: true
                spacing: 8

                MaterialTextField {
                    Layout.fillWidth: true
                    placeholderText: Translation.tr("Title")
                    text: eventRow.modelData.title ?? ""
                    onEditingFinished: if (text.trim() !== eventRow.modelData.title && !root.editEvent(eventRow.modelData, { title: text.trim() })) text = eventRow.modelData.title
                }
                MaterialTextField {
                    Layout.preferredWidth: 140
                    placeholderText: "2026-12-25"
                    text: eventRow.modelData.date ?? ""
                    onEditingFinished: if (text.trim() !== eventRow.modelData.date && !root.editEvent(eventRow.modelData, { date: text.trim() })) text = eventRow.modelData.date
                }
                RippleButtonWithIcon {
                    materialIcon: eventRow.modelData.yearly ? "event_repeat" : "event"
                    mainText: eventRow.modelData.yearly ? Translation.tr("Yearly") : Translation.tr("Once")
                    enabled: eventRow.modelData.kind !== "anniversary"
                    onClicked: root.editEvent(eventRow.modelData, { yearly: !eventRow.modelData.yearly })
                }
                RippleButtonWithIcon {
                    materialIcon: "delete"
                    mainText: ""
                    onClicked: SpecialDates.remove(eventRow.modelData.id)
                }
            }
        }

        RippleButtonWithIcon {
            materialIcon: "cake"
            mainText: Translation.tr("Open People & dates in Calendar")
            onClicked: Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "calendar", "openDates", ""])
        }

        RippleButtonWithIcon {
            materialIcon: "add"
            mainText: Translation.tr("Add a date")
            onClicked: {
                const d = new Date();
                d.setDate(d.getDate() + 30);
                SpecialDates.save({ kind: "countdown", title: Translation.tr("New date"), date: Qt.formatDate(d, "yyyy-MM-dd"), yearly: false, remind: [0] });
            }
        }
    }

    ContentSection {
        title: Translation.tr("Where the data comes from")
        icon: "contacts"

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Birthdays, photos and favorites come from your phone's contacts through KDE Connect; star people in the phone sidebar. Calling and messaging open on the phone and need ADB. Holidays follow Settings → Calendar.")
            color: Appearance.colors.colOnSurfaceVariant
            font.pixelSize: Appearance.font.pixelSize.small
            wrapMode: Text.Wrap
        }
    }

    component SizeSection: ContentSection {
        id: section
        property string widgetId
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            WidgetPlacementNote { widgetId: section.widgetId }
            WidgetSizeSlider { options: root.widgets[section.widgetId] }
        }
    }

    SizeSection { title: Translation.tr("Next Birthday (1x1)"); icon: "cake"; widgetId: "people_birthday" }
    SizeSection { title: Translation.tr("Birthdays (2x1)"); icon: "timeline"; widgetId: "people_birthdays" }
    SizeSection { title: Translation.tr("Next Holiday (1x1)"); icon: "celebration"; widgetId: "people_holiday" }
    SizeSection { title: Translation.tr("Countdowns (2x1)"); icon: "event_upcoming"; widgetId: "people_countdowns" }
    SizeSection { title: Translation.tr("Favorite People (1x2)"); icon: "group"; widgetId: "people_favorites" }

    ContentSection {
        title: Translation.tr("Shared")
        icon: "tune"

        DesktopWidgetVisualOptions {
            Layout.fillWidth: true
        }
    }
}
