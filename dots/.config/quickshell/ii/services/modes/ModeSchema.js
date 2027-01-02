.pragma library

// Shared shape of mode / routine definitions stored in
// Config.options.modes.modes and Config.options.modes.routines.
//
// Everything that reads a definition goes through normalizeMode() so the rest
// of the engine can assume every field exists and has the right type.
// JsonAdapter hands back QML sequences rather than JS arrays, so arrays are
// always rebuilt with Array.from before being touched.

var SCHEMA_VERSION = 1;
var HISTORY_MAX = 200;

// Trigger types whose watcher exists. Anything else evaluates as unsatisfied
// (and is reported once).
var CONDITION_SOURCES = {
    schedule: "conditions/ScheduleCondition.qml",
    app: "conditions/AppCondition.qml",
    process: "conditions/ProcessCondition.qml",
    game: "conditions/GameCondition.qml",
    battery: "conditions/BatteryCondition.qml",
    wifi: "conditions/WifiCondition.qml",
    bluetooth: "conditions/BluetoothCondition.qml",
    monitors: "conditions/MonitorsCondition.qml",
    fullscreen: "conditions/FullscreenCondition.qml",
    locked: "conditions/LockedCondition.qml",
    modeActive: "conditions/ModeActiveCondition.qml",
    audioDevice: "conditions/AudioDeviceCondition.qml",
    idle: "conditions/IdleCondition.qml",
    workspace: "conditions/WorkspaceCondition.qml",
    media: "conditions/MediaCondition.qml",
    deviceInUse: "conditions/DeviceInUseCondition.qml",
    discordVoice: "conditions/DiscordVoiceCondition.qml",
    phone: "conditions/PhoneCondition.qml",
    pomodoro: "conditions/PomodoroCondition.qml",
    calendar: "conditions/CalendarCondition.qml",
    resource: "conditions/ResourceCondition.qml",
    vpn: "conditions/VpnCondition.qml",
    lid: "conditions/LidCondition.qml",
    weather: "conditions/WeatherCondition.qml",
    keyboardLayout: "conditions/KeyboardLayoutCondition.qml",
    updates: "conditions/UpdatesCondition.qml",
    notification: "conditions/NotificationCondition.qml",
    alarm: "conditions/AlarmCondition.qml",
    alarmSoon: "conditions/AlarmSoonCondition.qml",
    bedtime: "conditions/BedtimeCondition.qml",
    timerDone: "conditions/TimerDoneCondition.qml",
    phoneAlarm: "conditions/PhoneAlarmCondition.qml",
    pomodoroLap: "conditions/PomodoroLapCondition.qml",
    shortcut: "conditions/ShortcutCondition.qml",
    vitalsSleep: "conditions/VitalsSleepCondition.qml",
    vitalsEnergy: "conditions/VitalsEnergyCondition.qml",
    vitalsStepGoal: "conditions/VitalsStepGoalCondition.qml"
};

// Milliseconds a trigger's verdict must hold before the watcher commits it.
// Only sources that flap by nature wait: a workspace scroll passes through
// several workspaces, a track change pauses the player for a moment, a
// Wi-Fi roam drops and reconnects. Everything else — clocks, the lock
// screen, shortcuts, thresholds with their own hysteresis — commits at once.
var SETTLE_MS = {
    workspace: 400,
    app: 400,
    fullscreen: 400,
    media: 800,
    audioDevice: 800,
    deviceInUse: 800,
    bluetooth: 800,
    wifi: 1500,
    monitors: 1500
};

// How long a game trigger keeps counting once the game is gone, unless the
// trigger sets `offSec`: long enough to survive a crash-restart or loading
// into a launcher, and an alt-tab to a chat for "focused".
function gameOffSec(t) {
    if (t && t.offSec !== null && t.offSec !== undefined && isFinite(Number(t.offSec)))
        return Math.max(0, Math.round(Number(t.offSec)));
    return t && t.when === "focused" ? 5 : 30;
}

function settleMs(type) {
    return SETTLE_MS[type] ?? 0;
}

// Sources that go false for a moment and come straight back: an app
// restarting, a player between tracks, headphones reconnecting. A mode or
// routine held by one of them waits the grace period (modes.graceSec) before
// it ends. Everything else is clear-cut — a schedule, the charger, the lid —
// and ends it at once. `game` is absent on purpose: its trigger has its own
// delay (`offSec`, gameOffSec()).
var GRACE_TYPES = {
    app: true,
    process: true,
    fullscreen: true,
    workspace: true,
    media: true,
    audioDevice: true,
    deviceInUse: true,
    bluetooth: true,
    discordVoice: true,
    phone: true
};

function hasGrace(type) {
    return GRACE_TYPES[type] === true;
}

// Editor metadata per trigger type: label, icon, group in the "add
// condition" menu and which parameter form the editor row shows. Every
// trigger also accepts `not: true`, which flips its verdict ("Zoom is not
// running" is how "when X closes" is said), and `forSec`.
var TRIGGER_GROUPS = {
    time: "Time",
    windows: "Apps & windows",
    you: "What you're doing",
    system: "Power & system",
    connectivity: "Connectivity & devices",
    outside: "Outside",
    automation: "Automation",
    events: "Moments"
};

