pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs
import qs.services
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Wayland
import Quickshell.Hyprland
import "notifications/importance.js" as Importance

/**
 * Provides extra features not in Quickshell.Services.Notifications:
 *  - Persistent storage
 *  - Popup notifications, with timeout
 *  - Notification groups by app
 */
Singleton {
	id: root
    component Notif: QtObject {
        id: wrapper
        required property int notificationId // Could just be `id` but it conflicts with the default prop in QtObject
        property Notification notification
        // Internal notifications have no freedesktop sender to keep alive.
        // They still use the same cards/actions/popup path as server traffic.
        property bool internal: false
        // A phone live update (KdeConnectService._syncLivePopups): its own card, kept
        // through "clear all", only dismissed by hand. `liveData` is the decoded view.
        property bool live: false
        property var liveData: null
        // A notification relayed from the phone by KDE Connect. Its home is the
        // Phone tab; here it only pops up and then leaves (never in history).
        property bool phone: false
        property list<var> customActions: []
        property string _qsFilePath: ""
        property var internalActionPayload: ({})
        property int internalExpireTimeout: -1
        property list<var> actions: {
            var base = notification ? notification.actions.map(function(action) {
                return { "identifier": action.identifier, "text": action.text };
            }) : [];
            if (customActions.length > 0) return base.concat(customActions);
            return base;
        }
        /**
         * The notification already offers to copy its file, so the card's own copy-text
         * button steps aside: two copy buttons side by side read as one ambiguous one.
         */
        readonly property bool hasFileCopyAction: actions.some(action => action.identifier === "__qs_copy_file")
        property bool popup: false
        property bool isTransient: notification?.hints.transient ?? false
        property string appIcon: notification?.appIcon ?? ""
        property string appName: notification?.appName ?? ""
        property string body: notification?.body ?? ""
        property string image: notification?.image ?? ""
        property string summary: notification?.summary ?? ""
        property double time
        property string urgency: notification ? Importance.normalizeUrgency(notification.urgency) : "1"
        property string category: String(notification?.hints?.category ?? "")
        property string desktopEntry: String(notification?.desktopEntry ?? notification?.hints?.["desktop-entry"] ?? "")
        property string origin: ""
        property string section: "general"
        property string importanceReason: ""
        property bool bypassDnd: false
        property bool legacyHistory: false
        property Timer timer
        // Discarding a server notification clears its `notification` property,
        // which normally triggers discardNotification again. Mark the wrapper
        // first so the lifecycle cleanup is one-way and re-entrant safe.
        property bool _releasing: false

        onNotificationChanged: {
            if (notification === null && !internal && !_releasing) {
                root.discardNotification(notificationId);
            }
        }
    }

    function notifToJSON(notif) {
        return {
            "notificationId": notif.notificationId,
            "actions": notif.actions,
            "appIcon": notif.appIcon,
            "appName": notif.appName,
            "body": notif.body,
            "image": notif.image,
            "summary": notif.summary,
            "time": notif.time,
            "urgency": notif.urgency,
            "category": notif.category ?? "",
            "desktopEntry": notif.desktopEntry ?? "",
            "origin": notif.origin ?? "",
            "section": notif.section ?? "general",
        }
    }
    function notifToString(notif) {
        return JSON.stringify(notifToJSON(notif), null, 2);
    }

    component NotifTimer: Timer {
        required property int notificationId
        interval: 7000
        running: true
        onTriggered: () => {
            const notifObject = root.findTrackedNotification(notificationId);
            const timer = notifObject?.timer ?? null;
            if (notifObject)
                notifObject.timer = null;
            print("[Notifications] Notification timer triggered for ID: " + notificationId + ", transient: " + notifObject?.isTransient);
            if (notifObject) {
                if (notifObject.isTransient) root.discardNotification(notificationId);
                else root.timeoutNotification(notificationId);
            }
            if (timer)
                timer.destroy();
            else
                destroy();
        }
    }

    property bool silent: false
    // Any fullscreen window on what the focused monitor is showing. HyprlandData resolves
    // the workspace through the client list, so this survives a workspace renumbering and
    // ignores a fullscreen window that a silent move left holding keyboard focus off-screen.
    readonly property bool focusedWindowFullscreen:
        HyprlandData.monitorHasFullscreenWindow(Hyprland.focusedMonitor?.name ?? "")

    readonly property bool autoSilent: (Config?.options.notifications.autoDndFullscreen ?? true) && focusedWindowFullscreen
    // Session overrides are transient. Keep the user's current settings intact.
    readonly property var spaceSession: Persistent.states.timer.spaceSession
    readonly property bool inSession: !!root.spaceSession && !root.spaceSession.end
    readonly property bool effectiveSilent: silent || autoSilent || (root.inSession && !!root.spaceSession.dnd)
    readonly property var importanceConf: Config.options?.notifications?.importance ?? null
    readonly property bool importanceEnabled: importanceConf?.enable ?? true
    property int unread: 0
    property var filePath: Directories.notificationsPath
    // Keep the list typed to the stable Qt base class. A list<Notif> retains the
    // generated QML type revision in its element type; after a hot reload, existing
    // Notif objects then fail assignment to the regenerated Notif type and become
    // null entries ("Cannot append Notif(...) to a QML list").
    property list<QtObject> list: []
    property var popupList: list.filter((notif) => notif && notif.popup);
    readonly property bool hasBypassPopup: popupList.some((notif) => notif && notif.bypassDnd)
    readonly property var sortedPopupList: {
        const items = Array.from(root.popupList ?? []);
        if (!root.importanceEnabled)
            return items;
        return items.sort((a, b) => {
            const rankDiff = Importance.sectionRank(a.section) - Importance.sectionRank(b.section);
            return rankDiff !== 0 ? rankDiff : (b.time - a.time);
        });
    }
    property bool popupInhibited: (GlobalStates?.sidebarRightOpen ?? false) || effectiveSilent || (root.inSession && root.spaceSession.profile === "noPopups")
    property var latestTimeForApp: ({})
    // Notification history is useful context, but retaining every wrapper and
    // image reference for the lifetime of the shell is not. Keep the newest
    // entries while the active notification center remains responsive.
    readonly property int maximumHistoryEntries: 200
    // See Config.qml for the rationale on these guards.
    property real initTimestamp: Date.now()
    property int missingFileGracePeriod: 2000
    property int missingFileRetryInterval: 1500

    // Debounced disk write timer - batches rapid notification changes
    property bool _pendingDiskWrite: false
    Timer {
        id: diskWriteTimer
        interval: 100
        repeat: false
        onTriggered: {
            notifFileView.setText(stringifyList(root.list));
            root._pendingDiskWrite = false;
        }
    }
    function scheduleDiskWrite() {
        root._pendingDiskWrite = true;
        diskWriteTimer.restart();
    }
    function flushDiskWrite() {
        diskWriteTimer.stop();
        if (root._pendingDiskWrite) {
            notifFileView.setText(stringifyList(root.list));
            root._pendingDiskWrite = false;
        }
    }

    // Pending notifications queue for batching
    property var _pendingNotifications: []
    Timer {
        id: batchNotificationTimer
        interval: 50
        repeat: false
        onTriggered: {
            if (root._pendingNotifications.length > 0) {
                const pending = root._pendingNotifications.slice().filter(notif => notif && !notif._releasing);
                root._pendingNotifications = [];
                if (pending.length > 0) {
                    root.list = root.trimHistory(root.list.concat(pending), pending.length);
                    root.scheduleDiskWrite();
                }
            }
        }
    }
    Component {
        id: notifComponent
        Notif {}
    }
    Component {
        id: notifTimerComponent
        NotifTimer {}
    }

    function stringifyList(list) {
        // Live updates are rebuilt from the phone after a restart, never restored.
        return JSON.stringify(list.filter((notif) => notif && !notif.live && !notif.phone).map((notif) => notifToJSON(notif)), null, 2);
    }

    function trimHistory(values, protectedCount) {
        const entries = Array.from(values ?? []).filter(notif => notif && !notif._releasing);
        if (entries.length <= root.maximumHistoryEntries)
            return entries;
        const result = Importance.selectHistoryEvictions(entries, root.maximumHistoryEntries, protectedCount);
        result.evicted.forEach(notif => root.releaseNotificationObject(notif));
        return result.retained;
    }

    function importanceConfigObject() {
        const conf = root.importanceConf;
        return {
            enable: conf?.enable ?? true,
            priorityApps: Array.from(conf?.priorityApps ?? []),
            generalApps: Array.from(conf?.generalApps ?? []),
            silentApps: Array.from(conf?.silentApps ?? []),
            dndBypassApps: Array.from(conf?.dndBypassApps ?? [])
        };
    }

    function sectionRank(section) {
        return Importance.sectionRank(section);
    }

    function _applyClassification(notifObj, logIfEnabled) {
        if (!notifObj)
            return null;
        const cfg = root.importanceConfigObject();
        const input = {
            live: notifObj.live === true,
            internal: notifObj.internal === true,
            appName: notifObj.appName,
            appIcon: notifObj.appIcon,
            body: notifObj.body,
            urgency: notifObj.urgency,
            category: notifObj.category,
            desktopEntry: notifObj.desktopEntry,
            origin: notifObj.origin,
            hints: notifObj.notification?.hints ?? ({})
        };
        const res = Importance.classify(input, cfg);
        notifObj.urgency = res.normalizedUrgency;
        if (!notifObj.origin && res.origin)
            notifObj.origin = res.origin;
        if (notifObj.legacyHistory && res.reason !== "user_rule" && !notifObj.live) {
            notifObj.section = "general";
            notifObj.importanceReason = "legacy";
            notifObj.bypassDnd = res.bypassDnd;
        } else {
            notifObj.section = res.section;
            notifObj.importanceReason = res.reason;
            notifObj.bypassDnd = res.bypassDnd;
        }
        if (logIfEnabled)
            root._logImportance(notifObj, res);
        return res;
    }

    function _logImportance(notifObj, res) {
        if (!(root.importanceConf?.logClassification ?? false))
            return;
        if (Quickshell.env("II_SANDBOX"))
            return;
        const entry = {
            ts: Date.now(),
            appName: String(notifObj?.appName ?? ""),
            desktopEntry: String(notifObj?.desktopEntry ?? ""),
            origin: String(notifObj?.origin ?? ""),
            category: String(notifObj?.category ?? ""),
            urgency: String(notifObj?.urgency ?? "1"),
            section: String(notifObj?.section ?? "general"),
            reason: String(res?.reason ?? notifObj?.importanceReason ?? ""),
            bypassDnd: notifObj?.bypassDnd === true,
            internal: notifObj?.internal === true
        };
        Quickshell.execDetached([
            "sh", "-c",
            'mkdir -p -- "$(dirname "$1")" && printf "%s\\n" "$2" >> "$1"',
            "sh",
            Directories.notificationsImportanceLogPath,
            JSON.stringify(entry)
        ]);
    }

    property int _reclassifyCount: 0
    Timer {
        id: reclassifyTimer
        interval: 0
        repeat: false
        onTriggered: root.reclassifyAll()
    }
    function scheduleReclassify() {
        reclassifyTimer.restart();
    }

    function reclassifyAll() {
        root._reclassifyCount++;
        let changed = false;
        const all = Array.from(root.list ?? []).concat(root._pendingNotifications ?? []);
        for (let i = 0; i < all.length; i++) {
            const n = all[i];
            if (!n || n._releasing)
                continue;
            const prevSec = n.section;
            const prevBypass = n.bypassDnd;
            root._applyClassification(n, false);
            if (n.section !== prevSec || n.bypassDnd !== prevBypass)
                changed = true;
        }
        if (changed) {
            root.triggerListChange();
            root.scheduleDiskWrite();
        }
    }

    Connections {
        target: root.importanceConf
        function onEnableChanged() { root.scheduleReclassify(); }
        function onPriorityAppsChanged() { root.scheduleReclassify(); }
        function onGeneralAppsChanged() { root.scheduleReclassify(); }
        function onSilentAppsChanged() { root.scheduleReclassify(); }
        function onDndBypassAppsChanged() { root.scheduleReclassify(); }
    }

    function _arraysEqual(a, b) {
        if (!a || !b || a.length !== b.length)
            return false;
        for (let i = 0; i < a.length; i++) {
            if (a[i] !== b[i])
                return false;
        }
        return true;
    }

    // `keys` is one rule name or, for an app, every name it answers to, most specific
    // first (desktop entry, then app name): Settings saves both, so a card has to
    // read, replace and clear them together.
    function appImportanceRule(keys) {
        const conf = root.importanceConf;
        if (!conf)
            return "auto";
        const has = (list, key) => Array.from(list ?? []).some(a => Importance.ruleKey(a) === key);
        for (const raw of [].concat(keys ?? [])) {
            const key = Importance.ruleKey(raw);
            if (!key)
                continue;
            if (has(conf.priorityApps, key))
                return "priority";
            if (has(conf.generalApps, key))
                return "general";
            if (has(conf.silentApps, key))
                return "silent";
        }
        return "auto";
    }

    function setAppImportanceRule(keys, rule) {
        const conf = root.importanceConf;
        const names = [];
        const taken = [];
        for (const raw of [].concat(keys ?? [])) {
            const key = Importance.ruleKey(raw);
            if (!key || taken.includes(key))
                continue;
            taken.push(key);
            names.push(String(raw).trim());
        }
        if (names.length === 0 || !conf)
            return;
        const lists = { priority: "priorityApps", general: "generalApps", silent: "silentApps" };
        for (const section in lists) {
            const current = Array.from(conf[lists[section]] ?? []);
            const next = current.filter(a => !taken.includes(Importance.ruleKey(a)));
            if (section === rule)
                next.push(...names);
            if (!root._arraysEqual(current, next))
                conf[lists[section]] = next;
        }
        root.scheduleReclassify();
    }

    function appDndBypass(targetKey) {
        const key = Importance.normalizeId(targetKey);
        const conf = root.importanceConf;
        if (!key || !conf)
            return false;
        return (conf.dndBypassApps ?? []).some(a => Importance.normalizeId(a) === key);
    }

    function setAppDndBypass(targetKey, enabled) {
        const name = String(targetKey ?? "").trim();
        const key = Importance.normalizeId(name);
        const conf = root.importanceConf;
        if (!key || !conf)
            return;
        const cur = Array.from(conf.dndBypassApps ?? []);
        const next = cur.filter(a => Importance.normalizeId(a) !== key);
        if (enabled)
            next.push(name);
        if (!root._arraysEqual(cur, next))
            conf.dndBypassApps = next;
        root.scheduleReclassify();
    }

    function toggleAppDndBypass(targetKey) {
        root.setAppDndBypass(targetKey, !root.appDndBypass(targetKey));
    }

    function releaseNotificationObject(notifObject) {
        if (!notifObject || notifObject._releasing)
            return;

        notifObject._releasing = true;
        const timer = notifObject.timer;
        notifObject.timer = null;
        if (timer) {
            timer.stop();
            timer.destroy();
        }

        // Drop the server-side QObject/image reference before destroying the
        // wrapper. The guard above prevents this assignment from recursively
        // entering discardNotification.
        notifObject.notification = null;
        notifObject.customActions = [];
        notifObject.internalActionPayload = ({});
        notifObject._qsFilePath = "";
        // Destroy on the next event-loop turn: Repeater releases pooled
        // delegates deferred, and binding re-evaluation against a wrapper
        // destroyed in this same tick logs "assign [undefined]" per property
        // and races in-flight image requests. The fields are already cleared
        // above, so those reads land on empty strings instead.
        Qt.callLater(() => notifObject.destroy());
    }
    
    onListChanged: {
        // Update latest time for each app reactively via reassignment
        const nextLatestTime = Object.assign({}, root.latestTimeForApp);
        root.list.forEach((notif) => {
            if (!notif) return;
            if (!nextLatestTime[notif.appName] || notif.time > nextLatestTime[notif.appName]) {
                nextLatestTime[notif.appName] = Math.max(nextLatestTime[notif.appName] || 0, notif.time);
            }
        });
        // Remove apps that no longer have notifications
        Object.keys(nextLatestTime).forEach((appName) => {
            if (!root.list.some((notif) => notif && notif.appName === appName)) {
                delete nextLatestTime[appName];
            }
        });
        root.latestTimeForApp = nextLatestTime;
    }

    function appNameListForGroups(groups, sortByImportance) {
        return Object.keys(groups).sort((a, b) => {
            // Live updates on top, optionally by importance rank, then by time descending
            const live = (groups[b].live === true) - (groups[a].live === true);
            if (live !== 0)
                return live;
            if (sortByImportance && root.importanceEnabled) {
                const rankA = Importance.sectionRank(groups[a].section);
                const rankB = Importance.sectionRank(groups[b].section);
                if (rankA !== rankB)
                    return rankA - rankB;
            }
            return groups[b].time - groups[a].time;
        });
    }

    // Phone notifications are routed to the Phone tab only when the user opted out of
    // mirroring them here and a phone is actually there to show them.
    readonly property bool hidePhoneNotifications: (KdeConnectService._enabled
        && KdeConnectService.activeReachable
        && !(Config.options?.phone?.mirrorNotificationsToDesktop ?? true))
        // The ii tools app mirrors them over ii link: KDE Connect's copy would be a double.
        || IiLinkService.mirrorsNotifications

    function isKdeConnectAppName(appName) {
        const appNameLower = String(appName || "").toLowerCase();
        return appNameLower === "kdeconnect"
            || appNameLower === "kde connect"
            || appNameLower === "org.kde.kdeconnect"
            || KdeConnectService.devices.some(d => d.name && d.name.toLowerCase() === appNameLower);
    }

    // Only the notifications plugin relays phone notifications ("notification"
    // event); pairing, transfers, pings and calls are the daemon's own.
    function isPhoneRelay(notification) {
        if (!root.isKdeConnectAppName(notification?.appName)) return false;
        const eventId = notification?.hints?.["x-kde-eventId"];
        return eventId === undefined || eventId === null || eventId === "" || eventId === "notification";
    }

    // `popups`: phone relays are popup-only; the history list never shows them.
    function groupsForList(list, popups) {
        const groups = {};
        list.forEach((notif) => {
            if (!notif) return;
            if (notif.phone && !popups) return;
            const isKdeConnect = root.isKdeConnectAppName(notif.appName);

            if (isKdeConnect && (root.hidePhoneNotifications || KdeConnectService.isIgnoredNotification(notif))) {
                return;
            }

            if (!String(notif.summary || "").trim() && !String(notif.body || "").trim()) {
                return;
            }

            // Each live update is a group of its own, never folded into its app's.
            if (notif.live) {
                groups[notif.appName + " · live " + notif.notificationId] = {
                    appName: notif.appName,
                    appIcon: notif.appIcon,
                    notifications: [notif],
                    time: notif.time,
                    live: true
                };
                return;
            }

            if (!groups[notif.appName]) {
                groups[notif.appName] = {
                    appName: notif.appName,
                    appIcon: notif.appIcon,
                    notifications: [],
                    time: 0,
                    section: notif.section || "general",
                    origin: notif.origin || ""
                };
            }
            groups[notif.appName].notifications.push(notif);
            if (Importance.sectionRank(notif.section) < Importance.sectionRank(groups[notif.appName].section))
                groups[notif.appName].section = notif.section;
            // Always set to the latest time in the group
            groups[notif.appName].time = latestTimeForApp[notif.appName] || notif.time;
        });
        return groups;
    }

    function sectionGroupsForList(list) {
        const groups = {};
        (list ?? []).forEach((notif) => {
            if (!notif) return;
            if (notif.phone) return;
            const isKdeConnect = root.isKdeConnectAppName(notif.appName);
            if (isKdeConnect && (root.hidePhoneNotifications || KdeConnectService.isIgnoredNotification(notif))) {
                return;
            }
            if (!String(notif.summary || "").trim() && !String(notif.body || "").trim()) {
                return;
            }

            if (notif.live) {
                const liveKey = "live::" + notif.appName + " · live " + notif.notificationId;
                groups[liveKey] = {
                    key: liveKey,
                    section: "live",
                    appName: notif.appName,
                    appIcon: notif.appIcon,
                    origin: notif.origin || "",
                    desktopEntry: notif.desktopEntry || "",
                    targetKey: notif.origin || notif.appName,
                    targetLabel: notif.origin || notif.appName,
                    isSite: Boolean(notif.origin),
                    notifications: [notif],
                    time: notif.time,
                    live: true
                };
                return;
            }

            const sec = root.importanceEnabled ? (notif.section || "general") : "general";
            const target = Importance.targetFor(notif, notif.origin || "");
            const bucketId = target.isSite ? (notif.appName + "::" + target.key) : notif.appName;
            const groupKey = sec + "::" + bucketId;
            if (!groups[groupKey]) {
                groups[groupKey] = {
                    key: groupKey,
                    section: sec,
                    appName: notif.appName,
                    appIcon: notif.appIcon,
                    origin: notif.origin || "",
                    desktopEntry: notif.desktopEntry || "",
                    targetKey: target.key || notif.appName,
                    targetLabel: target.label || notif.appName,
                    isSite: target.isSite,
                    // What a rule made from this card is saved under: the site alone, or
                    // the app's desktop entry and name.
                    ruleKeys: [target.key || notif.appName],
                    notifications: [],
                    time: 0,
                    live: false
                };
            }
            if (!target.isSite && notif.desktopEntry && !groups[groupKey].ruleKeys.includes(notif.desktopEntry))
                groups[groupKey].ruleKeys.unshift(notif.desktopEntry);
            groups[groupKey].notifications.push(notif);
            if (notif.time > groups[groupKey].time)
                groups[groupKey].time = notif.time;
        });
        return groups;
    }

    function sectionRows(silentExpanded) {
        return Importance.buildSectionRows(root.sectionGroupsByKey, {
            importanceEnabled: root.importanceEnabled,
            silentExpanded: silentExpanded === true
        });
    }

    // Whether a notification's app name is this dock app: the same loose match
    // the dock button uses to ring when one arrives.
    function appNameMatches(notifAppName, ...targets) {
        const appName = String(notifAppName || "").toLowerCase();
        if (appName === "")
            return false;
        return targets.some(target => {
            const name = String(target || "").toLowerCase();
            return name !== "" && (appName === name || name.includes(appName) || appName.includes(name));
        });
    }

    // The tracked notifications of one app, newest first, for its dock menu.
    function notificationsForApp(appId, appName) {
        return (root.list ?? [])
            .filter(notif => notif && root.appNameMatches(notif.appName, appName, appId)
                && (String(notif.summary || "").trim() || String(notif.body || "").trim()))
            .sort((a, b) => b.time - a.time);
    }

    // Computed group bindings - automatically cached by the QML engine and re-evaluated reactively.
    property var groupsByAppName: groupsForList(root.list)
    property var sectionGroupsByKey: sectionGroupsForList(root.list)
    property var popupGroupsByAppName: groupsForList(root.popupList, true)
    property list<string> appNameList: appNameListForGroups(root.groupsByAppName, false)
    property list<string> popupAppNameList: appNameListForGroups(root.popupGroupsByAppName, true)

    // fdo notification categories → sound naming spec events. Exact match is
    // tried first, then the part before the first dot ("im.received" → "im").
    readonly property var categorySoundMap: ({
        "im.received": "message-new-instant",
        "im": "message",
        "email.arrived": "message-new-email",
        "email": "message-new-email",
        "call.incoming": "phone-incoming-call",
        "device.added": "device-added",
        "device.removed": "device-removed",
        "device.error": "dialog-error",
        "network.connected": "network-connectivity-established",
        "network.disconnected": "network-connectivity-lost",
        "transfer.complete": "complete",
        "transfer.error": "dialog-error"
    })

    function soundPolicyFor(appName) {
        const conf = Config.options?.sounds;
        if (!conf) return "play";
        const lower = (appName || "").toLowerCase();
        const neverApps = conf.neverPlayApps ?? [];
        const alwaysApps = conf.alwaysPlayApps ?? [];
        if (neverApps.some(app => app.toLowerCase() === lower)) return "mute";
        if (alwaysApps.some(app => app.toLowerCase() === lower)) return "play";
        return conf.notificationDefaultPolicy ?? "play";
    }

    function appSoundsMuted(appName) {
        const conf = Config.options?.sounds;
        if (!conf) return false;
        const lower = (appName || "").toLowerCase();
        const neverApps = conf.neverPlayApps ?? [];
        return neverApps.some(app => app.toLowerCase() === lower);
    }

    function toggleAppSoundMute(appName) {
        if (!appName) return;
        const conf = Config.options?.sounds;
        if (!conf) return;
        const lower = appName.toLowerCase();
        const neverApps = conf.neverPlayApps ?? [];
        const alwaysApps = conf.alwaysPlayApps ?? [];
        if (root.appSoundsMuted(appName)) {
            conf.neverPlayApps = neverApps.filter(app => app.toLowerCase() !== lower);
        } else {
            conf.alwaysPlayApps = alwaysApps.filter(app => app.toLowerCase() !== lower);
            conf.neverPlayApps = [...neverApps, appName];
        }
    }

    // Follows the fdo notification spec: apps can suppress the sound or request
    // a specific one via hints. Do-not-disturb (silent) mutes everything except
    // notifications allowed to break through DND; Silent section never plays sound.
    function playNotificationSound(notification, notifObject) {
        if (root.importanceEnabled && notifObject?.section === "silent") return;
        const bypass = notifObject?.bypassDnd === true;
        if ((root.effectiveSilent && !bypass) || (root.inSession && root.spaceSession.profile === "quiet")) return;
        const hints = notification.hints ?? {};
        if (hints["suppress-sound"] || notification.expireTimeout === 0) return;
        if (root.soundPolicyFor(notification.appName) === "mute") return;

        if (hints["sound-file"]) {
            SoundService.playEventFile("notifications", hints["sound-file"]);
            return;
        }

        const events = [];
        if (hints["sound-name"]) events.push(hints["sound-name"]);
        const category = hints["category"] ?? "";
        if (category !== "") {
            if (root.categorySoundMap[category]) events.push(root.categorySoundMap[category]);
            const prefix = category.split(".")[0];
            if (root.categorySoundMap[prefix]) events.push(root.categorySoundMap[prefix]);
        }
        if (Importance.normalizeUrgency(notification.urgency) === "2") events.push("dialog-warning");
        events.push("message-new-instant");
        SoundService.playEvent("notifications", events);
    }

    // Quickshell's notification IDs starts at 1 on each run, while saved notifications
    // can already contain higher IDs. This is for avoiding id collisions
    property int idOffset
    signal initDone();
    signal notify(notification: var);
    signal discard(id: int);
    signal discardAll();
    signal timeout(id: var);
    // The sender of an internal notification is this process, so custom action
    // identifiers come back here rather than trying to call a dead notify-send.
    signal internalActionInvoked(string identifier, int notificationId, var payload);

    // A replacement notification keeps the freedesktop notification id. Keep
    // the same wrapper too, otherwise a long-running task such as an Ollama
    // pull would fill the center with one entry per percentage update.
    function findTrackedNotification(notificationId: int): var {
        const listed = root.list.find(notif => notif && notif.notificationId === notificationId);
        if (listed)
            return listed;
        return root._pendingNotifications.find(notif => notif && notif.notificationId === notificationId) ?? null;
    }

    function canShowPopup(notifObject) {
        if (!notifObject)
            return false;
        if (root.importanceEnabled && notifObject.section === "silent")
            return false;
        if (GlobalStates?.sidebarRightOpen ?? false)
            return false;
        if (root.inSession && root.spaceSession.profile === "noPopups")
            return false;
        if (root.effectiveSilent && !notifObject.bypassDnd)
            return false;
        return true;
    }

    function armNotificationTimeout(notifObject, notification) {
        // A phone relay must always leave: it has no place in the history.
        const expireTimeout = notifObject?.phone ? -1
            : (notification?.expireTimeout ?? notifObject?.internalExpireTimeout ?? -1);
        if (!root.canShowPopup(notifObject) || expireTimeout === 0)
            return;
        const interval = expireTimeout < 0
            ? (Config?.options.notifications.timeout ?? 7000)
            : expireTimeout;
        notifObject.popup = true;
        if (notifObject.timer) {
            notifObject.timer.interval = interval;
            notifObject.timer.restart();
        } else {
            notifObject.timer = notifTimerComponent.createObject(root, {
                "notificationId": notifObject.notificationId,
                "interval": interval,
            });
        }
    }

    function nextInternalNotificationId(): int {
        let candidate = -1;
        const used = new Set(Array.from(root.list ?? []).concat(root._pendingNotifications ?? [])
            .filter(notif => notif !== null && notif !== undefined)
            .map(notif => Number(notif.notificationId)));
        while (used.has(candidate))
            candidate--;
        return candidate;
    }

    /**
     * Adds a shell-owned notification without spawning notify-send. Actions
     * are regular `customActions`, so every notification surface dispatches
     * them through executeShellAction and the caller receives one signal.
     */
    function publishInternalNotification(options: var): var {
        const notificationId = root.nextInternalNotificationId();
        const appName = String(options?.appName ?? "Quickshell");
        const notifObject = notifComponent.createObject(root, {
            "notificationId": notificationId,
            "internal": true,
            "appName": appName,
            "appIcon": String(options?.appIcon ?? ""),
            "image": String(options?.image ?? ""),
            "summary": String(options?.summary ?? ""),
            "body": String(options?.body ?? ""),
            "urgency": Importance.normalizeUrgency(options?.urgency ?? "normal"),
            "category": String(options?.category ?? ""),
            "desktopEntry": String(options?.desktopEntry ?? ""),
            "origin": String(options?.origin ?? ""),
            "time": Date.now(),
            "internalExpireTimeout": Number(options?.expireTimeout ?? -1)
        });
        if (!notifObject)
            return null;
        notifObject.customActions = Array.from(options?.actions ?? []).filter(action => {
            return String(action?.identifier ?? "").startsWith("__qs_")
                && String(action?.text ?? "").length > 0;
        });
        notifObject.internalActionPayload = options?.actionPayload ?? ({});
        notifObject.live = options?.live === true;
        notifObject.phone = options?.phone === true;
        notifObject.liveData = options?.liveData ?? null;
        root._applyClassification(notifObject, true);
        // `quiet`, Silent section, or DND (without bypass): keep in history without popup/sound.
        const suppressedByDnd = root.effectiveSilent && !notifObject.bypassDnd;
        const suppressedBySection = root.importanceEnabled && notifObject.section === "silent";
        const suppressed = options?.quiet === true || suppressedByDnd || suppressedBySection;
        // Phone relays are popup-only (their home is the Phone tab): if they cannot
        // pop up (silent section, DND without bypass, sidebar open), never keep them
        // stuck invisible in `root.list`.
        if (notifObject.phone && (suppressed || !root.canShowPopup(notifObject))) {
            root.releaseNotificationObject(notifObject);
            return null;
        }
        root._pendingNotifications.push(notifObject);
        batchNotificationTimer.restart();
        if (suppressed) {
            root.scheduleDiskWrite();
            return notificationId;
        }
        if (root.canShowPopup(notifObject)) {
            root.armNotificationTimeout(notifObject, null);
            root.unread++;
        }
        if (options?.sound === true && !root.appSoundsMuted(appName))
            SoundService.playEvent("notifications", ["message-new-instant"]);
        root.notify(notifObject);
        root.scheduleDiskWrite();
        return notificationId;
    }

	NotificationServer {
        id: notifServer
        // actionIconsSupported: true
        actionsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        bodySupported: true
        imageSupported: true
        keepOnReload: false
        persistenceSupported: true

        onNotification: (notification) => {
            const isKdeConnect = root.isKdeConnectAppName(notification.appName);

            // The KDE Connect daemon reports outgoing file transfer results only
            // through this notification. The service consumes it, publishes a
            // translated shell notification instead, and the raw English one
            // stays hidden.
            if (isKdeConnect && KdeConnectService.considerTransferNotification(notification)) {
                notification.tracked = true;
                return;
            }

            // Filter out empty or unwanted System UI / lockscreen placeholder notifications from phone
            if (isKdeConnect && KdeConnectService.isIgnoredNotification(notification)) {
                notification.tracked = true;
                const existingNotifObject = root.findTrackedNotification(notification.id + root.idOffset);
                if (existingNotifObject) {
                    root.discardNotification(notification.id + root.idOffset);
                }
                return;
            }

            // Also ignore general notifications that have completely empty summary and body
            const summaryTrimmed = String(notification.summary || "").trim();
            const bodyTrimmed = String(notification.body || "").trim();
            if (!summaryTrimmed && !bodyTrimmed) {
                notification.tracked = true;
                return;
            }

            if (isKdeConnect && root.hidePhoneNotifications) {
                notification.tracked = true;
                return;
            }

            // Phone relays live in the Phone tab. Here they are popup-only: one that cannot
            // pop up never enters `root.list`, and a repeat of something already shown is
            // dropped (anti-spam). The repeat check also records the notification as shown,
            // so it only runs once a popup is possible.
            const isPhone = root.isPhoneRelay(notification);

            notification.tracked = true
            const notificationId = notification.id + root.idOffset;
            const existingNotifObject = root.findTrackedNotification(notificationId);
            if (existingNotifObject) {
                if (isPhone && (!root.canShowPopup(existingNotifObject)
                        || KdeConnectService.isRepeatedPhoneNotification(notification.summary, notification.body)))
                    return;
                existingNotifObject.notification = notification;
                existingNotifObject.time = Date.now();
                existingNotifObject.category = String(notification?.hints?.category ?? "");
                existingNotifObject.desktopEntry = String(notification?.desktopEntry ?? notification?.hints?.["desktop-entry"] ?? "");
                existingNotifObject.origin = "";
                existingNotifObject.urgency = Importance.normalizeUrgency(notification.urgency);
                root._handleShellNotification(existingNotifObject);
                root._applyClassification(existingNotifObject, true);
                if (root.canShowPopup(existingNotifObject))
                    root.armNotificationTimeout(existingNotifObject, notification);
                root.notify(existingNotifObject);
                root.triggerListChange();
                root.scheduleDiskWrite();
                return;
            }

            const newNotifObject = notifComponent.createObject(root, {
                "notificationId": notificationId,
                "notification": notification,
                "time": Date.now(),
                "phone": isPhone,
            });

            root._handleShellNotification(newNotifObject);
            root._applyClassification(newNotifObject, true);

            // A phone relay that cannot pop up (e.g. Silent section, DND without bypass,
            // sidebar open) must not sit invisible in `root.list`.
            if (isPhone && !root.canShowPopup(newNotifObject)) {
                root.releaseNotificationObject(newNotifObject);
                notification.expire();
                return;
            }
            if (isPhone && KdeConnectService.isRepeatedPhoneNotification(notification.summary, notification.body)) {
                root.releaseNotificationObject(newNotifObject);
                return;
            }

            try {
                root.playNotificationSound(notification, newNotifObject);
            } catch (e) {
                console.log("[Notifications] Sound playback error: " + e);
            }

            // Batch notifications to avoid rapid list updates
            root._pendingNotifications.push(newNotifObject);
            batchNotificationTimer.restart();

            // Popup
            if (root.canShowPopup(newNotifObject)) {
                root.armNotificationTimeout(newNotifObject, notification);
                if (!isPhone)
                    root.unread++;
            }
            root.notify(newNotifObject);
            // Schedule disk write instead of immediate write
            root.scheduleDiskWrite();
        }
    }

    function markAllRead() {
        root.unread = 0;
    }

    // Inject QML-handled action buttons for shell-internal notifications (screenshots, recordings).
    // Actions prefixed with "__qs_" are handled directly in QML via Quickshell.execDetached
    // instead of action.invoke(), since the original sender (notify-send) has already exited.
    function _handleShellNotification(notifObj) {
        var appName = notifObj.appName || "";
        var appIcon = notifObj.appIcon || "";
        var body = notifObj.body || "";

        // notify-send -i camera-photo → appIcon === "camera-photo"
        var isScreenshot = appIcon === "camera-photo";
        // notify-send -a 'Recorder' → appName === "Recorder"
        var isRecording = appName === "Recorder";

        // The battery warns before it suspends the machine, and the countdown is cancellable.
        if (notifObj.notification?.hints?.["x-qs-notif"] === "battery-suspend-warn") {
            notifObj.customActions = [
                { "identifier": "__qs_battery_suspend_now", "text": Translation.tr("Suspend now") },
                { "identifier": "__qs_battery_suspend_cancel", "text": Translation.tr("Stay awake") }
            ];
            return;
        }

        // The "Keep awake" timer warns before it expires and offers to push the deadline out.
        // Matched on a private hint rather than the icon: notify-send's -i doesn't reach appIcon.
        if (notifObj.notification?.hints?.["x-qs-notif"] === "keepawake-warn") {
            notifObj.customActions = [
                { "identifier": "__qs_keepawake_extend", "text": Translation.tr("Extend %1").arg(Idle.formatMinutes(Idle.extendMinutes)) },
                { "identifier": "__qs_keepawake_off", "text": Translation.tr("Stop") }
            ];
            return;
        }

        if (!isScreenshot && !isRecording) return;

        // Parse file path from body: "Saved to: /path" or "Saved to /path"
        var match = body.match(/(?:Saved to:?|Copied to)\s*(.+)/i);
        if (!match) return;
        var filePath = match[1].trim();
        if (!filePath || filePath.charAt(0) !== "/") return;

        var actions = [];
        if (isScreenshot) {
            actions.push(
                { "identifier": "__qs_open_file", "text": Translation.tr("Open"), "icon": "open_in_new", "iconOnly": true },
                { "identifier": "__qs_open_folder", "text": Translation.tr("Folder"), "icon": "folder_open" },
                { "identifier": "__qs_delete_file", "text": Translation.tr("Delete"), "icon": "delete" }
            );
        } else if (isRecording) {
            actions.push(
                { "identifier": "__qs_open_file", "text": Translation.tr("Open"), "icon": "open_in_new", "iconOnly": true },
                { "identifier": "__qs_open_folder", "text": Translation.tr("Folder"), "icon": "folder_open" },
                // The file itself, not the body text the card's own copy button takes -
                // label and glyph both say so, since the two sit in the same card.
                { "identifier": "__qs_copy_file", "text": Translation.tr("Copy video"), "icon": "movie" }
            );
        }

        notifObj.customActions = actions;
        notifObj._qsFilePath = filePath;
    }

    // Execute a QML-handled notification action (identified by "__qs_" prefix).
    function executeShellAction(notifObj, identifier) {
        if (String(identifier).startsWith("__qs_calendar_") || String(identifier).startsWith("__qs_reminder_")
                || String(identifier).startsWith("__qs_health_") || String(identifier).startsWith("__qs_qtrebuild_")
                || String(identifier).startsWith("__qs_phonecall_")) {
            root.internalActionInvoked(identifier, notifObj?.notificationId ?? 0, notifObj?.internalActionPayload ?? ({}));
            return;
        }
        if (identifier === "__qs_phonelive_open") {
            KdeConnectService.openNotificationIntent(notifObj?.internalActionPayload?.publicId ?? "");
            return;
        }
        if (identifier === "__qs_battery_suspend_now") {
            Battery.suspendNow();
            return;
        } else if (identifier === "__qs_battery_suspend_cancel") {
            Battery.cancelAutomaticSuspend(true);
            return;
        }
        // Keep-awake actions carry no file, so they're handled before the file-path guard
        if (identifier === "__qs_keepawake_extend") {
            Idle.extendBy(Idle.extendMinutes);
            return;
        } else if (identifier === "__qs_keepawake_off") {
            Idle.toggleInhibit(false);
            return;
        }

        var filePath = notifObj._qsFilePath || "";
        if (!filePath) return;

        if (identifier === "__qs_open_file" || identifier === "__qs_open_folder")
            WorkspaceHomes.markIntent(); // Opens an app: a deliberate launch for the home workspaces

        if (identifier === "__qs_open_file") {
            Quickshell.execDetached(["bash", "-c", 'xdg-open "$1"', "_", filePath]);
        } else if (identifier === "__qs_open_folder") {
            var dirPath = filePath.replace(/\/[^\/]*$/, "");
            Quickshell.execDetached(["bash", "-c", 'xdg-open "$1"', "_", dirPath]);
        } else if (identifier === "__qs_delete_file") {
            Quickshell.execDetached(["bash", "-c", 'rm -f "$1"', "_", filePath]);
        } else if (identifier === "__qs_copy_file") {
            // A real file copy (uri-list + file-manager targets), not the path as
            // text: the paste lands as the video itself in chats and editors.
            Quickshell.execDetached(["python3",
                Directories.scriptPath + "/clipboard/copy_file_to_clipboard.py", filePath]);
        }
    }

    function discardNotification(id) {
        console.log("[Notifications] Discarding notification with ID: " + id);
        const matchesId = notif => notif && notif.notificationId === id;
        const targets = Array.from(root.list ?? []).concat(root._pendingNotifications ?? [])
            .filter(matchesId)
            .filter((notif, index, values) => values.indexOf(notif) === index);
        const notifServerIndex = notifServer.trackedNotifications.values.findIndex((notif) => notif.id + root.idOffset === id);
        if (targets.length > 0) {
            root.list = root.list.filter(notif => !matchesId(notif));
            root._pendingNotifications = root._pendingNotifications.filter(notif => !matchesId(notif));
            targets.forEach(notif => root.releaseNotificationObject(notif));
            root.scheduleDiskWrite();
        }
        if (notifServerIndex !== -1) {
            notifServer.trackedNotifications.values[notifServerIndex].dismiss()
        }
        root.discard(id); // Emit signal
    }

    /** `includeLive`: only for a hand gesture on the live card itself. */
    function discardMultipleNotifications(ids, includeLive) {
        if (!ids || ids.length === 0) return;
        if (!includeLive) {
            const liveIds = new Set(Array.from(root.list ?? []).concat(root._pendingNotifications ?? [])
                .filter(n => n && n.live).map(n => n.notificationId));
            ids = ids.filter(id => !liveIds.has(id));
            if (ids.length === 0) return;
        }
        const idSet = new Set(ids);
        const matchesId = notif => notif && idSet.has(notif.notificationId);
        const targets = Array.from(root.list ?? []).concat(root._pendingNotifications ?? [])
            .filter(matchesId)
            .filter((notif, index, values) => values.indexOf(notif) === index);
        root.list = root.list.filter(notif => !matchesId(notif));
        root._pendingNotifications = root._pendingNotifications.filter(notif => !matchesId(notif));
        targets.forEach(notif => root.releaseNotificationObject(notif));
        root.scheduleDiskWrite();
        notifServer.trackedNotifications.values.forEach(notif => {
            if (idSet.has(notif.id + root.idOffset)) {
                notif.dismiss();
            }
        });
        ids.forEach(id => root.discard(id));
    }

    function discardSection(section) {
        if (!section || section === "live")
            return;
        const ids = Array.from(root.list ?? []).concat(root._pendingNotifications ?? [])
            .filter(notif => notif && !notif.live && (notif.section || "general") === section)
            .map(notif => notif.notificationId);
        if (ids.length > 0)
            root.discardMultipleNotifications(ids, false);
    }

    function discardAllNotifications() {
        // Live updates survive "clear all"; they only go by hand or when they end.
        const targets = Array.from(root.list ?? []).concat(root._pendingNotifications ?? [])
            .filter(notif => notif && !notif.live)
            .filter((notif, index, values) => values.indexOf(notif) === index);
        root.list = root.list.filter(notif => notif && notif.live);
        root._pendingNotifications = root._pendingNotifications.filter(notif => notif && notif.live);
        targets.forEach(notif => root.releaseNotificationObject(notif));
        root.scheduleDiskWrite();
        notifServer.trackedNotifications.values.forEach((notif) => {
            notif.dismiss()
        })
        targets.forEach(notif => root.discard(notif.notificationId));
    }

    function cancelTimeout(id) {
        const index = root.list.findIndex((notif) => notif && notif.notificationId === id);
        // The timer is gone once it has fired.
        if (root.list[index] != null)
            root.list[index].timer?.stop();
    }

    function timeoutNotification(id) {
        const index = root.list.findIndex((notif) => notif && notif.notificationId === id);
        if (root.list[index] != null)
            root.list[index].popup = false;
        root.timeout(id);
        root._dropPhoneRelays();
    }

    function timeoutAll() {
        root.popupList.forEach((notif) => {
            root.timeout(notif.notificationId);
        })
        root.popupList.forEach((notif) => {
            notif.popup = false;
        });
        root._dropPhoneRelays();
    }

    // A phone relay whose popup ended leaves the shell. Expired, not dismissed:
    // the phone keeps its notification, and the Phone tab keeps showing it.
    function _dropPhoneRelays() {
        const gone = Array.from(root.list ?? []).filter(notif => notif && notif.phone && !notif.popup);
        if (gone.length === 0) return;
        const goneIds = new Set(gone.map(notif => notif.notificationId));
        root.list = root.list.filter(notif => !(notif && goneIds.has(notif.notificationId)));
        // Release the wrappers first so expiring the server side can't loop
        // back into discardNotification (which would dismiss on the phone).
        gone.forEach(notif => root.releaseNotificationObject(notif));
        notifServer.trackedNotifications.values.forEach(notif => {
            if (goneIds.has(notif.id + root.idOffset))
                notif.expire();
        });
    }

    function attemptInvokeAction(id, notifIdentifier) {
        console.log("[Notifications] Attempting to invoke action with identifier: " + notifIdentifier + " for notification ID: " + id);
        const notifServerIndex = notifServer.trackedNotifications.values.findIndex((notif) => notif.id + root.idOffset === id);
        console.log("Notification server index: " + notifServerIndex);
        if (notifServerIndex !== -1) {
            const notifServerNotif = notifServer.trackedNotifications.values[notifServerIndex];
            const action = notifServerNotif.actions.find((action) => action.identifier === notifIdentifier);
            // console.log("Action found: " + JSON.stringify(action));
            // The app may open a window for it: a deliberate launch for the home workspaces.
            WorkspaceHomes.markIntent();
            action.invoke()
        } 
        else {
            console.log("Notification not found in server: " + id)
        }
        root.discardNotification(id);
    }

    function triggerListChange() {
        root.list = root.list.slice(0)
    }

    function refresh() {
        notifFileView.reload()
    }

    Component.onCompleted: {
        refresh()
    }

    property bool _initialized: false

    FileView {
        id: notifFileView
        path: Qt.resolvedUrl(filePath)
        atomicWrites: true
        onLoaded: {
            if (root._initialized) return;
            const fileContents = notifFileView.text();
            try {
                const parsed = JSON.parse(fileContents || "[]");
                const filtered = parsed.filter(notif => {
                    if (!notif) return false;
                    // Phone relays saved by older versions: their home is the Phone tab.
                    if (root.isPhoneRelay(notif)) return false;
                    if (!String(notif.summary || "").trim() && !String(notif.body || "").trim()) return false;
                    return true;
                });
                const retained = filtered.length > root.maximumHistoryEntries
                    ? Importance.selectHistoryEvictions(filtered, root.maximumHistoryEntries, 0).retained
                    : filtered;
                root.list = retained.map((notif) => {
                    const hasImportanceFields = notif.section !== undefined
                        || notif.category !== undefined
                        || notif.desktopEntry !== undefined
                        || notif.origin !== undefined;
                    const obj = notifComponent.createObject(root, {
                        "notificationId": notif.notificationId,
                        "actions": [], // Notification actions are meaningless if they're not tracked by the server or the sender is dead
                        "appIcon": notif.appIcon,
                        "appName": notif.appName,
                        "body": notif.body,
                        "image": notif.image,
                        "summary": notif.summary,
                        "time": notif.time,
                        "urgency": Importance.normalizeUrgency(notif.urgency),
                        "category": String(notif.category ?? ""),
                        "desktopEntry": String(notif.desktopEntry ?? ""),
                        "origin": String(notif.origin ?? ""),
                        "section": hasImportanceFields ? String(notif.section || "general") : "general",
                        "legacyHistory": !hasImportanceFields
                    });
                    if (obj)
                        root._applyClassification(obj, false);
                    return obj;
                });
                if (filtered.length !== parsed.length || parsed.length > root.maximumHistoryEntries)
                    root.scheduleDiskWrite();
            } catch (e) {
                console.log("[Notifications] Error parsing notifications JSON: " + e);
            }
            // Find largest notificationId
            let maxId = 0;
            root.list.forEach((notif) => {
                if (!notif) return;
                maxId = Math.max(maxId, notif.notificationId);
            });

            console.log("[Notifications] File loaded");
            root.idOffset = maxId;
            root._initialized = true;
            root.initDone();
        }
        onLoadFailed: (error) => {
            if(error != FileViewError.FileNotFound) {
                console.log("[Notifications] Error loading file: " + error);
                return;
            }
            // Lazy-rstoration: a transient missing file (hot-reload / restart /
            // partial disk I/O) should not erase the user's existing
            // notifications history. Only seed an empty list past the grace
            // window if the file is genuinely absent.
            if (Date.now() - root.initTimestamp > root.missingFileGracePeriod) {
                console.log("[Notifications] File genuinely missing, creating new file.")
                root.list = []
                root.scheduleDiskWrite();
            } else {
                missingFileRetryTimer.restart()
            }
        }
    }

    Timer {
        id: missingFileRetryTimer
        interval: root.missingFileRetryInterval
        repeat: false
        onTriggered: notifFileView.reload()
    }
}
