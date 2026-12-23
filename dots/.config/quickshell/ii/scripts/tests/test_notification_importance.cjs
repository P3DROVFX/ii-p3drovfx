const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');

const root = path.resolve(__dirname, '../..');
const src = fs
    .readFileSync(path.join(root, 'services/notifications/importance.js'), 'utf8')
    .replace(/^\.pragma library\s*/, '');

const ctx = vm.createContext({});
vm.runInContext(src, ctx);

const {
    classify,
    normalizeUrgency,
    extractBrowserOrigin,
    shouldBypassDnd,
    selectHistoryEvictions,
    buildSectionRows,
    sectionRank
} = ctx;

test('normalizeUrgency maps strings, numbers and enum names to 0/1/2', () => {
    assert.equal(normalizeUrgency('critical'), '2');
    assert.equal(normalizeUrgency('Critical'), '2');
    assert.equal(normalizeUrgency(2), '2');
    assert.equal(normalizeUrgency('2'), '2');
    assert.equal(normalizeUrgency('NotificationUrgency.Critical'), '2');
    assert.equal(normalizeUrgency('low'), '0');
    assert.equal(normalizeUrgency(0), '0');
    assert.equal(normalizeUrgency('0'), '0');
    assert.equal(normalizeUrgency('normal'), '1');
    assert.equal(normalizeUrgency(1), '1');
    assert.equal(normalizeUrgency(''), '1');
    assert.equal(normalizeUrgency(undefined), '1');
});

test('extractBrowserOrigin parses Chromium markup, plain domain, URL and hints', () => {
    assert.equal(
        extractBrowserOrigin({
            appName: 'Chromium',
            body: '<a href="https://web.whatsapp.com">web.whatsapp.com</a>\n\nOi!'
        }),
        'web.whatsapp.com'
    );
    assert.equal(
        extractBrowserOrigin({
            appName: 'Google Chrome',
            body: 'https://www.github.com/org/repo\nPR merged'
        }),
        'github.com'
    );
    assert.equal(
        extractBrowserOrigin({
            appName: 'Brave',
            body: 'mail.google.com\nNew email'
        }),
        'mail.google.com'
    );
    assert.equal(
        extractBrowserOrigin({
            appName: 'Firefox',
            hints: { 'x-kde-origin-name': 'discord.com' },
            body: 'Hello'
        }),
        'discord.com'
    );
    assert.equal(
        extractBrowserOrigin({
            appName: 'Kitty',
            body: 'example.com\nNot a browser'
        }),
        ''
    );
});

test('criterion: live always resolves to live', () => {
    const res = classify(
        { live: true, appName: 'File Manager', summary: 'Copying' },
        { enable: true, silentApps: ['File Manager'] }
    );
    assert.equal(res.section, 'live');
    assert.equal(res.reason, 'live');
});

test('criterion: disabled importance returns general (except live) and no DND bypass', () => {
    const res = classify(
        { appName: 'Alarm', category: 'alarm', urgency: 'critical' },
        { enable: false, dndBypassApps: ['Alarm'] }
    );
    assert.equal(res.section, 'general');
    assert.equal(res.reason, 'disabled');
    assert.equal(res.bypassDnd, false);

    const liveRes = classify({ live: true, appName: 'File Manager' }, { enable: false });
    assert.equal(liveRes.section, 'live');
});

