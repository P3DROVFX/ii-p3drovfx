pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// QueryState (§6.7): one backend query with status, cursor pagination and a first-page
// cache in MusicStore. A newer load() always wins over an older reply.
QtObject {
    id: root
    property var params: null        // backend op params, without cursor
    property bool autoLoad: true
    property bool useCache: true
    // Pulls the list out of the reply; pages override it when the list lives elsewhere.
    property var extract: d => Array.isArray(d) ? d : d?.items || d?.tracks || d?.episodes || []

    property string status: "idle"   // idle | loading | ready | empty | error | expired
    property string error: ""
    property var data: null
    property var items: []
    property string cursor: ""
    property bool hasMore: false
    property bool loadingMore: false
    property bool moreError: false
    property bool cursorExpired: false
    property int serial: 0
    property string loadedKey: ""
    // Kept by the replies on their way: a page that closed has no scope left to answer in.
    readonly property var life: ({ over: false })
    Component.onDestruction: life.over = true

    readonly property bool busy: status === "loading"
    readonly property bool ok: status === "ready" || status === "empty"
    readonly property string footer: loadingMore ? "loading" : moreError ? "error"
        : cursorExpired ? "expired" : status === "ready" && !hasMore ? "end" : "none"

    function key(): string { return JSON.stringify(params); }

    function reset(): void {
        ++serial;
        loadedKey = "";
        status = "idle";
        error = "";
        data = null;
        items = [];
        cursor = "";
        hasMore = false;
        loadingMore = false;
        moreError = false;
        cursorExpired = false;
    }

    readonly property Connections refresher: Connections {
        target: MusicStore
        function onRefreshRequested() {
            if (!root.params || root.status === "idle") return;
            MusicStore.refreshAnswers++;
            if (!root.busy) root.load(true, true);
        }
    }

    // `force` skips the pages remembered here; `fresh` also the ones the backend saved.
    function load(force: bool, fresh): void {
        if (!params) {
            reset();
            return;
        }
        const id = ++serial, life = root.life;
        const k = key();
        const keyChanged = k !== loadedKey;
        loadingMore = false;
        moreError = false;
        cursorExpired = false;
        error = "";
        if (keyChanged) {
            loadedKey = "";
            data = null;
            items = [];
            cursor = "";
            hasMore = false;
        }
        const hit = useCache && !force ? MusicStore.cached(k) : null;
        if (hit) {
            loadedKey = k;
            apply(hit, false);
            return;
        }
        if (keyChanged || (!items.length && !hasData(data)) || status === "error" || status === "expired")
            status = "loading";
        MusicStore.backend.call(fresh ? Object.assign({}, params, { refresh: true }) : params, result => {
            if (life.over || id !== serial) return;
            if (!result.ok) {
                error = result.error || "";
                status = result.error === "expired" ? "expired" : "error";
                return;
            }
            loadedKey = k;
            if (useCache) MusicStore.remember(k, result);
            apply(result, false);
        });
    }

    function more(): void {
        if (!cursor || loadingMore || !params) return;
        const id = serial, life = root.life;
        loadingMore = true;
        moreError = false;
        MusicStore.backend.call(Object.assign({}, params, { cursor: cursor }), result => {
            if (life.over || id !== serial) return;
            loadingMore = false;
            if (!result.ok) {
                if (result.error === "cursor_expired" || result.error === "notFound") {
                    cursorExpired = true;
                    cursor = "";
                    hasMore = false;
                } else {
                    moreError = true;
                }
                return;
            }
            apply(result, true);
        });
    }

    function apply(result, append: bool): void {
        const d = result?.data ?? null;
        data = append ? data : d;
        const list = extract(d) || [];
        items = append ? items.concat(list) : list;
        cursor = d?.cursor || "";
        hasMore = !!cursor && d?.hasMore !== false;
        status = items.length || (!append && hasData(d)) ? "ready" : "empty";
    }

    // A reply with no list may still be content (artist, episode, recap).
    function hasData(d): bool {
        if (!d || Array.isArray(d)) return false;
        return !!(d.sections?.length || d.title);
    }

    onParamsChanged: {
        if (!params) reset();
        else if (autoLoad) load(false);
    }
}