var TRIGGER_TYPES = {
    schedule: { label: "Schedule", icon: "schedule", editor: "schedule", group: "time" },
    calendar: { label: "Calendar event", icon: "event", editor: "calendar", group: "time" },
    alarmSoon: { label: "Alarm coming up", icon: "alarm", editor: "alarmSoon", group: "time" },
    bedtime: { label: "Bedtime", icon: "bedtime", editor: "bedtime", group: "time" },
    app: { label: "App", icon: "apps", editor: "app", group: "windows" },
    process: { label: "Program running", icon: "terminal", editor: "process", group: "windows" },
    game: { label: "Game", icon: "sports_esports", editor: "game", group: "windows" },
    fullscreen: { label: "Fullscreen window", icon: "fullscreen", editor: "none", group: "windows" },
    workspace: { label: "Workspace", icon: "grid_view", editor: "workspace", group: "windows" },
    idle: { label: "Away from the keyboard", icon: "hourglass_empty", editor: "idle", group: "you" },
    locked: { label: "Screen locked", icon: "lock", editor: "locked", group: "you" },
    lid: { label: "Laptop lid", icon: "laptop", editor: "lid", group: "you" },
    media: { label: "Media playing", icon: "music_note", editor: "media", group: "you" },
    deviceInUse: { label: "Mic, camera or screen in use", icon: "videocam", editor: "deviceInUse", group: "you" },
    discordVoice: { label: "Discord voice call", icon: "headset_mic", editor: "none", group: "you" },
    pomodoro: { label: "Pomodoro timer", icon: "timer", editor: "pomodoro", group: "you" },
    // ii Vitals, read after the fact from what the phone synced (every 10 min).
    vitalsSleep: { label: "Last night's sleep", icon: "bedtime", editor: "vitals", group: "you" },
    vitalsEnergy: { label: "Energy score", icon: "bolt", editor: "vitals", group: "you" },
    vitalsStepGoal: { label: "Step goal reached", icon: "directions_walk", editor: "vitals", group: "you" },
    battery: { label: "Battery", icon: "battery_5_bar", editor: "battery", group: "system" },
    resource: { label: "CPU, GPU, memory or disk", icon: "memory", editor: "resource", group: "system" },
    keyboardLayout: { label: "Keyboard layout", icon: "keyboard", editor: "keyboardLayout", group: "system" },
    updates: { label: "Updates pending", icon: "system_update", editor: "updates", group: "system" },
    wifi: { label: "Wi-Fi", icon: "wifi", editor: "wifi", group: "connectivity" },
    vpn: { label: "VPN or Tailscale", icon: "vpn_lock", editor: "vpn", group: "connectivity" },
    bluetooth: { label: "Bluetooth", icon: "bluetooth", editor: "bluetooth", group: "connectivity" },
    phone: { label: "Phone", icon: "smartphone", editor: "phone", group: "connectivity" },
    monitors: { label: "Monitors", icon: "monitor", editor: "monitors", group: "connectivity" },
    audioDevice: { label: "Audio device", icon: "headphones", editor: "audioDevice", group: "connectivity" },
    weather: { label: "Weather", icon: "partly_cloudy_day", editor: "weather", group: "outside" },
    modeActive: { label: "Mode active", icon: "tune", editor: "modeActive", group: "automation", routineOnly: true },
    // Events: a moment rather than a state. They pulse, so only a "when"
    // routine (kind once) can use them.
    notification: { label: "A notification arrives", icon: "notifications_active", editor: "notification",
        group: "events", routineOnly: true, event: true },
    alarm: { label: "An alarm rings", icon: "alarm", editor: "alarm", group: "events", routineOnly: true, event: true },
    timerDone: { label: "A timer finishes", icon: "hourglass_bottom", editor: "none", group: "events", routineOnly: true, event: true },
    phoneAlarm: { label: "The phone's alarm rings", icon: "phone_android", editor: "none", group: "events",
        routineOnly: true, event: true },
    pomodoroLap: { label: "A Pomodoro lap ends", icon: "timer_off", editor: "pomodoroLap", group: "events",
        routineOnly: true, event: true },
    shortcut: { label: "A shortcut is pressed", icon: "keyboard_command_key", editor: "shortcut", group: "events",
        routineOnly: true, event: true }
};

function isEventTrigger(type) {
    return TRIGGER_TYPES[type]?.event === true;
}

// Global shortcut name for a shortcut trigger: the chosen name, else the
// owning routine's id; only what Hyprland accepts in a dispatcher arg.
function shortcutName(trigger, ownerId) {
    var raw = String((trigger && trigger.name) || ownerId || "routine");
    return slugify(raw);
}

// WWO weather codes (what the weather service stores in wCode) folded into
// the few kinds a condition can ask for.
function weatherKind(code) {
    var c = Number(code);
    if (c === 113)
        return "clear";
    if (c === 116 || c === 119 || c === 122)
        return "cloudy";
    if (c === 143 || c === 248 || c === 260)
        return "fog";
    if (c === 200 || c === 386 || c === 389 || c === 392 || c === 395)
        return "storm";
    var snow = [179, 182, 185, 227, 230, 317, 320, 323, 326, 329, 332, 335, 338, 350, 362, 365, 368, 371, 374, 377];
    if (snow.indexOf(c) !== -1)
        return "snow";
    if (c >= 176)
        return "rain";
    return "";
}

// Default launcher class patterns for game detection (GameDetector signal 1).
var GAME_LAUNCHER_PATTERNS = [
    "^steam_app_\\d+$",
    "^gamescope",
    "^(heroic|lutris|bottles|net\\.lutris\\.)",
    "^(minecraft|prism|modrinth)",
    "^omikuji",
    "^bedrock[- ]?on[- ]?linux",
    "^mcpelauncher",
    "^orion"
];

// Game stores / launchers whose own windows are not a game. steam.desktop is
// categorised "Game" and Big Picture is fullscreen + GPU-heavy, so without this
// merely opening Steam would count. Games themselves show up as steam_app_<id>
// (or their own class), which none of these match. Skips the desktop-category
// and GPU signals only; GAME_LAUNCHER_PATTERNS and the user's list still win.
var GAME_CLIENT_PATTERNS = [
    "^steam$",
    "^steamwebhelper$",
    "^steam-runtime",
    "^steam_proton$"
];

// Emulator front-ends that are one window for both the library and the game.
// Such a window is a client until its title says a game is loaded. Ryujinx:
// idle "Ryujinx 1.3.3+hash", playing "Ryujinx 1.3.3+hash - Name (0100…16 hex) (64-bit)".
var GAME_CLIENT_TITLE_RULES = [
    { cls: "^ryujinx$", playing: " - .+ \\([0-9a-f]{16}\\) \\((32|64)-bit\\)$" }
];

// The exact option set the Game Mode quick toggle writes
// (modules/common/models/quickToggles/GameModeToggle.qml). Kept identical so
// the Gaming preset and the toggle cannot drift apart.
var GAME_MODE_OPTIONS = {
    "animations:enabled": 0,
    "decoration:shadow:enabled": 0,
    "decoration:blur:enabled": 0,
    "general:gaps_in": 0,
    "general:gaps_out": 0,
    "general:border_size": 1,
    "decoration:rounding": 0,
    // Irrelevant with rounding 0, but 0 is out of range (min 1, 2 before 0.57)
    "decoration:rounding_power": 2,
    "general:allow_tearing": 1
};
// The gaming mode's too: it can pause a game, and Hyprland would offer to close it for not answering.
var GAMING_MODE_OPTIONS = Object.assign({ "misc:enable_anr_dialog": 0 }, GAME_MODE_OPTIONS);
var GAME_MODE_RULE_MARKER = "shell:game-mode-opaque";
var GAME_MODE_RULE = 'hl.window_rule({name="' + GAME_MODE_RULE_MARKER + '",match={class=".*"},'
    + 'opacity="1.0 override 1.0 override 1.0 override",opaque=true})';

