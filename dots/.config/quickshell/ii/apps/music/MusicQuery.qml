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

    readonly property bool busy: status === "loading"
    readonly property bool ok: status === "ready" || status === "empty"
    readonly property string footer: loadingMore ? "loading" : moreError ? "error"
        : cursorExpired ? "expired" : status === "ready" && !hasMore ? "end" : "none"

    function key(): string { return JSON.stringify(params); }

    function load(force: bool): void {
        if (!params) return;
        const id = ++serial;
        loadingMore = false;
        moreError = false;
        cursorExpired = false;
        const hit = useCache && !force ? MusicStore.cached(key()) : null;
        if (hit) {
            apply(hit, false);
            return;
        }
        if (!items.length) status = "loading";
        MusicStore.backend.call(params, result => {
            if (id !== serial) return;
            if (!result.ok) {
                error = result.error;
                status = result.error === "expired" ? "expired" : "error";
                return;
            }
            if (useCache) MusicStore.remember(key(), result);
            apply(result, false);
        });
    }

    function more(): void {
        if (!cursor || loadingMore || !params) return;
        const id = serial;
        loadingMore = true;
        moreError = false;
        MusicStore.backend.call(Object.assign({}, params, { cursor: cursor }), result => {
            if (id !== serial) return;
            loadingMore = false;
            if (!result.ok) {
                if (result.error === "cursor_expired" || result.error === "notFound") cursorExpired = true;
                else moreError = true;
                return;
            }
            apply(result, true);
        });
    }

    function apply(result, append: bool): void {
        data = append ? data : result.data;
        const list = extract(result.data) || [];
        items = append ? items.concat(list) : list;
        cursor = result.data?.cursor || "";
        hasMore = !!cursor && result.data?.hasMore !== false;
        status = items.length || !append && hasData(result.data) ? "ready" : "empty";
    }

    // A reply with no list may still be content (artist, episode, recap).
    function hasData(d): bool {
        if (!d || Array.isArray(d)) return false;
        return !!(d.sections?.length || d.title);
    }

    onParamsChanged: if (autoLoad) load(false)
}
