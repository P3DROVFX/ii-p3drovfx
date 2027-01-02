import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common

Item {
    id: harness
    width: 100
    height: 100

    Component {
        id: entryFactory
        DesktopEntry {}
    }

    property int listChangedCount: 0
    property int preppedChangedCount: 0

    Connections {
        target: AppSearch
        function onListChanged() {
            harness.listChangedCount += 1;
        }
        function onPreppedAppsChanged() {
            harness.preppedChangedCount += 1;
        }
    }

    function makeEntry(id, name, icon, command) {
        return entryFactory.createObject(harness, {
            id: id,
            name: name,
            icon: icon || id,
            command: command || [id]
        });
    }

    function makeCatalog(count, prefix) {
        const out = [];
        for (let i = 0; i < count; i++) {
            const idx = String(i).padStart(3, "0");
            const id = (prefix || "app-") + idx;
            out.push(makeEntry(id, "App " + idx, id, [id]));
        }
        return out;
    }

    TestCase {
        name: "AppSearchDebounce"

        function resetToEmptyBeforeFirstPaint() {
            PanelSchedule.afterFirstPaint = false;
            AppSearch._loadRequested = false;
            DesktopEntries.applications.values = [];
            DesktopEntries.resetSignalCounts();
            harness.listChangedCount = 0;
            harness.preppedChangedCount = 0;
        }

        function test_initial_load_is_immediate_after_first_paint() {
            resetToEmptyBeforeFirstPaint();
            const catalog = harness.makeCatalog(12);
            DesktopEntries.applications.values = catalog;
            DesktopEntries.resetSignalCounts();

            // Held back before first paint.
            compare(AppSearch.list.length, 0, "list stays empty before first paint");

            // First paint populates synchronously without any timer delay.
            PanelSchedule.afterFirstPaint = true;
            compare(AppSearch.list.length, 12, "initial load populates synchronously on afterFirstPaint");
            compare(AppSearch.preppedApps.length, 12, "preppedApps populates synchronously");
            compare(harness.listChangedCount, 1);
            compare(harness.preppedChangedCount, 1);
        }

        function test_early_search_loads_immediately_before_first_paint() {
            resetToEmptyBeforeFirstPaint();
            const catalog = [
                harness.makeEntry("firefox", "Firefox", "firefox", ["firefox"]),
                harness.makeEntry("kitty", "Kitty Terminal", "kitty", ["kitty"])
            ];
            DesktopEntries.applications.values = catalog;

            const hits = AppSearch.fuzzyQuery("firefox");
            compare(hits.length, 1, "early fuzzyQuery loads synchronously and finds Firefox");
            compare(hits[0].id, "firefox");
            compare(AppSearch.list.length, 2);
        }

        function test_initial_scan_n_insertions_rebuilds_once_without_partial_window() {
            resetToEmptyBeforeFirstPaint();
            PanelSchedule.afterFirstPaint = true;
            compare(AppSearch.list.length, 0);
            DesktopEntries.resetSignalCounts();
            harness.listChangedCount = 0;
            harness.preppedChangedCount = 0;

            // Real Quickshell scan order: N incremental valuesChanged emissions during
            // ObjectModel.diffUpdate(), then one applicationsChanged in onScanCompleted().
            const catalog = harness.makeCatalog(12, "scan-app-");
            let partial = [];
            for (let i = 0; i < catalog.length; i++) {
                partial = partial.concat([catalog[i]]);
                DesktopEntries.emitIncrementalChange(partial);
                // Must never expose a partial window (e.g. list.length === 1) mid-scan.
                compare(AppSearch.list.length, 0, "list must not partially populate during valuesChanged step " + i);
                compare(harness.listChangedCount, 0, "no rebuild during per-item valuesChanged");
                compare(harness.preppedChangedCount, 0, "no preppedApps rebuild during per-item valuesChanged");
            }
            compare(DesktopEntries.valuesChangedCount, 12);
            compare(DesktopEntries.applicationsChangedCount, 0);

            DesktopEntries.finishScan();
            compare(DesktopEntries.applicationsChangedCount, 1);
            compare(harness.listChangedCount, 1, "initial N-item scan produces exactly one list rebuild");
            compare(harness.preppedChangedCount, 1, "initial N-item scan produces exactly one preppedApps rebuild");
            compare(AppSearch.list.length, 12, "all N entries are available immediately after applicationsChanged");
            compare(AppSearch.preppedApps.length, 12);
            compare(AppSearch.fuzzyQuery("App 011").length, 1);
        }

        function test_app_removal_updates_immediately_without_nulls_or_ghosts() {
            resetToEmptyBeforeFirstPaint();
            const alpha = harness.makeEntry("alpha", "Alpha", "alpha", ["alpha"]);
            const beta = harness.makeEntry("beta", "Beta", "beta", ["beta"]);
            const gamma = harness.makeEntry("gamma", "Gamma", "gamma", ["gamma"]);
            DesktopEntries.applications.values = [alpha, beta, gamma];
            PanelSchedule.afterFirstPaint = true;
            compare(AppSearch.list.length, 3);

            // Seed icon caches to confirm single invalidation on applicationsChanged.
            AppSearch._iconExistsCache = ({ "beta": true });
            AppSearch._iconCache = ({ "beta": "beta-icon" });
            AppSearch.getPreppedIcons();
            verify(AppSearch._preppedIconsCache !== null);

            DesktopEntries.resetSignalCounts();
            harness.listChangedCount = 0;
            harness.preppedChangedCount = 0;

            // Remove beta, schedule its deletion (deleteLater semantics via destroy()),
            // and complete the scan with applicationsChanged.
            DesktopEntries.emitIncrementalChange([alpha, gamma]);
            beta.destroy();
            compare(harness.listChangedCount, 0, "removal waits for scan completion signal");
            compare(AppSearch._iconCache["beta"], "beta-icon", "icon cache not cleared on valuesChanged alone");

            DesktopEntries.finishScan();
            // Immediately updated on applicationsChanged.
            compare(harness.listChangedCount, 1);
            compare(harness.preppedChangedCount, 1);
            compare(AppSearch.list.length, 2);
            compare(Object.keys(AppSearch._iconCache).length, 0, "_iconCache invalidated once on applicationsChanged");
            compare(Object.keys(AppSearch._iconExistsCache).length, 0, "_iconExistsCache invalidated once on applicationsChanged");
            compare(AppSearch._preppedIconsCache, null, "_preppedIconsCache invalidated once on applicationsChanged");

            // Flush Qt's event loop so destroy() / deleteLater() actually deletes beta.
            wait(0);
            compare(AppSearch.list.length, 2, "list remains clean after deleteLater flush");
            const ids = [];
            for (let i = 0; i < AppSearch.list.length; i++) {
                const app = AppSearch.list[i];
                verify(app !== null && app !== undefined, "no null DesktopEntry left in list");
                ids.push(app.id);
            }
            compare(ids, ["alpha", "gamma"]);
            compare(AppSearch.fuzzyQuery("Beta").length, 0, "removed app yields no ghost search results");
            compare(AppSearch.fuzzyQuery("Alpha").length, 1);
            compare(AppSearch.fuzzyQuery("Gamma").length, 1);
        }

        function test_multi_item_scan_138_to_132_to_138_rebuilds_once_per_scan() {
            resetToEmptyBeforeFirstPaint();

            const base = harness.makeCatalog(138, "org.example.app");
            DesktopEntries.applications.values = base;
            PanelSchedule.afterFirstPaint = true;
            compare(AppSearch.list.length, 138);

            // Seed icon caches to verify they are NOT wiped per valuesChanged and ARE wiped once on applicationsChanged.
            AppSearch._iconExistsCache = ({ "org.example.app137": true });
            AppSearch._iconCache = ({ "org.example.app137": "old-icon" });
            AppSearch.getPreppedIcons();
            verify(AppSearch._preppedIconsCache !== null);

            DesktopEntries.resetSignalCounts();
            harness.listChangedCount = 0;
            harness.preppedChangedCount = 0;

            // Simulate a multi-item scan: 138 -> 137 -> ... -> 132 -> ... -> 138
            // (12 per-item valuesChanged emissions, 6 deleted entries, then 1 applicationsChanged).
            const removedSix = base.slice(132);
            let current = base.slice();
            for (let n = 137; n >= 132; n--) {
                const removed = current[n];
                current = current.slice(0, n);
                DesktopEntries.emitIncrementalChange(current);
                removed.destroy();
            }
            for (let i = 0; i < removedSix.length; i++) {
                const idx = String(132 + i).padStart(3, "0");
                const isLast = i === removedSix.length - 1;
                const replacement = harness.makeEntry(
                    isLast ? "org.example.brandnew" : ("org.example.app" + idx),
                    isLast ? "BrandNewFlatpak" : ("App " + idx + " Updated"),
                    isLast ? "brandnew-icon" : ("org.example.app" + idx),
                    [isLast ? "brandnew" : ("org.example.app" + idx)]
                );
                current = current.concat([replacement]);
                DesktopEntries.emitIncrementalChange(current);
            }

            compare(DesktopEntries.valuesChangedCount, 12);
            compare(harness.listChangedCount, 0, "zero rebuilds across 12 per-item valuesChanged signals");
            compare(harness.preppedChangedCount, 0, "zero preppedApps rebuilds during diffUpdate");
            compare(AppSearch._iconCache["org.example.app137"], "old-icon", "icon cache preserved until applicationsChanged");

            DesktopEntries.finishScan();
            wait(0);

            compare(DesktopEntries.applicationsChangedCount, 1);
            compare(harness.listChangedCount, 1, "completed scan produces exactly 1 list rebuild");
            compare(harness.preppedChangedCount, 1, "completed scan produces exactly 1 preppedApps rebuild");
            compare(AppSearch.list.length, 138);
            compare(Object.keys(AppSearch._iconCache).length, 0);
            compare(Object.keys(AppSearch._iconExistsCache).length, 0);
            compare(AppSearch._preppedIconsCache, null);

            // Confirm no null entries remain after deleteLater().
            for (let i = 0; i < AppSearch.list.length; i++) {
                verify(AppSearch.list[i] !== null && AppSearch.list[i] !== undefined);
                verify(AppSearch.list[i].id.length > 0);
            }

            const newHits = AppSearch.fuzzyQuery("BrandNewFlatpak");
            compare(newHits.length, 1, "newly added app is immediately searchable");
            compare(newHits[0].id, "org.example.brandnew");

            const removedIds = Array.from(AppSearch.list).filter(e => e.id === "org.example.app137");
            compare(removedIds.length, 0, "removed app is absent from final list");
        }

        function test_multi_item_scan_net_count_change_rebuilds_once_per_scan() {
            resetToEmptyBeforeFirstPaint();

            const alpha = harness.makeEntry("alpha", "Alpha", "alpha", ["alpha"]);
            const beta = harness.makeEntry("beta", "Beta", "beta", ["beta"]);
            const gamma = harness.makeEntry("gamma", "Gamma", "gamma", ["gamma"]);
            DesktopEntries.applications.values = [alpha, beta, gamma];
            PanelSchedule.afterFirstPaint = true;
            compare(AppSearch.list.length, 3);

            DesktopEntries.resetSignalCounts();
            harness.listChangedCount = 0;
            harness.preppedChangedCount = 0;

            // Scan 1: remove beta and gamma, add delta, epsilon, zeta (5 valuesChanged + 1 applicationsChanged).
            DesktopEntries.emitIncrementalChange([alpha, gamma]);
            beta.destroy();
            DesktopEntries.emitIncrementalChange([alpha]);
            gamma.destroy();
            const delta = harness.makeEntry("delta", "Delta", "delta", ["delta"]);
            const epsilon = harness.makeEntry("epsilon", "Epsilon", "epsilon", ["epsilon"]);
            const zeta = harness.makeEntry("zeta", "Zeta", "zeta", ["zeta"]);
            DesktopEntries.emitIncrementalChange([alpha, delta]);
            DesktopEntries.emitIncrementalChange([alpha, delta, epsilon]);
            DesktopEntries.emitIncrementalChange([alpha, delta, epsilon, zeta]);

            compare(DesktopEntries.valuesChangedCount, 5);
            compare(harness.listChangedCount, 0);

            DesktopEntries.finishScan();
            wait(0);

            compare(harness.listChangedCount, 1, "one rebuild for scan 1");
            compare(harness.preppedChangedCount, 1);

            const finalIds = Array.from(AppSearch.list).map(e => e.id);
            compare(finalIds, ["alpha", "delta", "epsilon", "zeta"]);
            compare(AppSearch.fuzzyQuery("Zeta").length, 1);
            compare(AppSearch.fuzzyQuery("Beta").length, 0);

            // Scan 2: subsequent scan adding one more entry triggers exactly one more rebuild.
            const eta = harness.makeEntry("eta", "Eta", "eta", ["eta"]);
            DesktopEntries.emitIncrementalChange([alpha, delta, epsilon, zeta, eta]);
            compare(harness.listChangedCount, 1);
            DesktopEntries.finishScan();
            compare(harness.listChangedCount, 2, "second completed scan produces exactly one more rebuild");
            compare(harness.preppedChangedCount, 2);
            compare(AppSearch.list.length, 5);
        }
    }
}
