pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import "../weather/logic/WeatherLogic.js" as WL

/**
 * Single source of truth for ii Weather.
 *
 * Uses keyless Open-Meteo APIs (forecast, air-quality, geocoding) plus IP location &
 * BigDataCloud reverse geocoding so the app works out-of-the-box with zero API key setup.
 * An optional free OpenWeather API key can be stored in KeyringStorage to enable the
 * 5 weather map tile layers on the Map page.
 *
 * Zero child processes for network (XMLHttpRequest only), max 2 concurrent requests,
 * 12 s timeout per request, per-place generation tokens, debounced JSON persistence.
 */
Singleton {
    id: root

    // ── Public reactive state ───────────────────────────────────────────
    property bool ready: false
    property bool shown: true
    property bool activated: false

    readonly property string apiKey: String(KeyringStorage.keyringData?.apiKeys?.openweather ?? "").trim()
    readonly property bool hasKey: root.apiKey.length > 0
    property bool authError: false
    property bool rateLimited: false
    property bool offline: false
    property bool debugForceRateLimit: false
    property string keyCheckState: "unchecked" // "unchecked" | "checking" | "valid" | "invalid"

    property var places: []
    property string selectedId: ""
    property var selected: null
    property bool loading: false
    property bool refreshing: false
    property int sessionCalls: 0
    property string lastError: ""

    property string currentPage: "overview"
    property bool railExpanded: true

    property var settings: ({
        units: { temp: "C", wind: "kmh", pressure: "hpa" },
        refreshMinutes: 15,
        useLocation: true,
        followShellLanguage: true,
        forecastMetric: "temp",
        map: { layer: "precipitation_new", opacity: 0.7, zoom: 6 }
    })

    property var searchState: ({
        query: "",
        busy: false,
        results: [],
        error: ""
    })

    signal keyTested(bool ok, int status)

    // ── Internal state ──────────────────────────────────────────────────
    property var _cache: ({})
    property var _generations: ({})
    property var _queue: []
    property var _inFlight: ({})
    property int _activeCount: 0
    property bool _stateLoaded: false
    property bool _cacheLoaded: false
    property var _searchXhr: null
    property string _pendingSearchQuery: ""
    property var _retryCounts: ({})
    property var _warnedTypes: ({})
    property var _locationResolving: false

    readonly property string _statePath: `${Directories.appsState}/weather.json`
    readonly property string _cachePath: `${Directories.appsState}/weather-cache.json`

    function _warnOnce(kind, msg) {
        if (root._warnedTypes[kind]) return;
        root._warnedTypes[kind] = true;
        console.warn("[weather]", msg);
    }

    function _langCode() {
        if (root.settings?.followShellLanguage) {
            const uiLang = Config.options?.language?.ui ?? "en_US";
            return WL.owmLangFor(uiLang);
        }
        return "en";
    }

    function _shortLang() {
        const l = root._langCode();
        return l.indexOf("pt") === 0 ? "pt" : l.split("_")[0];
    }

    function _genOf(placeId) {
        return Number(root._generations[placeId] || 1);
    }

    function _bumpGen(placeId) {
        const next = root._genOf(placeId) + 1;
        root._generations[placeId] = next;
        return next;
    }

    function _findPlaceIndex(placeId) {
        for (let i = 0; i < root.places.length; i++) {
            if (root.places[i].id === placeId) return i;
        }
        return -1;
    }

    function _findPlace(placeId) {
        const idx = root._findPlaceIndex(placeId);
        return idx >= 0 ? root.places[idx] : null;
    }

    function _syncSelected() {
        if (root.selectedId.length === 0 && root.places.length > 0) {
            root.selectedId = root.places[0].id;
        }
        const b = root._cache[root.selectedId] ?? null;
        root.selected = b;
    }

    // ── Lifecycle ───────────────────────────────────────────────────────
    function activate() {
        if (root.activated) return;
        root.activated = true;
        stateFile.reload();
        cacheFile.reload();
    }

    function _checkReady() {
        if (!root._stateLoaded || !root._cacheLoaded) return;
        if (root.ready) return;

        // Apply cached light temperatures to places for instant rail display
        let updatedPlaces = root.places.slice();
        for (let i = 0; i < updatedPlaces.length; i++) {
            const p = updatedPlaces[i];
            const b = root._cache[p.id];
            if (b && b.current) {
                updatedPlaces[i] = Object.assign({}, p, {
                    light: {
                        temp: b.current.temp,
                        icon: b.current.icon,
                        id: b.current.id,
                        isNight: b.current.isNight
                    }
                });
            }
        }
        root.places = updatedPlaces;

        // Default to "here" place if first run with useLocation enabled and no places saved
        if (root.places.length === 0 && root.settings.useLocation) {
            root.places = [{
                id: "here",
                kind: "location",
                name: "",
                region: "",
                country: "",
                state: "",
                lat: 0,
                lon: 0,
                light: null
            }];
            root.selectedId = "here";
            root._scheduleSaveState();
        }

        if (root.selectedId.length === 0 && root.places.length > 0) {
            root.selectedId = root.places[0].id;
        } else if (root._findPlaceIndex(root.selectedId) < 0 && root.places.length > 0) {
            root.selectedId = root.places[0].id;
        }

        root._syncSelected();
        root.ready = true;

        if (root.hasKey && root.keyCheckState === "unchecked") {
            root.keyCheckState = "unchecked";
        }

        // Resolve IP location if needed, and refresh stale data
        const here = root._findPlace("here");
        if (here && root.settings.useLocation && (here.lat === 0 && here.lon === 0)) {
            root._resolveCurrentLocation();
        } else {
            root._refreshIfStale();
        }
    }

    function _refreshIfStale() {
        const minAgeMs = Math.max(10, Number(root.settings.refreshMinutes || 15)) * 60000;
        const now = Date.now();
        const sel = root._findPlace(root.selectedId);
        if (sel && !(sel.lat === 0 && sel.lon === 0)) {
            const b = root._cache[sel.id];
            if (!b || !b.fetchedAt || (now - b.fetchedAt) >= minAgeMs) {
                root._fetchPlaceFull(sel);
            }
        }
        for (let i = 0; i < root.places.length; i++) {
            const p = root.places[i];
            if (p.id === root.selectedId) continue;
            if (p.lat === 0 && p.lon === 0) continue;
            const pb = root._cache[p.id];
            if (!pb || !pb.fetchedAt || (now - pb.fetchedAt) >= minAgeMs) {
                root._fetchPlaceLight(p);
            }
        }
    }

    // ── Persistence (FileView, debounced 1 s) ───────────────────────────
    FileView {
        id: stateFile
        path: root._statePath
        watchChanges: false
        onLoaded: {
            try {
                const txt = stateFile.text();
                if (txt && txt.trim().length > 0) {
                    const parsed = JSON.parse(txt);
                    if (parsed && typeof parsed === "object") {
                        if (Array.isArray(parsed.places)) {
                            root.places = parsed.places.slice(0, 10).map(p => ({
                                id: String(p.id || ""),
                                kind: p.kind === "location" ? "location" : "fixed",
                                name: String(p.name || ""),
                                region: String(p.region || p.state || ""),
                                country: String(p.country || ""),
                                state: String(p.state || ""),
                                lat: Number(p.lat || 0),
                                lon: Number(p.lon || 0),
                                light: null
                            })).filter(p => p.id.length > 0);
                        }
                        if (typeof parsed.selected === "string") root.selectedId = parsed.selected;
                        if (typeof parsed.page === "string") root.currentPage = parsed.page;
                        if (typeof parsed.railExpanded === "boolean") root.railExpanded = parsed.railExpanded;
                        const u = parsed.units || {};
                        const m = parsed.map || {};
                        root.settings = {
                            units: {
                                temp: u.temp === "F" ? "F" : "C",
                                wind: (u.wind === "ms" || u.wind === "mph") ? u.wind : "kmh",
                                pressure: (u.pressure === "mmhg" || u.pressure === "inhg") ? u.pressure : "hpa"
                            },
                            refreshMinutes: Math.max(10, Number(parsed.refreshMinutes || 15)),
                            useLocation: parsed.useLocation !== false,
                            followShellLanguage: parsed.followShellLanguage !== false,
                            forecastMetric: String(parsed.forecastMetric || "temp"),
                            map: {
                                layer: String(m.layer || "precipitation_new"),
                                opacity: WL.clamp(Number(m.opacity !== undefined ? m.opacity : 0.7), 0.1, 1.0),
                                zoom: WL.clamp(Math.round(Number(m.zoom || 6)), 3, 10)
                            }
                        };
                    }
                }
            } catch (e) {
                root._warnOnce("stateParse", "Failed to parse weather.json: " + e);
            }
            root._stateLoaded = true;
            root._checkReady();
        }
        onLoadFailed: {
            root._stateLoaded = true;
            root._checkReady();
        }
    }

    FileView {
        id: cacheFile
        path: root._cachePath
        watchChanges: false
        onLoaded: {
            try {
                const txt = cacheFile.text();
                if (txt && txt.trim().length > 0) {
                    const parsed = JSON.parse(txt);
                    if (parsed && typeof parsed === "object") {
                        root._cache = parsed;
                    }
                }
            } catch (e) {
                root._warnOnce("cacheParse", "Failed to parse weather-cache.json: " + e);
                root._cache = {};
            }
            root._cacheLoaded = true;
            root._checkReady();
        }
        onLoadFailed: {
            root._cache = {};
            root._cacheLoaded = true;
            root._checkReady();
        }
    }

    Timer {
        id: saveStateTimer
        interval: 1000
        repeat: false
        onTriggered: {
            const payload = {
                version: 1,
                places: root.places.map(p => ({
                    id: p.id,
                    kind: p.kind,
                    name: p.name,
                    lat: p.lat,
                    lon: p.lon,
                    country: p.country || "",
                    state: p.state || p.region || ""
                })),
                selected: root.selectedId,
                page: root.currentPage,
                railExpanded: root.railExpanded,
                units: root.settings.units,
                refreshMinutes: root.settings.refreshMinutes,
                useLocation: root.settings.useLocation,
                followShellLanguage: root.settings.followShellLanguage,
                forecastMetric: root.settings.forecastMetric,
                map: root.settings.map
            };
            stateFile.setText(JSON.stringify(payload, null, 2));
        }
    }

    Timer {
        id: saveCacheTimer
        interval: 1000
        repeat: false
        onTriggered: {
            cacheFile.setText(JSON.stringify(root._cache));
        }
    }

    function _scheduleSaveState() {
        saveStateTimer.restart();
    }

    function _scheduleSaveCache() {
        saveCacheTimer.restart();
    }

    // ── Auto-refresh & rate-limit timers ────────────────────────────────
    Timer {
        id: autoRefreshTimer
        interval: Math.max(10, Number(root.settings.refreshMinutes || 15)) * 60000
        repeat: true
        running: root.ready && root.shown && root.places.length > 0 && !root.rateLimited
        triggeredOnStart: false
        onTriggered: root.refresh(false)
    }

    Timer {
        id: rateLimitResumeTimer
        interval: 60000
        repeat: false
        onTriggered: {
            root.rateLimited = false;
            root._drainQueue();
        }
    }

    Timer {
        id: retryTimer
        interval: 30000
        repeat: false
        onTriggered: {
            if (!root.shown || root.rateLimited) return;
            root.refresh(true);
        }
    }

    // ── Request Scheduler (max 2 concurrent, 12 s timeout, deduplicated) ─
    function _enqueue(key, url, placeId, generation, onSuccess, onError) {
        if (root.debugForceRateLimit) {
            root._handleRateLimit();
            if (onError) onError(429);
            return;
        }
        if (root._inFlight[key]) return;
        for (let i = 0; i < root._queue.length; i++) {
            if (root._queue[i].key === key) return;
        }
        root._queue.push({
            key: key,
            url: url,
            placeId: placeId,
            generation: generation,
            onSuccess: onSuccess,
            onError: onError
        });
        root._drainQueue();
    }

    function _drainQueue() {
        if (root.rateLimited) return;
        while (root._activeCount < 2 && root._queue.length > 0) {
            const job = root._queue.shift();
            if (job.placeId && job.generation !== root._genOf(job.placeId)) continue;
            root._runJob(job);
        }
    }

    function _runJob(job) {
        root._activeCount += 1;
        root._inFlight[job.key] = true;
        root.sessionCalls += 1;

        const xhr = new XMLHttpRequest();
        let finished = false;
        let timeoutTimer = Qt.createQmlObject(
            'import QtQuick; Timer { interval: 12000; repeat: false; running: true }',
            root,
            "weatherReqTimeout"
        );

        function cleanup() {
            if (finished) return false;
            finished = true;
            if (timeoutTimer) {
                timeoutTimer.stop();
                timeoutTimer.destroy();
                timeoutTimer = null;
            }
            delete root._inFlight[job.key];
            root._activeCount = Math.max(0, root._activeCount - 1);
            root._updateLoadingFlags();
            root._drainQueue();
            return true;
        }

        timeoutTimer.triggered.connect(function() {
            try { xhr.abort(); } catch (e) {}
            if (!cleanup()) return;
            if (job.placeId && job.generation !== root._genOf(job.placeId)) return;
            root._handleNetworkFailure(job.placeId, 0);
            if (job.onError) job.onError(0);
        });

        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            const status = xhr.status;
            const text = xhr.responseText;
            if (!cleanup()) return;
            if (job.placeId && job.generation !== root._genOf(job.placeId)) return;

            if (status === 200) {
                root.offline = false;
                root.lastError = "";
                if (job.placeId) root._retryCounts[job.placeId] = 0;
                try {
                    const parsed = JSON.parse(text);
                    if (job.onSuccess) job.onSuccess(parsed);
                } catch (e) {
                    root._warnOnce("json_" + job.key, "JSON parse error: " + e);
                    if (job.onError) job.onError(-1);
                }
            } else if (status === 429) {
                root._handleRateLimit();
                if (job.onError) job.onError(429);
            } else if (status === 404) {
                root.lastError = "Location not found (404)";
                if (job.onError) job.onError(404);
            } else {
                root._handleNetworkFailure(job.placeId, status);
                if (job.onError) job.onError(status);
            }
        };

        xhr.open("GET", job.url);
        xhr.send();
        root._updateLoadingFlags();
    }

    function _handleRateLimit() {
        root.rateLimited = true;
        root.lastError = "Too many requests (429)";
        rateLimitResumeTimer.restart();
    }

    function _handleNetworkFailure(placeId, status) {
        const hasAnyCache = root.selected !== null;
        if (hasAnyCache) {
            root.offline = true;
        }
        root.lastError = status === 0 ? "No connection" : ("Server error (" + status + ")");
        const count = Number(root._retryCounts[placeId || "_global"] || 0);
        if (count < 2) {
            root._retryCounts[placeId || "_global"] = count + 1;
            retryTimer.interval = count === 0 ? 30000 : 120000;
            retryTimer.restart();
        }
    }

    function _updateLoadingFlags() {
        const selKey1 = root.selectedId + ":weather";
        const selKey2 = root.selectedId + ":air";
        const selBusy = Boolean(root._inFlight[selKey1] || root._inFlight[selKey2]);
        const hasSelCache = root.selected !== null;
        root.loading = selBusy && !hasSelCache;
        root.refreshing = (selBusy || root._activeCount > 0) && hasSelCache;
    }

    // ── Fetching (Open-Meteo keyless) ───────────────────────────────────
    function _fetchPlaceFull(place) {
        if (!place || (place.lat === 0 && place.lon === 0)) return;
        const pid = place.id;
        const gen = root._genOf(pid);
        const lang = root._langCode();

        const weatherUrl = "https://api.open-meteo.com/v1/forecast"
            + "?latitude=" + place.lat.toFixed(4)
            + "&longitude=" + place.lon.toFixed(4)
            + "&timezone=auto&timeformat=unixtime&wind_speed_unit=ms&forecast_days=6"
            + "&current=temperature_2m,relative_humidity_2m,apparent_temperature,precipitation,rain,snowfall,weather_code,cloud_cover,pressure_msl,surface_pressure,wind_speed_10m,wind_direction_10m,wind_gusts_10m,is_day,visibility"
            + "&hourly=temperature_2m,relative_humidity_2m,precipitation_probability,precipitation,rain,weather_code,wind_speed_10m,is_day,visibility"
            + "&daily=sunrise,sunset,temperature_2m_max,temperature_2m_min";

        const airUrl = "https://air-quality-api.open-meteo.com/v1/air-quality"
            + "?latitude=" + place.lat.toFixed(4)
            + "&longitude=" + place.lon.toFixed(4)
            + "&timezone=auto&timeformat=unixtime&forecast_days=4"
            + "&current=european_aqi,pm10,pm2_5,carbon_monoxide,nitrogen_dioxide,sulphur_dioxide,ozone,ammonia"
            + "&hourly=european_aqi,pm10,pm2_5,carbon_monoxide,nitrogen_dioxide,sulphur_dioxide,ozone";

        root._enqueue(pid + ":weather", weatherUrl, pid, gen, function(json) {
            const norm = WL.normalizeOpenMeteoWeather(json, lang);
            if (!norm) return;
            const prev = root._cache[pid] || {};
            const bundle = {
                v: 1,
                fetchedAt: Date.now(),
                tz: norm.tz,
                current: norm.current,
                steps: norm.steps,
                days: norm.days,
                air: prev.air || null,
                airHours: prev.airHours || []
            };
            root._cache[pid] = bundle;
            root._updatePlaceLight(pid, norm.current);
            if (pid === root.selectedId) root.selected = bundle;
            root._scheduleSaveCache();
        }, null);

        root._enqueue(pid + ":air", airUrl, pid, gen, function(json) {
            const normAir = WL.normalizeOpenMeteoAir(json);
            const prev = root._cache[pid] || { v: 1, fetchedAt: Date.now(), tz: 0, current: null, steps: [], days: [] };
            const bundle = Object.assign({}, prev, {
                air: normAir.air,
                airHours: normAir.airHours
            });
            root._cache[pid] = bundle;
            if (pid === root.selectedId) root.selected = bundle;
            root._scheduleSaveCache();
        }, null);
    }

    function _fetchPlaceLight(place) {
        if (!place || (place.lat === 0 && place.lon === 0)) return;
        const pid = place.id;
        const gen = root._genOf(pid);
        const url = "https://api.open-meteo.com/v1/forecast"
            + "?latitude=" + place.lat.toFixed(4)
            + "&longitude=" + place.lon.toFixed(4)
            + "&timezone=auto&timeformat=unixtime&forecast_days=1"
            + "&current=temperature_2m,weather_code,is_day";

        root._enqueue(pid + ":light", url, pid, gen, function(json) {
            const cur = json && json.current ? json.current : null;
            if (!cur) return;
            const owmId = WL.wmoToOwmId(cur.weather_code);
            const night = Number(cur.is_day) === 0;
            root._updatePlaceLight(pid, {
                temp: Number(cur.temperature_2m),
                icon: WL.iconFor(owmId, night),
                id: owmId,
                isNight: night
            });
        }, null);
    }

    function _updatePlaceLight(placeId, cur) {
        const idx = root._findPlaceIndex(placeId);
        if (idx < 0 || !cur) return;
        let next = root.places.slice();
        next[idx] = Object.assign({}, next[idx], {
            light: {
                temp: cur.temp,
                icon: cur.icon,
                id: cur.id,
                isNight: Boolean(cur.isNight)
            }
        });
        root.places = next;
    }

    // ── Location resolution (IP + BigDataCloud reverse geocode) ─────────
    function _resolveCurrentLocation() {
        if (root._locationResolving) return;
        root._locationResolving = true;
        const gen = root._genOf("here");

        root._enqueue("here:ip", "https://ipinfo.io/json", "here", gen, function(info) {
            root._locationResolving = false;
            if (info && info.loc) {
                const parts = String(info.loc).split(",");
                const lat = parseFloat(parts[0]);
                const lon = parseFloat(parts[1]);
                if (!isNaN(lat) && !isNaN(lon)) {
                    root._applyHereCoords(lat, lon, info.city || "", info.region || "", info.country || "");
                    return;
                }
            }
            root._resolveLocationFallback(gen);
        }, function() {
            root._locationResolving = false;
            root._resolveLocationFallback(gen);
        });
    }

    function _resolveLocationFallback(gen) {
        root._enqueue("here:ip2", "http://ip-api.com/json/", "here", gen, function(info) {
            if (info && info.status === "success") {
                root._applyHereCoords(Number(info.lat), Number(info.lon), info.city || "", info.regionName || "", info.countryCode || "");
            }
        }, null);
    }

    function _applyHereCoords(lat, lon, city, region, country) {
        let idx = root._findPlaceIndex("here");
        let next = root.places.slice();
        const entry = {
            id: "here",
            kind: "location",
            name: city || Translation.tr("My location"),
            region: region || "",
            state: region || "",
            country: country || "",
            lat: lat,
            lon: lon,
            light: idx >= 0 ? next[idx].light : null
        };
        if (idx >= 0) {
            next[idx] = entry;
        } else {
            next.unshift(entry);
        }
        root.places = next;
        if (root.selectedId.length === 0) root.selectedId = "here";
        root._scheduleSaveState();

        // Reverse geocode for nicer localized city name
        const lang = root._shortLang();
        const revUrl = "https://api.bigdatacloud.net/data/reverse-geocode-client?latitude="
            + lat.toFixed(4) + "&longitude=" + lon.toFixed(4) + "&localityLanguage=" + lang;
        root._enqueue("here:rev", revUrl, "here", root._genOf("here"), function(geo) {
            const name = geo.city || geo.locality || geo.principalSubdivision || "";
            const st = geo.principalSubdivision || "";
            const cc = geo.countryCode || "";
            if (name.length > 0) {
                const i = root._findPlaceIndex("here");
                if (i >= 0) {
                    let arr = root.places.slice();
                    arr[i] = Object.assign({}, arr[i], { name: name, region: st, state: st, country: cc });
                    root.places = arr;
                    root._scheduleSaveState();
                }
            }
        }, null);

        if (root.selectedId === "here") {
            root._fetchPlaceFull(entry);
        } else {
            root._fetchPlaceLight(entry);
        }
    }

    // ── Public actions ──────────────────────────────────────────────────
    function select(placeId) {
        const p = root._findPlace(placeId);
        if (!p) return;
        root.selectedId = p.id;
        root._syncSelected();
        root._scheduleSaveState();

        const minAgeMs = Math.max(10, Number(root.settings.refreshMinutes || 15)) * 60000;
        const b = root._cache[p.id];
        if (p.id === "here" && p.lat === 0 && p.lon === 0) {
            root._resolveCurrentLocation();
        } else if (!b || !b.fetchedAt || (Date.now() - b.fetchedAt) >= minAgeMs || !b.air) {
            root._fetchPlaceFull(p);
        }
    }

    function refresh(force) {
        if (root.rateLimited) return;
        const sel = root._findPlace(root.selectedId);
        const now = Date.now();
        const minCooldown = force ? 10000 : (Math.max(10, Number(root.settings.refreshMinutes || 15)) * 60000);

        if (sel) {
            if (sel.id === "here" && sel.lat === 0 && sel.lon === 0) {
                root._resolveCurrentLocation();
            } else {
                const b = root._cache[sel.id];
                if (!b || !b.fetchedAt || (now - b.fetchedAt) >= minCooldown) {
                    root._bumpGen(sel.id);
                    root._fetchPlaceFull(sel);
                }
            }
        }
        for (let i = 0; i < root.places.length; i++) {
            const p = root.places[i];
            if (p.id === root.selectedId) continue;
            if (p.lat === 0 && p.lon === 0) continue;
            const pb = root._cache[p.id];
            if (!pb || !pb.fetchedAt || (now - pb.fetchedAt) >= minCooldown) {
                root._fetchPlaceLight(p);
            }
        }
    }

    // ── City search (Open-Meteo Geocoding, debounced 350 ms) ────────────
    Timer {
        id: searchDebounceTimer
        interval: 350
        repeat: false
        onTriggered: root._executeSearch(root._pendingSearchQuery)
    }

    function search(query) {
        const q = String(query || "").trim();
        root._pendingSearchQuery = q;
        if (root._searchXhr) {
            try { root._searchXhr.abort(); } catch (e) {}
            root._searchXhr = null;
        }
        if (q.length < 2) {
            searchDebounceTimer.stop();
            root.searchState = { query: q, busy: false, results: [], error: "" };
            return;
        }
        root.searchState = { query: q, busy: true, results: root.searchState.results, error: "" };
        searchDebounceTimer.restart();
    }

    function _executeSearch(q) {
        if (q.length < 2) return;
        const lang = root._shortLang();
        const url = "https://geocoding-api.open-meteo.com/v1/search?name="
            + encodeURIComponent(q) + "&count=5&language=" + encodeURIComponent(lang) + "&format=json";
        const xhr = new XMLHttpRequest();
        root._searchXhr = xhr;
        root.sessionCalls += 1;

        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (root._searchXhr !== xhr) return;
            root._searchXhr = null;
            if (xhr.status === 200) {
                try {
                    const parsed = JSON.parse(xhr.responseText);
                    const raw = parsed.results || [];
                    const list = raw.map(r => ({
                        name: String(r.name || ""),
                        state: String(r.admin1 || ""),
                        country: String(r.country_code || r.country || ""),
                        region: [r.admin1, r.country_code || r.country].filter(Boolean).join(", "),
                        lat: Number(r.latitude || 0),
                        lon: Number(r.longitude || 0)
                    }));
                    root.searchState = { query: q, busy: false, results: list, error: "" };
                } catch (e) {
                    root.searchState = { query: q, busy: false, results: [], error: "Parse error" };
                }
            } else {
                root.searchState = { query: q, busy: false, results: [], error: "Search failed (" + xhr.status + ")" };
            }
        };
        xhr.open("GET", url);
        xhr.send();
    }

    function hasPlaceCoords(lat, lon) {
        const rLat = Math.round(Number(lat) * 100);
        const rLon = Math.round(Number(lon) * 100);
        for (let i = 0; i < root.places.length; i++) {
            const p = root.places[i];
            if (Math.round(p.lat * 100) === rLat && Math.round(p.lon * 100) === rLon) {
                return p.id;
            }
        }
        return "";
    }

    function addPlace(result) {
        if (!result) return "";
        const existing = root.hasPlaceCoords(result.lat, result.lon);
        if (existing.length > 0) {
            root.select(existing);
            return existing;
        }
        if (root.places.length >= 10) return "";
        const id = "p_" + Date.now() + "_" + Math.floor(Math.random() * 1000);
        const entry = {
            id: id,
            kind: "fixed",
            name: String(result.name || "Place"),
            region: String(result.region || result.state || ""),
            state: String(result.state || ""),
            country: String(result.country || ""),
            lat: Number(result.lat || 0),
            lon: Number(result.lon || 0),
            light: null
        };
        let next = root.places.slice();
        next.push(entry);
        root.places = next;
        root.selectedId = id;
        root._syncSelected();
        root._scheduleSaveState();
        root._fetchPlaceFull(entry);
        return id;
    }

    function renamePlace(placeId, newName) {
        const trimmed = String(newName || "").trim();
        if (trimmed.length === 0) return;
        const idx = root._findPlaceIndex(placeId);
        if (idx < 0) return;
        let next = root.places.slice();
        next[idx] = Object.assign({}, next[idx], { name: trimmed });
        root.places = next;
        root._scheduleSaveState();
    }

    function removePlace(placeId) {
        if (placeId === "here") {
            root.setUseLocation(false);
            return;
        }
        const idx = root._findPlaceIndex(placeId);
        if (idx < 0) return;
        root._bumpGen(placeId);
        let next = root.places.slice();
        next.splice(idx, 1);
        root.places = next;
        delete root._cache[placeId];
        if (root.selectedId === placeId) {
            root.selectedId = next.length > 0 ? next[Math.min(idx, next.length - 1)].id : "";
            root._syncSelected();
            if (root.selectedId.length > 0 && !root.selected) {
                const p = root._findPlace(root.selectedId);
                if (p) root._fetchPlaceFull(p);
            }
        }
        root._scheduleSaveState();
        root._scheduleSaveCache();
    }

    function movePlace(placeId, delta) {
        const idx = root._findPlaceIndex(placeId);
        if (idx < 0) return;
        const target = idx + delta;
        if (target < 0 || target >= root.places.length) return;
        // Keep "here" pinned at index 0
        if (root.places[idx].kind === "location" || root.places[target].kind === "location") return;
        let next = root.places.slice();
        const tmp = next[idx];
        next[idx] = next[target];
        next[target] = tmp;
        root.places = next;
        root._scheduleSaveState();
    }

    // ── Settings setters (never trigger network for unit changes) ───────
    function setUnit(kind, value) {
        const u = Object.assign({}, root.settings.units);
        u[kind] = value;
        root.settings = Object.assign({}, root.settings, { units: u });
        root._scheduleSaveState();
    }

    function setRefreshMinutes(n) {
        const clamped = Math.max(10, Math.round(Number(n || 15)));
        root.settings = Object.assign({}, root.settings, { refreshMinutes: clamped });
        root._scheduleSaveState();
    }

    function setUseLocation(enabled) {
        const b = Boolean(enabled);
        root.settings = Object.assign({}, root.settings, { useLocation: b });
        if (b) {
            if (root._findPlaceIndex("here") < 0 && root.places.length < 10) {
                let next = root.places.slice();
                next.unshift({
                    id: "here",
                    kind: "location",
                    name: "",
                    region: "",
                    state: "",
                    country: "",
                    lat: 0,
                    lon: 0,
                    light: null
                });
                root.places = next;
                root.selectedId = "here";
                root._syncSelected();
            }
            root._resolveCurrentLocation();
        } else {
            const idx = root._findPlaceIndex("here");
            if (idx >= 0) {
                root._bumpGen("here");
                let next = root.places.slice();
                next.splice(idx, 1);
                root.places = next;
                delete root._cache["here"];
                if (root.selectedId === "here") {
                    root.selectedId = next.length > 0 ? next[0].id : "";
                    root._syncSelected();
                }
                root._scheduleSaveCache();
            }
        }
        root._scheduleSaveState();
    }

    function setFollowLanguage(enabled) {
        root.settings = Object.assign({}, root.settings, { followShellLanguage: Boolean(enabled) });
        root._scheduleSaveState();
    }

    function setMap(key, value) {
        const m = Object.assign({}, root.settings.map);
        m[key] = value;
        root.settings = Object.assign({}, root.settings, { map: m });
        root._scheduleSaveState();
    }

    function setForecastMetric(metric) {
        root.settings = Object.assign({}, root.settings, { forecastMetric: String(metric || "temp") });
        root._scheduleSaveState();
    }

    function setPage(pageId) {
        root.currentPage = String(pageId || "overview");
        root._scheduleSaveState();
    }

    function setRailExpanded(expanded) {
        root.railExpanded = Boolean(expanded);
        root._scheduleSaveState();
    }

    // ── Optional OpenWeather API key (for Map weather layers) ───────────
    function setApiKey(key) {
        const trimmed = String(key || "").trim();
        root.authError = false;
        root.keyCheckState = trimmed.length > 0 ? "unchecked" : "unchecked";
        KeyringStorage.setNestedField(["apiKeys", "openweather"], trimmed);
    }

    function testApiKey(candidateKey) {
        const key = String(candidateKey !== undefined ? candidateKey : root.apiKey).trim();
        if (key.length === 0) {
            root.keyCheckState = "unchecked";
            root.keyTested(false, 0);
            return;
        }
        root.keyCheckState = "checking";
        root.sessionCalls += 1;
        const xhr = new XMLHttpRequest();
        const url = "https://api.openweathermap.org/data/2.5/weather?lat=0&lon=0&appid=" + encodeURIComponent(key);
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            const ok = xhr.status === 200;
            root.keyCheckState = ok ? "valid" : "invalid";
            if (xhr.status === 401) {
                root.authError = true;
            } else if (ok) {
                root.authError = false;
            }
            root.keyTested(ok, xhr.status);
        };
        xhr.open("GET", url);
        xhr.send();
    }

    function clearCache() {
        root._cache = {};
        let next = root.places.map(p => Object.assign({}, p, { light: null }));
        root.places = next;
        root.selected = null;
        root.offline = false;
        cacheFile.setText("{}");
    }

    function cacheSizeEstimateKb() {
        try {
            return Math.max(0, Math.round(JSON.stringify(root._cache).length / 1024));
        } catch (e) {
            return 0;
        }
    }
}
