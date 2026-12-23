.pragma library

// Pure notification importance classification, browser-origin extraction,
// Do Not Disturb bypass rules, history eviction priority, and section row building.
//
// Sections (top to bottom):
//   "live"     — ongoing live activities (phone live updates, file transfers)
//   "priority" — conversations, alarms, calls, reminders, critical alerts
//   "general"  — everyday notifications (default)
//   "silent"   — low-priority / background noise (collapsed, no popup, no sound)

const SECTIONS = ["live", "priority", "general", "silent"];

const SECTION_RANK = {
    live: 0,
    priority: 1,
    general: 2,
    silent: 3
};

const BROWSER_IDS = new Set([
    "chromium",
    "chromium-browser",
    "google-chrome",
    "google-chrome-stable",
    "google-chrome-beta",
    "google-chrome-unstable",
    "chrome",
    "brave",
    "brave-browser",
    "vivaldi",
    "vivaldi-stable",
    "microsoft-edge",
    "microsoft-edge-stable",
    "edge",
    "opera",
    "thorium",
    "thorium-browser",
    "helium",
    "helium-browser",
    "ungoogled-chromium",
    "arc",
    "firefox",
    "firefox-esr",
    "librewolf",
    "zen",
    "zen-browser",
    "floorp"
]);

// Known apps / web origins that default to Priority (conversations, clocks, calendars).
const KNOWN_PRIORITY_APPS = new Set([
    // Messaging & chat
    "discord",
    "vesktop",
    "vencord",
    "webcord",
    "armcord",
    "legcord",
    "telegram",
    "telegramdesktop",
    "telegram desktop",
    "org.telegram.desktop",
    "ayugram",
    "kotatogram",
    "signal",
    "signal-desktop",
    "org.signal.signal",
    "whatsapp",
    "zapzap",
    "wasistlos",
    "slack",
    "element",
    "element-desktop",
    "im.riot.riot",
    "cinny",
    "fluffychat",
    "fractal",
    "mattermost",
    "teams",
    "teams-for-linux",
    "zoom",
    "skype",
    "viber",
    "weechat",
    "hexchat",
    "polari",
    "pidgin",
    "dino",
    "gajim",
    "beeper",
    "ferdium",
    "rambox",
    // Web chat / meeting origins (Chromium)
    "web.whatsapp.com",
    "whatsapp.com",
    "discord.com",
    "canary.discord.com",
    "ptb.discord.com",
    "web.telegram.org",
    "app.slack.com",
    "app.element.io",
    "messages.google.com",
    "messenger.com",
    "teams.microsoft.com",
    "teams.live.com",
    "meet.google.com",
    "chat.google.com",
    // Clocks, alarms, reminders
    "alarm",
    "reminder",
    "reminders",
    "gnome-clocks",
    "org.gnome.clocks",
    "kclock",
    "org.kde.kclock"
]);

// Known apps that default to Silent (background sync, updaters, music track changes).
const KNOWN_SILENT_APPS = new Set([
    "syncthing",
    "syncthing-gtk",
    "nextcloud",
    "com.nextcloud.desktopclient.nextcloud",
    "dropbox",
    "onedrive",
    "megasync",
    "pamac",
    "pamac-manager",
    "discover",
    "org.kde.discover",
    "gnome-software",
    "org.gnome.software",
    "update-notifier",
    "fwupd",
    "spotify",
    "com.spotify.client",
    "rhythmbox",
    "clementine",
    "strawberry",
    "audacious",
    "deadbeef",
    "lollypop",
    "elisa",
    "amberol",
    "gapless",
    "ii music",
    "youtube music",
    "pear-desktop",
    "mpd",
    "mpdris2",
    "playerctld"
]);

// Freedesktop categories mapped to sections.
const PRIORITY_CATEGORIES = new Set([
    "im",
    "im.received",
    "im.mention",
    "im.message",
    "call",
    "call.incoming",
    "call.unanswered",
    "alarm",
    "alarm.missed",
    "reminder",
    "calendar",
    "calendar.event",
    "battery.warning",
    "battery.critical",
    "device.error",
    "network.error",
    "transfer.error",
    "auth",
    "security"
]);

