pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Unsaved-changes recovery manager (`${Directories.appsState}/texteditor-recovery/`) (§4.4).
 *
 * Writes recovery snapshots with 2 s debounce while a document is dirty,
 * removes them on save/discard, and purges snapshots older than 7 days on startup.
 */
Item {
    id: root

    property bool writing: false
    property var pendingEntries: ({})  // key -> { key, path, displayName, text, updatedAt }
    property var recoveredItems: []    // loaded on startup if crash recovery exists

    signal recoveryScanned(var items)

    readonly property string recoveryDir: `${Directories.appsState}/texteditor-recovery`

    function keyForDoc(doc): string {
        const raw = doc.path && doc.path.length > 0 ? ("path:" + doc.path) : ("untitled:" + doc.docId);
        // Simple deterministic FNV-1a hex hash (no external dependency)
        let h = 2166136261;
        for (let i = 0; i < raw.length; i++) {
            h ^= raw.charCodeAt(i);
            h = Math.imul(h, 16777619);
        }
        return (h >>> 0).toString(16).padStart(8, "0");
    }

    function scheduleSnapshot(doc, textContent: string): void {
        if (!doc)
            return;
        const key = keyForDoc(doc);
        const map = Object.assign({}, root.pendingEntries);
        map[key] = {
            key: key,
            path: doc.path,
            displayName: doc.displayName,
            text: String(textContent ?? ""),
            updatedAt: Date.now()
        };
        root.pendingEntries = map;
        snapshotTimer.restart();
    }

    function clearSnapshot(doc): void {
        if (!doc)
            return;
        const key = keyForDoc(doc);
        const map = Object.assign({}, root.pendingEntries);
        delete map[key];
        root.pendingEntries = map;
        removeByKey(key);
    }

    function removeByKey(key: string): void {
        if (!key)
            return;
        Quickshell.execDetached([
            "rm", "-f",
            `${root.recoveryDir}/${key}.md`,
            `${root.recoveryDir}/${key}.json`
        ]);
    }

    function clearAll(): void {
        snapshotTimer.stop();
        root.pendingEntries = {};
        Quickshell.execDetached(["rm", "-rf", root.recoveryDir]);
    }

    function flushAll(): void {
        snapshotTimer.stop();
        const keys = Object.keys(root.pendingEntries);
        if (keys.length === 0)
            return;
        const batch = [];
        for (let i = 0; i < keys.length; i++)
            batch.push(root.pendingEntries[keys[i]]);
        root.pendingEntries = {};
        root.writing = true;
        writeProc.command = [
            "python3", "-c",
            "import json, os, sys; d=sys.argv[1]; os.makedirs(d, exist_ok=True); items=json.loads(sys.argv[2]);\n" +
            "for it in items:\n" +
            "  k=it['key']; md=os.path.join(d, k+'.md'); js=os.path.join(d, k+'.json')\n" +
            "  open(md+'.tmp','w',encoding='utf-8').write(it['text']); os.replace(md+'.tmp', md)\n" +
            "  meta={'key':k,'path':it['path'],'displayName':it['displayName'],'updatedAt':it['updatedAt']}\n" +
            "  open(js+'.tmp','w',encoding='utf-8').write(json.dumps(meta)); os.replace(js+'.tmp', js)\n",
            root.recoveryDir,
            JSON.stringify(batch)
        ];
        writeProc.running = true;
    }

    function scanAndPurge(): void {
        if (scanProc.running)
            return;
        scanProc.command = [
            "python3", "-c",
            "import json, os, sys, time; d=sys.argv[1]; out=[]\n" +
            "if os.path.isdir(d):\n" +
            "  now=time.time(); cutoff=7*86400\n" +
            "  for fn in os.listdir(d):\n" +
            "    if not fn.endswith('.json'): continue\n" +
            "    jp=os.path.join(d, fn); mp=jp[:-5]+'.md'\n" +
            "    if now - os.path.getmtime(jp) > cutoff:\n" +
            "      for p in (jp, mp):\n" +
            "        try: os.remove(p)\n" +
            "        except OSError: pass\n" +
            "      continue\n" +
            "    try:\n" +
            "      meta=json.load(open(jp,'r',encoding='utf-8'))\n" +
            "      if os.path.isfile(mp):\n" +
            "        meta['text']=open(mp,'r',encoding='utf-8').read()\n" +
            "        out.append(meta)\n" +
            "    except Exception: pass\n" +
            "print(json.dumps(out))\n",
            root.recoveryDir
        ];
        scanProc.running = true;
    }

    Timer {
        id: snapshotTimer
        interval: 2000
        repeat: false
        onTriggered: root.flushAll()
    }

    Process {
        id: writeProc
        onExited: root.writing = false
    }

    Process {
        id: scanProc
        stdout: StdioCollector { id: scanOut }
        onExited: code => {
            if (code === 0) {
                try {
                    const items = JSON.parse(String(scanOut.text || "[]"));
                    if (Array.isArray(items)) {
                        root.recoveredItems = items;
                        root.recoveryScanned(items);
                    }
                } catch (e) {
                    console.warn("[TeRecovery] failed to parse scan output:", e);
                }
            }
        }
    }
}
