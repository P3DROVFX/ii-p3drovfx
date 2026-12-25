pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common

/**
 * The process list: one row per program, sorted by any column, with its processes below it when
 * opened. `model` only holds who is in which place; a row reads its numbers with value(), so a
 * tick costs the rows on screen and not the five hundred that are not.
 */
Singleton {
    id: root

    readonly property var metrics: ["cpu", "mem", "gpu", "disk", "net"]
    /// name, or one of `metrics`
    property string sort: "cpu"
    property bool descending: true
    /// all | mine | root
    property string filter: "all"
    property string query: ""
    /// pids of the programs shown with their processes
    property var open: []
    /// Processes under the one that started them, instead of one row per program.
    property bool tree: false
    readonly property bool branching: root.tree && !!MonitorData.tree // the first answer takes a moment
    property var _turned: ({}) // pid → open or closed by hand, over what _branches picks
    /// How deep the tree on screen goes.
    property int depth: 0
    /// Set while the pointer rests on the list: rows keep their places and only the numbers move.
    property bool hold: false

    readonly property int count: model_.count
    property int programs: 0
    readonly property alias model: model_
    ListModel {
        id: model_ // {pid, group, child (bool), n (processes), depth, unfolds, unfolded, faint (only leads to a match)}
    }

    function value(pid: int, metric: string): real {
        MonitorData.beat;
        return MonitorData.rows[pid]?.[root.metrics.indexOf(metric) + 1] ?? 0;
    }
    function threads(pid: int): int {
        return MonitorData.rows[pid]?.[6] ?? 0;
    }
    /// The program is stopped (SIGSTOP).
    function suspended(pid: int): bool {
        MonitorData.beat;
        return MonitorData.rows[pid]?.[7] === "T";
    }

    /// What a row of the tree shows: the whole branch while it is `folded`, else the process alone.
    function branchValue(pid: int, metric: string, folded: bool): real {
        MonitorData.beat;
        return MonitorData.tree?.get(pid)?.[root.metrics.indexOf(metric) + (folded ? 7 : 1)] ?? 0;
    }
    function turn(pid: int, unfold: bool): void {
        root._turned = Object.assign({}, root._turned, { [pid]: unfold });
        root.refresh();
    }

    function toggleOpen(pid: int): void {
        root.open = root.open.includes(pid) ? root.open.filter(x => x !== pid) : root.open.concat([pid]);
    }
    // The session's own managers. They started everything, which says nothing.
    readonly property var _managers: /^(systemd|init|\(sd-pam\)|login|gdm.*|sddm.*|lightdm|greetd|uwsm.*|start-hyprland)$/
    /// Programs a program started or was started by: {pid: "parent" | "child"}.
    function relatives(pid: int): var {
        const info = MonitorData.info, out = {}, me = info[pid];
        const up = p => {
            const g = info[info[p.ppid]?.group];
            return g && g.pid > 2 && g.pid !== p.pid && !root._managers.test(g.comm) ? g.pid : 0;
        };
        if (!me)
            return out;
        const parent = up(me);
        if (parent)
            out[parent] = "parent";
        for (const k in info)
            if (info[k].group === info[k].pid && up(info[k]) === pid)
                out[k] = "child";
        return out;
    }
    function sortBy(column: string): void {
        if (root.sort === column)
            root.descending = !root.descending;
        else {
            root.sort = column;
            root.descending = true;
        }
    }

    onSortChanged: root.refresh()
    onDescendingChanged: root.refresh()
    onFilterChanged: root.refresh()
    onQueryChanged: root.refresh()
    onOpenChanged: root.refresh()
    onBranchingChanged: root.refresh()
    Binding {
        target: MonitorData
        property: "wantTree"
        value: root.tree
    }
    Connections {
        target: MonitorData
        enabled: MonitorData.wantProcesses
        function onBeatChanged() {
            root.refresh();
        }
        function onListed() {
            root.refresh();
        }
    }

    property var _places: ({}) // pid → where it was, for `hold`
    property string _placesOf: ""

    // Near silence is a tie between hundreds: programs before kernel threads, then the bigger ones.
    function _weight(row: var, kernel: bool): real {
        return kernel ? -1 : Math.round(Math.log2((row?.[2] ?? 0) + 1) * 2);
    }
    function _wanted(): var {
        const rows = MonitorData.rows, info = MonitorData.info, q = root.query.trim().toLowerCase(), col = root.metrics.indexOf(root.sort) + 1, me = MonitorData.fixture.length ? 1000 : root._uid;
        const hits = p => String(p.pid).includes(q) || p.cmd.toLowerCase().includes(q) || p.comm.toLowerCase().includes(q) || p.exe.toLowerCase().includes(q);
        // Who is below each program that is open, or that only a process of it answers the search.
        const kids = {}, found = [];
        if (q || root.open.length)
            for (const k in info) {
                const p = info[k];
                if (p.group !== p.pid && (root.open.includes(p.group) || q && hits(p)))
                    (kids[p.group] || (kids[p.group] = [])).push(p.pid);
            }
        let total = 0;
        const l = [];
        for (const k in rows) {
            const pid = Number(k), p = info[pid];
            if (!p || p.group !== pid)
                continue;
            total++;
            if (root.filter === "mine" && p.uid !== me || root.filter === "root" && p.uid !== 0)
                continue;
            const name = q || col === 0 ? MonitorNames.of(pid).name : "";
            const own = !q || name.toLowerCase().includes(q) || hits(p);
            if (!own && !kids[pid])
                continue;
            if (!own)
                found.push(pid);
            else if (!root.open.includes(pid))
                delete kids[pid]; // the program itself is the answer
            l.push({ pid: pid, v: col ? rows[k][col] : name, w: root._weight(rows[k], p.kernel), n: rows[k][8] });
        }
        root.programs = total;
        const way = root.descending ? 1 : -1;
        if (col)
            l.sort((a, b) => (b.v - a.v) * way || b.w - a.w || a.pid - b.pid);
        else
            l.sort((a, b) => a.v.localeCompare(b.v) * way || a.pid - b.pid);
        const view = [root.sort, root.descending, root.filter, q].join("|");
        const held = root.hold && view === root._placesOf, at = held ? root._places : {};
        const place = pid => at[pid] ?? 1e9; // newcomers go last while the order is held
        if (held)
            l.sort((a, b) => place(a.pid) - place(b.pid));
        const out = [], places = {};
        for (const x of l) {
            out.push({ pid: x.pid, group: x.pid, child: false, n: x.n, depth: 0, unfolds: x.n > 1, unfolded: root.open.includes(x.pid), faint: false });
            if (kids[x.pid])
                for (const c of kids[x.pid].sort((a, b) => held && place(a) - place(b) || (col ? ((rows[b]?.[col] ?? 0) - (rows[a]?.[col] ?? 0)) * way : 0) || a - b))
                    out.push({ pid: c, group: x.pid, child: true, n: 1, depth: 0, unfolds: false, unfolded: false, faint: false });
        }
        out.forEach((x, i) => places[x.pid] = i);
        root._places = places;
        root._placesOf = view;
        const ask = root.open.concat(found.slice(0, 40)).sort((a, b) => a - b);
        if (ask.join() !== MonitorData.expanded.join())
            MonitorData.expanded = ask;
        return out;
    }

    // The same, as a tree. A process starts open when it launched other programs (the session, a terminal)
    // and closed when it only has parts of itself (a browser's tabs) or is the kernel. Siblings are ranked by
    // their whole branch. What the session's managers launched stands at the top, not five levels in. A filter or a search keeps the matches and whoever leads to them.
    function _branches(): var {
        const info = MonitorData.info, tree = MonitorData.tree, q = root.query.trim().toLowerCase(), col = root.metrics.indexOf(root.sort) + 1, me = MonitorData.fixture.length ? 1000 : root._uid;
        const below = new Map([[0, []]]), hits = new Set(), kept = new Set(), launches = new Set(), narrow = q.length > 0 || root.filter !== "all";
        const up = p => p.ppid !== p.pid && tree.has(p.ppid) && info[p.ppid] && !root._managers.test(info[p.ppid].comm) ? p.ppid : 0;
        let programs = 0;
        for (const pid of tree.keys()) {
            const p = info[pid];
            if (!p)
                continue;
            const parent = up(p);
            if (!below.has(parent))
                below.set(parent, []);
            below.get(parent).push(pid);
            if (p.group === pid) {
                programs++;
                if (!p.kernel)
                    launches.add(parent);
            }
            if (!narrow || root.filter === "mine" && p.uid !== me || root.filter === "root" && p.uid !== 0)
                continue;
            if (q && !(String(pid).includes(q) || p.cmd.toLowerCase().includes(q) || p.comm.toLowerCase().includes(q) || p.exe.toLowerCase().includes(q) || MonitorNames.of(pid).name.toLowerCase().includes(q)))
                continue;
            hits.add(pid);
            for (let x = pid; x && !kept.has(x); x = up(info[x]))
                kept.add(x);
        }
        root.programs = programs;
        const view = ["tree", root.sort, root.descending, root.filter, q].join("|");
        const held = root.hold && view === root._placesOf, at = held ? root._places : {};
        const way = root.descending ? 1 : -1, out = [], places = {}, name = {};
        let deepest = 0;
        const place = pid => at[pid] ?? 1e9;
        const label = pid => name[pid] ?? (name[pid] = info[pid].group === pid ? MonitorNames.of(pid).name : MonitorNames.child(pid));
        const weigh = (pid, c) => tree.get(pid)[below.has(pid) ? c + 6 : c];
        const rank = (a, b) => held && place(a) - place(b) || (col ? (weigh(b, col) - weigh(a, col)) * way || weigh(b, 2) - weigh(a, 2) : label(a).localeCompare(label(b)) * way) || a - b;
        const walk = (parent, depth) => {
            const l = below.get(parent).filter(x => !narrow || kept.has(x)).sort(rank);
            for (const pid of l) {
                const p = info[pid], unfolds = (below.get(pid) ?? []).some(x => !narrow || kept.has(x));
                const unfolded = unfolds && (root._turned[pid] ?? (narrow || launches.has(pid)));
                deepest = Math.max(deepest, depth);
                places[pid] = out.length;
                out.push({ pid: pid, group: p.group, child: p.group !== pid, n: tree.get(pid)[6], depth: depth, unfolds: unfolds, unfolded: unfolded, faint: narrow && !hits.has(pid) });
                if (unfolded)
                    walk(pid, depth + 1);
            }
        };
        walk(0, 0);
        root.depth = deepest;
        root._places = places;
        root._placesOf = view;
        if (MonitorData.expanded.length)
            MonitorData.expanded = [];
        return out;
    }

    /// The first `count` of `live` ([{pid, …}], best first). While someone reads the list (`held`) its
    /// programs keep their places and only their numbers change. `memory` is the caller's, {of, list}.
    function steady(memory: var, of: string, live: var, count: int, held: bool): var {
        let out = live.slice(0, count);
        if (held && memory.of === of && memory.list?.length) {
            out = memory.list.filter(x => MonitorData.info[x.pid]).map(x => live.find(y => y.pid === x.pid) ?? x);
            for (const x of live)
                if (out.length < count && !out.some(y => y.pid === x.pid))
                    out.push(x);
        }
        memory.of = of;
        memory.list = out;
        return out;
    }

    // Written with moves, so the view can slide a row to its new place.
    function refresh(): void {
        const want = root.branching ? root._branches() : root._wanted(), key = x => x.child ? -x.pid : x.pid;
        const keep = new Set(want.map(key));
        for (let i = model_.count - 1; i >= 0; i--)
            if (!keep.has(key(model_.get(i))))
                model_.remove(i);
        const have = [];
        for (let i = 0; i < model_.count; i++)
            have.push(key(model_.get(i)));
        const present = new Set(have);
        want.forEach((x, i) => {
            const k = key(x);
            if (have[i] !== k) {
                if (present.has(k)) {
                    const from = have.indexOf(k, i);
                    model_.move(from, i, 1);
                    have.splice(from, 1);
                } else
                    model_.insert(i, x);
                have.splice(i, 0, k);
            }
            const row = model_.get(i);
            for (const role of ["group", "n", "depth", "unfolds", "unfolded", "faint"])
                if (row[role] !== x[role])
                    model_.setProperty(i, role, x[role]);
        });
    }

    readonly property int _uid: {
        const mine = Object.values(MonitorData.info).find(p => p.pid === Quickshell.processId);
        MonitorData.beat;
        return mine?.uid ?? 1000;
    }
}