const GENERAL_CATEGORIES = new Set([
    "email",
    "email.arrived",
    "transfer",
    "transfer.complete",
    "recording",
    "screenshot",
    "battery.info",
    "calendar.summary"
]);

const SILENT_CATEGORIES = new Set([
    "presence",
    "presence.online",
    "presence.offline",
    "im.status",
    "x-kde.background",
    "x-gnome.music",
    "silent",
    "media",
    "music",
    "playback",
    "network",
    "network.connected",
    "network.disconnected",
    "device",
    "device.added",
    "device.removed"
]);

const INTERNAL_PRIORITY_CATEGORIES = new Set([
    "alarm",
    "alarm.missed",
    "reminder",
    "calendar.event",
    "battery.warning",
    "battery.critical",
    "call",
    "call.incoming",
    "transfer.error",
    "device.error"
]);

const INTERNAL_GENERAL_CATEGORIES = new Set([
    "transfer",
    "transfer.complete",
    "recording",
    "screenshot",
    "battery.info",
    "calendar.summary"
]);

function sectionRank(section) {
    return Object.prototype.hasOwnProperty.call(SECTION_RANK, section)
        ? SECTION_RANK[section]
        : SECTION_RANK.general;
}

/**
 * Normalizes any urgency representation (number, enum string, "low"/"normal"/"critical")
 * to the canonical Quickshell NotificationUrgency string: "0" (Low), "1" (Normal), "2" (Critical).
 */
function normalizeUrgency(value) {
    if (value === 2 || value === "2")
        return "2";
    if (value === 0 || value === "0")
        return "0";
    if (value === 1 || value === "1")
        return "1";
    const s = String(value ?? "").trim().toLowerCase();
    if (s === "critical" || s === "high" || s === "urgent" || s.endsWith(".critical"))
        return "2";
    if (s === "low" || s.endsWith(".low"))
        return "0";
    return "1";
}

function normalizeId(value) {
    return String(value ?? "").trim().toLowerCase();
}

function _idVariants(value) {
    const base = normalizeId(value);
    if (!base)
        return [];
    if (base.endsWith(".desktop")) {
        const stripped = base.slice(0, -8);
        return stripped ? [base, stripped] : [base];
    }
    return [base];
}

