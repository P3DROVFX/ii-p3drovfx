import QtQuick
import qs.services

/**
 * Pick the app a new window rule is about.
 *
 * Open windows come first, because the class an app actually maps with is frequently not the one
 * its desktop file advertises - picking the running window is the only way to be certain, and it
 * is also the only way to write a rule for something with no desktop file at all. The installed
 * list is underneath for the app that is not running right now.
 *
 * Choosing either writes an anchored pattern, `^(class)$`, which is what stops a rule meant for
 * "code" from also catching "codium".
 */
HyprPickPage {
    id: page

    title: Translation.tr("Which app?")
    subtitle: Translation.tr("Picking a window that is open uses the class it really has.")
    placeholderText: Translation.tr("Search apps and open windows")

    function row(cls: string, name: string, detail: string, icon: string): var {
        return {
            "cls": cls,
            "title": name,
            "detail": detail,
            "appIcon": icon || "application-x-executable",
            "trailing": HyprlandRules.find("windowrule", HyprlandRules.appId(cls)) !== null
                ? Translation.tr("Already has rules") : ""
        };
    }

    /// One row per class, not per window: three terminals are one rule.
    readonly property var openWindows: {
        const seen = {};
        const out = [];
        for (const window of Array.from(HyprlandData.windowList ?? [])) {
            const cls = String(window.class ?? "");
            if (cls === "" || seen[cls]) continue;
            if (!page.matches(cls) && !page.matches(window.title)) continue;
            seen[cls] = true;
            out.push(page.row(cls, HyprlandRules.appLabel(cls), String(window.title ?? ""),
                AppSearch.guessIcon(cls)));
        }
        return out;
    }

    readonly property var installed: {
        const seen = {};
        for (const row of page.openWindows) seen[row.cls] = true;
        const out = [];
        for (const entry of Array.from(AppSearch.list ?? [])) {
            const cls = String(entry.startupClass ?? "") !== ""
                ? String(entry.startupClass) : String(entry.id ?? "").replace(/\.desktop$/, "");
            if (cls === "" || seen[cls]) continue;
            if (!page.matches(entry.name) && !page.matches(cls)) continue;
            seen[cls] = true;
            out.push(page.row(cls, String(entry.name ?? cls), cls, String(entry.icon ?? "")));
        }
        return out.sort((left, right) => left.title.localeCompare(right.title));
    }

    rows: {
        let out = [];
        if (page.openWindows.length > 0)
            out = out.concat([{ "header": Translation.tr("Open now") }], page.openWindows);
        if (page.installed.length > 0)
            out = out.concat([{ "header": Translation.tr("Installed") }], page.installed);
        return out;
    }

    onPicked: row => {
        // Opened by the home workspace editor (Settings -> Workspaces): the app joins its draft.
        if (WorkspaceHomes.pickingApp) {
            WorkspaceHomes.addDraftApp(row.cls);
            page.goBack();
            return;
        }
        const id = HyprlandRules.appId(row.cls);
        if (HyprlandRules.find("windowrule", id) === null)
            HyprlandRules.save("windowrule", id, { "match": { "class": HyprlandRules.exactPattern(row.cls) } });
        page.goBack();
    }
}
