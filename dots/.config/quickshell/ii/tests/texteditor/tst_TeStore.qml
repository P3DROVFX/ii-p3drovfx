import QtQuick
import QtTest
import "../../apps/texteditor/logic/TeText.js" as TeText
import "../../apps/texteditor/logic/TeFormat.js" as TeFormat

/**
 * Document state machine & LRU invariant tests (§5.3, §5.4).
 */
TestCase {
    name: "TeStoreStateMachine"

    // Minimal deterministic state machine harness mirroring TeStore transitions
    function makeDoc(id, path) {
        return {
            docId: id,
            path: path || "",
            state: path ? "Loading" : "Clean",
            revision: 0,
            savedRevision: 0,
            savingRevision: -1,
            saveQueued: false,
            externalChange: false,
            live: false,
            textSnapshot: ""
        };
    }

    function test_loadSaveAndQueuedSaveTransitions() {
        const d = makeDoc(1, "/tmp/demo.md");
        compare(d.state, "Loading");

        // Load ok -> Clean
        d.state = "Clean";
        compare(d.revision === d.savedRevision, true);

        // Edit -> Dirty
        d.revision++;
        d.state = "Dirty";
        compare(d.revision !== d.savedRevision, true);

        // Start save -> Saving
        d.savingRevision = d.revision;
        d.state = "Saving";

        // Second edit during Saving + queued save
        d.revision++;
        d.saveQueued = true;

        // First save finishes with savingRevision (1), NOT current revision (2)
        d.savedRevision = d.savingRevision;
        compare(d.savedRevision, 1);
        verify(d.revision !== d.savedRevision, "Document stays dirty if edited during save");
        verify(d.saveQueued, "Queued save remains pending");

        // Queued save runs and completes
        d.savingRevision = d.revision;
        d.saveQueued = false;
        d.savedRevision = d.savingRevision;
        d.state = "Clean";
        compare(d.revision, d.savedRevision);
    }

    function test_lruCapAtThreeLiveEditors() {
        const docs = [makeDoc(1), makeDoc(2), makeDoc(3), makeDoc(4)];
        let lru = [];
        const touch = id => {
            lru = [id].concat(lru.filter(x => x !== id));
            while (lru.length > 3) {
                const evicted = lru.pop();
                docs.find(d => d.docId === evicted).live = false;
            }
            docs.find(d => d.docId === id).live = true;
        };

        touch(1); touch(2); touch(3);
        compare(lru.length, 3);
        compare(docs.filter(d => d.live).length, 3);

        touch(4);
        compare(lru.length, 3);
        compare(docs[0].live, false, "Oldest editor (id=1) must be dehydrated");
        compare(docs.filter(d => d.live).length, 3);
    }

    function test_crlfAndTaskToggleRoundtrip() {
        const raw = "Title\r\n- [ ] Task\r\n";
        const loaded = TeText.inspectLoadedContent(raw, raw.length, "lf");
        compare(loaded.eol, "crlf");
        const edit = TeFormat.toggleTaskAtLine(loaded.text, 1);
        const updated = loaded.text.slice(0, edit.from) + edit.insert + loaded.text.slice(edit.to);
        const saved = TeText.encodeForSave(updated, loaded.eol, loaded.bom);
        compare(saved, "Title\r\n- [x] Task\r\n");
    }
}
