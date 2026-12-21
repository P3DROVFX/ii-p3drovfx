pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * State, persistence and capture orchestration for the standalone Camera app.
 *
 * Preferences live in `${Directories.appsState}/camera.json`; the shell's
 * config.json is never written. The multimedia objects themselves (MediaDevices,
 * CaptureSession, Camera, ImageCapture, MediaRecorder) live in apps/camera.qml,
 * because instantiating them links QtMultimedia's FFmpeg backend.
 */
QtObject {
    id: store

    // ── Persisted preferences ───────────────────────────────────────────
    property string deviceId: ""
    property string resolution: "720p"      // "720p" | "1080p"
    property bool mirror: false
    property int countdown: 0               // 0 | 3 | 5 | 10 seconds
    property bool grid: false
    property bool burst: false
    property int burstCount: 5              // 3 | 5 | 10
    property string filter: "none"
    property bool virtualEnabled: false
    property string virtualDevicePath: ""
    property string saveDir: ""             // "" = Pictures/Camera
    property string mode: "photo"           // "photo" | "video"
    property bool sheetOpen: false
    property var _mirrorByCamera: ({})
    property var _resByCamera: ({})

    // ── UI / overlay state ──────────────────────────────────────────────
    property bool filterStripOpen: false
    property bool flashActive: false
    property bool windowVisible: true

    readonly property bool phoneConnected: phoneBridge.connected
    readonly property string phoneName: phoneBridge.phoneName
    readonly property bool isIiToolsPhoneCamera: store.currentDeviceIsLoopback
        && phoneBridge.backend === "ii"
        && (/ii tools/i.test(store.currentDeviceName) || (phoneBridge.videoDevice.length > 0 && store.devicePath(store.currentDevice) === phoneBridge.videoDevice))
    readonly property var phoneLenses: {
        if (!store.isIiToolsPhoneCamera)
            return [];
        const raw = phoneBridge.lenses;
        if (Array.isArray(raw) && raw.length > 0)
            return raw;
        return phoneBridge.cameraRunning ? ["front", "main"] : [];
    }
    readonly property string phoneLens: phoneBridge.lens || "front"
    readonly property bool effectiveSupports1080p: store.isIiToolsPhoneCamera || store.supports1080p
    readonly property var zoomSteps: [1.0, 1.5, 2.0, 3.0, 4.0]
    readonly property string zoomLabel: {
        const rounded = Math.round(store.zoom * 10) / 10;
        return (rounded === Math.floor(rounded) ? String(Math.floor(rounded)) : String(rounded)) + "×";
    }
    readonly property bool zoomAtMin: store.zoom <= 1.001
    readonly property bool zoomAtMax: store.zoom >= 3.999
    readonly property string resolutionShort: store.isIiToolsPhoneCamera
        ? (store.resolution === "1080p" ? "1080p" : "720p")
        : (store.resolution === "1080p" ? "1080p · MJPG" : "720p · MJPG")
    readonly property string resolutionCompact: store.resolution === "1080p" ? "1080p" : "720p"
    readonly property string shutterBadge: {
        if (store.mode !== "photo")
            return "";
        const parts = [];
        if (store.countdown > 0)
            parts.push(store.countdown + "s");
        if (store.burst)
            parts.push("×" + store.burstCount);
        return parts.join(" · ");
    }
    readonly property string displayCameraTitle: {
        if (!store.currentDevice)
            return "";
        if (store.currentDeviceIsLoopback && store.phoneConnected && store.phoneName.length > 0)
            return store.phoneName + " · " + store.currentDeviceName;
        return store.currentDeviceName;
    }
    readonly property string appSubtitle: {
        if (store.status === "noCamera" || !store.currentDevice)
            return Translation.tr("No camera connected");
        return store.displayCameraTitle + " · " + store.resolutionShort + " · " + store.activeFilter.name;
    }
    readonly property string sheetSubtitle: {
        if (!store.currentDevice)
            return Translation.tr("No camera connected");
        const shortName = (store.currentDeviceIsLoopback && store.phoneConnected && store.phoneName.length > 0)
            ? store.phoneName : store.currentDeviceName;
        return shortName + " · " + store.resolutionCompact + " · " + store.activeFilter.name;
    }
    readonly property var sourceRows: {
        const rows = [];
        const devs = store.devices ?? [];
        let hasPhoneRow = false;
        for (let i = 0; i < devs.length; i++) {
            const d = devs[i];
            const path = store.devicePath(d);
            const isPhone = store.isLoopbackDevice(d);
            if (isPhone)
                hasPhoneRow = true;
            const desc = String(d.description ?? "").trim() || path;
            const kind = isPhone ? "phone" : (/integrated|built-in|internal/i.test(desc) ? "builtin" : "usb");
            rows.push({
                id: store.deviceKey(d),
                name: (isPhone && store.phoneConnected && store.phoneName.length > 0) ? store.phoneName : desc,
                detail: isPhone
                    ? (desc + (path ? " · " + path : ""))
                    : ((kind === "builtin" ? Translation.tr("Built-in") : Translation.tr("USB")) + (path ? " · " + path : "")),
                kind: kind,
                away: false,
                selected: store.deviceKey(store.currentDevice) === store.deviceKey(d)
            });
        }
        if (!hasPhoneRow && !store.phoneConnected) {
            rows.unshift({
                id: "__phone_offline__",
                name: store.phoneName.length > 0 ? store.phoneName : Translation.tr("Phone"),
                detail: Translation.tr("Not connected · open Phone in the sidebar"),
                kind: "phone",
                away: true,
                selected: false
            });
        }
        return rows;
    }

    // ── Device state ────────────────────────────────────────────────────
    property var _qtDevices: []
    property var devices: []
    property var currentDevice: null
    property string defaultDeviceId: ""
    property bool previewActive: false
    property string previewMode: "camera"   // "camera" | "player"
    property string playerSourceUrl: ""
    property bool playerActive: false
    property string status: "idle"          // idle | starting | active | error | noCamera
    property string errorMessage: ""
    property string errorKind: ""           // busy | missing | noSignal | generic
    property bool supports1080p: false
    property bool supportsMjpg: false
    property bool libcameraPresent: false
    property var virtualDevices: []         // [{ path, name, format, buffers, active }]
    property bool virtualRunning: false
    property bool virtualStreamReady: false
    property string virtualErrorMessage: ""
    property string _virtualPlayerUrl: ""
    property string _relayPlayerUrl: ""
    property bool _relayRunning: false
    property int _relayToken: 0

    // ── Capture state ───────────────────────────────────────────────────
    property bool photoBusy: false
    property bool burstActive: false
    property string pendingPhotoPath: ""
    property string lastSavedPath: ""
    property bool lastSavedIsVideo: false
    property bool showReview: false
    property real zoom: 1.0

    // ── Countdown / recording (recording is filled in by the video phase) ─
    property bool countdownActive: false
    property int countdownRemaining: 0
    property bool recording: false
    property int recordingElapsed: 0
    property string pendingVideoPath: ""
    property string pendingVideoUrl: ""

    // ── Feedback ────────────────────────────────────────────────────────
    property string snackMessage: ""

    property bool _prefsLoaded: false
    property bool _fallbackInFlight: false
    property bool _recordPreparing: false
    property bool _frameSeen: false
    property int _startToken: 0
    property string _deviceProbePath: ""
    property int _burstRemaining: 0
    property int _burstTotal: 0
    property int _burstIndex: 0
    property bool _pendingVirtualStart: false
    property bool _formatsProbed: false

    signal photoCaptureRequested(string path)
    signal photoFallbackRequested()
    signal videoRecordRequested()
    signal videoStopRequested()

    readonly property string stateFilePath: `${Directories.appsState}/camera.json`
    readonly property string photosDirPath: {
        const custom = String(store.saveDir ?? "").trim();
        if (custom.length > 0)
            return FileUtils.trimFileProtocol(custom).replace(/\/+$/, "");
        return FileUtils.trimFileProtocol(Directories.pictures).replace(/\/+$/, "") + "/Camera";
    }
    readonly property string videosDirPath: FileUtils.trimFileProtocol(Directories.videos).replace(/\/+$/, "") + "/Camera"
    readonly property string currentDeviceName: {
        const d = store.currentDevice;
        if (!d)
            return "";
        return String(d.description ?? "").trim() || String(d.id ?? "").trim();
    }
    readonly property bool currentDeviceIsLoopback: store.isLoopbackDevice(store.currentDevice)
    readonly property var availableVirtualTargets: {
        const list = store.virtualDevices ?? [];
        const srcPath = store.devicePath(store.currentDevice);
        const ownDst = store.virtualRunning ? String(store.virtualDevicePath ?? "").trim() : "";
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const d = list[i];
            if (!d.path || d.path === srcPath)
                continue;
            if (d.active && d.path !== ownDst)
                continue;
            out.push(d);
        }
        return out;
    }
    readonly property var virtualDevice: {
        const path = String(store.virtualDevicePath ?? "").trim();
        const list = store.virtualDevices ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].path === path)
                return list[i];
        }
        return null;
    }
    readonly property string virtualDeviceLabel: {
        const d = store.virtualDevice;
        if (d)
            return String(d.name || "") + " · " + d.path;
        return store.virtualDevicePath;
    }
    readonly property var previewDevice: {
        if (store.virtualEnabled)
            return null;
        return store.qtDeviceForPath(store.devicePath(store.currentDevice));
    }
    readonly property var cameraPreviewDevice: store.previewMode === "camera" ? store.previewDevice : null
    readonly property bool cameraPreviewActive: store.previewActive && store.previewMode === "camera" && store.cameraPreviewDevice !== null
    readonly property bool previewIsLoopback: store.virtualEnabled || store.currentDeviceIsLoopback
    readonly property bool captureBusy: store.photoBusy || store.burstActive

    // Filter presets are uniforms for MultiEffect (shader-based colour grading).
    readonly property var filterPresets: [
        { id: "none", name: Translation.tr("Original"), brightness: 0.0, contrast: 0.0, saturation: 0.0, colorization: 0.0, tint: "#ffffff" },
        { id: "mono", name: Translation.tr("Mono"), brightness: 0.0, contrast: 0.08, saturation: -1.0, colorization: 0.0, tint: "#ffffff" },
        { id: "vivid", name: Translation.tr("Vivid"), brightness: 0.02, contrast: 0.12, saturation: 0.38, colorization: 0.0, tint: "#ffffff" },
        { id: "warm", name: Translation.tr("Warm"), brightness: 0.03, contrast: 0.04, saturation: 0.12, colorization: 0.18, tint: "#ff9a3c" },
        { id: "cool", name: Translation.tr("Cool"), brightness: 0.01, contrast: 0.04, saturation: 0.08, colorization: 0.18, tint: "#4aa8ff" },
        { id: "fade", name: Translation.tr("Fade"), brightness: 0.06, contrast: -0.18, saturation: -0.25, colorization: 0.0, tint: "#ffffff" },
        { id: "noir", name: Translation.tr("Noir"), brightness: -0.02, contrast: 0.24, saturation: -1.0, colorization: 0.0, tint: "#ffffff" }
    ]
    readonly property var activeFilter: {
        const wanted = store.filter;
        const list = store.filterPresets;
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === wanted)
                return list[i];
        }
        return list[0];
    }
    readonly property string elapsedText: {
        const total = Math.max(0, Math.floor(store.recordingElapsed));
        const h = Math.floor(total / 3600);
        const m = Math.floor((total % 3600) / 60);
        const s = total % 60;
        const p = n => String(n).padStart(2, "0");
        return h > 0 ? `${p(h)}:${p(m)}:${p(s)}` : `${p(m)}:${p(s)}`;
    }

    // ── Helpers ─────────────────────────────────────────────────────────
    function deviceKey(dev): string {
        if (!dev)
            return "";
        const id = String(dev.id ?? "").trim();
        if (id.length > 0)
            return id;
        return String(dev.description ?? "").trim();
    }

    function devicePath(dev): string {
        if (!dev)
            return "";
        const id = String(dev.id ?? "").trim();
        return id.indexOf("/dev/") === 0 ? id : "";
    }

    function timestamp(): string {
        const d = new Date();
        const p = n => String(n).padStart(2, "0");
        return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}_${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}`;
    }

    function showSnack(message): void {
        const text = String(message ?? "").trim();
        if (!text)
            return;
        store.snackMessage = text;
        snackTimer.restart();
    }

    function normalizeDir(dir): string {
        return FileUtils.trimFileProtocol(String(dir ?? "")).replace(/\/+$/, "");
    }

    function virtualInfo(path): var {
        const p = String(path ?? "").trim();
        if (!p)
            return null;
        const list = store.virtualDevices ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].path === p)
                return list[i];
        }
        return null;
    }

    function isLoopbackDevice(dev): bool {
        if (!dev)
            return false;
        const path = store.devicePath(dev);
        if (path && store.virtualInfo(path))
            return true;
        const name = String(dev.description ?? "") + " " + String(dev.id ?? "");
        return /loopback|scrcpy|droidcam|ii tools|ii camera|phone|v4l2/i.test(name);
    }

    function qtDeviceForPath(path): var {
        const p = String(path ?? "").trim();
        if (!p)
            return null;
        const list = store._qtDevices ?? [];
        for (let i = 0; i < list.length; i++) {
            if (store.devicePath(list[i]) === p)
                return list[i];
        }
        return null;
    }

    function qtDeviceHasBogusLoopbackFormat(qdev): bool {
        if (!qdev)
            return true;
        const fmts = qdev.videoFormats;
        if (!fmts || fmts.length === 0)
            return true;
        for (let i = 0; i < fmts.length; i++) {
            const res = fmts[i].resolution;
            if (res && (res.width >= 8000 || res.height >= 8000))
                return true;
        }
        return false;
    }

    function nextLocalUdpPort(): int {
        return 42000 + Math.floor(Math.random() * 16000);
    }

    // ── Devices ─────────────────────────────────────────────────────────
    function syncDevices(list, defaultDevice): void {
        const arr = [];
        if (list) {
            for (let i = 0; i < list.length; i++)
                arr.push(list[i]);
        }
        store._qtDevices = arr;
        store.defaultDeviceId = defaultDevice ? store.deviceKey(defaultDevice) : store.defaultDeviceId;
        store.rebuildDevices();
    }

    function rebuildDevices(): void {
        const qtList = store._qtDevices ?? [];
        const vdevs = store.virtualDevices ?? [];
        const ownDst = store.virtualRunning ? String(store.virtualDevicePath ?? "").trim() : "";
        const merged = [];
        const seen = {};
        for (let i = 0; i < qtList.length; i++) {
            const d = qtList[i];
            const path = store.devicePath(d);
            if (path && path === ownDst)
                continue;
            if (store.isLoopbackDevice(d)) {
                const vd = store.virtualInfo(path);
                // Hide idle/empty loopback devices (e.g. scrcpy-loopback with exclusive_caps=0
                // and no active producer) so only usable cameras appear in the list.
                if (vd && !vd.active)
                    continue;
                if (!vd && store.qtDeviceHasBogusLoopbackFormat(d))
                    continue;
            }
            const k = store.deviceKey(d);
            if (k)
                seen[k] = true;
            merged.push(d);
        }
        for (let i = 0; i < vdevs.length; i++) {
            const vd = vdevs[i];
            if (!vd.path || seen[vd.path])
                continue;
            // Include active exclusive_caps=1 loopback devices (e.g. ii tools camera)
            // that started streaming after MediaDevices scanned /dev/video*.
            if (!vd.active || vd.path === ownDst)
                continue;
            seen[vd.path] = true;
            merged.push({
                id: vd.path,
                description: vd.name || "v4l2loopback",
                isSyntheticLoopback: true
            });
        }
        const prev = store.devices ?? [];
        let changed = prev.length !== merged.length;
        if (!changed) {
            for (let i = 0; i < merged.length; i++) {
                if (store.deviceKey(prev[i]) !== store.deviceKey(merged[i])
                    || String(prev[i]?.description ?? "") !== String(merged[i]?.description ?? "")) {
                    changed = true;
                    break;
                }
            }
        }
        if (changed)
            store.devices = merged;
        if (!store._prefsLoaded)
            return;
        if (changed || !store.currentDevice || store.status === "noCamera")
            store.reconcileDevices();
    }

    function reconcileDevices(): void {
        const arr = store.devices ?? [];
        if (arr.length === 0) {
            store._startToken++;
            store.previewActive = false;
            store.recording = false;
            store.recordingElapsed = 0;
            store.countdownActive = false;
            store.currentDevice = null;
            store.status = "noCamera";
            store.errorMessage = "";
            store.errorKind = "";
            store.supports1080p = false;
            store.supportsMjpg = false;
            return;
        }

        const prevKey = store.deviceKey(store.currentDevice);
        let idx = arr.findIndex(d => store.deviceKey(d) === store.deviceId);
        if (idx < 0)
            idx = arr.findIndex(d => store.deviceKey(d) === store.defaultDeviceId);
        if (idx < 0)
            idx = 0;
        const chosen = arr[idx];
        const key = store.deviceKey(chosen);
        const wasEmpty = store.status === "noCamera" || store.status === "idle" || !store.currentDevice;

        if (prevKey !== key) {
            const restart = !wasEmpty && (store.previewActive || store.status === "active"
                || store.status === "starting" || store.recording
                || (store.status === "error" && store.errorKind === "missing"));
            if (store.recording && !store.lastSavedIsVideo) {
                // Recording is stopped by the entry before the device goes away.
                store.recording = false;
                store.recordingElapsed = 0;
            }
            store._startToken++;
            store.previewActive = false;
            store.countdownActive = false;
            store.currentDevice = chosen;
            store.zoom = 1.0;
            store.supports1080p = false;
            store.supportsMjpg = false;
            if (key !== store.deviceId) {
                store.deviceId = key;
                store.savePrefs();
            }
            store.probeDeviceFormats(chosen);
            if (restart) {
                store.status = "starting";
                store.errorMessage = "";
                store.errorKind = "";
                switchTimer.restart();
            } else if (wasEmpty) {
                store.startPreview();
            }
        } else if (wasEmpty) {
            store.startPreview();
        }
    }

    function selectDevice(id): void {
        const key = String(id ?? "").trim();
        if (!key)
            return;
        const idx = (store.devices ?? []).findIndex(d => store.deviceKey(d) === key);
        if (idx < 0)
            return;
        if (store.recording) {
            store.showSnack(Translation.tr("Stop recording before switching cameras"));
            return;
        }
        if (store.virtualEnabled && key === store.virtualDevicePath) {
            store.showSnack(Translation.tr("Pick a camera other than the virtual output device"));
            return;
        }
        if (store.deviceKey(store.currentDevice) === key && store.status === "active")
            return;
        store._startToken++;
        store.previewActive = false;
        store.countdownActive = false;
        store.currentDevice = store.devices[idx];
        store.deviceId = key;
        store.zoom = 1.0;
        store.errorMessage = "";
        store.errorKind = "";
        store.status = "starting";
        store.supports1080p = false;
        store.supportsMjpg = false;
        store.probeDeviceFormats(store.currentDevice);
        store.savePrefsSoon();
        if (store.virtualEnabled) {
            store.restartVirtualWebcam();
            return;
        }
        switchTimer.restart();
    }

    function cycleDevice(): void {
        const arr = store.devices ?? [];
        if (arr.length < 2)
            return;
        const key = store.deviceKey(store.currentDevice);
        let idx = arr.findIndex(d => store.deviceKey(d) === key);
        if (idx < 0)
            idx = 0;
        const next = arr[(idx + 1) % arr.length];
        store.selectDevice(store.deviceKey(next));
    }

    function probeDeviceFormats(dev): void {
        const path = store.devicePath(dev);
        if (!path) {
            store.supports1080p = false;
            store.supportsMjpg = false;
            store._formatsProbed = true;
            return;
        }
        store._deviceProbePath = path;
        store._formatsProbed = false;
        formatsProc.buffer = "";
        formatsProc.command = ["sh", "-c",
            'if command -v v4l2-ctl >/dev/null 2>&1 && [ -e "$1" ]; then v4l2-ctl -d "$1" --list-formats-ext 2>/dev/null; fi',
            "sh", path];
        formatsProc.running = true;
    }

    function parseFormats(text): void {
        const lines = String(text ?? "").split("\n");
        const isLoop = store.currentDeviceIsLoopback;
        let codec = "";
        let supportsMjpg = false;
        let supports1080 = false;
        for (const raw of lines) {
            const codecMatch = raw.match(/\[\d+\]\s*:\s*'([^']+)'/);
            if (codecMatch) {
                codec = codecMatch[1].toUpperCase();
                if (codec === "MJPG")
                    supportsMjpg = true;
                continue;
            }
            if (!isLoop && codec !== "MJPG")
                continue;
            const sizeMatch = raw.match(/Size:\s*Discrete\s+(\d+)x(\d+)/i);
            if (sizeMatch) {
                const w = parseInt(sizeMatch[1], 10);
                const h = parseInt(sizeMatch[2], 10);
                if (Math.max(w, h) >= 1920 && Math.min(w, h) >= 1080)
                    supports1080 = true;
            }
        }
        // Also check sysfs format for active loopback devices (e.g. YU12:1920x1080@30)
        if (isLoop) {
            const vinfo = store.virtualInfo(store.devicePath(store.currentDevice));
            if (vinfo && vinfo.format) {
                const fm = vinfo.format.match(/(\d+)x(\d+)/);
                if (fm) {
                    const w = parseInt(fm[1], 10);
                    const h = parseInt(fm[2], 10);
                    if (Math.max(w, h) >= 1920 && Math.min(w, h) >= 1080) {
                        supports1080 = true;
                        store.resolution = "1080p";
                    } else if (Math.max(w, h) >= 1280) {
                        store.resolution = "720p";
                    }
                }
            }
            if (store.isIiToolsPhoneCamera) {
                supports1080 = true;
                if (phoneBridge.quality === "1080p" || phoneBridge.quality === "720p")
                    store.resolution = phoneBridge.quality;
            }
        }
        store.supportsMjpg = supportsMjpg;
        store.supports1080p = supports1080;
        store._formatsProbed = true;
        if (!store.effectiveSupports1080p && store.resolution === "1080p") {
            store.resolution = "720p";
            store.savePrefsSoon();
            if (store.virtualEnabled) {
                if (store.virtualRunning)
                    store.restartVirtualWebcam();
            } else if (store.status === "active" || store.status === "starting") {
                store._startToken++;
                store.previewActive = false;
                store.status = "starting";
                switchTimer.restart();
            }
        }
    }

    // ── v4l2loopback virtual webcam ─────────────────────────────────────
    function refreshVirtualDevices(): void {
        if (vdevProc.running)
            return;
        vdevProc.buffer = "";
        vdevProc.command = ["sh", "-c",
            'for d in /sys/devices/virtual/video4linux/video*; do ' +
            '[ -d "$d" ] || continue; ' +
            '[ -e "$d/format" ] || [ -e "$d/buffers" ] || continue; ' +
            'dev="/dev/${d##*/}"; [ -c "$dev" ] || continue; ' +
            'n=$(tr "\\n" " " < "$d/name" 2>/dev/null | sed "s/[[:space:]]*$//"); ' +
            'fmt=$(tr "\\n" " " < "$d/format" 2>/dev/null | sed "s/[[:space:]]*$//"); ' +
            'buf=$(cat "$d/buffers" 2>/dev/null || echo 0); ' +
            'printf "%s|%s|%s|%s\\n" "$dev" "$n" "$fmt" "$buf"; ' +
            'done'];
        vdevProc.running = true;
    }

    function parseVirtualDevices(text): void {
        const arr = [];
        const seen = {};
        for (const raw of String(text ?? "").split("\n")) {
            const line = raw.trim();
            if (!line)
                continue;
            const parts = line.split("|");
            if (parts.length < 2)
                continue;
            const path = parts[0].trim();
            if (!path || seen[path])
                continue;
            seen[path] = true;
            const name = (parts[1] || "").trim() || "v4l2loopback";
            const fmt = (parts[2] || "").trim();
            const bufs = parseInt((parts[3] || "0").trim(), 10) || 0;
            arr.push({
                path: path,
                name: name,
                format: fmt,
                buffers: bufs,
                active: fmt.length > 0 || bufs > 0
            });
        }
        store.virtualDevices = arr;
        const current = String(store.virtualDevicePath ?? "").trim();
        if (arr.length === 0 && store.virtualEnabled) {
            store.stopVirtualWriter();
            store.virtualEnabled = false;
            store.virtualErrorMessage = "";
            store.savePrefsSoon();
            if (!store.recording && store.status !== "noCamera") {
                store.stopPreview();
                switchTimer.restart();
            }
        }
        const sourcePath = store.devicePath(store.currentDevice);
        let valid = false;
        for (const d of arr) {
            if (d.path === current)
                valid = true;
        }
        if (!valid || (!store.virtualEnabled && current === sourcePath)) {
            const pick = store._pickDefaultVirtualDevice(arr, sourcePath);
            const changed = pick !== current;
            if (changed && store.virtualEnabled) {
                store._startToken++;
                store.previewActive = false;
                frameWatchdog.stop();
            }
            store.virtualDevicePath = pick;
            if (pick)
                store.savePrefsSoon();
            if (changed && pick && store.virtualEnabled && !store.recording)
                store.restartVirtualWebcam();
        }
        store.rebuildDevices();
        // Auto-recover if the currently selected loopback device just started receiving a stream.
        if (!store.virtualEnabled && store.status === "error" && store.errorKind === "noSignal") {
            const curInfo = store.virtualInfo(sourcePath);
            if (curInfo && curInfo.active)
                store.startPreview();
        }
    }

    function _pickDefaultVirtualDevice(list, sourcePath): string {
        const arr = list ?? [];
        // 1. Prefer an idle loopback device that isn't ii tools camera or the source.
        for (const d of arr) {
            if (d.path !== sourcePath && !d.active && !/ii tools/i.test(d.name))
                return d.path;
        }
        // 2. Any idle loopback device other than the source.
        for (const d of arr) {
            if (d.path !== sourcePath && !d.active)
                return d.path;
        }
        // 3. Any loopback device other than the source.
        for (const d of arr) {
            if (d.path !== sourcePath)
                return d.path;
        }
        return arr.length > 0 ? arr[0].path : "";
    }

    function setVirtualDevice(path): void {
        const p = String(path ?? "").trim();
        if (!p || p === store.virtualDevicePath)
            return;
        if (store.recording || store.captureBusy) {
            store.showSnack(Translation.tr("Stop recording or burst before switching the virtual device"));
            return;
        }
        if (p === store.devicePath(store.currentDevice)) {
            store.showSnack(Translation.tr("The virtual device must be different from the camera source"));
            return;
        }
        if (store.virtualEnabled) {
            store._startToken++;
            store.previewActive = false;
            frameWatchdog.stop();
        }
        store.virtualDevicePath = p;
        store.savePrefsSoon();
        if (store.virtualEnabled)
            store.restartVirtualWebcam();
    }

    function toggleVirtualWebcam(): void {
        if (store.virtualEnabled)
            store.disableVirtualWebcam();
        else
            store.enableVirtualWebcam();
    }

    function enableVirtualWebcam(): void {
        if (store.recording || store.captureBusy) {
            store.showSnack(Translation.tr("Stop recording or burst before enabling the virtual webcam"));
            return;
        }
        const src = store.devicePath(store.currentDevice);
        if (!src) {
            store.showSnack(Translation.tr("Select a real camera before enabling the virtual webcam"));
            return;
        }
        let dst = String(store.virtualDevicePath ?? "").trim();
        const dstInfo = store.virtualInfo(dst);
        if (!dst || dst === src || (dstInfo && dstInfo.active && !store.virtualRunning)) {
            const alt = store._pickDefaultVirtualDevice(store.virtualDevices, src);
            if (alt && alt !== src) {
                const altInfo = store.virtualInfo(alt);
                if (!altInfo || !altInfo.active) {
                    dst = alt;
                    store.virtualDevicePath = alt;
                }
            }
        }
        if (!dst) {
            store.refreshVirtualDevices();
            store.showSnack(Translation.tr("No v4l2loopback device found — install or load the v4l2loopback module"));
            return;
        }
        if (src === dst) {
            store.showSnack(Translation.tr("The virtual device must be different from the camera source"));
            return;
        }
        const pickedInfo = store.virtualInfo(dst);
        if (pickedInfo && pickedInfo.active && !store.virtualRunning) {
            store.showSnack(Translation.tr("%1 is already in use by another app. Choose another virtual device or stop the other app first.")
                .arg(pickedInfo.name + " (" + dst + ")"));
            return;
        }
        const srcLoopInfo = store.virtualInfo(src);
        if (srcLoopInfo && !srcLoopInfo.active) {
            store.showSnack(Translation.tr("No active video stream on %1 — start your phone webcam first.")
                .arg(srcLoopInfo.name + " (" + src + ")"));
            return;
        }
        store._startToken++;
        store.previewActive = false;
        store.stopPreviewRelay();
        frameWatchdog.stop();
        store.virtualEnabled = true;
        store.virtualErrorMessage = "";
        store.savePrefsSoon();
        store.restartVirtualWebcam();
    }

    function disableVirtualWebcam(): void {
        if (store.recording || store.captureBusy) {
            store.showSnack(Translation.tr("Stop recording or burst before disabling the virtual webcam"));
            return;
        }
        store.stopPreview();
        store.stopVirtualWriter();
        store.virtualEnabled = false;
        store.virtualErrorMessage = "";
        store.savePrefsSoon();
        store.switchTimer.restart();
    }

    function restartVirtualWebcam(): void {
        if (!store.virtualEnabled)
            return;
        store._startToken++;
        store.previewActive = false;
        store.stopPreviewRelay();
        frameWatchdog.stop();
        store.stopVirtualWriter();
        store._pendingVirtualStart = false;
        const src = store.devicePath(store.currentDevice);
        const dst = String(store.virtualDevicePath ?? "").trim();
        if (!src || !dst || src === dst) {
            store.virtualErrorMessage = Translation.tr("The virtual device must be different from the camera source");
            store.showSnack(store.virtualErrorMessage);
            store.virtualEnabled = false;
            store.virtualRunning = false;
            store.savePrefsSoon();
            store.startPreview();
            return;
        }
        const dstInfo = store.virtualInfo(dst);
        if (dstInfo && dstInfo.active) {
            store.virtualWriterFailed(Translation.tr("%1 is already in use by another app").arg(dstInfo.name + " (" + dst + ")"));
            return;
        }
        const inputLoopback = store.currentDeviceIsLoopback;
        if (inputLoopback) {
            const srcInfo = store.virtualInfo(src);
            if (srcInfo && !srcInfo.active) {
                store.virtualWriterFailed(Translation.tr("No active video stream on %1").arg(srcInfo.name + " (" + src + ")"));
                return;
            }
        }
        if (!inputLoopback && store._deviceProbePath !== src)
            store.probeDeviceFormats(store.currentDevice);
        if (!inputLoopback && !store._formatsProbed && store._deviceProbePath === src) {
            store._pendingVirtualStart = true;
            store.status = "starting";
            return;
        }
        const use1080 = store.resolution === "1080p" && store.supports1080p;
        const size = use1080 ? "1920x1080" : "1280x720";
        const port = store.nextLocalUdpPort();
        const udpOut = "udp://127.0.0.1:" + port + "?pkt_size=1316";
        store._virtualPlayerUrl = "udp://127.0.0.1:" + port + "?fifo_size=1000000&overrun_nonfatal=1";
        const cmd = [
            "ffmpeg", "-hide_banner", "-loglevel", "error",
            "-progress", "pipe:1", "-stats_period", "0.2",
            "-f", "v4l2"
        ];
        if (!inputLoopback) {
            if (store.supportsMjpg)
                cmd.push("-input_format", "mjpeg", "-video_size", size);
            cmd.push("-framerate", "30");
        }
        // Output 1: virtual v4l2loopback camera for other apps.
        // Output 2: local MPEG-TS UDP stream for our own preview, avoiding Qt's
        // MediaDevices udev/exclusive_caps=1 blindness and 8192x8192 loopback bug.
        cmd.push(
            "-i", src,
            "-map", "0:v", "-r", "30", "-f", "v4l2", "-pix_fmt", "yuyv422", dst,
            "-map", "0:v", "-c:v", "mpeg2video", "-q:v", "4", "-g", "15", "-bf", "0",
            "-f", "mpegts", udpOut
        );
        store.status = (store.devices ?? []).length > 0 ? "starting" : store.status;
        virtualFfmpegProc.errorBuffer = "";
        virtualFfmpegProc.command = cmd;
        store.virtualRunning = true;
        store.virtualStreamReady = false;
        streamStartTimer.restart();
        virtualFfmpegProc.running = true;
    }

    function virtualReady(): void {
        if (!store.virtualRunning || !store.virtualEnabled || store.virtualStreamReady
            || virtualReadyTimer.running)
            return;
        streamStartTimer.stop();
        virtualReadyTimer.restart();
    }

    function stopVirtualWriter(): void {
        store._pendingVirtualStart = false;
        store.virtualStreamReady = false;
        store._virtualPlayerUrl = "";
        streamStartTimer.stop();
        virtualReadyTimer.stop();
        if (store.previewMode === "player" && !store._relayRunning) {
            store.playerActive = false;
            store.playerSourceUrl = "";
        }
        if (virtualFfmpegProc.running)
            virtualFfmpegProc.running = false;
        store.virtualRunning = false;
    }

    function stopPreviewRelay(): void {
        store._relayToken++;
        relayStartTimer.stop();
        if (previewRelayProc.running)
            previewRelayProc.running = false;
        store._relayRunning = false;
        store._relayPlayerUrl = "";
        if (!store.virtualEnabled) {
            store.playerActive = false;
            store.playerSourceUrl = "";
        }
    }

    function startPreviewRelay(srcPath, token): void {
        store.stopPreviewRelay();
        const port = store.nextLocalUdpPort();
        const udpOut = "udp://127.0.0.1:" + port + "?pkt_size=1316";
        store._relayPlayerUrl = "udp://127.0.0.1:" + port + "?fifo_size=1000000&overrun_nonfatal=1";
        store._relayToken = token;
        store._relayRunning = true;
        previewRelayProc.errorBuffer = "";
        previewRelayProc.command = [
            "ffmpeg", "-hide_banner", "-loglevel", "error",
            "-progress", "pipe:1", "-stats_period", "0.2",
            "-f", "v4l2", "-i", srcPath,
            "-c:v", "mpeg2video", "-q:v", "4", "-g", "15", "-bf", "0",
            "-f", "mpegts", udpOut
        ];
        relayStartTimer.restart();
        previewRelayProc.running = true;
    }

    function relayReady(): void {
        if (!store._relayRunning || store._relayToken !== store._startToken || store.status !== "starting")
            return;
        relayStartTimer.stop();
        store.previewMode = "player";
        store.playerSourceUrl = store._relayPlayerUrl;
        store.playerActive = true;
        store.previewActive = true;
        store.status = "active";
        store._frameSeen = false;
        frameWatchdog.restart();
    }

    function virtualWriterFailed(message): void {
        const text = String(message ?? "").trim();
        store.stopVirtualWriter();
        store.virtualEnabled = false;
        store.virtualErrorMessage = text || Translation.tr("Virtual webcam writer stopped");
        store.savePrefsSoon();
        store.showSnack(store.virtualErrorMessage);
        store._startToken++;
        store.previewActive = false;
        frameWatchdog.stop();
        if (store.status !== "noCamera") {
            store.stopPreview();
            switchTimer.restart();
        }
    }

    function reportPlayerError(message): void {
        const msg = String(message ?? "").trim();
        if (store.previewMode !== "player" || !store.playerActive)
            return;
        if (store.virtualEnabled) {
            store.virtualWriterFailed(msg || Translation.tr("Virtual webcam preview failed"));
            return;
        }
        store.stopPreviewRelay();
        store.reportCameraError(-1, msg || Translation.tr("Could not read the virtual camera stream"));
    }

    function startPreview(): void {
        if (store.virtualEnabled) {
            if (!store.virtualStreamReady) {
                if (!store.virtualRunning)
                    store.restartVirtualWebcam();
                return;
            }
            if (!store._virtualPlayerUrl) {
                store.virtualWriterFailed(Translation.tr("Virtual webcam preview stream is not available"));
                return;
            }
            store._startToken++;
            store.errorMessage = "";
            store.errorKind = "";
            store.previewMode = "player";
            store.playerSourceUrl = store._virtualPlayerUrl;
            store.playerActive = true;
            store.previewActive = true;
            store.status = "active";
            store._frameSeen = false;
            frameWatchdog.restart();
            return;
        }
        store.stopPreviewRelay();
        const target = store.currentDevice;
        if (!target) {
            store.status = (store.devices ?? []).length > 0 ? "idle" : "noCamera";
            store.previewActive = false;
            store.playerActive = false;
            return;
        }
        store._startToken++;
        const token = store._startToken;
        store.errorMessage = "";
        store.errorKind = "";
        store.previewActive = false;
        store.playerActive = false;
        store.status = "starting";
        const devPath = store.devicePath(target);
        const isLoop = store.isLoopbackDevice(target);
        if (isLoop) {
            const vinfo = store.virtualInfo(devPath);
            const qdev = store.qtDeviceForPath(devPath);
            const bogusFmt = store.qtDeviceHasBogusLoopbackFormat(qdev);
            if (vinfo && !vinfo.active) {
                store.status = "error";
                store.errorKind = "noSignal";
                store.errorMessage = Translation.tr("No active video stream on %1. Start your phone webcam (ii tools, DroidCam, or scrcpy) and try again.")
                    .arg((vinfo.name || devPath) + " (" + devPath + ")");
                return;
            }
            if (!vinfo && bogusFmt) {
                // Sysfs probe not finished yet, and Qt reports bogus 8192x8192 format:
                // wait for sysfs probe instead of crashing QSGRenderThread.
                store.status = "error";
                store.errorKind = "noSignal";
                store.errorMessage = Translation.tr("No active video stream on %1. Start your phone webcam (ii tools, DroidCam, or scrcpy) and try again.")
                    .arg(store.currentDeviceName || devPath);
                store.refreshVirtualDevices();
                return;
            }
            if (!qdev || bogusFmt) {
                store.startPreviewRelay(devPath, token);
                return;
            }
            store.previewMode = "camera";
            store.activatePreview(token);
            return;
        }
        store.previewMode = "camera";
        if (devPath.length > 0) {
            const use1080 = store.resolution === "1080p" && store.supports1080p;
            const w = use1080 ? 1920 : 1280;
            const h = use1080 ? 1080 : 720;
            formatProc.token = token;
            formatProc.command = ["sh", "-c",
                'if command -v v4l2-ctl >/dev/null 2>&1 && [ -e "$1" ]; then v4l2-ctl -d "$1" --set-fmt-video=width="$2",height="$3",pixelformat=MJPG >/dev/null 2>&1 || true; fi',
                "sh", devPath, String(w), String(h)];
            formatProc.running = true;
        } else {
            store.activatePreview(token);
        }
    }

    function activatePreview(token): void {
        if (token !== store._startToken)
            return;
        if (!store.cameraPreviewDevice || store.status !== "starting")
            return;
        store.previewActive = true;
        store.status = "active";
        store._frameSeen = false;
        frameWatchdog.restart();
    }

    function noteFrame(): void {
        if (store._frameSeen)
            return;
        store._frameSeen = true;
        frameWatchdog.stop();
    }

    function stopPreview(): void {
        store._startToken++;
        store.previewActive = false;
        store.stopPreviewRelay();
        if (store.virtualEnabled) {
            store.playerActive = false;
            store.playerSourceUrl = "";
        }
        frameWatchdog.stop();
        store.countdownActive = false;
        store.finishBurst();
        if (store.recording || store._recordPreparing)
            store.abortRecording(true);
        store.recording = false;
        store.recordingElapsed = 0;
        if (store.status !== "noCamera")
            store.status = "idle";
    }

    function retryPreview(): void {
        store.refreshVirtualDevices();
        if ((store.devices ?? []).length === 0)
            return;
        if (!store.currentDevice)
            store.reconcileDevices();
        if (!store.currentDevice)
            return;
        store.errorMessage = "";
        store.errorKind = "";
        if (store.virtualEnabled)
            store.restartVirtualWebcam();
        else
            store.startPreview();
    }

    function reportCameraError(error, message): void {
        const msg = String(message ?? "").trim();
        const lower = msg.toLowerCase();
        store._startToken++;
        store.previewActive = false;
        frameWatchdog.stop();
        if (store.recording || store._recordPreparing)
            store.abortRecording(true);
        store.recording = false;
        store.recordingElapsed = 0;
        store.countdownActive = false;
        store.finishBurst();
        if (store.virtualEnabled) {
            store.virtualWriterFailed(msg || Translation.tr("Could not open the camera"));
            return;
        }
        let kind = "generic";
        if (lower.indexOf("busy") >= 0 || lower.indexOf("in use") >= 0 || lower.indexOf("resource") >= 0
            || lower.indexOf("unavailable") >= 0 || lower.indexOf("exclusive") >= 0)
            kind = "busy";
        else if (lower.indexOf("no such") >= 0 || lower.indexOf("not found") >= 0
            || lower.indexOf("no camera") >= 0 || lower.indexOf("disconnect") >= 0
            || lower.indexOf("removed") >= 0)
            kind = "missing";
        store.errorKind = kind;
        store.errorMessage = msg || Translation.tr("Could not open the camera");
        store.status = "error";
    }

    // ── Settings actions ────────────────────────────────────────────────
    function toggleMirror(): void {
        store.mirror = !store.mirror;
        store.savePrefsSoon();
    }

    function toggleGrid(): void {
        store.grid = !store.grid;
        store.savePrefsSoon();
    }

    function toggleBurst(): void {
        store.burst = !store.burst;
        store.savePrefsSoon();
    }

    function setFilter(id): void {
        const key = String(id ?? "").trim();
        let found = false;
        for (let i = 0; i < store.filterPresets.length; i++) {
            if (store.filterPresets[i].id === key) {
                found = true;
                break;
            }
        }
        if (!found || store.filter === key)
            return;
        store.filter = key;
        store.savePrefsSoon();
    }

    function cycleFilter(): void {
        const list = store.filterPresets;
        let idx = 0;
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === store.filter) {
                idx = i;
                break;
            }
        }
        store.setFilter(list[(idx + 1) % list.length].id);
    }

    function setZoom(value): void {
        const n = Number(value);
        if (!isFinite(n))
            return;
        store.zoom = Math.max(1.0, Math.min(4.0, Math.round(n * 100) / 100));
    }

    function zoomBy(delta): void {
        store.setZoom(store.zoom + Number(delta));
    }

    function zoomIn(): void {
        const steps = store.zoomSteps;
        for (let i = 0; i < steps.length; i++) {
            if (steps[i] > store.zoom + 0.01) {
                store.zoom = steps[i];
                return;
            }
        }
        store.zoom = steps[steps.length - 1];
    }

    function zoomOut(): void {
        const steps = store.zoomSteps;
        for (let i = steps.length - 1; i >= 0; i--) {
            if (steps[i] < store.zoom - 0.01) {
                store.zoom = steps[i];
                return;
            }
        }
        store.zoom = steps[0];
    }

    function resetZoom(): void {
        store.zoom = 1.0;
    }

    function cycleTimer(): void {
        const next = store.countdown === 0 ? 3
            : store.countdown === 3 ? 5
            : store.countdown === 5 ? 10 : 0;
        store.setCountdown(next);
    }

    function setBurstCount(n): void {
        const allowed = [3, 5, 10];
        const v = Number(n);
        if (allowed.indexOf(v) < 0 || store.burstCount === v)
            return;
        store.burstCount = v;
        store.savePrefsSoon();
    }

    function toggleSheet(): void {
        store.sheetOpen = !store.sheetOpen;
        store.savePrefsSoon();
    }

    function openSheet(): void {
        if (!store.sheetOpen) {
            store.sheetOpen = true;
            store.savePrefsSoon();
        }
    }

    function closeSheet(): void {
        if (store.sheetOpen) {
            store.sheetOpen = false;
            store.savePrefsSoon();
        }
    }

    function toggleFilterStrip(): void {
        store.filterStripOpen = !store.filterStripOpen;
    }

    function triggerFlash(): void {
        store.flashActive = true;
        flashTimer.restart();
    }

    function shutter(): void {
        if (store.mode === "video") {
            store.requestVideoToggle();
            return;
        }
        store.requestPhoto();
    }

    function openCapturesFolder(): void {
        const dir = store.photosDirPath;
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && xdg-open "$1"', "sh", dir]);
    }

    function openGallery(): void {
        const p = String(store.lastSavedPath ?? "").trim();
        if (p.length > 0) {
            store.openInGallery(p);
            return;
        }
        const entry = Quickshell.shellPath("gallery.qml");
        Quickshell.execDetached([
            "bash", "-c",
            'ENTRY="$1"; qs -c ii ipc call gallery open >/dev/null 2>&1 || ' +
            'qs -p "$ENTRY" ipc call gallery open >/dev/null 2>&1 || ' +
            'setsid -f qs -p "$ENTRY" >/dev/null 2>&1 </dev/null',
            "--", entry
        ]);
    }

    function setPhoneLens(lens): void {
        if (!store.isIiToolsPhoneCamera)
            return;
        phoneBridge.setLens(lens);
    }

    function resetDefaults(): void {
        if (store.recording)
            return;
        if (store.virtualEnabled)
            store.disableVirtualWebcam();
        store.countdown = 0;
        store.burst = false;
        store.burstCount = 5;
        store.grid = false;
        store.mirror = store.currentDevice ? !store.currentDeviceIsLoopback : false;
        store.zoom = 1.0;
        store.filter = "none";
        if (store.resolution !== "720p")
            store.setResolution("720p");
        store.savePrefsSoon();
    }

    function setCountdown(seconds): void {
        const allowed = [0, 3, 5, 10];
        const n = Number(seconds);
        store.countdown = allowed.indexOf(n) >= 0 ? n : 0;
        store.savePrefsSoon();
    }

    function setMode(m): void {
        const next = String(m ?? "").trim().toLowerCase();
        if (next !== "photo" && next !== "video")
            return;
        if (store.recording && next !== store.mode)
            return;
        store.mode = next;
        store.savePrefsSoon();
    }

    function setResolution(res): void {
        const next = String(res ?? "").trim();
        if (next !== "720p" && next !== "1080p")
            return;
        if (next === "1080p" && !store.effectiveSupports1080p) {
            store.showSnack(Translation.tr("This camera does not announce MJPG 1080p"));
            return;
        }
        if (store.resolution === next && !store.isIiToolsPhoneCamera)
            return;
        store.resolution = next;
        store.savePrefsSoon();
        if (store.isIiToolsPhoneCamera) {
            phoneBridge.setQuality(next);
            return;
        }
        if (store.recording)
            return;
        store.startPreview();
    }

    // ── Photo capture ───────────────────────────────────────────────────
    function requestPhoto(): void {
        if (store.recording || store.captureBusy)
            return;
        if (store.status !== "active") {
            if (store.status === "error")
                store.showSnack(Translation.tr("Camera is not ready"));
            return;
        }
        if (store.countdownActive) {
            store.cancelCountdown();
            return;
        }
        if (store.countdown > 0) {
            store.countdownRemaining = store.countdown;
            store.countdownActive = true;
            countdownTimer.restart();
            return;
        }
        store.shoot();
    }

    function shoot(): void {
        if (store.burst) {
            store.startBurst();
            return;
        }
        store.capturePhotoNow();
    }

    function startBurst(): void {
        if (store.burstActive)
            return;
        const count = Math.max(1, store.burstCount || 5);
        store.burstActive = true;
        store._burstTotal = count;
        store._burstRemaining = count;
        store._burstIndex = 0;
        store.capturePhotoNow();
    }

    function finishBurst(): void {
        store.burstActive = false;
        store._burstRemaining = 0;
        burstTimer.stop();
    }

    function cancelCountdown(): void {
        countdownTimer.stop();
        store.countdownActive = false;
        store.countdownRemaining = 0;
    }

    function capturePhotoNow(): void {
        if (store.status !== "active" || !store.currentDevice || store.recording)
            return;
        const dir = store.photosDirPath;
        let path = `${dir}/IMG_${store.timestamp()}.jpg`;
        if (store.burstActive) {
            store._burstIndex += 1;
            path = `${dir}/IMG_${store.timestamp()}_${String(store._burstIndex).padStart(2, "0")}.jpg`;
        }
        store.pendingPhotoPath = path;
        store.photoBusy = true;
        store._fallbackInFlight = false;
        mkdirPhotoProc.targetDir = dir;
        mkdirPhotoProc.command = ["mkdir", "-p", dir];
        mkdirPhotoProc.running = true;
    }

    function reportCaptureError(message): void {
        if (store._fallbackInFlight)
            return;
        const msg = String(message ?? "").trim();
        console.warn("[camera] image capture error, trying preview fallback:", msg);
        if (store.pendingPhotoPath.length > 0) {
            store._fallbackInFlight = true;
            store.photoFallbackRequested();
            return;
        }
        store.failPhoto(msg || Translation.tr("Could not capture photo"));
    }

    function onPhotoSaved(path): void {
        let p = String(path ?? "").trim();
        if (p.indexOf("file://") === 0)
            p = p.substring(7);
        if (p.length === 0)
            p = store.pendingPhotoPath;
        store.pendingPhotoPath = "";
        store.photoBusy = false;
        store._fallbackInFlight = false;
        store.lastSavedPath = p;
        store.lastSavedIsVideo = false;
        store.triggerFlash();
        if (store.burstActive) {
            if (store._burstRemaining > 1) {
                store._burstRemaining -= 1;
                store.showReview = false;
                burstTimer.restart();
                return;
            }
            store.finishBurst();
            store.showSnack(Translation.tr("%1 photos saved to Pictures").arg(store._burstTotal));
            return;
        }
        store.showSnack(Translation.tr("Photo saved to Pictures"));
    }

    function completePhotoFallback(ok, path): void {
        if (ok)
            store.onPhotoSaved(path || store.pendingPhotoPath);
        else
            store.failPhoto(Translation.tr("Could not save photo"));
    }

    function failPhoto(message): void {
        store.pendingPhotoPath = "";
        store.photoBusy = false;
        store._fallbackInFlight = false;
        store.finishBurst();
        store.showSnack(String(message ?? "").trim() || Translation.tr("Could not capture photo"));
    }

    function discardLastShot(): void {
        const p = String(store.lastSavedPath ?? "").trim();
        if (p.length > 0)
            Quickshell.execDetached(["rm", "-f", p]);
        store.lastSavedPath = "";
        store.lastSavedIsVideo = false;
        store.showReview = false;
    }

    function dismissReview(): void {
        store.showReview = false;
    }

    function openInGallery(path): void {
        const p = String(path ?? "").trim();
        if (p.length === 0)
            return;
        const entry = Quickshell.shellPath("gallery.qml");
        Quickshell.execDetached([
            "bash", "-c",
            'ENTRY="$1"; FILE="$2"; qs -c ii ipc call gallery openPath "$FILE" >/dev/null 2>&1 || ' +
            'qs -p "$ENTRY" ipc call gallery openPath "$FILE" >/dev/null 2>&1 || ' +
            'II_GALLERY_INITIAL_PATH="$FILE" setsid -f qs -p "$ENTRY" >/dev/null 2>&1 </dev/null',
            "--", entry, p
        ]);
    }

    function openLastShot(): void {
        if (store.lastSavedPath.length > 0)
            store.openInGallery(store.lastSavedPath);
    }

    // ── Video recording ─────────────────────────────────────────────────
    function requestVideoToggle(): void {
        if (store.recording) {
            store.videoStopRequested();
            return;
        }
        if (store._recordPreparing || store.photoBusy)
            return;
        if (store.mode !== "video") {
            store.setMode("video");
            return;
        }
        if (store.status !== "active") {
            if (store.status === "error")
                store.showSnack(Translation.tr("Camera is not ready"));
            return;
        }
        if (store.previewMode === "player") {
            store.showSnack(store.virtualEnabled
                ? Translation.tr("Disable virtual webcam before recording video")
                : Translation.tr("Reopen Camera after starting the phone webcam to record video"));
            return;
        }
        const dir = store.videosDirPath;
        const path = `${dir}/VID_${store.timestamp()}.mp4`;
        store.pendingVideoPath = path;
        store.pendingVideoUrl = "";
        store._recordPreparing = true;
        mkdirVideoProc.targetDir = dir;
        mkdirVideoProc.command = ["mkdir", "-p", dir];
        mkdirVideoProc.running = true;
    }

    function syncRecorderState(state): void {
        const name = typeof state === "string" ? state : (state === 1 ? "recording" : (state === 0 ? "stopped" : "paused"));
        if (name === "recording") {
            store._recordPreparing = false;
            if (!store.recording) {
                store.recording = true;
                store.recordingElapsed = 0;
                recordingTimer.restart();
            }
        } else if (name === "stopped") {
            recordingTimer.stop();
            store._recordPreparing = false;
            if (store.recording) {
                const path = store.pendingVideoPath;
                store.recording = false;
                store.recordingElapsed = 0;
                store.pendingVideoPath = "";
                store.pendingVideoUrl = "";
                if (path.length > 0) {
                    store.lastSavedPath = path;
                    store.lastSavedIsVideo = true;
                    store.showSnack(Translation.tr("Video saved to Videos"));
                }
            }
        }
    }

    function reportRecordError(message): void {
        const msg = String(message ?? "").trim();
        console.warn("[camera] recorder error:", msg);
        recordingTimer.stop();
        store.recording = false;
        store.recordingElapsed = 0;
        store._recordPreparing = false;
        const partial = store.pendingVideoPath;
        store.pendingVideoPath = "";
        store.pendingVideoUrl = "";
        if (partial.length > 0)
            Quickshell.execDetached(["rm", "-f", partial]);
        store.showSnack(msg || Translation.tr("Could not record video"));
    }

    function abortRecording(deletePartial): void {
        if (!store.recording && !store._recordPreparing)
            return;
        recordingTimer.stop();
        store.recording = false;
        store.recordingElapsed = 0;
        store._recordPreparing = false;
        const partial = store.pendingVideoPath;
        store.pendingVideoPath = "";
        store.pendingVideoUrl = "";
        store.videoStopRequested();
        if (deletePartial && partial.length > 0)
            Quickshell.execDetached(["rm", "-f", partial]);
    }

    // ── Persistence ─────────────────────────────────────────────────────
    function loadPrefs(content: string): void {
        try {
            const parsed = JSON.parse(content);
            if (parsed && typeof parsed === "object") {
                if (typeof parsed.deviceId === "string")
                    store.deviceId = parsed.deviceId;
                if (parsed.resolution === "720p" || parsed.resolution === "1080p")
                    store.resolution = parsed.resolution;
                if (typeof parsed.mirror === "boolean")
                    store.mirror = parsed.mirror;
                if ([0, 3, 5, 10].indexOf(Number(parsed.countdown)) >= 0)
                    store.countdown = Number(parsed.countdown);
                if (typeof parsed.grid === "boolean")
                    store.grid = parsed.grid;
                if (typeof parsed.burst === "boolean")
                    store.burst = parsed.burst;
                if ([3, 5, 10].indexOf(Number(parsed.burstCount)) >= 0)
                    store.burstCount = Number(parsed.burstCount);
                if (typeof parsed.filter === "string")
                    store.filter = parsed.filter;
                if (typeof parsed.sheetOpen === "boolean")
                    store.sheetOpen = parsed.sheetOpen;
                if (typeof parsed.virtualEnabled === "boolean")
                    store.virtualEnabled = parsed.virtualEnabled;
                if (typeof parsed.virtualDevicePath === "string")
                    store.virtualDevicePath = parsed.virtualDevicePath;
                if (typeof parsed.saveDir === "string")
                    store.saveDir = parsed.saveDir;
                if (parsed.mode === "photo" || parsed.mode === "video")
                    store.mode = parsed.mode;
            }
        } catch (e) {
            // Missing or corrupt file: keep defaults.
        }
        store._prefsLoaded = true;
        store.reconcileDevices();
    }

    function savePrefsSoon(): void {
        if (!store._prefsLoaded)
            return;
        savePrefsTimer.restart();
    }

    function savePrefs(): void {
        const payload = JSON.stringify({
            deviceId: store.deviceId,
            resolution: store.resolution,
            mirror: store.mirror,
            countdown: store.countdown,
            grid: store.grid,
            burst: store.burst,
            burstCount: store.burstCount,
            filter: store.filter,
            sheetOpen: store.sheetOpen,
            virtualEnabled: store.virtualEnabled,
            virtualDevicePath: store.virtualDevicePath,
            saveDir: store.saveDir,
            mode: store.mode
        }, null, 2);
        Quickshell.execDetached([
            "sh", "-c",
            'mkdir -p "$(dirname "$1")" && printf %s "$2" > "$1.tmp" && mv -f "$1.tmp" "$1"',
            "sh", store.stateFilePath, payload
        ]);
    }

    // ── Child objects ───────────────────────────────────────────────────
    property CameraPhoneBridge phoneBridge: CameraPhoneBridge {
        id: phoneBridge
        active: store.windowVisible
        onQualityChanged: {
            if (store.isIiToolsPhoneCamera && (quality === "720p" || quality === "1080p"))
                store.resolution = quality;
        }
        onPhoneDisconnected: previousName => {
            if (!store.currentDeviceIsLoopback)
                return;
            if (store.recording)
                store.videoStopRequested();
            const devs = store.devices ?? [];
            for (let i = 0; i < devs.length; i++) {
                if (!store.isLoopbackDevice(devs[i])) {
                    const nextName = String(devs[i].description ?? "").trim() || store.devicePath(devs[i]);
                    store.selectDevice(store.deviceKey(devs[i]));
                    store.showSnack(Translation.tr("Phone disconnected · switched to %1").arg(nextName));
                    return;
                }
            }
        }
    }

    property Timer flashTimer: Timer {
        id: flashTimer
        interval: CameraStyle.flashDurationMs
        repeat: false
        onTriggered: store.flashActive = false
    }

    property Process lastCaptureProc: Process {
        id: lastCaptureProc
        command: ["sh", "-c", 'ls -t "$1"/*.jpg "$1"/*.png 2>/dev/null | head -n 1', "sh", store.photosDirPath]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = String(this.text ?? "").trim();
                if (p.length > 0 && store.lastSavedPath.length === 0) {
                    store.lastSavedPath = p;
                    store.lastSavedIsVideo = false;
                }
            }
        }
    }

    property Timer snackTimer: Timer {
        id: snackTimer
        interval: CameraStyle.toastDurationMs
        repeat: false
        onTriggered: store.snackMessage = ""
    }

    property Timer savePrefsTimer: Timer {
        id: savePrefsTimer
        interval: 250
        repeat: false
        onTriggered: store.savePrefs()
    }

    property Timer streamStartTimer: Timer {
        id: streamStartTimer
        interval: 4500
        repeat: false
        onTriggered: {
            if (store.virtualEnabled && store.virtualRunning && !store.virtualStreamReady)
                store.virtualWriterFailed(Translation.tr("Virtual webcam did not start"));
        }
    }

    property Timer virtualReadyTimer: Timer {
        id: virtualReadyTimer
        interval: 200
        repeat: false
        onTriggered: {
            if (!store.virtualEnabled || !store.virtualRunning)
                return;
            store.virtualStreamReady = true;
            store.startPreview();
        }
    }

    property Timer relayStartTimer: Timer {
        id: relayStartTimer
        interval: 4500
        repeat: false
        onTriggered: {
            if (store._relayRunning && store.status === "starting") {
                store.stopPreviewRelay();
                store.reportCameraError(-1, Translation.tr("Could not read frames from the virtual camera device"));
            }
        }
    }

    property Timer loopbackPollTimer: Timer {
        id: loopbackPollTimer
        interval: 3000
        repeat: true
        running: true
        onTriggered: store.refreshVirtualDevices()
    }

    property Timer switchTimer: Timer {
        id: switchTimer
        interval: 150
        repeat: false
        onTriggered: {
            if (store.currentDevice)
                store.startPreview();
        }
    }

    property Timer countdownTimer: Timer {
        id: countdownTimer
        interval: 1000
        repeat: true
        onTriggered: {
            if (store.countdownRemaining > 1) {
                store.countdownRemaining -= 1;
            } else {
                countdownTimer.stop();
                store.countdownActive = false;
                store.countdownRemaining = 0;
                store.shoot();
            }
        }
    }

    property Timer burstTimer: Timer {
        id: burstTimer
        interval: 300
        repeat: false
        onTriggered: {
            if (store.burstActive && store.status === "active")
                store.capturePhotoNow();
            else
                store.finishBurst();
        }
    }

    property Timer frameWatchdog: Timer {
        id: frameWatchdog
        interval: 4000
        repeat: false
        onTriggered: {
            if (store.status === "active" && !store._frameSeen)
                store.reportCameraError(-1, Translation.tr("The camera stream did not start. The device may not be producing frames."));
        }
    }

    property Timer recordingTimer: Timer {
        id: recordingTimer
        interval: 1000
        repeat: true
        onTriggered: if (store.recording) store.recordingElapsed += 1
    }

    property Process formatProc: Process {
        id: formatProc
        property int token: -1
        onExited: (exitCode, exitStatus) => {
            if (formatProc.token !== store._startToken)
                return;
            store.activatePreview(formatProc.token);
        }
    }

    property Process formatsProc: Process {
        id: formatsProc
        property string buffer: ""
        stdout: StdioCollector {
            onStreamFinished: {
                formatsProc.buffer = this.text;
                const currentPath = store.devicePath(store.currentDevice);
                const probePath = store._deviceProbePath;
                if (probePath.length === 0 || currentPath === probePath)
                    store.parseFormats(formatsProc.buffer);
                formatsProc.buffer = "";
                if (store._pendingVirtualStart && currentPath === probePath) {
                    store._pendingVirtualStart = false;
                    if (store.virtualEnabled)
                        store.restartVirtualWebcam();
                }
            }
        }
    }

    property Process mkdirPhotoProc: Process {
        id: mkdirPhotoProc
        property string targetDir: ""
        onExited: (exitCode, exitStatus) => {
            if (store.pendingPhotoPath.length === 0) {
                store.photoBusy = false;
                return;
            }
            if (exitCode !== 0) {
                store.failPhoto(Translation.tr("Could not create the save folder"));
                return;
            }
            if (store.previewMode === "player") {
                store._fallbackInFlight = true;
                store.photoFallbackRequested();
                return;
            }
            store.photoCaptureRequested(store.pendingPhotoPath);
        }
    }

    property Process mkdirVideoProc: Process {
        id: mkdirVideoProc
        property string targetDir: ""
        onExited: (exitCode, exitStatus) => {
            if (store.pendingVideoPath.length === 0 || !store._recordPreparing) {
                store._recordPreparing = false;
                return;
            }
            if (exitCode !== 0) {
                store.pendingVideoPath = "";
                store.pendingVideoUrl = "";
                store._recordPreparing = false;
                store.showSnack(Translation.tr("Could not create the save folder"));
                return;
            }
            store.pendingVideoUrl = "file://" + store.pendingVideoPath;
            store.videoRecordRequested();
        }
    }

    property Process vdevProc: Process {
        id: vdevProc
        property string buffer: ""
        stdout: StdioCollector {
            onStreamFinished: {
                vdevProc.buffer = this.text;
                store.parseVirtualDevices(vdevProc.buffer);
                vdevProc.buffer = "";
            }
        }
    }

    property Process virtualFfmpegProc: Process {
        id: virtualFfmpegProc
        property string errorBuffer: ""
        stdout: SplitParser {
            onRead: data => {
                if (typeof data !== "string" || !data.startsWith("frame="))
                    return;
                const frame = parseInt(data.substring(6), 10);
                if (!Number.isNaN(frame) && frame > 0)
                    store.virtualReady();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: virtualFfmpegProc.errorBuffer = this.text
        }
        onExited: (exitCode, exitStatus) => {
            if (store.virtualRunning && store.virtualEnabled) {
                const lines = String(virtualFfmpegProc.errorBuffer ?? "").trim().split("\n");
                const msg = lines.length > 0 ? lines[lines.length - 1].trim() : "";
                store.virtualWriterFailed(msg);
            }
            virtualFfmpegProc.errorBuffer = "";
        }
    }

    property Process previewRelayProc: Process {
        id: previewRelayProc
        property string errorBuffer: ""
        stdout: SplitParser {
            onRead: data => {
                if (typeof data !== "string" || !data.startsWith("frame="))
                    return;
                const frame = parseInt(data.substring(6), 10);
                if (!Number.isNaN(frame) && frame > 0)
                    store.relayReady();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: previewRelayProc.errorBuffer = this.text
        }
        onExited: (exitCode, exitStatus) => {
            const wasRunning = store._relayRunning;
            const expectedToken = store._relayToken;
            relayStartTimer.stop();
            store._relayRunning = false;
            if (wasRunning && expectedToken === store._startToken && !store.virtualEnabled) {
                const lines = String(previewRelayProc.errorBuffer ?? "").trim().split("\n");
                const msg = lines.length > 0 ? lines[lines.length - 1].trim() : "";
                store.playerActive = false;
                store.playerSourceUrl = "";
                store.reportCameraError(-1, msg || Translation.tr("Virtual camera stream ended"));
            }
            previewRelayProc.errorBuffer = "";
        }
    }

    property Process envProbeProc: Process {
        id: envProbeProc
        command: ["sh", "-c", "command -v libcamera-hello >/dev/null 2>&1 || ls /usr/lib/libcamera* >/dev/null 2>&1"]
        onExited: (exitCode, exitStatus) => store.libcameraPresent = exitCode === 0
    }

    property FileView prefsFile: FileView {
        id: prefsFile
        path: store.stateFilePath
        blockLoading: true
        printErrors: false
        onLoaded: store.loadPrefs(text())
        onLoadFailed: {
            store._prefsLoaded = true;
            store.reconcileDevices();
        }
    }

    property Timer prefsFallbackTimer: Timer {
        id: prefsFallbackTimer
        interval: 350
        repeat: false
        running: true
        onTriggered: {
            if (store._prefsLoaded)
                return;
            store._prefsLoaded = true;
            store.reconcileDevices();
        }
    }

    Component.onCompleted: {
        envProbeProc.running = true;
        lastCaptureProc.running = true;
        store.refreshVirtualDevices();
        if (!store._prefsLoaded) {
            const raw = prefsFile.text();
            if (raw && raw.length > 0)
                store.loadPrefs(raw);
        }
    }
}