// Named option sets for the `hyprland` action's preset chips.
var HYPRLAND_PRESETS = {
    animations: { "animations:enabled": 0 },
    blur: { "decoration:blur:enabled": 0 },
    shadows: { "decoration:shadow:enabled": 0 },
    gaps: { "general:gaps_in": 0, "general:gaps_out": 0 },
    rounding: { "decoration:rounding": 0, "decoration:rounding_power": 2 },
    tearing: { "general:allow_tearing": 1 },
    // A window rule rather than options: see HYPRLAND_PRESET_RULES.
    transparency: {}
};

// Presets carried as window rules, added while the action runs and removed by
// their marker afterwards. `transparency` makes every window opaque, over the
// per-app opacity rules, the way Game Mode does (its own marker, so the two
// never remove each other's rule).
var OPAQUE_RULE_MARKER = "shell:routine-opaque";
var HYPRLAND_PRESET_RULES = {
    transparency: { marker: OPAQUE_RULE_MARKER,
        line: 'hl.window_rule({name="' + OPAQUE_RULE_MARKER + '",match={class=".*"},'
            + 'opacity="1.0 override 1.0 override 1.0 override",opaque=true})' }
};

function isArrayLike(value) {
    return typeof value === "object" && value !== null && typeof value.length === "number";
}

function toArray(value) {
    if (value === undefined || value === null)
        return [];
    if (Array.isArray(value))
        return value.slice();
    if (isArrayLike(value))
        return Array.from(value);
    return [];
}

// Deep copy through JSON so nothing keeps a reference into the adapter.
function clone(value) {
    if (value === undefined)
        return undefined;
    return JSON.parse(JSON.stringify(value));
}

function slugify(text) {
    return String(text || "")
        .toLowerCase()
        .normalize("NFD").replace(/[\u0300-\u036f]/g, "")
        .replace(/[^a-z0-9]+/g, "-")
        .replace(/^-+|-+$/g, "") || "mode";
}

function uniqueId(base, taken) {
    var id = base;
    var n = 2;
    while (taken.indexOf(id) !== -1) {
        id = base + "-" + n;
        n += 1;
    }
    return id;
}

function stringList(value) {
    return toArray(value)
        .map(function (x) { return String(x); })
        .filter(function (x) { return x.length > 0; });
}

function optionalBool(value) {
    return typeof value === "boolean" ? value : null;
}

function optionalInt(value, min, max) {
    if (value === null || value === undefined || value === "")
        return null;
    var n = Number(value);
    if (!isFinite(n))
        return null;
    return Math.max(min, Math.min(max, Math.round(n)));
}

var MAX_DURATION_SEC = 86400;

function durationSec(value) {
    var n = Number(value);
    if (!isFinite(n) || n <= 0)
        return 0;
    return Math.min(MAX_DURATION_SEC, Math.round(n));
}

// Every trigger also accepts `forSec`: the verdict must hold that long
// before it counts ("idle for 10 min", "in a game for 5 min").
function normalizeTrigger(raw) {
    var t = (raw && typeof raw === "object") ? clone(raw) : {};
    t.type = typeof t.type === "string" ? t.type : "";
    t.not = t.not === true;
    t.forSec = durationSec(t.forSec);
    switch (t.type) {
    case "schedule":
        t.from = validTime(t.from) ? t.from : "22:00";
        t.to = validTime(t.to) ? t.to : "07:00";
        var days = toArray(t.days).map(Number).filter(function (d) { return d >= 1 && d <= 7; });
        t.days = days.length ? days : [1, 2, 3, 4, 5, 6, 7];
        break;
    case "app":
        t.classes = stringList(t.classes);
        t.title = typeof t.title === "string" ? t.title.trim() : "";
        t.when = t.when === "focused" ? "focused" : "running";
        break;
    case "process":
        t.names = stringList(t.names);
        break;
    case "game":
        t.when = t.when === "focused" ? "focused" : "running";
        // Seconds it keeps counting after the game is gone (null: the default).
        t.offSec = optionalInt(t.offSec, 0, 3600);
        break;
    case "battery":
        t.below = optionalInt(t.below, 0, 100);
        t.above = optionalInt(t.above, 0, 100);
        t.pluggedIn = optionalBool(t.pluggedIn);
        break;
    case "wifi":
        t.ssids = stringList(t.ssids);
        t.connected = t.connected !== false;
        t.ethernet = optionalBool(t.ethernet);
        break;
    case "bluetooth":
        t.devices = stringList(t.devices).map(function (a) { return a.toUpperCase(); });
        t.connected = t.connected !== false;
        break;
    case "monitors":
        t.count = optionalInt(t.count, 1, 16) || 2;
        t.names = stringList(t.names);
        break;
    case "locked":
        t.is = t.is !== false;
        break;
    case "modeActive":
        t.id = typeof t.id === "string" ? t.id : "";
        break;
    case "audioDevice":
        t.match = typeof t.match === "string" ? t.match : "";
        t.kind = t.kind === "source" ? "source" : "sink";
        break;
    case "idle":
        t.sec = Math.max(5, durationSec(t.sec) || 300);
        t.ignoreInhibitors = t.ignoreInhibitors === true;
        break;
    case "workspace":
        t.names = stringList(t.names);
        t.special = t.special === true;
        break;
    case "media":
        t.playing = t.playing !== false;
        t.player = typeof t.player === "string" ? t.player.trim() : "";
        break;
    case "deviceInUse":
        t.what = ["mic", "camera", "screen"].indexOf(t.what) !== -1 ? t.what : "mic";
        break;
    case "phone":
        t.reachable = t.reachable !== false;
        t.batteryBelow = optionalInt(t.batteryBelow, 1, 100);
        t.batteryAbove = optionalInt(t.batteryAbove, 0, 99);
        // What the phone itself reports over ii tools; "any" ignores it.
        t.charging = ["any", "yes", "no"].indexOf(t.charging) !== -1 ? t.charging : "any";
        t.dnd = ["any", "on", "off"].indexOf(t.dnd) !== -1 ? t.dnd : "any";
        t.call = ["any", "yes", "no"].indexOf(t.call) !== -1 ? t.call : "any";
        t.ringer = ["any", "normal", "vibrate", "silent"].indexOf(t.ringer) !== -1 ? t.ringer : "any";
        t.net = ["any", "wifi", "cellular", "none"].indexOf(t.net) !== -1 ? t.net : "any";
        break;
    case "pomodoro":
        t.phase = ["focus", "break", "any"].indexOf(t.phase) !== -1 ? t.phase : "any";
        break;
    case "calendar":
        t.match = typeof t.match === "string" ? t.match.trim() : "";
        break;
    case "resource":
        t.metric = RESOURCE_METRICS.indexOf(t.metric) !== -1 ? t.metric : "cpuUsage";
        t.above = optionalInt(t.above, 0, 1000);
        t.below = optionalInt(t.below, 0, 1000);
        if (t.above === null && t.below === null)
            t.above = 80;
        break;
    case "vpn":
        t.kind = t.kind === "tailscale" ? "tailscale" : "vpn";
        t.connected = t.connected !== false;
        break;
    case "lid":
        t.closed = t.closed !== false;
        break;
    case "weather":
        t.kind = WEATHER_KINDS.indexOf(t.kind) !== -1 ? t.kind : "any";
        t.tempBelow = optionalInt(t.tempBelow, -100, 150);
        t.tempAbove = optionalInt(t.tempAbove, -100, 150);
        break;
    case "keyboardLayout":
        t.code = typeof t.code === "string" ? t.code.trim().toLowerCase() : "";
        break;
    case "updates":
        t.atLeast = Math.max(1, optionalInt(t.atLeast, 1, 10000) || 1);
        break;
    case "notification":
        t.app = typeof t.app === "string" ? t.app.trim() : "";
        t.text = typeof t.text === "string" ? t.text.trim() : "";
        break;
    case "pomodoroLap":
        t.lap = ["focusEnd", "breakEnd", "any"].indexOf(t.lap) !== -1 ? t.lap : "any";
        break;
    case "alarm":
        t.event = ["ringing", "dismissed", "snoozed", "missed"].indexOf(t.event) !== -1 ? t.event : "ringing";
        break;
    case "alarmSoon":
        t.source = ["pc", "phone", "any"].indexOf(t.source) !== -1 ? t.source : "any";
        t.minutes = Math.max(1, Math.min(1440, optionalInt(t.minutes, 1, 1440) || 60));
        break;
    case "bedtime":
        t.phase = ["windDown", "bedtime", "either"].indexOf(t.phase) !== -1 ? t.phase : "either";
        break;
    case "shortcut":
        t.name = typeof t.name === "string" && t.name.trim().length ? slugify(t.name) : "";
        break;
    case "vitalsSleep":
        // `below` / `above` are minutes for the duration, points for the score.
        t.metric = t.metric === "score" ? "score" : "duration";
        t.below = optionalInt(t.below, 0, t.metric === "score" ? 100 : 1440);
        t.above = optionalInt(t.above, 0, t.metric === "score" ? 100 : 1440);
        if (t.below === null && t.above === null)
            t.below = t.metric === "score" ? 60 : 360;
        break;
    case "vitalsEnergy":
        t.below = optionalInt(t.below, 0, 100);
        t.above = optionalInt(t.above, 0, 100);
        if (t.below === null && t.above === null)
            t.below = 50;
        break;
    }
    // A pulse is a moment; holding it for a while makes no sense.
    if (isEventTrigger(t.type))
        t.forSec = 0;
    return t;
}