function normalizeHost(raw) {
    let host = String(raw ?? "").trim().toLowerCase();
    if (!host)
        return "";
    host = host.replace(/^https?:\/\//, "");
    host = host.split(/[/?#\s]/)[0];
    host = host.replace(/:\d+$/, "");
    host = host.replace(/^www\./, "");
    // Must look like a domain (at least one dot, valid hostname chars)
    if (!/^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)+$/.test(host))
        return "";
    return host;
}

function isBrowserNotif(notif) {
    const app = normalizeId(notif?.appName);
    const desk = normalizeId(notif?.desktopEntry ?? notif?.hints?.["desktop-entry"]);
    if (BROWSER_IDS.has(app) || BROWSER_IDS.has(desk))
        return true;
    // Match variants like "Google Chrome", "Brave Browser", "Chromium"
    const combined = app + " " + desk;
    return /\b(chromium|chrome|brave|vivaldi|edge|opera|thorium|helium|firefox|librewolf|zen)\b/.test(combined);
}

/**
 * Extracts the origin hostname for Chromium/browser web notifications.
 * Checks explicit `origin`, `x-kde-origin-name` hint, `<a href="...">` markup at the
 * start of `body` (Chromium with bodyMarkupSupported), or a domain on the first line of `body`.
 */
function extractBrowserOrigin(notif) {
    if (!notif)
        return "";
    const explicit = normalizeHost(notif.origin);
    if (explicit)
        return explicit;

    const hints = notif.hints ?? {};
    const hintOrigin = normalizeHost(hints["x-kde-origin-name"] ?? hints["origin"]);
    if (hintOrigin)
        return hintOrigin;

    if (!isBrowserNotif(notif))
        return "";

    const body = String(notif.body ?? "").trim();
    if (!body)
        return "";

    // Chromium with body-markup: <a href="https://web.whatsapp.com">web.whatsapp.com</a>\n\n...
    const anchorMatch = body.match(/^<a\s+[^>]*href=["']https?:\/\/([^/"'>\s]+)/i);
    if (anchorMatch) {
        const host = normalizeHost(anchorMatch[1]);
        if (host)
            return host;
    }

    // Plain-text first line: "web.whatsapp.com" or "https://web.whatsapp.com/..."
    const firstLine = body.split(/\r?\n/)[0].trim();
    const urlMatch = firstLine.match(/^https?:\/\/([^\s/?#]+)/i);
    if (urlMatch) {
        const host = normalizeHost(urlMatch[1]);
        if (host)
            return host;
    }

    const bareHost = normalizeHost(firstLine);
    if (bareHost)
        return bareHost;

    return "";
}

/** Canonical form of a rule entry, matching what `_idVariants` treats as equal. */
function ruleKey(value) {
    const variants = _idVariants(value);
    return variants.length ? variants[variants.length - 1] : "";
}

function _candidateKeys(notif, origin) {
    const keys = [];
    const push = (v) => {
        const variants = _idVariants(v);
        for (let i = 0; i < variants.length; i++) {
            if (keys.indexOf(variants[i]) === -1)
                keys.push(variants[i]);
        }
    };
    if (origin)
        push(origin);
    push(notif?.desktopEntry ?? notif?.hints?.["desktop-entry"]);
    push(notif?.appName);
    return keys;
}

function _listContainsKey(list, key) {
    if (!list || !list.length || !key)
        return false;
    for (let i = 0; i < list.length; i++) {
        const entryVariants = _idVariants(list[i]);
        for (let e = 0; e < entryVariants.length; e++) {
            if (entryVariants[e] === key)
                return true;
        }
    }
    return false;
}

/**
 * Resolves the user rule for the most specific matching key in `keys`
 * (origin -> desktopEntry -> appName). A more specific rule (e.g. site)
 * always wins over a broader rule (e.g. browser).
 */
function _resolveUserRule(cfg, keys) {
    if (!cfg || !keys || !keys.length)
        return "";
    for (let i = 0; i < keys.length; i++) {
        const key = keys[i];
        if (_listContainsKey(cfg.priorityApps, key))
            return "priority";
        if (_listContainsKey(cfg.generalApps, key))
            return "general";
        if (_listContainsKey(cfg.silentApps, key))
            return "silent";
    }
    return "";
}

function targetFor(notif, origin) {
    const resolvedOrigin = origin !== undefined ? origin : extractBrowserOrigin(notif);
    if (resolvedOrigin) {
        return {
            key: resolvedOrigin,
            label: resolvedOrigin,
            isSite: true
        };
    }
    const appName = String(notif?.appName ?? "").trim();
    return {
        key: appName,
        label: appName,
        isSite: false
    };
}

/**
 * Only alarms, incoming calls, and apps/sites explicitly marked by the user
 * may break through Do Not Disturb.
 */
function shouldBypassDnd(notif, config) {
    if (!notif || config?.enable === false)
        return false;
    if (notif.live === true)
        return false;

    const category = String(notif.category ?? notif.hints?.category ?? "").trim().toLowerCase();
    const appLower = normalizeId(notif.appName);
    const qsNotif = String(notif.hints?.["x-qs-notif"] ?? "").trim().toLowerCase();

    // Alarms (active alarm / timer finish, not a passive missed-alarm log)
    if (category === "alarm" || qsNotif === "alarm"
            || (appLower === "alarm" && category !== "alarm.missed" && normalizeUrgency(notif.urgency) === "2"))
        return true;

    // Incoming calls only (never missed / unanswered / ended calls)
    if (category === "call" || category === "call.incoming"
            || qsNotif === "call" || qsNotif === "call.incoming")
        return true;

    // User-marked DND bypass apps/sites
    const origin = extractBrowserOrigin(notif);
    const keys = _candidateKeys(notif, origin);
    for (let i = 0; i < keys.length; i++) {
        if (_listContainsKey(config?.dndBypassApps, keys[i]))
            return true;
    }

    return false;
}

function _categorySection(category) {
    if (!category)
        return "";
    if (PRIORITY_CATEGORIES.has(category))
        return "priority";
    if (GENERAL_CATEGORIES.has(category))
        return "general";
    if (SILENT_CATEGORIES.has(category))
        return "silent";

    const prefix = category.split(".")[0];
    if (prefix && prefix !== category) {
        if (PRIORITY_CATEGORIES.has(prefix))
            return "priority";
        if (GENERAL_CATEGORIES.has(prefix))
            return "general";
        if (SILENT_CATEGORIES.has(prefix))
            return "silent";
    }
    return "";
}

function _isShellOrigin(notif) {
    if (notif?.internal === true)
        return true;
    const qsNotif = String(notif?.hints?.["x-qs-notif"] ?? "").trim();
    if (qsNotif !== "")
        return true;
    const appLower = normalizeId(notif?.appName);
    const iconLower = normalizeId(notif?.appIcon);
    if (appLower === "recorder" || iconLower === "camera-photo")
        return true;
    return false;
}

/**
 * Classifies a notification into a section and returns the reason.
 *
 * Precedence order:
 *   0. Live activity -> "live"
 *   (if disabled -> "general")
 *   1. User rule (priorityApps / generalApps / silentApps, matching origin -> desktopEntry -> appName)
 *   2. Internal / shell origin (alarm, battery, reminder -> priority; download, recording -> general; critical -> priority; low -> silent)
 *   3. Freedesktop category
 *   4. Urgency ("2" -> priority, "0" -> silent)
 *   5. Known app / site list
 *   6. Fallback -> "general"
 */
function classify(notif, config) {
    const cfg = config || {};
    const urgency = normalizeUrgency(notif?.urgency);
    const origin = extractBrowserOrigin(notif);
    const target = targetFor(notif, origin);

    if (notif?.live === true) {
        return {
            section: "live",
            reason: "live",
            bypassDnd: false,
            targetKey: target.key,
            targetLabel: target.label,
            isSite: target.isSite,
            normalizedUrgency: urgency,
            origin: origin
        };
    }

    if (cfg.enable === false) {
        return {
            section: "general",
            reason: "disabled",
            bypassDnd: false,
            targetKey: target.key,
            targetLabel: target.label,
            isSite: target.isSite,
            normalizedUrgency: urgency,
            origin: origin
        };
    }

    const bypassDnd = shouldBypassDnd(notif, cfg);
    const keys = _candidateKeys(notif, origin);

    // 1. User rule (highest precedence; most specific key wins: origin -> desktopEntry -> appName)
    const userRule = _resolveUserRule(cfg, keys);
    if (userRule) {
        return {
            section: userRule,
            reason: "user_rule",
            bypassDnd: bypassDnd,
            targetKey: target.key,
            targetLabel: target.label,
            isSite: target.isSite,
            normalizedUrgency: urgency,
            origin: origin
        };
    }

    const category = String(notif?.category ?? notif?.hints?.category ?? "").trim().toLowerCase();
    const qsNotif = String(notif?.hints?.["x-qs-notif"] ?? "").trim().toLowerCase();
    const appLower = normalizeId(notif?.appName);
    const iconLower = normalizeId(notif?.appIcon);

    // 2. Internal / shell origin
    if (_isShellOrigin(notif)) {
        if (qsNotif === "battery-suspend-warn" || qsNotif === "alarm" || qsNotif === "keepawake-warn") {
            return {
                section: "priority",
                reason: "internal",
                bypassDnd: bypassDnd,
                targetKey: target.key,
                targetLabel: target.label,
                isSite: target.isSite,
                normalizedUrgency: urgency,
                origin: origin
            };
        }
        if (INTERNAL_PRIORITY_CATEGORIES.has(category)) {
            return {
                section: "priority",
                reason: "internal",
                bypassDnd: bypassDnd,
                targetKey: target.key,
                targetLabel: target.label,
                isSite: target.isSite,
                normalizedUrgency: urgency,
                origin: origin
            };
        }
        if (INTERNAL_GENERAL_CATEGORIES.has(category) || appLower === "recorder" || iconLower === "camera-photo") {
            return {
                section: "general",
                reason: "internal",
                bypassDnd: bypassDnd,
                targetKey: target.key,
                targetLabel: target.label,
                isSite: target.isSite,
                normalizedUrgency: urgency,
                origin: origin
            };
        }
        if (urgency === "2") {
            return {
                section: "priority",
                reason: "internal",
                bypassDnd: bypassDnd,
                targetKey: target.key,
                targetLabel: target.label,
                isSite: target.isSite,
                normalizedUrgency: urgency,
                origin: origin
            };
        }
        if (urgency === "0") {
            return {
                section: "silent",
                reason: "internal",
                bypassDnd: bypassDnd,
                targetKey: target.key,
                targetLabel: target.label,
                isSite: target.isSite,
                normalizedUrgency: urgency,
                origin: origin
            };
        }
        return {
            section: "general",
            reason: "internal",
            bypassDnd: bypassDnd,
            targetKey: target.key,
            targetLabel: target.label,
            isSite: target.isSite,
            normalizedUrgency: urgency,
            origin: origin
        };
    }

    // 3. Freedesktop category
    const catSec = _categorySection(category);
    if (catSec) {
        return {
            section: catSec,
            reason: "category",
            bypassDnd: bypassDnd,
            targetKey: target.key,
            targetLabel: target.label,
            isSite: target.isSite,
            normalizedUrgency: urgency,
            origin: origin
        };
    }

    // 4. Urgency
    if (urgency === "2") {
        return {
            section: "priority",
            reason: "urgency",
            bypassDnd: bypassDnd,
            targetKey: target.key,
            targetLabel: target.label,
            isSite: target.isSite,
            normalizedUrgency: urgency,
            origin: origin
        };
    }
    if (urgency === "0") {
        return {
            section: "silent",
            reason: "urgency",
            bypassDnd: bypassDnd,
            targetKey: target.key,
            targetLabel: target.label,
            isSite: target.isSite,
            normalizedUrgency: urgency,
            origin: origin
        };
    }

    // 5. Known app / site list
    for (let i = 0; i < keys.length; i++) {
        if (KNOWN_PRIORITY_APPS.has(keys[i])) {
            return {
                section: "priority",
                reason: "known_app",
                bypassDnd: bypassDnd,
                targetKey: target.key,
                targetLabel: target.label,
                isSite: target.isSite,
                normalizedUrgency: urgency,
                origin: origin
            };
        }
        if (KNOWN_SILENT_APPS.has(keys[i])) {
            return {
                section: "silent",
                reason: "known_app",
                bypassDnd: bypassDnd,
                targetKey: target.key,
                targetLabel: target.label,
                isSite: target.isSite,
                normalizedUrgency: urgency,
                origin: origin
            };
        }
    }

    // 6. Default
    return {
        section: "general",
        reason: "default",
        bypassDnd: bypassDnd,
        targetKey: target.key,
        targetLabel: target.label,
        isSite: target.isSite,
        normalizedUrgency: urgency,
        origin: origin
    };
}

/**
 * Selects which history entries to evict when exceeding `maxEntries`.
 * Protects the newest `protectedCount` entries (default 1 when omitted) and any
 * entry currently showing a popup so freshly arrived notifications are never
 * immediately dropped. Among evictable entries, drops oldest "silent" first,
 * then "general", then "priority", then "live".
 * Preserves the original relative order of `retained`.
 */
function selectHistoryEvictions(entries, maxEntries, protectedCount) {
    const list = Array.from(entries ?? []);
    if (list.length <= maxEntries) {
        return { retained: list, evicted: [] };
    }
    const needToDrop = list.length - maxEntries;
    const droppedIndices = new Set();
    const evictionOrder = ["silent", "general", "priority", "live"];
    const tailProtect = protectedCount === undefined ? 1 : Math.max(0, Number(protectedCount) || 0);
    const unprotectedLimit = Math.max(0, list.length - tailProtect);

    // Pass 1: evict only unprotected, non-popup entries by section priority
    for (let p = 0; p < evictionOrder.length && droppedIndices.size < needToDrop; p++) {
        const sec = evictionOrder[p];
        for (let i = 0; i < unprotectedLimit && droppedIndices.size < needToDrop; i++) {
            if (droppedIndices.has(i) || list[i]?.popup === true)
                continue;
            const entrySec = list[i]?.live === true ? "live" : (list[i]?.section || "general");
            if (entrySec === sec)
                droppedIndices.add(i);
        }
    }

    // Pass 2: if still over limit, allow evicting unprotected popup entries
    for (let p = 0; p < evictionOrder.length && droppedIndices.size < needToDrop; p++) {
        const sec = evictionOrder[p];
        for (let i = 0; i < unprotectedLimit && droppedIndices.size < needToDrop; i++) {
            if (droppedIndices.has(i))
                continue;
            const entrySec = list[i]?.live === true ? "live" : (list[i]?.section || "general");
            if (entrySec === sec)
                droppedIndices.add(i);
        }
    }

    // Pass 3: safety net if protectedCount itself exceeded maxEntries
    for (let i = 0; i < list.length && droppedIndices.size < needToDrop; i++) {
        if (!droppedIndices.has(i))
            droppedIndices.add(i);
    }

    const retained = [];
    const evicted = [];
    for (let i = 0; i < list.length; i++) {
        if (droppedIndices.has(i))
            evicted.push(list[i]);
        else
            retained.push(list[i]);
    }
    return { retained: retained, evicted: evicted };
}

/**
 * Builds the flat list of section headers and group rows for NotificationListView
 * and Waffle NotificationPaneContent.
 *
 * - Headers are omitted when `importanceEnabled` is false OR when only "general" has items.
 * - "silent" group rows are omitted when `silentExpanded` is false (header still shows count + clear).
 */
function buildSectionRows(groupsByKey, options) {
    const importanceEnabled = options?.importanceEnabled !== false;
    const silentExpanded = options?.silentExpanded === true;
    const groups = groupsByKey || {};
    const keys = Object.keys(groups);
    if (keys.length === 0)
        return [];

    if (!importanceEnabled) {
        const sorted = keys.slice().sort((a, b) => {
            const liveDiff = (groups[b].live === true) - (groups[a].live === true);
            return liveDiff !== 0 ? liveDiff : (groups[b].time - groups[a].time);
        });
        return sorted.map(key => ({
            kind: "group",
            key: key,
            section: groups[key].live === true ? "live" : "general",
            group: groups[key]
        }));
    }

    const buckets = { live: [], priority: [], general: [], silent: [] };
    for (let i = 0; i < keys.length; i++) {
        const key = keys[i];
        const g = groups[key];
        const sec = g.live === true ? "live" : (Object.prototype.hasOwnProperty.call(buckets, g.section) ? g.section : "general");
        buckets[sec].push({ key: key, group: g });
    }

    for (let i = 0; i < SECTIONS.length; i++) {
        buckets[SECTIONS[i]].sort((a, b) => (b.group.time ?? 0) - (a.group.time ?? 0));
    }

    const hasNonGeneral = buckets.live.length > 0 || buckets.priority.length > 0 || buckets.silent.length > 0;
    const showHeaders = hasNonGeneral;

    const rows = [];
    for (let i = 0; i < SECTIONS.length; i++) {
        const sec = SECTIONS[i];
        const items = buckets[sec];
        if (items.length === 0)
            continue;

        let notifCount = 0;
        for (let j = 0; j < items.length; j++)
            notifCount += (items[j].group.notifications?.length ?? 0);

        if (showHeaders) {
            rows.push({
                kind: "header",
                key: "header:" + sec,
                section: sec,
                count: notifCount,
                groupCount: items.length,
                collapsible: sec === "silent",
                expanded: sec === "silent" ? silentExpanded : true
            });
        }

        if (sec === "silent" && !silentExpanded)
            continue;

        for (let j = 0; j < items.length; j++) {
            rows.push({
                kind: "group",
                key: items[j].key,
                section: sec,
                group: items[j].group
            });
        }
    }

    return rows;
}