test('criterion: user rules override internal, category, urgency and known apps', () => {
    // Override known priority app to silent
    let res = classify(
        { appName: 'Discord', category: 'im.received', urgency: 'critical' },
        { enable: true, silentApps: ['discord'] }
    );
    assert.equal(res.section, 'silent');
    assert.equal(res.reason, 'user_rule');

    // Override known silent app to priority
    res = classify(
        { appName: 'Spotify', urgency: 'low' },
        { enable: true, priorityApps: ['Spotify'] }
    );
    assert.equal(res.section, 'priority');
    assert.equal(res.reason, 'user_rule');

    // Override internal reminder to general
    res = classify(
        { internal: true, appName: 'Reminder', category: 'reminder', urgency: 'critical' },
        { enable: true, generalApps: ['Reminder'] }
    );
    assert.equal(res.section, 'general');
    assert.equal(res.reason, 'user_rule');

    // Site-level rule for Chromium origin
    res = classify(
        { appName: 'Chromium', body: '<a href="https://web.whatsapp.com">web.whatsapp.com</a>\nHi' },
        { enable: true, silentApps: ['web.whatsapp.com'] }
    );
    assert.equal(res.section, 'silent');
    assert.equal(res.reason, 'user_rule');
    assert.equal(res.targetKey, 'web.whatsapp.com');
    assert.equal(res.isSite, true);

    // Site rule beats browser rule (more specific key wins)
    res = classify(
        { appName: 'Google Chrome', body: '<a href="https://news.com">news.com</a>\nBreaking' },
        { enable: true, priorityApps: ['Google Chrome'], silentApps: ['news.com'] }
    );
    assert.equal(res.section, 'silent');
    assert.equal(res.reason, 'user_rule');

    res = classify(
        { appName: 'Google Chrome', body: '<a href="https://web.whatsapp.com">web.whatsapp.com</a>\nPing' },
        { enable: true, silentApps: ['Google Chrome'], priorityApps: ['web.whatsapp.com'] }
    );
    assert.equal(res.section, 'priority');
    assert.equal(res.reason, 'user_rule');

    // Desktop entry rule matches even when notification appName differs from menu name
    res = classify(
        { appName: 'Telegram', desktopEntry: 'org.telegram.desktop.desktop' },
        { enable: true, generalApps: ['Telegram Desktop', 'org.telegram.desktop'] }
    );
    assert.equal(res.section, 'general');
    assert.equal(res.reason, 'user_rule');
});

test('criterion: internal origin elevates alarms, battery, reminders, critical health and keeps downloads/recordings general', () => {
    assert.equal(
        classify({ internal: true, appName: 'Reminder', category: 'reminder' }, { enable: true }).section,
        'priority'
    );
    assert.equal(
        classify({ internal: true, appName: 'System Health', urgency: 'critical' }, { enable: true }).section,
        'priority'
    );
    assert.equal(
        classify({ appName: 'Shell', hints: { 'x-qs-notif': 'battery-suspend-warn' } }, { enable: true }).section,
        'priority'
    );
    assert.equal(
        classify({ internal: true, appName: 'File Manager', category: 'transfer.complete' }, { enable: true }).section,
        'general'
    );
    assert.equal(
        classify({ appName: 'Recorder', summary: 'Recording saved' }, { enable: true }).section,
        'general'
    );
    assert.equal(
        classify({ appName: 'Shell', appIcon: 'camera-photo', summary: 'Screenshot' }, { enable: true }).section,
        'general'
    );
    assert.equal(
        classify({ internal: true, appName: 'ii tools', category: 'transfer.complete' }, { enable: true }).section,
        'general'
    );
    assert.equal(
        classify({ internal: true, appName: 'Timetable', category: 'calendar.event' }, { enable: true }).section,
        'priority'
    );
    assert.equal(
        classify({ internal: true, appName: 'Timetable', category: 'calendar.summary' }, { enable: true }).section,
        'general'
    );
});

test('criterion: freedesktop categories classify conversations, calls, transfers and presence', () => {
    assert.deepEqual(
        classify({ appName: 'CustomChat', category: 'im.received' }, { enable: true }).section,
        'priority'
    );
    assert.equal(
        classify({ appName: 'CustomChat', category: 'im.received' }, { enable: true }).reason,
        'category'
    );
    assert.equal(
        classify({ appName: 'Phone', category: 'call.incoming' }, { enable: true }).section,
        'priority'
    );
    assert.equal(
        classify({ appName: 'Mail', category: 'email.arrived' }, { enable: true }).section,
        'general'
    );
    assert.equal(
        classify({ appName: 'Discord', category: 'presence.online' }, { enable: true }).section,
        'silent'
    );
    assert.equal(
        classify({ appName: 'Player', category: 'x-gnome.music' }, { enable: true }).section,
        'silent'
    );
    // Network & device events are silent except errors
    assert.equal(
        classify({ appName: 'NetworkManager', category: 'network.connected' }, { enable: true }).section,
        'silent'
    );
    assert.equal(
        classify({ appName: 'UDisks', category: 'device.added' }, { enable: true }).section,
        'silent'
    );
    assert.equal(
        classify({ appName: 'NetworkManager', category: 'network.error' }, { enable: true }).section,
        'priority'
    );
    assert.equal(
        classify({ appName: 'UDisks', category: 'device.error' }, { enable: true }).section,
        'priority'
    );
});