var RESOURCE_METRICS = ["cpuUsage", "cpuTemp", "gpuUsage", "gpuTemp", "memory", "swap", "disk"];
var WEATHER_KINDS = ["any", "clear", "cloudy", "fog", "rain", "snow", "storm"];

// Class patterns: a plain name matches exactly (case-insensitive); anything
// containing regex metacharacters is taken as a regex.
function classRegex(text) {
    var s = String(text || "").trim();
    if (!s.length)
        return null;
    try {
        if (/[\\^$.*+?()\[\]{}|]/.test(s))
            return new RegExp(s, "i");
        return new RegExp("^" + s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "$", "i");
    } catch (e) {
        return null;
    }
}

function classRegexes(list) {
    return toArray(list).map(classRegex).filter(function (r) { return r !== null; });
}

// Hyprland client JSON carries both `class` and `initialClass`; match
// either. With `titleRegex` the title has to match as well (or alone, when
// there are no class patterns).
function windowMatches(win, regexes, titleRegex) {
    if (!win)
        return false;
    if (titleRegex && !titleRegex.test(String(win.title || "")))
        return false;
    if (regexes.length === 0)
        return !!titleRegex;
    var a = String(win.initialClass || "");
    var b = String(win["class"] || "");
    for (var i = 0; i < regexes.length; ++i) {
        if ((a.length && regexes[i].test(a)) || (b.length && regexes[i].test(b)))
            return true;
    }
    return false;
}

