//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// The home opens with the saved copy, takes the real one only at the top, survives being offline
// and never outlives the account. The replies are made up here, in the order each case needs.
import QtQuick
import Quickshell
import qs.music

ShellRoot {
    id: test
    property int failures: 0
    function check(name, ok): void {
        if (!ok) failures++;
        console.info((ok ? "PASS " : "FAIL ") + name);
    }
    function home(title): var {
        return { personalized: true, filters: [], feedCursor: "c-" + title, sections: [
            { title: "Same", items: [{ type: "album", title: "a", browseId: "MPREa" }] },
            { title: title, items: [{ type: "album", title: title, browseId: "MPRE" + title }] }] };
    }
    function open(scrolled): var {
        const s = MusicStore;
        s.revision++;
        s.account = { signedIn: true };
        s.forgetHome();
        s.homeScrolled = scrolled;
        s.homeStatus = "loading";
        s.homeStale = true;
        s.homeDataFilter = "";
        s._setHome(home("old"));
        s.tasteData = Object.assign(s.emptyTaste(), { ready: true, liked: [{ videoId: "x" }] });
        s.homeStatus = "ready";
        return s.homeData.sections[0];
    }
    Timer {
        running: true
        repeat: true
        interval: 100
        onTriggered: {
            const s = MusicStore;
            if (!s.preferencesReady) return;
            running = false;
            const kept = test.open(false);
            s.tastePending = true;
            s._nextHome = test.home("new");
            s._settleHome();
            test.check("waits for the taste", s.homeStale && s.homeData.sections[1].title === "old");
            s._nextTaste = Object.assign(s.emptyTaste(), { ready: true, liked: [{ videoId: "y" }] });
            s.tastePending = false;
            s._settleHome();
            test.check("both go in together", !s.homeStale && s.homeData.sections[1].title === "new" && s.tasteData.liked[0].videoId === "y");
            test.check("an equal section keeps its object", s.homeData.sections[0] === kept);

            test.open(true);
            s._nextHome = test.home("new");
            s._settleHome();
            test.check("scrolled: the page stays, the feed goes on", s.homeData.sections[1].title === "old" && s.homeData.feedCursor === "c-new" && !s.homeStale);

            test.open(false);
            s._homeFailed("network", "");
            test.check("offline keeps the page", s.homeStatus === "ready" && s.homeData !== null && s.homeRetry.running);
            s.homeRetry.stop();
            s._homeFailed("expired", "");
            test.check("an expired session does not", s.homeStatus === "expired" && s.homeData === null);
            test.open(false);
            s.forgetHome();
            test.check("nothing of the account stays", s.homeData === null && !s.tasteData.ready);
            s._homeFailed("server", "");
            test.check("without a page it says why", s.homeStatus === "error" && s.homeError === "server");

            // A new home puts first the songs that were not on screen.
            test.open(false);
            const songs = ids => ({ personalized: true, filters: [], sections: [
                { title: "Song mixes", items: ids.map(i => ({ type: "song", title: "s" + i, videoId: "v" + i })) },
                { title: "Top songs", items: ids.map(i => ({ type: "song", title: "s" + i, videoId: "v" + i })) }] });
            const range = (a, b) => Array.from({ length: b - a }, (_, i) => a + i);
            s._setHome(songs(range(0, 20)), true);
            s._setHome(songs(range(0, 14).concat(range(20, 26))), true);
            const first = s.homeData.sections[0].items.map(i => i.videoId);
            test.check("unseen songs come first", first.slice(0, 8).join() === "v12,v13,v20,v21,v22,v23,v24,v25" && first.length === 20);
            test.check("a chart keeps its order", s.homeData.sections[1].items[0].videoId === "v0");

            const b = s.backend;
            b.receive('{"event":"backendSetup","state":"downloading","percent":40}');
            test.check("download on screen", b.preparing && b.setup.percent === 40);
            b.receive('{"event":"backendSetup","state":"ready"}');
            test.check("and gone", !b.preparing);
            s.loginState = "preparing";
            b.loginOpened();
            test.check("sign-in window open", s.loginState === "waiting");
            b.loginFinished(11);
            test.check("sign-in timed out", s.loginState === "timeout");
            s.loginState = "preparing";
            b.loginFinished(127);
            test.check("sign-in never opened", s.loginState === "failed");
            console.info(test.failures ? "RESULT FAIL" : "RESULT PASS");
            Qt.exit(test.failures ? 1 : 0);
        }
    }
}