test('criterion: urgency beats known apps when category is absent', () => {
    const critSpotify = classify({ appName: 'Spotify', urgency: 'critical' }, { enable: true });
    assert.equal(critSpotify.section, 'priority');
    assert.equal(critSpotify.reason, 'urgency');

    const lowDiscord = classify({ appName: 'Discord', urgency: 'low' }, { enable: true });
    assert.equal(lowDiscord.section, 'silent');
    assert.equal(lowDiscord.reason, 'urgency');
});

test('criterion: known apps and web origins classify conversations as priority and background/music as silent', () => {
    const wa = classify(
        { appName: 'Chromium', body: '<a href="https://web.whatsapp.com">web.whatsapp.com</a>\nNew message' },
        { enable: true }
    );
    assert.equal(wa.section, 'priority');
    assert.equal(wa.reason, 'known_app');
    assert.equal(wa.origin, 'web.whatsapp.com');

    const tg = classify({ appName: 'Telegram Desktop', desktopEntry: 'org.telegram.desktop' }, { enable: true });
    assert.equal(tg.section, 'priority');
    assert.equal(tg.reason, 'known_app');

    const sync = classify({ appName: 'Syncthing' }, { enable: true });
    assert.equal(sync.section, 'silent');
    assert.equal(sync.reason, 'known_app');

    const unknown = classify({ appName: 'RandomApp' }, { enable: true });
    assert.equal(unknown.section, 'general');
    assert.equal(unknown.reason, 'default');
});

test('Do Not Disturb bypass: only alarms, calls, and user-marked apps/sites break through', () => {
    assert.equal(shouldBypassDnd({ appName: 'Alarm', category: 'alarm', urgency: 'critical' }, { enable: true }), true);
    assert.equal(shouldBypassDnd({ appName: 'Shell', category: 'alarm' }, { enable: true }), true);
    assert.equal(shouldBypassDnd({ appName: 'Alarm', category: 'alarm.missed', urgency: 'normal' }, { enable: true }), false);
    assert.equal(shouldBypassDnd({ appName: 'Phone', category: 'call.incoming' }, { enable: true }), true);
    assert.equal(shouldBypassDnd({ appName: 'Phone', category: 'call' }, { enable: true }), true);
    assert.equal(shouldBypassDnd({ appName: 'Phone', category: 'call.ended' }, { enable: true }), false);
    assert.equal(shouldBypassDnd({ appName: 'Phone', category: 'call.unanswered' }, { enable: true }), false);
    assert.equal(shouldBypassDnd({ appName: 'Phone', category: 'call.missed' }, { enable: true }), false);
    assert.equal(shouldBypassDnd({ appName: 'Discord', category: 'im.received' }, { enable: true }), false);
    assert.equal(shouldBypassDnd({ appName: 'Shell', category: 'battery.critical', urgency: 'critical' }, { enable: true }), false);
    assert.equal(
        shouldBypassDnd({ appName: 'Discord', category: 'im.received' }, { enable: true, dndBypassApps: ['Discord'] }),
        true
    );
    assert.equal(
        shouldBypassDnd(
            { appName: 'Chromium', body: 'web.whatsapp.com\nCall me' },
            { enable: true, dndBypassApps: ['web.whatsapp.com'] }
        ),
        true
    );
});

test('history eviction drops silent entries oldest-first before general and priority', () => {
    const entries = [];
    for (let i = 0; i < 100; i++) entries.push({ id: 'p' + i, section: 'priority' });
    for (let i = 0; i < 80; i++) entries.push({ id: 'g' + i, section: 'general' });
    for (let i = 0; i < 50; i++) entries.push({ id: 's' + i, section: 'silent' });

    const { retained, evicted } = selectHistoryEvictions(entries, 200, 0);
    assert.equal(retained.length, 200);
    assert.equal(evicted.length, 30);
    // All 30 evicted must be the oldest 30 silent entries
    assert.ok(evicted.every(e => e.section === 'silent'));
    assert.equal(evicted[0].id, 's0');
    assert.equal(evicted[29].id, 's29');
    assert.equal(retained.filter(e => e.section === 'silent').length, 20);
    assert.equal(retained.filter(e => e.section === 'priority').length, 100);
    assert.equal(retained.filter(e => e.section === 'general').length, 80);
});