// Title patterns: plain text matches anywhere (case-insensitive); anything
// with regex metacharacters is a regex.
function titleRegex(text) {
    var s = String(text || "").trim();
    if (!s.length)
        return null;
    try {
        if (/[\\^$.*+?()\[\]{}|]/.test(s))
            return new RegExp(s, "i");
        return new RegExp(s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i");
    } catch (e) {
        return null;
    }
}

// `revert: false` keeps an action's effect when its owner ends (routines
// offer it per action); absent means revert like everything else.
// `delaySec` holds the action — and everything below it — that long after
// the previous step; a `wait` action is the same pause as a row of its own.
function normalizeAction(raw) {
    var a = (raw && typeof raw === "object") ? clone(raw) : {};
    a.type = typeof a.type === "string" ? a.type : "";
    if (a.value === undefined)
        a.value = null;
    if (typeof a.revert !== "boolean")
        delete a.revert;
    var delay = durationSec(a.delaySec);
    if (delay > 0)
        a.delaySec = delay;
    else
        delete a.delaySec;
    if (a.type === "wait")
        a.value = Math.max(1, durationSec(a.value) || 60);
    return a;
}

// Seconds an action holds the sequence before it runs (its own delay, or
// the length of a wait step).
function actionPauseSec(action) {
    if (!action)
        return 0;
    if (action.type === "wait")
        return durationSec(action.value);
    return durationSec(action.delaySec);
}

// Total time from start to the last action, for the editor's summary.
function sequenceSpanSec(actions) {
    var total = 0;
    toArray(actions).forEach(function (a) { total += actionPauseSec(a); });
    return total;
}

function normalizeMode(raw) {
    var m = (raw && typeof raw === "object") ? clone(raw) : {};
    m.id = typeof m.id === "string" && m.id.length ? m.id : slugify(m.name);
    m.name = typeof m.name === "string" && m.name.length ? m.name : m.id;
    m.icon = typeof m.icon === "string" && m.icon.length ? m.icon : "tune";
    m.color = typeof m.color === "string" ? m.color : "";
    m.preset = m.preset === true;
    m.auto = m.auto === true;
    // Banner when it starts; the end half lives in m.end.notify.
    m.notify = m.notify !== false;
    m.match = m.match === "all" ? "all" : "any";
    m.triggers = toArray(m.triggers).map(normalizeTrigger).filter(function (t) { return t.type.length > 0; });
    m.actions = toArray(m.actions).map(normalizeAction).filter(function (a) { return a.type.length > 0; });
    var end = (m.end && typeof m.end === "object") ? m.end : {};
    m.end = {
        revert: end.revert !== false,
        strict: end.strict === true,
        autoOffMin: Math.max(0, Number(end.autoOffMin) || 0),
        notify: end.notify !== false
    };
    return m;
}

function normalizeModes(rawList) {
    var taken = [];
    return toArray(rawList).map(function (raw) {
        var m = normalizeMode(raw);
        m.id = uniqueId(m.id, taken);
        taken.push(m.id);
        return m;
    });
}

// Routines share the trigger/action vocabulary but are not exclusive.
//  - kind "while": applies on true, reverts on false (same grace as modes)
//  - kind "once":  fires on the false→true edge, never reverts, honours cooldownSec
//                   (and, with catchUp, on a schedule window it missed)
function normalizeRoutine(raw) {
    var r = (raw && typeof raw === "object") ? clone(raw) : {};
    r.id = typeof r.id === "string" && r.id.length ? r.id : slugify(r.name);
    r.name = typeof r.name === "string" && r.name.length ? r.name : r.id;
    r.icon = typeof r.icon === "string" && r.icon.length ? r.icon : "bolt";
    r.color = typeof r.color === "string" ? r.color : "";
    r.preset = r.preset === true;
    r.template = typeof r.template === "string" ? r.template : "";
    r.enabled = r.enabled !== false;
    r.kind = r.kind === "once" ? "once" : "while";
    r.match = r.match === "all" ? "all" : "any";
    r.cooldownSec = Math.max(0, Number(r.cooldownSec) || 0);
    // `once` routines on a schedule: run when the shell finds the window
    // already open and the routine has not run in it (off or asleep at its start).
    r.catchUp = r.kind === "once" && r.catchUp === true;
    r.notify = r.notify !== false;
    r.triggers = toArray(r.triggers).map(normalizeTrigger).filter(function (t) { return t.type.length > 0; });
    r.actions = toArray(r.actions).map(normalizeAction).filter(function (a) { return a.type.length > 0; });
    var end = (r.end && typeof r.end === "object") ? r.end : {};
    r.end = {
        revert: r.kind === "while" && end.revert !== false,
        strict: end.strict === true,
        // Split out of the single banner switch: definitions written before
        // the split take their end half from what they already had.
        notify: end.notify === undefined ? r.notify : end.notify !== false
    };
    return r;
}

function normalizeRoutines(rawList) {
    var taken = [];
    return toArray(rawList).map(function (raw) {
        var r = normalizeRoutine(raw);
        r.id = uniqueId(r.id, taken);
        taken.push(r.id);
        return r;
    });
}

var SUN_TOKENS = ["sunrise", "sunset"];

function validTime(text) {
    return typeof text === "string"
        && (/^([01]\d|2[0-3]):[0-5]\d$/.test(text) || SUN_TOKENS.indexOf(text) !== -1);
}

// "HH:MM" (or "h:MM AM/PM", which the weather service may hand back) to
// minutes since midnight; -1 when unreadable.
function clockMinutes(text) {
    var m = /^\s*(\d{1,2}):(\d{2})\s*(AM|PM)?\s*$/i.exec(String(text || ""));
    if (!m)
        return -1;
    var h = Number(m[1]);
    if (m[3]) {
        h = h % 12;
        if (m[3].toUpperCase() === "PM")
            h += 12;
    }
    return h * 60 + Number(m[2]);
}

// `sun` is { sunrise, sunset } as clock text, for the tokens; without it a
// token does not resolve and the window is closed.
function timeToMinutes(text, sun) {
    if (SUN_TOKENS.indexOf(text) !== -1) {
        var t = sun ? clockMinutes(sun[text]) : -1;
        // The service's placeholder before any fetch.
        if (t === 0 && sun && clockMinutes(sun.sunrise) === 0 && clockMinutes(sun.sunset) === 0)
            return -1;
        return t;
    }
    return clockMinutes(text);
}

// ISO weekday, 1 = Monday … 7 = Sunday.
function isoDay(date) {
    return ((date.getDay() + 6) % 7) + 1;
}

// Whether `date` falls inside a schedule trigger. Overnight windows belong to
// the day they start on: 23:00–07:00 on Friday runs into Saturday morning.
function scheduleSatisfied(trigger, date, sun) {
    var from = timeToMinutes(trigger.from, sun);
    var to = timeToMinutes(trigger.to, sun);
    var now = date.getHours() * 60 + date.getMinutes();
    var days = toArray(trigger.days);
    if (from < 0 || to < 0 || from === to)
        return false;
    if (from < to)
        return now >= from && now < to && days.indexOf(isoDay(date)) !== -1;
    if (now >= from)
        return days.indexOf(isoDay(date)) !== -1;
    if (now < to) {
        var yesterday = new Date(date.getTime() - 86400000);
        return days.indexOf(isoDay(yesterday)) !== -1;
    }
    return false;
}

// Epoch ms of the moment the currently satisfied window began, 0 if not inside one.
function scheduleStartedAt(trigger, date, sun) {
    if (!scheduleSatisfied(trigger, date, sun))
        return 0;
    var from = timeToMinutes(trigger.from, sun);
    var start = new Date(date.getTime());
    start.setHours(Math.floor(from / 60), from % 60, 0, 0);
    // Past midnight inside an overnight window: it began yesterday.
    if (start.getTime() > date.getTime())
        start.setTime(start.getTime() - 86400000);
    return start.getTime();
}

// Epoch ms of the moment the currently satisfied window ends, 0 if not inside one.
function scheduleEndsAt(trigger, date, sun) {
    if (!scheduleSatisfied(trigger, date, sun))
        return 0;
    var to = timeToMinutes(trigger.to, sun);
    var end = new Date(date.getTime());
    end.setSeconds(0, 0);
    end.setHours(Math.floor(to / 60), to % 60, 0, 0);
    if (end.getTime() <= date.getTime())
        end.setTime(end.getTime() + 86400000);
    return end.getTime();
}

// Objects with their keys in a fixed order: a snapshot that went through
// the state file comes back with its keys sorted, and must still compare
// equal to the value read live.
function canonical(value) {
    if (value === null || value === undefined)
        return value;
    if (Array.isArray(value) || isArrayLike(value))
        return toArray(value).map(canonical);
    if (typeof value !== "object")
        return value;
    var out = {};
    Object.keys(value).sort().forEach(function (key) { out[key] = canonical(value[key]); });
    return out;
}

function valuesEqual(a, b) {
    if (a === b)
        return true;
    if (a === null || b === null || a === undefined || b === undefined)
        return false;
    if (typeof a === "number" && typeof b === "number")
        return Math.abs(a - b) < 1e-6;
    if (typeof a === "object" || typeof b === "object") {
        try {
            return JSON.stringify(canonical(a)) === JSON.stringify(canonical(b));
        } catch (e) {
            return false;
        }
    }
    return false;
}

// Seeded once into Config.options.modes.modes. All ship with auto off: a
// preset must never start on its own before the user has looked at it.
function presets() {
    var all = [1, 2, 3, 4, 5, 6, 7];
    return [
        {
            id: "sleep", name: "Sleep", icon: "bedtime",
            color: "", preset: true, auto: false, match: "any",
            triggers: [{ type: "schedule", from: "23:00", to: "07:00", days: all }],
            actions: [
                { type: "dnd", value: true },
                { type: "nightLight", value: true },
                { type: "screenShader", value: "grayscale" },
                { type: "brightness", value: 20 },
                { type: "keepAwake", value: false }
            ],
            end: { revert: true, strict: false, autoOffMin: 0, notify: true }
        },
        {
            id: "work", name: "Work", icon: "work",
            color: "", preset: true, auto: false, match: "any",
            triggers: [{ type: "schedule", from: "09:00", to: "18:00", days: [1, 2, 3, 4, 5] }],
            actions: [
                { type: "dnd", value: true },
                { type: "keepAwake", value: true },
                { type: "powerProfile", value: "balanced" }
            ],
            end: { revert: true, strict: false, autoOffMin: 0, notify: true }
        },
        {
            id: "focus", name: "Focus", icon: "center_focus_strong",
            color: "", preset: true, auto: false, match: "any",
            triggers: [],
            actions: [
                { type: "dnd", value: true },
                { type: "media", value: "pause" }
            ],
            end: { revert: true, strict: false, autoOffMin: 0, notify: true }
        },
        {
            id: "gaming", name: "Gaming", icon: "sports_esports",
            color: "", preset: true, auto: false, match: "any",
            triggers: [{ type: "game", when: "running" }],
            actions: [
                { type: "gameMode", value: true },
                { type: "dnd", value: true },
                { type: "powerProfile", value: "performance" },
                { type: "keepAwake", value: true },
                { type: "nightLight", value: false }
            ],
            end: { revert: true, strict: false, autoOffMin: 0, notify: true }
        },
        {
            id: "theater", name: "Theater", icon: "theaters",
            color: "", preset: true, auto: false, match: "any",
            triggers: [{ type: "fullscreen" }],
            actions: [
                { type: "dnd", value: true },
                { type: "keepAwake", value: true },
                { type: "nightLight", value: false }
            ],
            end: { revert: true, strict: false, autoOffMin: 0, notify: true }
        },
        {
            id: "presentation", name: "Presentation", icon: "co_present",
            color: "", preset: true, auto: false, match: "any",
            triggers: [{ type: "monitors", count: 2 }],
            actions: [
                { type: "dnd", value: true },
                { type: "keepAwake", value: true },
                { type: "nightLight", value: false },
                { type: "screenShader", value: "" }
            ],
            end: { revert: true, strict: false, autoOffMin: 0, notify: true }
        },
        {
            id: "relax", name: "Relax", icon: "spa",
            color: "", preset: true, auto: false, match: "any",
            triggers: [{ type: "schedule", from: "20:00", to: "23:00", days: all }],
            actions: [
                { type: "nightLight", value: true },
                { type: "brightness", value: 50 }
            ],
            end: { revert: true, strict: false, autoOffMin: 0, notify: true }
        },
        {
            id: "study", name: "Study", icon: "menu_book", since: 2,
            color: "", preset: true, auto: false, match: "any",
            triggers: [],
            actions: [
                // No "media: pause": the guard pauses what is not allowed and, unlike
                // it, is not re-applied over the ambient sound after a shell reload.
                { type: "dnd", value: true },
                { type: "blockApps", value: { apps: DEFAULT_BLOCKED_APPS.slice(), allowOnly: false, allow: [], strict: false } },
                { type: "blockSites", value: { sites: DEFAULT_BLOCKED_SITES.slice(), allow: [], strict: false } },
                { type: "mediaGuard", value: { allowPlayers: DEFAULT_ALLOWED_PLAYERS.slice(), allowTitles: [] } },
                { type: "browserExtension", value: focusExtensionValue("leechblock") },
                { type: "ambientSound", value: ambientSoundValue(DEFAULT_AMBIENT_SOUND, "browser") },
                { type: "pomodoro", value: "start" }
            ],
            end: { revert: true, strict: false, autoOffMin: 0, notify: true }
        }
    ];
}

// Bumped when a preset is added after release. Users who were already seeded
// get the presets whose `since` is above the revision they saw, once.
var PRESETS_REVISION = 2;

// Presets added after `revision`, without the bookkeeping field.
function presetsSince(revision) {
    return presets().filter(function (p) { return (p.since || 1) > revision; })
        .map(function (p) { var c = clone(p); delete c.since; return c; });
}

// ---------------------------------------------------------------- focus

// Window classes the Study preset blocks out of the box.
var DEFAULT_BLOCKED_APPS = ["discord", "vesktop", "steam", "org.telegram.desktop", "org.vinegarhq.Sober"];

// Site names matched against browser window titles. A plain word matches a
// title segment ("Home / X") or, from four letters, a whole word anywhere;
// /…/ is a case-insensitive regular expression.
var DEFAULT_BLOCKED_SITES = ["Instagram", "TikTok", "Facebook", "Reddit", "X", "Twitch", "Netflix"];

// MPRIS players (identity or desktop entry, substring) the media guard leaves alone.
var DEFAULT_ALLOWED_PLAYERS = ["Spotify", "YouTube Music", "Cider", "Tidal", "Deezer"];

// Ambient tracks offered by the ambientSound editor. Every one is an existing
// YouTube video or live stream: nothing is stored or redistributed here.
// `title` is the track title MPRIS reports, so the media guard can tell the
// ambient sound from a distraction playing in the same browser.
var DEFAULT_AMBIENT_SOUND = "delta-tremolo";
var AMBIENT_SOUNDS = [
    { id: "delta-tremolo", group: "binaural", label: "Delta waves", icon: "graphic_eq",
      title: "Delta Wave with Full Tremolo", url: "https://music.youtube.com/watch?v=yCASmyTcceA" },
    { id: "alpha-binaural", group: "binaural", label: "Alpha waves", icon: "graphic_eq",
      title: "Focus Music: Binaural Beats Alpha Waves", url: "https://www.youtube.com/watch?v=LXsfShblX-8" },
    { id: "gamma-40hz", group: "binaural", label: "40 Hz gamma", icon: "graphic_eq",
      title: "40Hz Binaural Gamma Waves", url: "https://www.youtube.com/watch?v=FtukH_bCDHg" },
    { id: "rain", group: "nature", label: "Rain", icon: "rainy",
      title: "10 Hours of Rain Sound Relaxation", url: "https://www.youtube.com/watch?v=8plwv25NYRo" },
    { id: "ocean", group: "nature", label: "Ocean waves", icon: "waves",
      title: "Ocean Waves Relaxation 10 Hours", url: "https://www.youtube.com/watch?v=WHPEKLQID4U" },
    { id: "forest", group: "nature", label: "Forest", icon: "forest",
      title: "Forest Sounds | Woodland Ambience, Bird Song", url: "https://www.youtube.com/watch?v=xNN7iTA57jM" },
    { id: "fireplace", group: "nature", label: "Fireplace", icon: "fireplace",
      title: "Fireplace 10 Hours", url: "https://www.youtube.com/watch?v=cdKop6aixVE" },
    { id: "brown-noise", group: "noise", label: "Brown noise", icon: "blur_on",
      title: "Deep Layered Brown Noise", url: "https://www.youtube.com/watch?v=GrwTSN2Saak" },
    { id: "white-noise", group: "noise", label: "White noise", icon: "blur_on",
      title: "White Noise Black Screen", url: "https://www.youtube.com/watch?v=nMfPqeZjc2c" },
    { id: "cafe", group: "music", label: "Coffee shop", icon: "local_cafe",
      title: "Cozy Fall Coffee Shop Ambience", url: "https://www.youtube.com/watch?v=VMAPTo7RVCo" },
    { id: "lofi", group: "music", label: "Lofi radio", icon: "headphones",
      title: "lofi hip hop radio", url: "https://www.youtube.com/watch?v=rFZHOHl-L8A" },
    { id: "jazz-lofi", group: "music", label: "Jazz lofi radio", icon: "piano",
      title: "jazz lofi radio", url: "https://www.youtube.com/watch?v=E2vONfzoyRI" },
    { id: "synthwave", group: "music", label: "Synthwave radio", icon: "nightlife",
      title: "synthwave radio", url: "https://www.youtube.com/watch?v=4xDzrJKXOOY" }
];

var AMBIENT_GROUPS = ["binaural", "nature", "noise", "music"];

function ambientSoundById(id) {
    for (var i = 0; i < AMBIENT_SOUNDS.length; ++i) {
        if (AMBIENT_SOUNDS[i].id === id)
            return AMBIENT_SOUNDS[i];
    }
    return null;
}

// The stored value of an ambientSound action: the catalog entry is copied in,
// so a catalog change never moves what a user already picked.
function ambientSoundValue(id, player) {
    var s = ambientSoundById(id);
    return {
        id: s ? s.id : "custom", label: s ? s.label : "", url: s ? s.url : "",
        title: s ? s.title : "", player: player === "audio" ? "audio" : "browser"
    };
}

// Browser extensions a mode can ask for. The shell cannot switch one on: it
// checks the default browser has it and offers a button that opens `page`
// (or the store page when missing). `page` empty = the extension is always on.
var FOCUS_EXTENSIONS = [
    { id: "leechblock", name: "LeechBlock NG", page: "lockdown.html",
      note: "Blocks sites on schedules; the button opens its Lockdown page.",
      firefoxId: "leechblockng@proginosko.com", chromeId: "blaaajhemilngeeffpbfkdjjoefldkok",
      firefoxUrl: "https://addons.mozilla.org/firefox/addon/leechblock-ng/",
      chromeUrl: "https://chromewebstore.google.com/detail/blaaajhemilngeeffpbfkdjjoefldkok" },
    { id: "unhook", name: "Unhook", page: "",
      note: "Hides YouTube recommendations, Shorts and comments. Always on.",
      firefoxId: "myallychou@gmail.com", chromeId: "khncfooichmfjbepaaaebmommgaepoid",
      firefoxUrl: "https://addons.mozilla.org/firefox/addon/youtube-recommended-videos/",
      chromeUrl: "https://chromewebstore.google.com/detail/khncfooichmfjbepaaaebmommgaepoid" },
    { id: "news-feed-eradicator", name: "News Feed Eradicator", page: "",
      note: "Replaces social media feeds with a quote. Always on.",
      firefoxId: "@news-feed-eradicator", chromeId: "fjcldmjmjhkklehbacihaiopjklihlgg",
      firefoxUrl: "https://addons.mozilla.org/firefox/addon/news-feed-eradicator/",
      chromeUrl: "https://chromewebstore.google.com/detail/fjcldmjmjhkklehbacihaiopjklihlgg" }
];

function focusExtensionById(id) {
    for (var i = 0; i < FOCUS_EXTENSIONS.length; ++i) {
        if (FOCUS_EXTENSIONS[i].id === id)
            return FOCUS_EXTENSIONS[i];
    }
    return null;
}

function focusExtensionValue(id) {
    var e = focusExtensionById(id);
    return e ? clone(e) : { id: "custom", name: "", page: "", note: "", firefoxId: "", chromeId: "", firefoxUrl: "", chromeUrl: "" };
}

// Ready-made routines offered in the editor's Templates group (Samsung's
// "Discover"). Adding one copies it into the list; the copy is then an
// ordinary routine, linked back here only by `template` so the list can say
// it has been added already.
function routineTemplates() {
    return [
        {
            template: "battery-saver", id: "battery-saver", name: "Battery saver below 20 %",
            icon: "battery_alert", color: "orange", enabled: true, kind: "while", match: "all",
            triggers: [{ type: "battery", below: 20, pluggedIn: false }],
            actions: [
                { type: "powerProfile", value: "power-saver" },
                { type: "brightness", value: { level: 40, scope: "all" } }
            ],
            cooldownSec: 0, notify: true, end: { revert: true, strict: false }
        },
        {
            template: "focus-headphones", id: "focus-headphones", name: "Focus when headphones connect",
            icon: "headphones", color: "purple", enabled: true, kind: "once", match: "any",
            triggers: [{ type: "audioDevice", kind: "sink", match: "headphone" }],
            actions: [{ type: "mode", value: { action: "start", id: "focus" } }],
            cooldownSec: 60, notify: true, end: { revert: false, strict: false }
        },
        {
            template: "pause-on-lock", id: "pause-on-lock", name: "Pause media on lock",
            icon: "pause_circle", color: "blue", enabled: true, kind: "once", match: "any",
            triggers: [{ type: "locked", is: true }],
            actions: [{ type: "media", value: "pause" }],
            cooldownSec: 5, notify: false, end: { revert: false, strict: false }
        },
        {
            template: "mute-after-call", id: "mute-after-call", name: "Mute mic when Zoom closes",
            icon: "mic_off", color: "red", enabled: true, kind: "once", match: "any",
            triggers: [{ type: "app", when: "running", classes: ["zoom", "Zoom", "us.zoom.Zoom"], not: true }],
            actions: [{ type: "micMute", value: true }],
            cooldownSec: 30, notify: true, end: { revert: false, strict: false }
        },
        {
            template: "performance-gaming", id: "performance-gaming", name: "Performance profile while a game runs",
            icon: "speed", color: "green", enabled: true, kind: "while", match: "any",
            triggers: [{ type: "game", when: "running" }],
            actions: [{ type: "powerProfile", value: "performance" }],
            cooldownSec: 0, notify: false, end: { revert: true, strict: false }
        },
        {
            template: "quiet-in-calls", id: "quiet-in-calls", name: "Quiet while the mic is in use",
            icon: "voice_chat", color: "teal", enabled: true, kind: "while", match: "any",
            triggers: [{ type: "deviceInUse", what: "mic" }],
            actions: [
                { type: "dnd", value: true },
                { type: "media", value: "pause" }
            ],
            cooldownSec: 0, notify: false, end: { revert: true, strict: false }
        },
        {
            template: "lock-phone-away", id: "lock-phone-away", name: "Lock when the phone is out of reach",
            icon: "phonelink_lock", color: "blue", enabled: true, kind: "once", match: "any",
            triggers: [{ type: "phone", reachable: false, forSec: 120 }],
            actions: [{ type: "lock", value: null }],
            cooldownSec: 300, notify: true, end: { revert: false, strict: false }
        },
        {
            template: "break-reminder", id: "break-reminder", name: "Break reminder after 50 min of Work",
            icon: "self_improvement", color: "green", enabled: true, kind: "once", match: "any",
            triggers: [{ type: "modeActive", id: "work", forSec: 3000 }],
            actions: [{ type: "notify", value: { title: "Time for a break", body: "Work has been on for 50 minutes.", icon: "" } }],
            cooldownSec: 0, notify: false, end: { revert: false, strict: false }
        },
        {
            template: "suspend-locked-battery", id: "suspend-locked-battery", name: "Suspend when locked for 30 min on battery",
            icon: "bedtime", color: "purple", enabled: true, kind: "once", match: "all",
            triggers: [
                { type: "locked", is: true, forSec: 1800 },
                { type: "battery", pluggedIn: false }
            ],
            actions: [{ type: "suspend", value: null }],
            cooldownSec: 600, notify: false, end: { revert: false, strict: false }
        },
        {
            template: "bedtime-wind-down", id: "bedtime-wind-down", name: "Wind down at bedtime",
            icon: "bedtime", color: "purple", enabled: true, kind: "while", match: "any",
            triggers: [{ type: "bedtime", phase: "either" }],
            actions: [
                { type: "nightLight", value: true },
                { type: "dnd", value: true }
            ],
            cooldownSec: 0, notify: false, end: { revert: true, strict: false }
        },
        {
            template: "missed-alarm-notice", id: "missed-alarm-notice", name: "Tell me about a missed alarm",
            icon: "alarm_off", color: "red", enabled: true, kind: "once", match: "any",
            triggers: [{ type: "alarm", event: "missed" }],
            actions: [{ type: "notify", value: { title: "An alarm was missed", body: "It rang while the computer was asleep or off.", icon: "" } }],
            cooldownSec: 0, notify: false, end: { revert: false, strict: false }
        },
        {
            template: "phone-alarm-pause-media", id: "phone-alarm-pause-media", name: "Pause media when the phone's alarm rings",
            icon: "phone_android", color: "blue", enabled: true, kind: "once", match: "any",
            triggers: [{ type: "phoneAlarm" }],
            actions: [{ type: "media", value: "pause" }],
            cooldownSec: 300, notify: false, end: { revert: false, strict: false }
        }
    ];
}

function routineTemplate(key) {
    var all = routineTemplates();
    for (var i = 0; i < all.length; ++i) {
        if (all[i].template === key)
            return all[i];
    }
    return null;
}

// Routines that `actions` would set in motion, directly (run another
// routine) or through a mode (start a mode that another routine waits for).
function routinesTriggeredBy(actions, routines) {
    var out = [];
    toArray(actions).forEach(function (a) {
        var v = (a && a.value && typeof a.value === "object") ? a.value : {};
        if (a.type === "routine" && v.action !== "stop" && typeof v.id === "string" && v.id.length) {
            if (out.indexOf(v.id) === -1)
                out.push(v.id);
        } else if (a.type === "mode" && v.action !== "stop" && typeof v.id === "string" && v.id.length) {
            toArray(routines).forEach(function (r) {
                var waits = toArray(r.triggers).some(function (t) {
                    return t.type === "modeActive" && !t.not && (t.id === "" || t.id === v.id);
                });
                if (waits && out.indexOf(r.id) === -1)
                    out.push(r.id);
            });
        }
    });
    return out;
}

// If running `actions` as routine `ownerId` would eventually run `ownerId`
// again, returns the chain of routine ids that closes the loop (without the
// owner at either end); otherwise null.
function routineLoop(ownerId, actions, routines) {
    var byId = {};
    toArray(routines).forEach(function (r) { byId[r.id] = r; });
    var seen = {};
    function walk(id, path) {
        if (id === ownerId)
            return path;
        if (seen[id])
            return null;
        seen[id] = true;
        var r = byId[id];
        if (!r)
            return null;
        var next = routinesTriggeredBy(r.actions, routines);
        for (var i = 0; i < next.length; ++i) {
            var found = walk(next[i], path.concat([id]));
            if (found)
                return found;
        }
        return null;
    }
    var starts = routinesTriggeredBy(actions, routines);
    for (var i = 0; i < starts.length; ++i) {
        var found = walk(starts[i], []);
        if (found)
            return found;
    }
    return null;
}
