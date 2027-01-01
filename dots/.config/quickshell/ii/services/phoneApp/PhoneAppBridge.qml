pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * What the ii tools app sees of the phone, and what it may ask for. It adds no state of its own:
 * every topic is a view of a phone service, every command a call to one, and both lists are
 * closed. Exists only while an app is connected (PhoneAppLink).
 */
Scope {
    id: root

    required property var clients
    readonly property var _wanted: {
        const all = {};
        for (const client of root.clients)
            for (const topic of client?.topics ?? [])
                all[topic] = true;
        return all;
    }
    readonly property string _device: KdeConnectService.activeDeviceId || ""

    function publish(topic: string, text: string): void {
        for (const client of root.clients) {
            if (!client?.connected || !client.topics.includes(topic))
                continue;
            client.write(`{"topic":"${topic}","data":${text}}\n`);
            client.flush();
        }
    }

    /// A window asked for topics another one may already follow: it gets them as they stand.
    function refresh(client: var, topics: var): void {
        for (const name of topics) {
            const topic = root._topics.find(t => t.name === name);
            if (topic?.text)
                client.send({ topic: name, data: JSON.parse(topic.text) });
        }
    }

    function toast(text: string, ok: bool): void {
        for (const client of root.clients)
            client?.send({ toast: text, ok: ok });
    }

    // ── What can be followed ────────────────────────────────────────────

    component Topic: PhoneAppTopic {
        wanted: root._wanted[name] === true
        onChanged: (name, text) => root.publish(name, text)
    }

    /// Since when something runs, so nobody has to send a clock that ticks.
    component Since: QtObject {
        property bool on: false
        property int elapsed: 0
        property double at: 0
        onOnChanged: at = on ? Date.now() - elapsed : 0
        Component.onCompleted: if (on) at = Date.now() - elapsed
    }
    Since { id: mirrorSince; on: mirrorTopic.wanted && (PhoneMirrorService.running || PhoneScrcpyService.mirrorRunning || KdeConnectService.scrcpyRunning); elapsed: 0 }
    Since { id: recordSince; on: mirrorTopic.wanted && PhoneScrcpyService.recordingRunning }
    Since { id: cameraSince; on: cameraTopic.wanted && PhoneCameraService.running }
    Since { id: micSince; on: micTopic.wanted && PhoneMicService.running }

    readonly property list<QtObject> _topics: [
        Topic { name: "device"; read: root._readDevice },
        Topic { name: "notifs"; read: root._readNotifications },
        Topic { name: "call"; read: root._readCall },
        Topic { id: mirrorTopic; name: "mirror"; read: root._readMirror },
        Topic { name: "apps"; read: root._readApps },
        Topic { id: cameraTopic; name: "camera"; read: root._readCamera },
        Topic { id: micTopic; name: "mic"; read: root._readMic },
        Topic { name: "level"; read: () => ({ peak: Math.round(PhoneMicService.peakVolumePercent) }) },
        Topic { id: galleryTopic; name: "gallery"; read: root._readGallery },
        Topic { name: "files"; read: root._readFiles },
        Topic { id: recentsTopic; name: "recents"; read: root._readRecents },
        Topic { name: "clip"; read: root._readClip },
        Topic { name: "transfers"; read: root._readTransfers },
        Topic { id: perfTopic; name: "perf"; read: root._readPerf },
        Topic { name: "contacts"; read: root._readContacts },
        Topic { name: "link"; read: root._readLink },
        Topic { name: "config"; read: root._readConfig }
    ]

    // Services that only work while somebody looks.
    Connections {
        target: galleryTopic
        function onWantedChanged(): void {
            if (galleryTopic.wanted)
                PhoneGalleryService.open();
            else
                PhoneGalleryService.close();
        }
    }
    Connections {
        target: recentsTopic
        function onWantedChanged(): void {
            PhoneGalleryService.watchRecents(recentsTopic.wanted);
        }
    }
    Connections {
        target: perfTopic
        function onWantedChanged(): void {
            IiLinkService.watchPhonePerf(perfTopic.wanted);
        }
    }
    Component.onDestruction: {
        // The last window went away without saying goodbye.
        if (galleryTopic.wanted)
            PhoneGalleryService.close();
        if (recentsTopic.wanted)
            PhoneGalleryService.watchRecents(false);
        if (perfTopic.wanted)
            IiLinkService.watchPhonePerf(false);
        PhoneMirrorService.host = null;
    }

    function _peer(id: string): var {
        const key = String(id).replace(/^iitools:/, "");
        return IiLinkService.peers.find(p => p.id === key) ?? null;
    }
    function _route(id: string): string {
        const addr = IiLinkService.connections[String(id).replace(/^iitools:/, "")]?.addr ?? "";
        return IiLinkService.isLoopback(addr) ? "usb" : IiLinkService.isTailnet(addr) ? "tailscale" : "wifi";
    }
    function _deviceView(d: var): var {
        if (!d)
            return null;
        const model = root._peer(d.id)?.model ?? "";
        return {
            id: d.id,
            name: d.id === root._device ? KdeConnectService.activeDeviceDisplayName || d.name : d.name,
            model: model,
            type: d.type ?? "smartphone",
            reachable: d.reachable === true,
            charge: d.charge ?? -1,
            charging: d.charging === true,
            network: d.signalType ?? "",
            signal: d.signalStrength ?? 0,
            peripherals: (d.peripherals ?? []).map(p => ({ name: p.name ?? "", kind: p.kind ?? "", icon: IiLinkService.peripheralIcon(p.kind), level: p.level ?? -1 })),
            can: d.supportedPlugins ?? [],
            route: d.backend === "iitools" ? root._route(d.id) : "wifi",
            address: d.reachableAddresses?.[0] ?? "",
            picture: BluetoothDeviceImages.phoneImageFor(d.name, model || d.name)
        };
    }
    function _readDevice(): var {
        return {
            service: KdeConnectService.activePhoneService,
            backend: KdeConnectService.backendName,
            isIi: KdeConnectService.activeIsIi,
            available: KdeConnectService.available,
            active: root._deviceView(KdeConnectService.activeDevice),
            others: KdeConnectService.devices.filter(d => d.paired !== false).map(d => ({ id: d.id, name: d.name, type: d.type ?? "smartphone", reachable: d.reachable === true })),
            recent: KdeConnectService.recentDevices.map(d => d.id),
            ringing: KdeConnectService.activeRinging,
            requests: (KdeConnectService.pendingPairRequests ?? []).map(r => ({ id: r.id ?? r.devId, name: r.name ?? "" })),
            adb: KdeConnectService.adbReachable ? KdeConnectService.resolvedAdbSerial || "USB" : "",
            wireless: KdeConnectService.resolvedWirelessHost,
            pinned: KdeConnectService.pinnedAdbHost,
            distro: KdeConnectService.detectedDistro,
            transfer: IiLinkService.transfer ? { name: IiLinkService.transfer.name, state: IiLinkService.transfer.state } : null
        };
    }
    function _readNotifications(): var {
        return {
            groups: KdeConnectService.appNameList.map(name => {
                const group = KdeConnectService.groupsByAppName[name];
                return {
                    app: name,
                    icon: group.appIcon,
                    items: group.notifications.filter(n => !n.live).map(n => ({
                        id: n.publicId, title: n.summary, body: n.body, time: n.time, image: n.image || "", avatar: n.avatar || "",
                        actions: n.actions, reply: n.replyId ? n.replyPlaceholder : "", dismissable: n.dismissable
                    }))
                };
            }).filter(g => g.items.length > 0),
            lives: KdeConnectService.shownLives.map(u => Object.assign(KdeConnectService.liveView(u), { id: u.id, chrono: u.chrono, countdown: u.countdown }))
        };
    }
    function _readCall(): var {
        return {
            state: PhoneCallService.callState,
            name: PhoneCallService.displayName,
            number: PhoneCallService.number,
            avatar: PhoneCallService.avatarPath,
            since: PhoneCallService.stateSince,
            controllable: PhoneCallService.controllable,
            onPc: PhoneCallService.pcAudio,
            canUsePc: PhoneCallService.canUsePc,
            moving: PhoneCallService.pcAudioBusy,
            silenced: PhoneCallService.silenced,
            error: PhoneCallService.pcAudioError
        };
    }
    function _readMirror(): var {
        const s = PhoneScrcpyService, m = PhoneMirrorService, k = KdeConnectService;
        const windowed = s.mirrorRunning || k.scrcpyRunning;
        return {
            available: k.scrcpyAvailable,
            missing: k.scrcpyMissingDeps,
            version: s.version,
            window: windowed ? "live" : s.mirrorLaunching || k.scrcpyLaunching ? "busy" : "idle",
            embed: m.running ? "live" : m.launching ? "busy" : "idle",
            attached: m.attached && m.host !== null,
            error: s.embedError || s.mirrorLaunchError || k.scrcpyLaunchError,
            since: mirrorSince.at,
            width: m.deviceWidth,
            height: m.deviceHeight,
            aspect: m.deviceAspect,
            recording: s.recordingRunning,
            recordingSince: recordSince.at,
            recordingPath: s.recordingPath
        };
    }
    function _readApps(): var {
        const s = PhoneScrcpyService, i = PhoneAppIconService;
        return {
            supported: s.appModeSupported,
            version: s.version,
            loading: s.appsLoading,
            error: s.appsError,
            list: (s.apps ?? []).map(a => ({ id: a.package, name: a.name ?? a.label ?? a.package, icon: i.iconFor(a.package) })),
            running: (s.sessions ?? []).filter(x => x.type === "app").map(x => x.package ?? String(x.id).replace(/^app:/, "")),
            fetched: i.fetching ? i.fetched : 0,
            fetching: i.fetching ? i.batchSize : 0
        };
    }
    function _readCamera(): var {
        const c = PhoneCameraService, st = IiCameraService.phoneStatus ?? {};
        const ii = c.backend === "ii";
        return {
            backend: c.backend,
            state: c.running ? "live" : ii && IiCameraService.state === "asking" ? "asking" : c.connecting ? "busy" : "idle",
            available: c.available,
            missing: c.missingDeps,
            error: c.lastError,
            since: cameraSince.at,
            device: c.videoDevice,
            output: ii ? IiCameraService.output : "",
            mirrored: c.mirrored,
            lens: st.lens ?? "",
            lenses: Array.from(st.lenses ?? []).map(String),
            aspect: st.aspect ?? "",
            quality: st.quality ?? "",
            stabilize: st.stabilize === true,
            hasTorch: st.hasTorch === true,
            torch: st.torch === true
        };
    }
    function _readMic(): var {
        const m = PhoneMicService;
        return {
            backend: m.iiBackend ? "ii" : "other",
            state: m.running ? "live" : m.waitingForPhoneTap ? "asking" : m.connecting ? "busy" : "idle",
            available: m.available,
            missing: m.missingDeps,
            error: m.lastError,
            since: micSince.at,
            muted: m.muted,
            hearing: m.monitorEnabled,
            gain: m.micGain,
            isDefault: m.defaultOverridden
        };
    }
    function _mediaItem(item: var): var {
        return {
            id: String(item.id), name: item.name ?? "", kind: item.kind ?? "image", taken: item.taken ?? 0,
            w: item.w ?? 0, h: item.h ?? 0, duration: item.dur ?? 0, album: String(item.album ?? "")
        };
    }
    function _readGallery(): var {
        const g = PhoneGalleryService;
        return {
            state: g.setupState,
            error: g.error,
            loading: g.loading || !g.loadedOnce && g.error === "",
            more: g.more,
            album: g.album,
            albums: g.albums,
            total: g.totalCount,
            files: g.hasFilesCap && IiLinkService.filesEnabled,
            items: g.items.map(root._mediaItem),
            thumbs: g.thumbDir
        };
    }
    /// The files behind the pictures: they change far more often than the list does.
    function _readFiles(): var {
        const g = PhoneGalleryService;
        g.thumbRevision; // the set of thumbnails on disk is not a property
        const known = g.items.concat(g.recents).map(it => String(it.id));
        return {
            thumbs: known.filter(id => g.hasThumb(id)),
            full: g.fullPaths,
            progress: g.fullProgress,
            errors: g.fullErrors,
            saved: Object.keys(g.savedPaths)
        };
    }
    function _readRecents(): var {
        return { state: PhoneGalleryService.setupState, thumbs: PhoneGalleryService.thumbDir, items: PhoneGalleryService.recents.slice(0, 6).map(root._mediaItem) };
    }
    function _readClip(): var {
        return {
            enabled: IiLinkService.clipEnabled,
            items: (IiLinkService.phoneClipHistory ?? []).slice(0, 6).map(c => ({ kind: c.kind, text: String(c.text ?? "").slice(0, 400), path: c.path ?? "", at: c.at ?? 0 }))
        };
    }
    /// Files of ii link, both ways, the ones under way first.
    function _readTransfers(): var {
        const t = PhoneTransfers.list;
        const waits = t.filter(x => x.state === "queued").reverse(); // in the order they will go
        const now = t.filter(x => PhoneTransfers.isOpen(x) && x.state !== "queued");
        return {
            open: now.length + waits.length,
            items: [...now, ...waits, ...t.filter(x => !PhoneTransfers.isOpen(x))].slice(0, 8).map(x => ({
                key: x.key, dir: x.dir, device: x.device, name: x.name, size: x.size, done: x.done,
                speed: Math.round(x.speed), state: x.state, why: x.why ?? "", at: x.at
            }))
        };
    }
    function _openTransfer(key: string, folder: bool): void {
        const path = PhoneTransfers.list.find(t => t.key === key)?.path;
        if (path)
            Quickshell.execDetached(folder ? [`${Directories.scriptPath}/filemanager/launch.sh`, "--select", path] : ["xdg-open", path]);
    }
    function _readPerf(): var {
        return { available: IiLinkService.phonePerfAvailable, live: IiLinkService.phonePerf !== null && IiLinkService.phonePerfDev === IiLinkService.phonePerf.dev, sample: IiLinkService.phonePerf, ram: Array.from(IiLinkService.phonePerfRam) };
    }
    function _readContacts(): var {
        const c = PhoneContactsService;
        return {
            enabled: Config.options.phone.contacts.enabled,
            ready: c.ready || c.contacts.length > 0,
            error: c.lastError,
            hidden: c.hiddenCount,
            favorites: Array.from(Config.options.phone.contacts.favoriteIds),
            list: c.contacts.map(p => ({
                id: String(p.id), name: p.displayName ?? "", org: p.organization ?? "", photo: p.avatarPath ?? "",
                phones: Array.from(p.phones ?? []).map(n => ({ value: String(n?.value ?? n), type: String(n?.type ?? "") })),
                mails: Array.from(p.emails ?? []).map(m => String(m?.value ?? m))
            }))
        };
    }
    /// The Settings page's side of the link: pairing, other PCs, the helper.
    function _readLink(): var {
        const l = IiLinkService, w = IiWebService, h = l.helperBuild;
        return {
            running: l.running,
            present: l.binaryPresent,
            pid: l.helperPid,
            port: l.port,
            addresses: l.addresses,
            fingerprint: l.fingerprint,
            error: l.lastError,
            pairing: l.pairing ? { url: l.pairing.url, qr: Array.from(l.pairing.qr), expires: l.pairing.expires } : null,
            asked: l.pairingRequested,
            peers: l.peers.map(p => ({ id: p.id, name: p.name || p.model || "", online: l.connections[p.id] !== undefined, address: l.connections[p.id]?.addr ?? "", seen: p.lastSeen ?? 0 })),
            pcs: l.pcPeers.map(p => ({ id: p.fp, name: p.name ?? "", online: l.pcConnections[p.fp] !== undefined })),
            pcCode: l.localPair?.code ?? "",
            pcFound: l.pcFound.map(p => ({ name: p.name ?? "", addr: p.addr ?? "" })),
            pcLooking: l.pcDiscovering,
            pcJoin: l.localJoin,
            build: { state: h.state, busy: h.building || h.fetching, prebuilt: h.prebuilt, cargo: h.cargoAvailable, result: h.fetchResult || h.buildResult },
            notifApps: Array.from(l.notifApps ?? []).map(a => ({ id: a.pkg, name: a.name ?? a.label ?? a.pkg, allowed: a.blocked !== true })),
            usb: IiLinkUsbService.state,
            web: { devices: w.connectedList.length, peers: w.peers.map(p => ({ id: p.id, name: p.name ?? "" })), state: w.state, origin: w.origin, problem: w.problem || w.lastError, pairing: w.pairing ? { url: w.pairing.url ?? "", pin: w.pairing.pin ?? "" } : null }
        };
    }

    // ── Options ─────────────────────────────────────────────────────────

    readonly property list<string> _sections: ["phone", "iiTools"]
    readonly property list<string> _leaves: ["dock.utilities.shelf.phoneRecents"]

    /// Every option the app shows, as { "phone.scrcpy.maxFps": 60 }.
    function _readConfig(): var {
        const out = {};
        const walk = (object, path) => {
            for (const key of Object.keys(object)) {
                const value = object[key];
                if (key === "objectName" || typeof value === "function")
                    continue;
                const at = `${path}.${key}`;
                if (value !== null && typeof value === "object" && value.length === undefined)
                    walk(value, at);
                else
                    out[at] = typeof value === "object" && value !== null ? Array.from(value) : value;
            }
        };
        for (const section of root._sections)
            walk(Config.options[section], section);
        for (const leaf of root._leaves)
            out[leaf] = leaf.split(".").reduce((o, k) => o?.[k], Config.options);
        return out;
    }

    /// Writes options of the phone and of ii tools, and only ones that exist, keeping their type.
    function configure(values: var): void {
        for (const path of Object.keys(values)) {
            const keys = path.split(".");
            if (!root._sections.includes(keys[0]) && !root._leaves.includes(path))
                continue;
            const last = keys.pop();
            const parent = keys.reduce((o, k) => o?.[k], Config.options);
            const value = values[path];
            if (parent === undefined || parent === null || parent[last] === undefined || typeof parent[last] !== typeof value) {
                console.warn("[PhoneAppBridge] refused option", path);
                continue;
            }
            parent[last] = value;
        }
    }

    // ── What can be asked for ───────────────────────────────────────────

    readonly property var _commands: ({
        "service": mode => KdeConnectService.selectPhoneService(["iiTools", "kdeconnect", "off"].includes(mode) ? mode : "iiTools"),

        "device.select": id => KdeConnectService.selectDevice(String(id)),
        "device.refresh": () => {
            KdeConnectService.refreshDevices();
            KdeConnectService._probeAdb();
        },
        "device.accept": id => KdeConnectService.acceptPairing(String(id)),
        "device.decline": id => KdeConnectService.declinePairing(String(id)),
        "device.ring": () => KdeConnectService.activeRinging ? KdeConnectService.stopRinging(root._device) : KdeConnectService.findMyPhone(root._device),
        "device.ping": () => KdeConnectService.sendPing(root._device, Translation.tr("Ping from ii")),
        "device.sendClipboard": () => KdeConnectService.sendClipboard(root._device),
        "device.shareClipboard": () => root._shareClipboard(),
        "device.pickFile": () => KdeConnectService.sendFile(root._device),
        "device.sendFile": path => KdeConnectService.shareUrl(root._device, String(path).startsWith("file://") ? String(path) : "file://" + String(path).split("/").map(encodeURIComponent).join("/")),
        "device.files": () => KdeConnectService.browseFiles(root._device),
        "device.probe": () => KdeConnectService._probeAdb(),
        "device.wireless": () => KdeConnectService.enableWirelessAdb(),
        "device.connectWireless": () => KdeConnectService.promptWirelessConnect(root._device),
        "device.extendedUnlock": () => KdeConnectService.openExtendedUnlockSettings(),
        "device.screenshot": () => KdeConnectService.adbScreenshot(),
        "device.power": () => KdeConnectService.adbTogglePower(),
        "device.checkTools": () => root._checkTools(),

        "type.text": text => KdeConnectService.sendRemoteText(String(text)),
        "type.key": (key, shift, ctrl, alt) => KdeConnectService.sendRemoteKey(String(key), shift === true, ctrl === true, alt === true),
        "type.paste": () => KdeConnectService.sendRemoteText(Quickshell.clipboardText ?? ""),

        "notifs.sync": () => KdeConnectService.requestNotificationsRefresh(),
        "notifs.clear": () => KdeConnectService.discardAllNotifications(),
        "notifs.dismiss": id => KdeConnectService.discardNotification(String(id)),
        "notifs.act": (id, key) => KdeConnectService.sendAction(root._device, String(id), String(key)),
        "notifs.reply": (id, text) => KdeConnectService.replyNotification(String(id), String(text)),
        "notifs.open": id => KdeConnectService.openNotificationIntent(String(id)),
        "notifs.allow": (pkg, allowed) => IiLinkService.setNotifBlocked(String(pkg), allowed !== true),
        "live.dismiss": id => {
            const live = KdeConnectService.shownLives.find(u => u.id === id);
            if (live)
                KdeConnectService.putLiveAway(live);
        },

        "call.answer": () => PhoneCallService.answer(),
        "call.answerHere": () => PhoneCallService.answerOnPc(),
        "call.end": () => PhoneCallService.decline(),
        "call.silence": () => PhoneCallService.silence(),
        "call.move": () => PhoneCallService.pcAudio ? PhoneCallService.moveToPhone() : PhoneCallService.moveToPc(),

        "mirror.window": () => PhoneScrcpyService.openMirrorWindow(),
        "mirror.stop": () => {
            PhoneMirrorService.host = null; // or it would start again for the page that still waits
            PhoneScrcpyService.stopMirroring();
        },
        "mirror.focus": () => PhoneScrcpyService.mirrorRunning ? PhoneScrcpyService.focusMirror() : KdeConnectService.focusScrcpyWindow(),
        "mirror.record": () => PhoneScrcpyService.toggleRecording(),
        "mirror.key": key => root._mirrorKey(key),
        "mirror.host": host => PhoneMirrorService.host = host && Number(host.pid) > 0
            ? { pid: Math.round(Number(host.pid)), rect: Qt.rect(Number(host.x), Number(host.y), Number(host.width), Number(host.height)), settled: host.settled === true, radius: Math.round(Number(host.radius) || 0) }
            : null,

        "apps.refresh": () => {
            root._harvestIcons = PhoneAppIconService.enabled;
            PhoneScrcpyService.refreshApps();
        },
        "apps.load": () => {
            if (PhoneScrcpyService.appModeSupported && !(PhoneScrcpyService.apps?.length > 0) && !PhoneScrcpyService.appsLoading)
                PhoneScrcpyService.refreshApps();
        },
        "apps.launch": pkg => PhoneScrcpyService.launchApp(String(pkg)),
        "apps.focus": pkg => PhoneScrcpyService.focusApp(String(pkg)),
        "apps.stop": pkg => PhoneScrcpyService.stopApp(String(pkg)),
        "apps.stopAll": () => PhoneScrcpyService.stopAllApps(),
        "apps.star": pkg => PhoneScrcpyService.toggleAppFavorite(String(pkg)),
        "apps.forgetIcons": () => PhoneAppIconService.clearCache(),

        "camera.start": () => PhoneCameraService.startCamera(),
        "camera.stop": () => PhoneCameraService.stopCamera(),
        "camera.flip": () => PhoneCameraService.flipCamera(),
        "camera.mirror": () => PhoneCameraService.toggleMirror(),
        "camera.rotate": degrees => PhoneCameraService.setRotation([0, 90, 180, 270].includes(degrees) ? degrees : 0),
        "camera.set": values => {
            const picked = {};
            for (const key of ["lens", "aspect", "quality", "torch", "stabilize"])
                if (values?.[key] !== undefined)
                    picked[key] = values[key];
            IiCameraService.set(picked);
        },
        "camera.test": () => PhoneCameraService.openExternalPreview(),

        "mic.start": () => PhoneMicService.startMic(),
        "mic.stop": () => PhoneMicService.stopMic(),
        "mic.mute": () => PhoneMicService.toggleMute(),
        "mic.gain": percent => PhoneMicService.setGain(Number(percent) || 0),
        "mic.hear": () => PhoneMicService.toggleMonitor(),
        "mic.default": on => {
            Config.options.phone.microphone.setAsDefault = on === true;
            if (on)
                PhoneMicService.overrideDefaultSource();
            else
                PhoneMicService.restoreDefaultSource();
        },

        "gallery.album": id => PhoneGalleryService.setAlbum(String(id ?? "")),
        "gallery.more": () => PhoneGalleryService.loadMore(),
        "gallery.refresh": () => PhoneGalleryService.refresh(),
        "gallery.thumbs": ids => PhoneGalleryService.wantThumbs(Array.isArray(ids) ? ids : []),
        "gallery.get": id => PhoneGalleryService.get(String(id)),
        "gallery.save": id => root._withMedia(id, item => PhoneGalleryService.saveItem(item)),
        "gallery.copy": id => root._withMedia(id, item => PhoneGalleryService.copyItem(item)),
        "gallery.open": id => root._withMedia(id, item => PhoneGalleryService.openItem(item)),
        "gallery.reveal": id => root._withMedia(id, item => PhoneGalleryService.showInFolder(item)),

        "clip.pull": () => IiLinkService.pullPhoneClipboard(root._device),
        "clip.copyFile": path => {
            // Only what the phone sent, never a path of the caller's own.
            if ((IiLinkService.phoneClipHistory ?? []).some(c => c.path === path))
                IiLinkService.copyFileToClipboard(path);
        },

        "transfers.cancel": key => PhoneTransfers.cancel(String(key)),
        "transfers.retry": key => PhoneTransfers.retry(String(key)),
        "transfers.open": key => root._openTransfer(String(key), false),
        "transfers.reveal": key => root._openTransfer(String(key), true),
        "transfers.clear": () => PhoneTransfers.clear(),

        "contacts.refresh": () => PhoneContactsService.refresh(),
        "contacts.star": id => PhoneContactsService.toggleFavorite(String(id)),
        "contacts.dial": number => PhoneContactsService.openDialer(String(number)),
        "contacts.sms": number => PhoneContactsService.composeSms(String(number)),

        "media.continue": player => {
            const found = MprisController.players.find(p => p?.dbusName === player);
            if (found)
                IiLinkService.continueOnPc(found);
        },

        "link.pair": () => {
            if (KdeConnectService.activePhoneService !== "iiTools")
                KdeConnectService.selectPhoneService("iiTools");
            if (!IiLinkService.probed)
                IiLinkService.checkBinary();
            IiLinkService.startPairing();
        },
        "link.cancel": () => IiLinkService.cancelPairing(),
        "link.unpair": id => IiLinkService.unpair(String(id)),
        "link.fetchHelper": () => IiLinkService.helperBuild.fetch(),
        "link.buildHelper": () => IiLinkService.helperBuild.build(),
        "pc.code": on => on ? IiLinkService.openPcCode() : IiLinkService.closePcCode(),
        "pc.look": () => IiLinkService.discoverPcs(),
        "pc.join": (index, code) => {
            const found = IiLinkService.pcFound[index];
            if (found)
                IiLinkService.joinPcByCode(found, String(code));
        },
        "pc.wake": id => IiLinkService.wakePc(String(id)),
        "pc.unpair": id => IiLinkService.unpairPc(String(id)),

        "settings.open": where => GlobalStates.openSettingsPage("devicesPhone", where === "iiTools" ? "devices/IiToolsConfig.qml" : "", "")
    })

    function call(name: string, args: var): void {
        const run = Object.prototype.hasOwnProperty.call(root._commands, name) ? root._commands[name] : null;
        if (!run) {
            console.warn("[PhoneAppBridge] unknown command", name);
            return;
        }
        run(...args);
    }

    function _withMedia(id: var, run: var): void {
        const key = String(id);
        const item = PhoneGalleryService.items.find(i => String(i.id) === key) ?? PhoneGalleryService.recentById(key);
        if (item)
            run(item);
    }

    function _mirrorKey(key: string): void {
        const m = PhoneMirrorService;
        const keys = { back: m.goBack, home: m.goHome, recents: m.goRecents, up: m.volumeUp, down: m.volumeDown, shade: m.openNotifications, power: m.togglePower };
        if (Object.keys(keys).includes(key))
            keys[key]();
    }

    function _shareClipboard(): void {
        const text = String(Quickshell.clipboardText ?? "").trim();
        if (text === "")
            root.toast(Translation.tr("Clipboard is empty"), false);
        else if (/^(https?|ftp|mailto|tel):/i.test(text))
            KdeConnectService.shareUrl(root._device, text);
        else
            KdeConnectService.shareText(root._device, text);
    }

    function _checkTools(): void {
        KdeConnectService.recheckTools();
        PhoneScrcpyService.refreshCapabilities();
        PhoneCameraService.refresh();
        PhoneMicService.refresh();
    }

    // The list comes back later: only then is it known which icons are missing.
    property bool _harvestIcons: false
    Connections {
        target: PhoneScrcpyService
        function onAppsLoadingChanged(): void {
            if (PhoneScrcpyService.appsLoading || !root._harvestIcons)
                return;
            root._harvestIcons = false;
            PhoneAppIconService.fetchMissing((PhoneScrcpyService.apps ?? []).map(a => a.package));
        }
    }

    Connections {
        target: KdeConnectService
        function onActionFeedback(message: string, ok: bool): void {
            root.toast(message, ok);
        }
    }
}
