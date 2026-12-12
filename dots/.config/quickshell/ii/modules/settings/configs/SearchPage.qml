import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: searchPageRoot

    property string queryString: SearchRegistry.query
    property var results: []
    property bool initialized: false
    // Sections are live QML compiled from source, so a broad query ("show":
    // 69 sections, 156 controls) blocked the window for ~1 s when built in one
    // pass. They are built best-first in slices of at most `buildBudgetMs`,
    // letting frames render between slices.
    readonly property int buildBudgetMs: 6
    property int nextSlot: 0
    // Keep a screenful ahead of the scroll position. Broad queries may
    // contain hundreds of live controls the user never scrolls to.
    readonly property bool needsMore: flickable.contentHeight <= flickable.contentY + 2 * flickable.height
    onNeedsMoreChanged: {
        if (initialized && needsMore && nextSlot < results.length)
            buildSliceTimer.start();
    }
    // Only materialized results own a layout. Reuse controls by key while
    // typing, but keep them out of contentHeight until their rank is reached.
    property var slotsByKey: ({})

    onQueryStringChanged: if (initialized) buildResults()

    ColumnLayout {
        id: dynamicContainer
        Layout.fillWidth: true
        spacing: 12
    }

    // Slots wait here while the container is put back in rank order.
    Item {
        id: slotParking
        visible: false
    }

    Component {
        id: slotComponent
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
        }
    }

    // A page the query names, as one row that opens it.
    Component {
        id: pageLinkComponent

        ContentSection {
            id: pageLink
            searchResult: true
            Layout.fillWidth: true

            ConfigSubpageRow {
                title: Translation.tr("Open %1").arg(pageLink.title)
                onOpenSubPage: pageLink.navigateToPage("")
            }
        }
    }

    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: searchPageRoot.queryString !== "" && searchPageRoot.results.length === 0

        PagePlaceholder {
            anchors.fill: parent
            icon: "search_off"
            shape: MaterialShape.Shape.Circle
            title: Translation.tr("No results")
            description: Translation.tr("No settings match your search.")
        }
    }

    Timer {
        id: buildSliceTimer
        interval: 1
        onTriggered: searchPageRoot.buildSlice()
    }

    function resultKey(r) {
        if (r.page)
            return "page|" + r.pageId;
        const base = r.pageId + "|" + (r.subPage || "") + "|" + r.title + "|" + (r.sourceKey || "") + "|";
        if (r.landmarks)
            return base + "L|" + (r.components || []).join(",") + "|" + r.landmarks.map(l => l.text).join(",");
        return base + "S|" + r.items.map(i => i.sourceStart).join(",") + "|"
            + r.subsections.map(s => s.title + ":" + s.items.map(i => i.sourceStart).join(",")).join(";");
    }

    function buildResults() {
        buildSliceTimer.stop();
        const next = [];
        const reusable = {};
        for (const result of SearchRegistry.getDynamicSearchResults(queryString)) {
            const key = resultKey(result);
            if (key in reusable)
                continue;
            const slot = slotsByKey[key] ?? null;
            if (slot)
                slot.parent = slotParking;
            reusable[key] = slot;
            next.push({key, result});
        }
        for (const key in slotsByKey) {
            const slot = slotsByKey[key];
            if (slot && !reusable[key])
                slot.destroy();
        }

        slotsByKey = reusable;
        results = next;
        nextSlot = 0;
        flickable.contentY = flickable.originY;
        // Let deferred destroy() calls finish before compiling new results.
        if (next.length)
            buildSliceTimer.restart();
    }

    function buildSlice() {
        if (!needsMore)
            return;
        const deadline = Date.now() + buildBudgetMs;
        while (nextSlot < results.length) {
            const i = nextSlot++;
            const entry = results[i];
            let slot = slotsByKey[entry.key];
            if (!slot) {
                slot = slotComponent.createObject(slotParking);
                slotsByKey[entry.key] = slot;
                buildSection(entry.result, i, slot);
            }
            slot.parent = dynamicContainer;
            if (Date.now() >= deadline)
                break;
        }
        if (nextSlot < results.length)
            buildSliceTimer.restart();
    }

    // Headings of redesigned pages (hero cards, panes, chips) are not
    // cloneable: each is a row that opens its page and flashes it there.
    Component {
        id: landmarkGroupComponent

        ContentSection {
            id: landmarkGroup
            property var landmarks: []
            searchResult: true
            Layout.fillWidth: true

            Repeater {
                model: landmarkGroup.landmarks
                delegate: ConfigSubpageRow {
                    required property var modelData
                    title: modelData.text
                    onOpenSubPage: landmarkGroup.navigateToLandmark(modelData.text)
                }
            }
        }
    }

    // A landmark group with components: the components are cloned from the
    // page source, with its imports and from its directory, like the controls
    // below. A page-root id the block names (`page.activeSubPage = …`) gets a
    // stand-in that opens that sub-page instead.
    function buildComponentGroup(section, i, slot) {
        const blocks = section.components.map(id => SearchRegistry.landmarkBlocks[id]).filter(b => !!b);
        let imports = [];
        for (let b of blocks)
            for (let line of b.imports.split("\n"))
                if (line && imports.indexOf(line) === -1)
                    imports.push(line);
        let qmlStr = imports.join("\n") + "\n";
        qmlStr += "import QtQuick; import QtQuick.Layouts; import qs.modules.common.widgets; import qs.services; import qs.modules.common; \n";
        qmlStr += "ContentSection { id: __searchSection; searchResult: true; Layout.fillWidth: true; title: " + JSON.stringify(section.title)
            + "; icon: " + JSON.stringify(section.icon) + "; pageId: " + JSON.stringify(section.pageId)
            + "; subPage: " + JSON.stringify(section.subPage || "") + "\n";
        let rootIds = [];
        for (let b of blocks) {
            if (b.rootId && rootIds.indexOf(b.rootId) === -1) {
                rootIds.push(b.rootId);
                qmlStr += "QtObject { id: " + b.rootId + "; property var activeSubPage; onActiveSubPageChanged: if (activeSubPage) "
                    + "__searchSection.navigateToPage(String(activeSubPage).replace(/^.*\\/modules\\/settings\\/configs\\//, \"\")) }\n";
            }
        }
        for (let b of blocks)
            qmlStr += b.source + "\n";
        for (let l of section.landmarks)
            qmlStr += "ConfigSubpageRow { title: " + JSON.stringify(l.text)
                + "; onOpenSubPage: __searchSection.navigateToLandmark(" + JSON.stringify(l.text) + ") }\n";
        qmlStr += "}";

        try {
            Qt.createQmlObject(qmlStr, slot, "file://" + blocks[0].dir + "landmarkSection_" + i);
        } catch (e) {
            console.warn("[SearchPage] Failed to build landmark component:", section.title, e, "\nQML String:", qmlStr);
            // The links still lead there.
            landmarkGroupComponent.createObject(slot, {
                title: section.title,
                icon: section.icon,
                pageId: section.pageId,
                subPage: section.subPage,
                landmarks: section.landmarks.concat(section.coveredLandmarks ?? [])
            });
        }
    }

    function buildSection(section, i, slot) {
        if (section.page) {
            pageLinkComponent.createObject(slot, {
                title: section.title,
                icon: section.icon,
                pageId: section.pageId
            });
            return;
        }
        if (section.components && section.components.length > 0
                && section.components.some(id => !!SearchRegistry.landmarkBlocks[id])) {
            buildComponentGroup(section, i, slot);
            return;
        }
        if (section.landmarks) {
            landmarkGroupComponent.createObject(slot, {
                title: section.title,
                icon: section.icon,
                pageId: section.pageId,
                subPage: section.subPage,
                landmarks: section.landmarks
            });
            return;
        }
        let qmlStr = section.fileImports + "\n";
        qmlStr += "import QtQuick; import QtQuick.Layouts; import qs.modules.common.widgets; import qs.services; import qs.modules.common; \n";
        qmlStr += "ContentSection { searchResult: true; title: \"" + section.title.replace(/"/g, '\\"') + "\"; icon: \"" + section.icon + "\"; pageId: \"" + (section.pageId ? section.pageId.replace(/"/g, '\\"') : "") + "\"; subPage: \"" + (section.subPage ? section.subPage.replace(/"/g, '\\"') : "") + "\"; Layout.fillWidth: true; \n";

        for (let j = 0; j < section.items.length; j++) {
            qmlStr += SearchRegistry.getBlockSource(section.items[j]) + "\n";
        }

        for (let k = 0; k < section.subsections.length; k++) {
            let sub = section.subsections[k];
            qmlStr += "ContentSubsection { title: \"" + sub.title.replace(/"/g, '\\"') + "\"; icon: \"" + sub.icon + "\"; Layout.fillWidth: true; \n";
            for (let j = 0; j < sub.items.length; j++) {
                qmlStr += SearchRegistry.getBlockSource(sub.items[j]) + "\n";
            }
            qmlStr += "}\n";
        }

        qmlStr += "}";

        // The clone carries its source file's imports, so relative ones
        // ("../../../ii/recordingToolbar", `import "."`) must resolve from that
        // file's directory, not this page's: a sub-page in widgets/ otherwise
        // failed to compile and its matches were counted but never shown.
        const sourceDir = section.sourceKey.substring(0, section.sourceKey.lastIndexOf("/") + 1);
        const cloneUrl = "file://" + sourceDir + "dynamicSection_" + i;

        try {
            Qt.createQmlObject(qmlStr, slot, cloneUrl);
        } catch (e) {
            console.log("[SearchPage] Failed to build section:", section.title, e, "\nQML String:", qmlStr);
        }
    }
    
    Component.onCompleted: {
        initialized = true;
        buildResults();
    }
}
