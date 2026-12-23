import QtQuick
import qs.services

/**
 * Installed-app picker for one XDG default association.
 *
 * Every desktop entry is offered deliberately. XDG associations are user intent, and some
 * desktop files omit a MimeType declaration even though their command handles the file well.
 */
HyprPickPage {
    id: page

    readonly property var category: DefaultApps.category(DefaultApps.editCategory)
    readonly property string categoryId: String(category?.id ?? "")
    readonly property string currentId: DefaultApps.defaultId(categoryId)

    title: category?.label ?? Translation.tr("Default application")
    subtitle: currentId === "" ? Translation.tr("No default application is set")
        : Translation.tr("Now using %1").arg(DefaultApps.appName(categoryId))
    appIcon: DefaultApps.appIcon(categoryId)
    placeholderText: Translation.tr("Search installed applications")
    emptyText: Translation.tr("No installed applications match that search.")

    rows: Array.from(typed === "" ? AppSearch.list : AppSearch.fuzzyQuery(typed)).map(entry => ({
        "entry": entry,
        "title": String(entry.name ?? entry.id ?? ""),
        "detail": String(entry.id ?? ""),
        "appIcon": String(entry.icon ?? "") || "application-x-executable",
        "current": DefaultApps.desktopFileId(entry.id ?? "") === DefaultApps.desktopFileId(page.currentId)
    }))

    onPicked: row => {
        if (DefaultApps.setDefault(categoryId, String(row.entry.id ?? "")))
            goBack();
    }
}
