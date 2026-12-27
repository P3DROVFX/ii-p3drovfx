import QtQuick
import QtTest
import "../../../../apps/music/mix"

TestCase {
    id: suite
    name: "MixSession"

    QtObject {
        id: transport
        property var requests: []
        property var catalog: ({
            volume_subpresets: { fade: { vol_a: [[0, 1]], vol_b: [[0, 0]], interp: "linear" } },
            patches: { blend: { preset_name: "blend", bars: 4, curves: { vol_a: [[0, 1]] } } }
        })
        function request(payload, cb) {
            requests.push({ payload, cb });
        }
        function saveTransition(pid, draft, cb) {
            request({ op: "save", playlistId: pid, transition: draft }, cb);
        }
    }
    MixPreview { id: loop; backend: transport }
    MixAnalysis { id: index; backend: transport }
    MixEditorSession {
        id: editor
        backend: transport
        playlists: transport
        preview: loop
        analysis: index
    }
    function pair(id) {
        return { playlistId: id, fromTrack: { videoId: id }, toTrack: { videoId: "b" } };
    }
    function reply(bars) {
        return { ok: true, data: {
            analysisA: { bpm: 120, duration: 90 }, analysisB: { bpm: 130, duration: 110 },
            transition: { bars, out_start_sec: 18, in_start_sec: 2, curves: {} }
        } };
    }
    function init() {
        editor.close();
        transport.requests = [];
    }
    function test_late_load() {
        editor.open(pair("old"));
        editor.open(pair("new"));
        transport.requests[1].cb(reply(8));
        transport.requests[0].cb(reply(4));
        compare(editor.draft.from_track_id, "new");
        compare(editor.draft.bars, 8);
        editor.load(true);
        editor.patch({ bars: 16 });
        transport.requests[2].cb(reply(2));
        compare(editor.draft.bars, 16);
    }
    function test_subpreset_and_fx() {
        editor.open(pair("a"));
        transport.requests[0].cb(reply(8));
        editor.applySubpreset("volume", "fade");
        compare(editor.draft.curves.vol_interp, "linear");
        editor.applyFxType(true, "noise_out_end", 2);
        compare(editor.draft.fx_a_2.type, "noise_out_end");
        editor.undo();
        compare(editor.draft.fx_a_2.type, "none");
        compare(editor.draft.volume_preset, "fade");
        editor.undo();
        verify(!editor.draft.curves.vol_a);
    }
    function test_manual_cue_leaves_auto() {
        editor.open(pair("a"));
        const res = reply(2);
        res.data.transition.mode = "auto";
        transport.requests[0].cb(res);
        editor.patch({ in_start_sec: 6 }, true, true);
        compare(editor.draft.mode, "custom");
        compare(editor.draft.inCueSec, 6);
        editor.undo();
        compare(editor.draft.mode, "auto");
        compare(editor.draft.inCueSec, 2);
    }
    function test_history_and_save() {
        editor.open(pair("a"));
        transport.requests[0].cb(reply(8));
        editor.applyPreset("blend");
        compare(editor.draft.bars, 4);
        compare(editor.draft.out_start_sec, 18);
        compare(editor.draft.in_start_sec, 2);
        editor.undo();
        compare(editor.draft.bars, 8);
        editor.redo();
        compare(editor.draft.bars, 4);
        editor.save(null);
        editor.undo();
        compare(editor.draft.bars, 4);
        transport.requests[1].cb({ ok: false });
        verify(editor.opened);
        verify(!editor.saving);
        editor.save(null);
        transport.requests[2].cb({ ok: true });
        verify(!editor.opened);
        verify(!editor.canUndo && !editor.canRedo);
    }
    function test_preview_close_while_loading() {
        const p = pair("a");
        loop.start(p.fromTrack, p.toTrack, {}, null);
        editor.close();
        compare(transport.requests[1].payload.op, "stopPreview");
        transport.requests[0].cb({ ok: true });
        verify(!loop.playing && !loop.busy);
    }
    function test_failed_preview_discards_changes() {
        const p = pair("a");
        loop.start(p.fromTrack, p.toTrack, {}, null);
        loop.update({ bars: 4 });
        transport.requests[0].cb({ ok: false });
        verify(!loop.queued && !loop.playing && !loop.busy);
    }
    function test_preview_updates() {
        const p = pair("a");
        loop.start(p.fromTrack, p.toTrack, {}, null);
        transport.requests[0].cb({ ok: true });
        for (let i = 0; i < 80; i++) loop.update({ cue: i });
        tryVerify(() => transport.requests.length === 2);
        compare(transport.requests[1].payload.transition.cue, 79);
        loop.update({ cue: 80 });
        loop.update({ cue: 81 });
        wait(50);
        compare(transport.requests.length, 2);
        transport.requests[1].cb({ ok: true });
        tryVerify(() => transport.requests.length === 3);
        compare(transport.requests[2].payload.transition.cue, 81);
        loop.stop();
        transport.requests[2].cb({ ok: true });
        verify(!loop.playing && !loop.updating);
    }
    function test_analysis_progress() {
        index.receive({ event: "analysisProgress", playlistId: "x", done: 1, total: 3, active: true });
        index.receive({ event: "analysisReady", videoId: "y", summary: { bpm: 100 } });
        compare(index.analysisOf("y").bpm, 100);
        compare(index.progressOf("x").done, 1);
        index.disconnectBackend();
        compare(index.progressOf("x"), null);
    }
}