test('history eviction protects newly arrived notifications and active popups when full', () => {
    // 200 non-silent entries + 1 freshly arrived silent entry
    const fullGeneral = [];
    for (let i = 0; i < 200; i++) fullGeneral.push({ id: 'g' + i, section: 'general' });
    fullGeneral.push({ id: 'new_silent', section: 'silent' });
    const res1 = selectHistoryEvictions(fullGeneral, 200, 1);
    assert.equal(res1.retained.length, 200);
    assert.equal(res1.evicted.length, 1);
    assert.equal(res1.evicted[0].id, 'g0');
    assert.ok(res1.retained.some(e => e.id === 'new_silent'));

    // 200 priority entries + 1 freshly arrived general entry with active popup
    const fullPriority = [];
    for (let i = 0; i < 200; i++) fullPriority.push({ id: 'p' + i, section: 'priority' });
    fullPriority.push({ id: 'new_general', section: 'general', popup: true });
    const res2 = selectHistoryEvictions(fullPriority, 200, 1);
    assert.equal(res2.retained.length, 200);
    assert.equal(res2.evicted.length, 1);
    assert.equal(res2.evicted[0].id, 'p0');
    assert.ok(res2.retained.some(e => e.id === 'new_general'));
});

test('buildSectionRows omits headers when only general exists or disabled, and collapses silent by default', () => {
    const onlyGeneral = {
        'general::AppA': { key: 'general::AppA', section: 'general', time: 20, notifications: [{}] },
        'general::AppB': { key: 'general::AppB', section: 'general', time: 10, notifications: [{}] }
    };
    const rowsOnlyGen = buildSectionRows(onlyGeneral, { importanceEnabled: true, silentExpanded: false });
    assert.equal(rowsOnlyGen.length, 2);
    assert.ok(rowsOnlyGen.every(r => r.kind === 'group'));

    const mixed = {
        'silent::Spotify': { key: 'silent::Spotify', section: 'silent', time: 40, notifications: [{}, {}] },
        'general::Mail': { key: 'general::Mail', section: 'general', time: 30, notifications: [{}] },
        'priority::Discord': { key: 'priority::Discord', section: 'priority', time: 20, notifications: [{}] },
        'live::FM': { key: 'live::FM', section: 'live', live: true, time: 10, notifications: [{}] }
    };

    const collapsed = buildSectionRows(mixed, { importanceEnabled: true, silentExpanded: false });
    assert.deepEqual(
        Array.from(collapsed.map(r => r.key)),
        ['header:live', 'live::FM', 'header:priority', 'priority::Discord', 'header:general', 'general::Mail', 'header:silent']
    );
    const silentHeader = collapsed[collapsed.length - 1];
    assert.equal(silentHeader.count, 2);
    assert.equal(silentHeader.collapsible, true);
    assert.equal(silentHeader.expanded, false);

    const expanded = buildSectionRows(mixed, { importanceEnabled: true, silentExpanded: true });
    assert.deepEqual(
        Array.from(expanded.map(r => r.key)),
        ['header:live', 'live::FM', 'header:priority', 'priority::Discord', 'header:general', 'general::Mail', 'header:silent', 'silent::Spotify']
    );

    const disabled = buildSectionRows(mixed, { importanceEnabled: false, silentExpanded: false });
    assert.ok(disabled.every(r => r.kind === 'group'));
    assert.equal(disabled[0].key, 'live::FM');
    assert.equal(disabled[1].key, 'silent::Spotify');
});

test('sectionRank orders live < priority < general < silent', () => {
    assert.ok(sectionRank('live') < sectionRank('priority'));
    assert.ok(sectionRank('priority') < sectionRank('general'));
    assert.ok(sectionRank('general') < sectionRank('silent'));
});
