pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * Inline cursor creator for Settings -> Hyprland -> Cursor & icons.
 *
 * Modes:
 *   - "two"  : Quick 2-image creator (normal pointer + hover/link pointer).
 *   - "pack" : Full multi-role pack builder (assign any of the 21 desktop roles).
 *   - "win"  : Import/inspect Windows .cur/.ani/.zip/.inf packs or folders.
 *
 * An inline URL bar works from any mode: it fetches a cursor link, auto-decides whether
 * it is a 2-cursor pack, a complete pack, or a prebuilt Linux cursor theme, and routes
 * to the matching UI. Portable cursor-pack.json .zip archives can be exported and
 * imported just like Settings presets.
 */
HyprPane {
    id: maker

    property bool wide: true

    // "two" | "pack" | "win"
    property string mode: "two"
    property bool adjustmentsOpen: false
    property string backdrop: "checker" // "checker" | "dark" | "light"
    property string fetchUrl: ""

    readonly property string scriptPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/hyprland/cursor_studio.py`)
    readonly property string portalScript: FileUtils.trimFileProtocol(`${Directories.scriptPath}/portal_pick.py`)
    readonly property string homeDir: FileUtils.trimFileProtocol(String(Directories.home ?? ""))
    readonly property string pythonBin: {
        const venv = String(Quickshell.env("ILLOGICAL_IMPULSE_VIRTUAL_ENV") ?? "").trim();
        if (venv !== "")
            return venv.replace(/^~\//, maker.homeDir + "/") + "/bin/python";
        return "python3";
    }

    property var caps: ({ "pillow": true, "hyprcursorUtil": true, "magick": true })

    // 2-image state
    property string normalPath: ""
    property string normalRawPreview: ""
    property string normalFxPreview: ""
    property bool normalShowingFx: false
    property real normalFxHotspotX: 0.0
    property real normalFxHotspotY: 0.0
    property real normalHotspotX: 0.0
    property real normalHotspotY: 0.0
    property int normalFrames: 1
    property string normalFormat: ""
    property bool normalKeepEmbedded: false
    property int normalRotateDeg: 0

    property string pointerPath: ""
    property string pointerRawPreview: ""
    property string pointerFxPreview: ""
    property bool pointerShowingFx: false
    property real pointerFxHotspotX: 0.25
    property real pointerFxHotspotY: 0.05
    property real pointerHotspotX: 0.25
    property real pointerHotspotY: 0.05
    property int pointerFrames: 1
    property string pointerFormat: ""
    property bool pointerKeepEmbedded: false
    property int pointerRotateDeg: 0

    // Complete pack state: map roleId -> { path, previewPng, hotspotX, hotspotY, keepHotspot, frames, format, width, height, name }
    property var packSlots: ({})
    property string activePackRole: ""
    property string packAuthor: ""
    property string packComment: ""
    property bool showExtraRoles: false

    // Ready-made Linux cursor theme state (when fetching/importing a compiled archive)
    property var readyTheme: null

    // Shared build settings
    property string themeName: ""
    property string inheritsTheme: "Bibata-Modern-Classic"
    property bool extraPointerAliases: true
    property bool applyAfterBuild: true
    property bool buildHyprcursor: true
    property string sizePreset: "standard" // "standard" | "hidpi"
    property string scaling: "bilinear"    // "bilinear" | "nearest"
    property string bgRemove: "none"       // "none" | "edge-flood" | "color-key"
    property real bgTolerance: 28
    property bool trimAlpha: false
    property real paddingPct: 0
    property bool dropShadow: false
    property bool outlineEnabled: false
    property string outlineColor: "#FFFFFF"
    property int rotateDeg: 0
    property bool flipX: false

    // Windows / raw pack import list
    property var winItems: []
    property bool winInfFound: false
    property string winSourceLabel: ""
    property string editingItemId: ""

    // Async state & status
    property bool busy: false
    property string statusText: ""
    property string statusIcon: "info"
    property bool statusError: false
    property string _pickTarget: ""
    property var _pendingPreviewSlots: []
    property string _previewSlotActive: ""
    property string _pendingBuildJson: ""
    property string _pendingExportJson: ""

    readonly property var essentialRoles: [
        { "id": "default", "label": Translation.tr("Normal pointer"), "hint": Translation.tr("Everyday arrow"), "hx": 0.0, "hy": 0.0 },
        { "id": "pointer", "label": Translation.tr("Hover / link"), "hint": Translation.tr("Links & buttons"), "hx": 0.25, "hy": 0.05 },
        { "id": "text", "label": Translation.tr("Text select"), "hint": Translation.tr("I-beam cursor"), "hx": 0.5, "hy": 0.5 },
        { "id": "wait", "label": Translation.tr("Busy / wait"), "hint": Translation.tr("Loading spinner"), "hx": 0.5, "hy": 0.5 },
        { "id": "progress", "label": Translation.tr("Progress"), "hint": Translation.tr("Arrow + spinner"), "hx": 0.0, "hy": 0.0 },
        { "id": "not-allowed", "label": Translation.tr("Unavailable"), "hint": Translation.tr("Forbidden / no-drop"), "hx": 0.5, "hy": 0.5 },
        { "id": "crosshair", "label": Translation.tr("Crosshair"), "hint": Translation.tr("Precision select"), "hx": 0.5, "hy": 0.5 },
        { "id": "help", "label": Translation.tr("Help"), "hint": Translation.tr("Question pointer"), "hx": 0.0, "hy": 0.0 },
        { "id": "move", "label": Translation.tr("Move"), "hint": Translation.tr("Four-way arrows"), "hx": 0.5, "hy": 0.5 },
        { "id": "ns-resize", "label": Translation.tr("Vertical resize"), "hint": Translation.tr("Up-down arrows"), "hx": 0.5, "hy": 0.5 },
        { "id": "ew-resize", "label": Translation.tr("Horizontal resize"), "hint": Translation.tr("Left-right arrows"), "hx": 0.5, "hy": 0.5 },
        { "id": "nwse-resize", "label": Translation.tr("Diag resize ↘"), "hint": Translation.tr("Top-left to bottom-right"), "hx": 0.5, "hy": 0.5 },
        { "id": "nesw-resize", "label": Translation.tr("Diag resize ↙"), "hint": Translation.tr("Top-right to bottom-left"), "hx": 0.5, "hy": 0.5 }
    ]

    readonly property var extraRoles: [
        { "id": "pencil", "label": Translation.tr("Pencil / draw"), "hint": Translation.tr("Handwriting cursor"), "hx": 0.0, "hy": 1.0 },
        { "id": "up-arrow", "label": Translation.tr("Up arrow"), "hint": Translation.tr("Alternate select"), "hx": 0.5, "hy": 0.0 },
        { "id": "grab", "label": Translation.tr("Grab (open hand)"), "hint": Translation.tr("Draggable hover"), "hx": 0.5, "hy": 0.5 },
        { "id": "grabbing", "label": Translation.tr("Grabbing"), "hint": Translation.tr("Actively dragging"), "hx": 0.5, "hy": 0.5 },
        { "id": "pin", "label": Translation.tr("Pin / location"), "hint": Translation.tr("Map pin pointer"), "hx": 0.0, "hy": 0.0 },
        { "id": "person", "label": Translation.tr("Person"), "hint": Translation.tr("Contact pointer"), "hx": 0.0, "hy": 0.0 },
        { "id": "zoom-in", "label": Translation.tr("Zoom in"), "hint": Translation.tr("Magnifier plus"), "hx": 0.4, "hy": 0.4 },
        { "id": "zoom-out", "label": Translation.tr("Zoom out"), "hint": Translation.tr("Magnifier minus"), "hx": 0.4, "hy": 0.4 }
    ]

    readonly property var shownPackRoles: maker.showExtraRoles
        ? maker.essentialRoles.concat(maker.extraRoles)
        : maker.essentialRoles

    readonly property var roleChoices: [
        { "label": Translation.tr("Skip"), "value": "skip" }
    ].concat(maker.essentialRoles.concat(maker.extraRoles).map(r => ({ "label": r.label, "value": r.id })))

    readonly property var fallbackOptions: {
        const out = [];
        const preferred = ["Bibata-Modern-Classic", "Adwaita", "Breeze_Light", "breeze_cursors"];
        const installed = Array.from(HyprlandEnv.themes ?? []);
        const currentSlug = maker.sanitizedName;
        const added = {};
        const pushOpt = name => {
            if (!name || name === currentSlug || added[name]) return;
            added[name] = true;
            const found = installed.find(t => t.name === name);
            out.push({ "label": found?.title ?? name, "value": name });
        };
        for (const p of preferred) {
            if (installed.some(t => t.name === p)) pushOpt(p);
        }
        for (const t of installed) {
            if (out.length >= 6) break;
            if (String(t.dir ?? "").indexOf("/usr/share/icons") >= 0) pushOpt(t.name);
        }
        if (out.length === 0) pushOpt("Adwaita");
        return out;
    }

    readonly property string sanitizedName: {
        const raw = maker.themeName.trim();
        if (raw === "") return "";
        return raw.replace(/[^A-Za-z0-9._\-]+/g, "-").replace(/^[-._]+|[-._]+$/g, "").slice(0, 48);
    }

    readonly property var targetSizes: maker.sizePreset === "hidpi"
        ? [16, 24, 32, 48, 64, 96, 128, 192, 256]
        : [16, 24, 32, 48, 64, 96, 128]

    readonly property bool hasTransformFx: maker.bgRemove !== "none"
        || maker.trimAlpha || maker.paddingPct > 0
        || maker.dropShadow || maker.outlineEnabled
        || maker.rotateDeg !== 0 || maker.flipX

    readonly property int packCount: Object.keys(maker.packSlots).length

    readonly property int mappedWinCount: {
        let count = 0;
        for (const item of maker.winItems) {
            if (item.role && item.role !== "skip") count += 1;
        }
        return count;
    }

    readonly property bool canBuild: {
        if (maker.busy || maker.sanitizedName === "") return false;
        if (maker.mode === "two") return maker.normalPath !== "";
        if (maker.mode === "pack") return maker.packCount > 0;
        return maker.mappedWinCount > 0;
    }

    function roleLabel(roleId: string): string {
        const hit = maker.roleChoices.find(c => c.value === roleId);
        return hit ? hit.label : roleId;
    }

    function setStatus(text: string, icon: string, isError: bool) {
        maker.statusText = text;
        maker.statusIcon = icon;
        maker.statusError = isError;
    }

    function _runPy(args: var): var {
        return [
            "bash", "-c",
            "py=\"$1\"; script=\"$2\"; shift 2; "
            + "if [ -x \"$py\" ] && \"$py\" -c 'import PIL' >/dev/null 2>&1; then exec \"$py\" \"$script\" \"$@\"; "
            + "else exec python3 \"$script\" \"$@\"; fi",
            "cursor-studio",
            maker.pythonBin,
            maker.scriptPath
        ].concat(args);
    }

    function pickFile(target: string) {
        if (pickProc.running) return;
        maker._pickTarget = target;
        let cmd = ["python3", maker.portalScript, "--folder", maker.homeDir];
        if (target === "normal" || target === "pointer" || target.startsWith("packRole:")) {
            cmd = cmd.concat([
                "--title", target === "normal"
                    ? Translation.tr("Pick normal pointer image")
                    : target === "pointer"
                        ? Translation.tr("Pick hover / link pointer image")
                        : Translation.tr("Pick cursor image"),
                "--filter", Translation.tr("Images & cursors") + "|*.png;*.jpg;*.jpeg;*.webp;*.svg;*.gif;*.bmp;*.cur;*.ani",
                "--filter", Translation.tr("All files") + "|*"
            ]);
        } else if (target === "winFiles" || target === "importPack") {
            cmd = cmd.concat([
                "--title", target === "importPack"
                    ? Translation.tr("Import cursor pack or archive")
                    : Translation.tr("Pick Windows cursor files or archive"),
                "--multiple",
                "--filter", Translation.tr("Cursor packs & files") + "|*.zip;*.tar.gz;*.tgz;*.tar.xz;*.tar;*.cur;*.ani;*.inf;*.json",
                "--filter", Translation.tr("All files") + "|*"
            ]);
        } else if (target === "winDir") {
            cmd = cmd.concat([
                "--title", Translation.tr("Pick Windows cursor folder"),
                "--directory"
            ]);
        }
        pickProc.command = cmd;
        pickProc.running = true;
    }

    function handlePickedPaths(paths: var) {
        const list = Array.from(paths ?? []).map(p => String(p).trim()).filter(p => p !== "");
        if (list.length === 0) return;
        if (maker._pickTarget === "normal" || maker._pickTarget === "pointer" || maker._pickTarget.startsWith("packRole:")) {
            maker._inspectSlot(maker._pickTarget, list[0]);
        } else {
            maker.winSourceLabel = list.length === 1 ? list[0].split("/").pop() : Translation.tr("%1 items").arg(list.length);
            maker._inspectPack(list, true);
        }
    }

    function _inspectSlot(slot: string, path: string) {
        slotInspectProc.slot = slot;
        slotInspectProc.command = maker._runPy(["inspect", path]);
        slotInspectProc.running = true;
        if (maker.themeName.trim() === "" && (slot === "normal" || slot === "packRole:default")) {
            const base = path.split("/").pop().replace(/\.[^.]+$/, "");
            maker.themeName = base.replace(/[^A-Za-z0-9._\-]+/g, "-").replace(/^[-._]+|[-._]+$/g, "").slice(0, 32) || "MyCursor";
        }
    }

    function _inspectPack(paths: var, autoRoute: bool) {
        maker.busy = true;
        maker.readyTheme = null;
        packInspectProc.autoRoute = autoRoute;
        maker.setStatus(Translation.tr("Scanning cursor files…"), "hourglass_top", false);
        packInspectProc.command = maker._runPy(["inspect"].concat(paths));
        packInspectProc.running = true;
    }

    function fetchFromLink() {
        const url = maker.fetchUrl.trim();
        if (url === "" || maker.busy) return;
        maker.busy = true;
        maker.readyTheme = null;
        maker.setStatus(Translation.tr("Fetching cursor link…"), "cloud_download", false);
        fetchProc.command = maker._runPy(["fetch", url]);
        fetchProc.running = true;
    }

    function applyPackMeta(meta: var) {
        if (!meta) return;
        if (meta.author !== undefined) maker.packAuthor = String(meta.author);
        if (meta.comment !== undefined) maker.packComment = String(meta.comment);
        if (meta.inherits) maker.inheritsTheme = String(meta.inherits);
        if (meta.scaling) maker.scaling = String(meta.scaling);
        if (Array.isArray(meta.sizes) && meta.sizes.some(s => Number(s) >= 192))
            maker.sizePreset = "hidpi";
        else if (Array.isArray(meta.sizes))
            maker.sizePreset = "standard";
        if (meta.bgRemove !== undefined) maker.bgRemove = String(meta.bgRemove);
        if (meta.bgTolerance !== undefined) maker.bgTolerance = Number(meta.bgTolerance);
        if (meta.trimAlpha !== undefined) maker.trimAlpha = Boolean(meta.trimAlpha);
        if (meta.paddingPct !== undefined) maker.paddingPct = Number(meta.paddingPct);
        if (meta.shadow !== undefined) maker.dropShadow = Boolean(meta.shadow);
        if (meta.outlineEnabled !== undefined) maker.outlineEnabled = Boolean(meta.outlineEnabled);
        if (meta.outlineColor !== undefined) maker.outlineColor = String(meta.outlineColor);
        if (meta.rotateDeg !== undefined) maker.rotateDeg = Number(meta.rotateDeg);
        if (meta.flipX !== undefined) maker.flipX = Boolean(meta.flipX);
        if (meta.twoImageExtraPointerAliases !== undefined)
            maker.extraPointerAliases = Boolean(meta.twoImageExtraPointerAliases);
    }

    function applyInspectedResult(data: var, autoRoute: bool, fromUrl: bool) {
        const prefix = fromUrl ? Translation.tr("Fetched") : Translation.tr("Imported");
        const noteSuffix = data.sourceNote ? ` · ${data.sourceNote}` : "";
        if (data.suggestedName && (maker.themeName.trim() === "" || fromUrl || data.sourceKind === "cursor-pack" || data.detectedMode === "linux-theme"))
            maker.themeName = String(data.suggestedName);
        if (data.packMeta) maker.applyPackMeta(data.packMeta);

        // Ready-made compiled Linux cursor theme archive
        if (data.detectedMode === "linux-theme") {
            maker.readyTheme = data;
            maker.setStatus(
                Translation.tr("%1 ready Linux theme \"%2\" (%3 shapes). Click Install & apply below.%4")
                    .arg(prefix).arg(data.title || data.suggestedName).arg(data.shapeCount ?? 0).arg(noteSuffix),
                "check_circle",
                false
            );
            return;
        }

        maker.readyTheme = null;
        const items = Array.from(data.items ?? []);

        // Auto-route 2-cursor pack directly into "2 images" mode (unless user is already building a Full pack).
        if (autoRoute && data.detectedMode === "two") {
            if (maker.mode === "pack") {
                const nextSlots = Object.assign({}, maker.packSlots);
                for (const info of items) {
                    const roleId = info.role === "pointer" ? "pointer" : "default";
                    nextSlots[roleId] = info;
                }
                maker.packSlots = nextSlots;
                maker.setStatus(
                    (items.length === 2
                        ? Translation.tr("%1 2 cursors into Full pack (normal & hover). Add more roles or click Create & apply.").arg(prefix)
                        : (items.length === 1 && items[0].role === "pointer"
                            ? Translation.tr("%1 hover / link pointer into Full pack.").arg(prefix)
                            : Translation.tr("%1 normal pointer into Full pack.").arg(prefix))) + noteSuffix,
                    "check_circle",
                    false
                );
                return;
            }
            maker.mode = "two";
            maker.clearSlot("normal");
            maker.clearSlot("pointer");
            for (const info of items) {
                const isWin = info.format === "cur" || info.format === "ani";
                const keep = info.keepHotspot !== undefined ? Boolean(info.keepHotspot) : isWin;
                if (info.role === "pointer") {
                    maker.pointerPath = info.path;
                    maker.pointerRawPreview = info.previewPng;
                    maker.pointerHotspotX = info.hotspotX ?? 0.25;
                    maker.pointerHotspotY = info.hotspotY ?? 0.05;
                    maker.pointerFrames = info.frames ?? 1;
                    maker.pointerFormat = info.format ?? "";
                    maker.pointerKeepEmbedded = keep;
                    maker.pointerRotateDeg = Number(info.rotateDeg ?? 0) % 360;
                } else {
                    maker.normalPath = info.path;
                    maker.normalRawPreview = info.previewPng;
                    maker.normalHotspotX = info.hotspotX ?? 0.0;
                    maker.normalHotspotY = info.hotspotY ?? 0.0;
                    maker.normalFrames = info.frames ?? 1;
                    maker.normalFormat = info.format ?? "";
                    maker.normalKeepEmbedded = keep;
                    maker.normalRotateDeg = Number(info.rotateDeg ?? 0) % 360;
                }
            }
            maker.setStatus(
                (items.length === 2
                    ? Translation.tr("%1 2-cursor pack — normal & hover pointers are ready.").arg(prefix)
                    : (items.length === 1 && items[0].role === "pointer"
                        ? Translation.tr("%1 single cursor — loaded into hover / link pointer.").arg(prefix)
                        : Translation.tr("%1 single cursor — loaded into normal pointer.").arg(prefix))) + noteSuffix,
                "check_circle",
                false
            );
            return;
        }

        // Complete portable cursor-pack.json -> route straight into "Full pack" builder
        if (data.sourceKind === "cursor-pack") {
            const nextSlots = {};
            let needsExtra = false;
            for (const info of items) {
                if (!info.role || info.role === "skip") continue;
                nextSlots[info.role] = info;
                if (maker.extraRoles.some(r => r.id === info.role)) needsExtra = true;
            }
            maker.packSlots = nextSlots;
            if (needsExtra) maker.showExtraRoles = true;
            maker.mode = "pack";
            maker.setStatus(
                Translation.tr("%1 complete pack (%2 roles loaded). Edit any slot or click Create & apply.%3")
                    .arg(prefix).arg(Object.keys(nextSlots).length).arg(noteSuffix),
                "check_circle",
                false
            );
            return;
        }

        // Complete Windows / multi-file pack
        maker.winItems = items;
        maker.winInfFound = data.infFound === true;
        if (autoRoute && maker.mode !== "pack") maker.mode = "win";
        // Also populate Full pack slots from auto-mapped items so users can tweak or export as pack
        const mapped = {};
        let hasExtra = false;
        for (const info of items) {
            if (!info.role || info.role === "skip") continue;
            mapped[info.role] = info;
            if (maker.extraRoles.some(r => r.id === info.role)) hasExtra = true;
        }
        maker.packSlots = mapped;
        if (hasExtra) maker.showExtraRoles = true;
        maker.setStatus(
            Translation.tr("%1 complete pack: %2 files (%3 mapped automatically).%4")
                .arg(prefix).arg(items.length).arg(maker.mappedWinCount).arg(noteSuffix),
            "check_circle",
            false
        );
    }

    function clearSlot(slot: string) {
        if (slot === "normal") {
            maker.normalPath = "";
            maker.normalRawPreview = "";
            maker.normalFxPreview = "";
            maker.normalShowingFx = false;
            maker.normalFxHotspotX = 0.0;
            maker.normalFxHotspotY = 0.0;
            maker.normalHotspotX = 0.0;
            maker.normalHotspotY = 0.0;
            maker.normalFrames = 1;
            maker.normalFormat = "";
            maker.normalKeepEmbedded = false;
            maker.normalRotateDeg = 0;
        } else {
            maker.pointerPath = "";
            maker.pointerRawPreview = "";
            maker.pointerFxPreview = "";
            maker.pointerShowingFx = false;
            maker.pointerFxHotspotX = 0.25;
            maker.pointerFxHotspotY = 0.05;
            maker.pointerHotspotX = 0.25;
            maker.pointerHotspotY = 0.05;
            maker.pointerFrames = 1;
            maker.pointerFormat = "";
            maker.pointerKeepEmbedded = false;
            maker.pointerRotateDeg = 0;
        }
    }

    function updatePackSlot(roleId: string, entry: var) {
        const next = Object.assign({}, maker.packSlots);
        if (entry === null) delete next[roleId];
        else next[roleId] = entry;
        maker.packSlots = next;
    }

    function copyTwoImagesToPack() {
        const next = Object.assign({}, maker.packSlots);
        if (maker.normalPath !== "") {
            next["default"] = {
                "name": maker.normalPath.split("/").pop(),
                "path": maker.normalPath,
                "previewPng": maker.normalRawPreview || maker.normalPath,
                "format": maker.normalFormat,
                "frames": maker.normalFrames,
                "hotspotX": maker.normalHotspotX,
                "hotspotY": maker.normalHotspotY,
                "keepHotspot": maker.normalKeepEmbedded,
                "rotateDeg": maker.normalRotateDeg
            };
        }
        if (maker.pointerPath !== "") {
            next["pointer"] = {
                "name": maker.pointerPath.split("/").pop(),
                "path": maker.pointerPath,
                "previewPng": maker.pointerRawPreview || maker.pointerPath,
                "format": maker.pointerFormat,
                "frames": maker.pointerFrames,
                "hotspotX": maker.pointerHotspotX,
                "hotspotY": maker.pointerHotspotY,
                "keepHotspot": maker.pointerKeepEmbedded,
                "rotateDeg": maker.pointerRotateDeg
            };
        }
        maker.packSlots = next;
        maker.setStatus(Translation.tr("Copied normal and hover pointers into Full pack."), "content_copy", false);
    }

    function queueFxPreview(slot: string) {
        const path = slot === "normal" ? maker.normalPath : maker.pointerPath;
        if (path === "") return;
        if (maker._pendingPreviewSlots.indexOf(slot) < 0 && maker._previewSlotActive !== slot)
            maker._pendingPreviewSlots = maker._pendingPreviewSlots.concat([slot]);
        maker._drainPreviewQueue();
    }

    function refreshAllPreviews() {
        if (maker.normalPath !== "") maker.queueFxPreview("normal");
        if (maker.pointerPath !== "") maker.queueFxPreview("pointer");
    }

    function _drainPreviewQueue() {
        if (previewProc.running || maker._pendingPreviewSlots.length === 0) return;
        const slot = maker._pendingPreviewSlots[0];
        maker._pendingPreviewSlots = maker._pendingPreviewSlots.slice(1);
        maker._previewSlotActive = slot;
        const path = slot === "normal" ? maker.normalPath : maker.pointerPath;
        const slotRot = slot === "normal" ? maker.normalRotateDeg : maker.pointerRotateDeg;
        const totalRot = (maker.rotateDeg + slotRot) % 360;
        const args = [
            "preview", path,
            "--size", "192",
            "--scaling", maker.scaling,
            "--bg-remove", maker.bgRemove,
            "--bg-tolerance", String(Math.round(maker.bgTolerance)),
            "--padding", String(Math.round(maker.paddingPct)),
            "--rotate", String(totalRot),
            "--outline", String(maker.outlineEnabled ? 2 : 0),
            "--outline-color", maker.outlineColor,
            "--hotspot-x", String(slot === "normal" ? maker.normalHotspotX : maker.pointerHotspotX),
            "--hotspot-y", String(slot === "normal" ? maker.normalHotspotY : maker.pointerHotspotY)
        ];
        if (maker.trimAlpha) args.push("--trim");
        if (maker.dropShadow) args.push("--shadow");
        if (maker.flipX) args.push("--flip-x");
        if (maker.bgRemove !== "none") args.push("--force-bg-remove");
        previewProc.command = maker._runPy(args);
        previewProc.running = true;
    }

    function setWinItemRole(itemId: string, role: string) {
        const next = [];
        for (const item of maker.winItems) {
            if (item.id === itemId) {
                next.push(Object.assign({}, item, { "role": role, "confidence": "manual" }));
            } else if (role !== "skip" && item.role === role) {
                next.push(Object.assign({}, item, { "role": "skip", "confidence": "cleared" }));
            } else {
                next.push(item);
            }
        }
        maker.winItems = next;
    }

    function assembleSpec(): var {
        const name = maker.sanitizedName || "CustomCursor";
        const formats = (maker.buildHyprcursor && maker.caps.hyprcursorUtil)
            ? ["xcursor", "hyprcursor"]
            : ["xcursor"];
        const items = [];
        if (maker.mode === "two") {
            if (maker.normalPath !== "") {
                const nRot = (maker.rotateDeg + maker.normalRotateDeg) % 360;
                items.push({
                    "role": "default",
                    "path": maker.normalPath,
                    "keepHotspot": maker.normalKeepEmbedded && !maker.hasTransformFx && maker.normalRotateDeg === 0,
                    "hotspotX": maker.normalHotspotX,
                    "hotspotY": maker.normalHotspotY,
                    "bgRemove": maker.bgRemove,
                    "bgTolerance": maker.bgTolerance,
                    "trimAlpha": maker.trimAlpha,
                    "paddingPct": maker.paddingPct,
                    "rotateDeg": nRot,
                    "slotRotateDeg": maker.normalRotateDeg,
                    "flipX": maker.flipX,
                    "shadow": maker.dropShadow,
                    "outlineWidth": maker.outlineEnabled ? 2 : 0,
                    "outlineColor": maker.outlineColor
                });
            }
            if (maker.pointerPath !== "") {
                const pRot = (maker.rotateDeg + maker.pointerRotateDeg) % 360;
                items.push({
                    "role": "pointer",
                    "path": maker.pointerPath,
                    "keepHotspot": maker.pointerKeepEmbedded && !maker.hasTransformFx && maker.pointerRotateDeg === 0,
                    "hotspotX": maker.pointerHotspotX,
                    "hotspotY": maker.pointerHotspotY,
                    "bgRemove": maker.bgRemove,
                    "bgTolerance": maker.bgTolerance,
                    "trimAlpha": maker.trimAlpha,
                    "paddingPct": maker.paddingPct,
                    "rotateDeg": pRot,
                    "slotRotateDeg": maker.pointerRotateDeg,
                    "flipX": maker.flipX,
                    "shadow": maker.dropShadow,
                    "outlineWidth": maker.outlineEnabled ? 2 : 0,
                    "outlineColor": maker.outlineColor
                });
            }
        } else if (maker.mode === "pack") {
            const keys = Object.keys(maker.packSlots);
            for (const roleId of keys) {
                const slot = maker.packSlots[roleId];
                if (!slot || !slot.path) continue;
                const isWin = slot.format === "cur" || slot.format === "ani";
                const slotRot = Number(slot.rotateDeg ?? 0) % 360;
                const totalRot = (maker.rotateDeg + slotRot) % 360;
                items.push({
                    "role": roleId,
                    "path": slot.path,
                    "keepHotspot": Boolean(slot.keepHotspot) && isWin && !maker.hasTransformFx && slotRot === 0,
                    "hotspotX": slot.hotspotX ?? 0,
                    "hotspotY": slot.hotspotY ?? 0,
                    "bgRemove": isWin ? "none" : maker.bgRemove,
                    "bgTolerance": maker.bgTolerance,
                    "trimAlpha": isWin ? false : maker.trimAlpha,
                    "paddingPct": isWin ? 0 : maker.paddingPct,
                    "rotateDeg": totalRot,
                    "slotRotateDeg": slotRot,
                    "flipX": maker.flipX,
                    "shadow": maker.dropShadow,
                    "outlineWidth": isWin ? 0 : (maker.outlineEnabled ? 2 : 0),
                    "outlineColor": maker.outlineColor
                });
            }
        } else {
            for (const item of maker.winItems) {
                if (!item.role || item.role === "skip") continue;
                items.push({
                    "role": item.role,
                    "path": item.path,
                    "keepHotspot": item.format === "cur" || item.format === "ani",
                    "hotspotX": item.hotspotX ?? 0,
                    "hotspotY": item.hotspotY ?? 0,
                    "shadow": maker.dropShadow
                });
            }
        }
        return {
            "name": name,
            "title": maker.themeName.trim() || name,
            "author": maker.packAuthor.trim(),
            "comment": maker.packComment.trim(),
            "kind": maker.mode === "two" ? "two" : "pack",
            "inherits": maker.inheritsTheme,
            "sizes": maker.targetSizes,
            "scaling": maker.scaling,
            "formats": formats,
            "bgRemove": maker.bgRemove,
            "bgTolerance": maker.bgTolerance,
            "trimAlpha": maker.trimAlpha,
            "paddingPct": maker.paddingPct,
            "shadow": maker.dropShadow,
            "outlineEnabled": maker.outlineEnabled,
            "outlineColor": maker.outlineColor,
            "rotateDeg": maker.rotateDeg,
            "flipX": maker.flipX,
            "overwrite": true,
            "twoImageExtraPointerAliases": maker.mode === "two" && maker.extraPointerAliases,
            "items": items
        };
    }

    function buildCursor() {
        if (!maker.canBuild) return;
        const spec = maker.assembleSpec();
        maker.busy = true;
        maker.setStatus(Translation.tr("Building %1…").arg(spec.name), "build", false);
        maker._pendingBuildJson = JSON.stringify(spec);
        buildProc.stdinEnabled = true;
        buildProc.command = maker._runPy(["build", "--spec", "-"]);
        buildProc.running = true;
    }

    function installReadyTheme() {
        if (!maker.readyTheme || maker.busy) return;
        const name = maker.sanitizedName || maker.readyTheme.suggestedName || "CustomCursor";
        maker.busy = true;
        maker.setStatus(Translation.tr("Installing %1…").arg(name), "download", false);
        buildProc.command = maker._runPy(["install-theme", maker.readyTheme.linuxThemeDir, "--name", name, "--overwrite"]);
        buildProc.running = true;
    }

    function requestExportPack() {
        if (!maker.canBuild) return;
        if (exportDialogLoader.active) exportDialogLoader.item.open();
        else exportDialogLoader.active = true;
    }

    function runExportPack(destPath: string) {
        if (destPath === "" || maker.busy) return;
        const spec = maker.assembleSpec();
        maker.busy = true;
        maker.setStatus(Translation.tr("Exporting shareable pack…"), "archive", false);
        maker._pendingExportJson = JSON.stringify(spec);
        exportProc.stdinEnabled = true;
        exportProc.command = maker._runPy(["export-pack", "--spec", "-", "--out", destPath]);
        exportProc.running = true;
    }

    symbol: "add_photo_alternate"
    shape: MaterialShape.Shape.Cookie7Sided
    title: Translation.tr("Make a custom cursor")
    subtitle: maker.mode === "two"
        ? Translation.tr("Pick 2 images, make a full pack, or fetch from a link")
        : maker.mode === "pack"
            ? Translation.tr("Build a complete multi-role pack you can install or share")
            : Translation.tr("Import Windows .cur, .ani, .zip/.tar.gz packs or folders")

    actions: RowLayout {
        spacing: 6

        HyprPill {
            materialIcon: "collections"
            mainText: Translation.tr("2 images")
            prominent: maker.mode === "two"
            onClicked: maker.mode = "two"
        }

        HyprPill {
            materialIcon: "grid_view"
            mainText: Translation.tr("Full pack")
            prominent: maker.mode === "pack"
            onClicked: maker.mode = "pack"
        }

        HyprPill {
            materialIcon: "folder_zip"
            mainText: Translation.tr("Windows")
            prominent: maker.mode === "win"
            onClicked: maker.mode = "win"
        }
    }

    Component.onCompleted: {
        capsProc.command = maker._runPy(["capabilities"]);
        capsProc.running = true;
    }

    onFallbackOptionsChanged: {
        if (maker.fallbackOptions.length > 0
            && !maker.fallbackOptions.some(o => o.value === maker.inheritsTheme)) {
            maker.inheritsTheme = maker.fallbackOptions[0].value;
        }
    }

    // ------------------------------------------------------------------ Online fetch bar

    Rectangle {
        visible: maker.mode === "two"
        Layout.fillWidth: true
        implicitHeight: fetchRow.implicitHeight + 16
        radius: Appearance.rounding.large
        color: Appearance.colors.colLayer2

        RowLayout {
            id: fetchRow
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                margins: 10
            }
            spacing: 8

            MaterialTextField {
                id: urlField
                Layout.fillWidth: true
                placeholderText: Translation.tr("Paste link to any cursor site, zip, tar.gz, .cur, .ani, or image")
                text: maker.fetchUrl
                onTextChanged: {
                    if (maker.fetchUrl !== text) maker.fetchUrl = text;
                }
                onAccepted: maker.fetchFromLink()
            }

            HyprPill {
                materialIcon: maker.busy ? "hourglass_top" : "cloud_download"
                mainText: Translation.tr("Fetch")
                enabled: !maker.busy && maker.fetchUrl.trim() !== ""
                onClicked: maker.fetchFromLink()
            }
        }
    }

    // Ready-made Linux cursor theme banner (when fetched/imported archive already has cursors/)
    Rectangle {
        visible: maker.readyTheme !== null
        Layout.fillWidth: true
        implicitHeight: readyRow.implicitHeight + 24
        radius: Appearance.rounding.large
        color: Appearance.colors.colSecondaryContainer

        RowLayout {
            id: readyRow
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                margins: 12
            }
            spacing: 12

            MaterialSymbol {
                text: "inventory_2"
                iconSize: 24
                color: Appearance.colors.colOnSecondaryContainer
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: maker.readyTheme ? String(maker.readyTheme.title || maker.readyTheme.suggestedName || "") : ""
                    elide: Text.ElideRight
                    font.family: Appearance.font.family.title
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnSecondaryContainer
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        if (!maker.readyTheme) return "";
                        const parts = [];
                        if (maker.readyTheme.hasXcursor && maker.readyTheme.hasHyprcursor) parts.push(Translation.tr("XCursor + Hyprcursor"));
                        else if (maker.readyTheme.hasHyprcursor) parts.push(Translation.tr("Hyprcursor"));
                        else parts.push(Translation.tr("XCursor"));
                        if (maker.readyTheme.shapeCount > 0) parts.push(Translation.tr("%1 entries").arg(maker.readyTheme.shapeCount));
                        return parts.join(" · ");
                    }
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }

            HyprPill {
                prominent: true
                enabled: !maker.busy
                materialIcon: "download"
                mainText: maker.applyAfterBuild ? Translation.tr("Install & apply") : Translation.tr("Install theme")
                onClicked: maker.installReadyTheme()
            }

            RippleButton {
                implicitWidth: 32
                implicitHeight: 32
                buttonRadius: Appearance.rounding.full
                colBackground: "transparent"
                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                onClicked: maker.readyTheme = null
                contentItem: MaterialSymbol {
                    text: "close"
                    iconSize: 18
                    color: Appearance.colors.colOnSecondaryContainer
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }

    // ------------------------------------------------------------------ 2-image mode

    GridLayout {
        visible: maker.mode === "two"
        Layout.fillWidth: true
        columns: maker.wide ? 2 : 1
        columnSpacing: 14
        rowSpacing: 14
        uniformCellWidths: true

        CursorSlotCard {
            slotLabel: Translation.tr("1. Normal pointer")
            slotHint: Translation.tr("Everyday arrow (default / left_ptr)")
            sourcePath: maker.normalPath
            previewPath: maker.normalShowingFx && maker.normalFxPreview !== "" ? maker.normalFxPreview : maker.normalRawPreview
            showingFx: maker.normalShowingFx && maker.normalFxPreview !== ""
            hotspotX: maker.normalShowingFx && maker.normalFxPreview !== "" ? maker.normalFxHotspotX : maker.normalHotspotX
            hotspotY: maker.normalShowingFx && maker.normalFxPreview !== "" ? maker.normalFxHotspotY : maker.normalHotspotY
            frameCount: maker.normalFrames
            fileFormat: maker.normalFormat
            backdrop: maker.backdrop
            hasFx: maker.hasTransformFx || maker.normalRotateDeg !== 0
            rotateDeg: maker.normalRotateDeg
            onPickRequested: maker.pickFile("normal")
            onClearRequested: maker.clearSlot("normal")
            onRotateRequested: deg => {
                maker.normalShowingFx = false;
                maker.normalRotateDeg = deg;
                maker.normalKeepEmbedded = false;
            }
            onPreviewFxRequested: {
                if (maker.normalShowingFx) maker.normalShowingFx = false;
                else maker.queueFxPreview("normal");
            }
            onExitFxRequested: maker.normalShowingFx = false
            onHotspotPicked: (hx, hy) => {
                maker.normalShowingFx = false;
                maker.normalHotspotX = hx;
                maker.normalHotspotY = hy;
                maker.normalKeepEmbedded = false;
            }
        }

        CursorSlotCard {
            slotLabel: Translation.tr("2. Hover / link pointer")
            slotHint: Translation.tr("Links & buttons (pointer / hand2)")
            sourcePath: maker.pointerPath
            previewPath: maker.pointerShowingFx && maker.pointerFxPreview !== "" ? maker.pointerFxPreview : maker.pointerRawPreview
            showingFx: maker.pointerShowingFx && maker.pointerFxPreview !== ""
            hotspotX: maker.pointerShowingFx && maker.pointerFxPreview !== "" ? maker.pointerFxHotspotX : maker.pointerHotspotX
            hotspotY: maker.pointerShowingFx && maker.pointerFxPreview !== "" ? maker.pointerFxHotspotY : maker.pointerHotspotY
            frameCount: maker.pointerFrames
            fileFormat: maker.pointerFormat
            backdrop: maker.backdrop
            hasFx: maker.hasTransformFx || maker.pointerRotateDeg !== 0
            rotateDeg: maker.pointerRotateDeg
            onPickRequested: maker.pickFile("pointer")
            onClearRequested: maker.clearSlot("pointer")
            onRotateRequested: deg => {
                maker.pointerShowingFx = false;
                maker.pointerRotateDeg = deg;
                maker.pointerKeepEmbedded = false;
            }
            onPreviewFxRequested: {
                if (maker.pointerShowingFx) maker.pointerShowingFx = false;
                else maker.queueFxPreview("pointer");
            }
            onExitFxRequested: maker.pointerShowingFx = false
            onHotspotPicked: (hx, hy) => {
                maker.pointerShowingFx = false;
                maker.pointerHotspotX = hx;
                maker.pointerHotspotY = hy;
                maker.pointerKeepEmbedded = false;
            }
        }
    }

    // ------------------------------------------------------------------ Full pack builder mode

    ColumnLayout {
        visible: maker.mode === "pack"
        Layout.fillWidth: true
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("%1 of %2 roles assigned. Empty roles inherit from the fallback theme.")
                    .arg(maker.packCount).arg(maker.essentialRoles.length + maker.extraRoles.length)
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            HyprPill {
                visible: maker.normalPath !== "" || maker.pointerPath !== ""
                materialIcon: "content_copy"
                mainText: Translation.tr("Use 2 images")
                onClicked: maker.copyTwoImagesToPack()
            }

            HyprPill {
                materialIcon: maker.showExtraRoles ? "unfold_less" : "unfold_more"
                mainText: maker.showExtraRoles ? Translation.tr("Fewer roles") : Translation.tr("More roles")
                onClicked: maker.showExtraRoles = !maker.showExtraRoles
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: maker.wide ? 2 : 1
            columnSpacing: 10
            rowSpacing: 10
            uniformCellWidths: true

            Repeater {
                model: maker.shownPackRoles

                delegate: PackRoleTile {
                    required property var modelData
                    roleInfo: modelData
                    entry: maker.packSlots[modelData.id] ?? null
                    isEditing: maker.activePackRole === modelData.id
                    onPickRequested: maker.pickFile("packRole:" + modelData.id)
                    onClearRequested: {
                        if (maker.activePackRole === modelData.id) maker.activePackRole = "";
                        maker.updatePackSlot(modelData.id, null);
                    }
                    onEditToggle: maker.activePackRole = (maker.activePackRole === modelData.id ? "" : modelData.id)
                }
            }
        }

        // Expanded hotspot editor for the selected pack role
        CursorSlotCard {
            readonly property var activeInfo: maker.essentialRoles.concat(maker.extraRoles).find(r => r.id === maker.activePackRole) ?? null
            readonly property var activeEntry: maker.activePackRole !== "" ? (maker.packSlots[maker.activePackRole] ?? null) : null
            visible: activeInfo !== null && activeEntry !== null
            slotLabel: activeInfo ? Translation.tr("Tip for %1").arg(activeInfo.label) : ""
            slotHint: activeEntry ? String(activeEntry.name ?? "") : ""
            sourcePath: activeEntry ? String(activeEntry.path ?? "") : ""
            previewPath: activeEntry ? String(activeEntry.previewPng ?? "") : ""
            hotspotX: activeEntry ? Number(activeEntry.hotspotX ?? 0) : 0
            hotspotY: activeEntry ? Number(activeEntry.hotspotY ?? 0) : 0
            frameCount: activeEntry ? Number(activeEntry.frames ?? 1) : 1
            fileFormat: activeEntry ? String(activeEntry.format ?? "") : ""
            backdrop: maker.backdrop
            hasFx: false
            rotateDeg: activeEntry ? Number(activeEntry.rotateDeg ?? 0) % 360 : 0
            onRotateRequested: deg => {
                if (!activeEntry) return;
                maker.updatePackSlot(maker.activePackRole, Object.assign({}, activeEntry, {
                    "rotateDeg": deg,
                    "keepHotspot": false
                }));
            }
            onPickRequested: maker.pickFile("packRole:" + maker.activePackRole)
            onClearRequested: {
                const rid = maker.activePackRole;
                maker.activePackRole = "";
                maker.updatePackSlot(rid, null);
            }
            onHotspotPicked: (hx, hy) => {
                if (!activeEntry) return;
                maker.updatePackSlot(maker.activePackRole, Object.assign({}, activeEntry, {
                    "hotspotX": hx,
                    "hotspotY": hy,
                    "keepHotspot": false
                }));
            }
        }
    }

    // ------------------------------------------------------------------ Windows / archive import mode

    ColumnLayout {
        visible: maker.mode === "win"
        Layout.fillWidth: true
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            HyprPill {
                materialIcon: "upload_file"
                mainText: Translation.tr("Pick .cur / .ani / .zip")
                onClicked: maker.pickFile("winFiles")
            }

            HyprPill {
                materialIcon: "folder_open"
                mainText: Translation.tr("Pick folder")
                onClicked: maker.pickFile("winDir")
            }

            StyledText {
                Layout.fillWidth: true
                visible: maker.winSourceLabel !== ""
                text: maker.winInfFound
                    ? Translation.tr("%1 · %2 files · Install.inf matched").arg(maker.winSourceLabel).arg(maker.winItems.length)
                    : Translation.tr("%1 · %2 files").arg(maker.winSourceLabel).arg(maker.winItems.length)
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }

        Rectangle {
            visible: maker.winItems.length > 0
            Layout.fillWidth: true
            implicitHeight: winListCol.implicitHeight + 16
            radius: Appearance.rounding.large
            color: Appearance.colors.colLayer2

            ColumnLayout {
                id: winListCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: 8
                }
                spacing: 6

                Repeater {
                    model: maker.winItems

                    delegate: WinItemRow {
                        required property var modelData
                        item: modelData
                        expanded: maker.editingItemId === modelData.id
                        onToggleExpand: maker.editingItemId = (maker.editingItemId === modelData.id ? "" : modelData.id)
                        onRoleSelected: role => {
                            maker.setWinItemRole(modelData.id, role);
                            maker.editingItemId = "";
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ Shared metadata & build bar

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: metaCol.implicitHeight + 24
        radius: Appearance.rounding.large
        color: Appearance.colors.colLayer2

        ColumnLayout {
            id: metaCol
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: 12
            }
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                MaterialTextField {
                    id: nameField
                    Layout.fillWidth: true
                    placeholderText: Translation.tr("Theme name (e.g. ZoroSword)")
                    text: maker.themeName
                    onTextChanged: {
                        if (maker.themeName !== text) maker.themeName = text;
                    }
                }

                RowLayout {
                    spacing: 4
                    visible: maker.mode === "two" || (maker.mode === "pack" && maker.activePackRole !== "")

                    Repeater {
                        model: [
                            { "id": "checker", "icon": "grid_on" },
                            { "id": "dark", "icon": "dark_mode" },
                            { "id": "light", "icon": "light_mode" }
                        ]

                        delegate: RippleButton {
                            id: backdropBtn
                            required property var modelData
                            readonly property bool chosen: maker.backdrop === modelData.id
                            implicitWidth: 34
                            implicitHeight: 34
                            buttonRadius: Appearance.rounding.full
                            colBackground: backdropBtn.chosen ? Appearance.colors.colSecondaryContainer : "transparent"
                            colBackgroundHover: Appearance.colors.colLayer3Hover
                            onClicked: maker.backdrop = backdropBtn.modelData.id
                            contentItem: MaterialSymbol {
                                text: backdropBtn.modelData.icon
                                iconSize: 18
                                color: backdropBtn.chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                    }
                }
            }

            // Optional author & description for shareable cursor packs
            GridLayout {
                visible: maker.mode === "pack" || maker.adjustmentsOpen
                Layout.fillWidth: true
                columns: maker.wide ? 2 : 1
                columnSpacing: 12
                rowSpacing: 10
                uniformCellWidths: true

                MaterialTextField {
                    Layout.fillWidth: true
                    placeholderText: Translation.tr("Author (optional, saved in shared zip)")
                    text: maker.packAuthor
                    onTextChanged: {
                        if (maker.packAuthor !== text) maker.packAuthor = text;
                    }
                }

                MaterialTextField {
                    Layout.fillWidth: true
                    placeholderText: Translation.tr("Description (optional)")
                    text: maker.packComment
                    onTextChanged: {
                        if (maker.packComment !== text) maker.packComment = text;
                    }
                }
            }

            StyledText {
                visible: maker.sanitizedName !== ""
                text: Translation.tr("Installs to ~/.local/share/icons/%1").arg(maker.sanitizedName)
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            AppChoiceRow {
                symbol: "palette"
                title: Translation.tr("Inherit remaining cursors from")
                currentValue: maker.inheritsTheme
                options: maker.fallbackOptions
                onSelected: value => maker.inheritsTheme = String(value)
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ToggleChip {
                    visible: maker.mode === "two"
                    label: Translation.tr("Use hover image for grab & link")
                    chipSelected: maker.extraPointerAliases
                    onChipToggled: maker.extraPointerAliases = !maker.extraPointerAliases
                }

                ToggleChip {
                    label: Translation.tr("Apply right after creating")
                    chipSelected: maker.applyAfterBuild
                    onChipToggled: maker.applyAfterBuild = !maker.applyAfterBuild
                }

                ToggleChip {
                    visible: maker.mode === "win"
                    label: Translation.tr("Emulate Windows shadow")
                    chipSelected: maker.dropShadow
                    onChipToggled: maker.dropShadow = !maker.dropShadow
                }

                Item { Layout.fillWidth: true }

                HyprPill {
                    materialIcon: maker.adjustmentsOpen ? "expand_less" : "tune"
                    mainText: Translation.tr("Adjustments")
                    onClicked: maker.adjustmentsOpen = !maker.adjustmentsOpen
                }
            }

            // Expandable image & output adjustments
            ColumnLayout {
                visible: maker.adjustmentsOpen
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: Appearance.colors.colOutlineVariant
                    opacity: 0.4
                }

                AppChoiceRow {
                    visible: maker.mode !== "win"
                    symbol: "auto_fix_high"
                    title: Translation.tr("Background removal")
                    currentValue: maker.bgRemove
                    options: [
                        { "label": Translation.tr("Off"), "value": "none" },
                        { "label": Translation.tr("Edge flood"), "value": "edge-flood" },
                        { "label": Translation.tr("Color key"), "value": "color-key" }
                    ]
                    onSelected: value => maker.bgRemove = String(value)
                }

                GridLayout {
                    visible: maker.mode !== "win"
                    Layout.fillWidth: true
                    columns: maker.wide ? 2 : 1
                    columnSpacing: 20
                    rowSpacing: 8
                    uniformCellWidths: true

                    HyprSlider {
                        bare: true
                        enabled: maker.bgRemove !== "none"
                        text: Translation.tr("Color tolerance")
                        valueText: `${Math.round(value)}`
                        defaultValue: maker.bgTolerance
                        integer: true
                        from: 4
                        to: 100
                        stepSize: 2
                        onCommitted: value => maker.bgTolerance = value
                    }

                    HyprSlider {
                        bare: true
                        text: Translation.tr("Canvas padding")
                        valueText: `${Math.round(value)}%`
                        defaultValue: maker.paddingPct
                        integer: true
                        from: 0
                        to: 25
                        stepSize: 1
                        onCommitted: value => maker.paddingPct = value
                    }
                }

                AppChoiceRow {
                    visible: maker.mode !== "win"
                    symbol: "rotate_right"
                    title: Translation.tr("Rotate")
                    currentValue: maker.rotateDeg
                    options: [
                        { "label": "0°", "value": 0 },
                        { "label": "90°", "value": 90 },
                        { "label": "180°", "value": 180 },
                        { "label": "270°", "value": 270 }
                    ]
                    onSelected: value => maker.rotateDeg = Number(value)
                }

                Flow {
                    visible: maker.mode !== "win"
                    Layout.fillWidth: true
                    spacing: 8

                    ToggleChip {
                        label: Translation.tr("Trim transparent margins")
                        chipSelected: maker.trimAlpha
                        onChipToggled: maker.trimAlpha = !maker.trimAlpha
                    }

                    ToggleChip {
                        label: Translation.tr("Flip horizontally")
                        chipSelected: maker.flipX
                        onChipToggled: maker.flipX = !maker.flipX
                    }

                    ToggleChip {
                        label: Translation.tr("Drop shadow")
                        chipSelected: maker.dropShadow
                        onChipToggled: maker.dropShadow = !maker.dropShadow
                    }

                    ToggleChip {
                        label: Translation.tr("Outline halo")
                        chipSelected: maker.outlineEnabled
                        onChipToggled: maker.outlineEnabled = !maker.outlineEnabled
                    }

                    HyprPill {
                        visible: maker.outlineEnabled
                        materialIcon: "contrast"
                        mainText: maker.outlineColor === "#FFFFFF" ? Translation.tr("White outline") : Translation.tr("Dark outline")
                        onClicked: maker.outlineColor = (maker.outlineColor === "#FFFFFF" ? "#141413" : "#FFFFFF")
                    }
                }

                AppChoiceRow {
                    symbol: "aspect_ratio"
                    title: Translation.tr("Output sizes")
                    currentValue: maker.sizePreset
                    options: [
                        { "label": Translation.tr("Standard (16–128 px)"), "value": "standard" },
                        { "label": Translation.tr("HiDPI (16–256 px)"), "value": "hidpi" }
                    ]
                    onSelected: value => maker.sizePreset = String(value)
                }

                AppChoiceRow {
                    symbol: "blur_linear"
                    title: Translation.tr("Scaling")
                    currentValue: maker.scaling
                    options: [
                        { "label": Translation.tr("Smooth"), "value": "bilinear" },
                        { "label": Translation.tr("Pixel art"), "value": "nearest" }
                    ]
                    onSelected: value => maker.scaling = String(value)
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ToggleChip {
                        enabled: maker.caps.hyprcursorUtil === true
                        label: maker.caps.hyprcursorUtil === true
                            ? Translation.tr("Also compile Hyprcursor (.hlc)")
                            : Translation.tr("Hyprcursor unavailable (install hyprcursor-util)")
                        chipSelected: maker.buildHyprcursor && maker.caps.hyprcursorUtil === true
                        onChipToggled: maker.buildHyprcursor = !maker.buildHyprcursor
                    }

                    Item { Layout.fillWidth: true }

                    HyprPill {
                        visible: maker.mode === "two" && (maker.normalPath !== "" || maker.pointerPath !== "")
                        materialIcon: "visibility"
                        mainText: Translation.tr("Preview FX")
                        onClicked: maker.refreshAllPreviews()
                    }
                }
            }
        }
    }

    // Primary build + shareable pack Import / Export row
    Flow {
        Layout.fillWidth: true
        spacing: 8

        HyprPill {
            prominent: true
            enabled: maker.canBuild
            materialIcon: maker.busy ? "hourglass_top" : "check"
            mainText: maker.busy
                ? Translation.tr("Working…")
                : maker.mode === "two"
                    ? (maker.applyAfterBuild ? Translation.tr("Create & apply cursor") : Translation.tr("Create cursor"))
                    : (maker.applyAfterBuild ? Translation.tr("Build & apply pack") : Translation.tr("Build pack"))
            onClicked: maker.buildCursor()
        }

        HyprPill {
            enabled: maker.canBuild
            materialIcon: "archive"
            mainText: Translation.tr("Export pack (.zip)")
            onClicked: maker.requestExportPack()
        }

        HyprPill {
            enabled: !maker.busy
            materialIcon: "unarchive"
            mainText: Translation.tr("Import pack")
            onClicked: maker.pickFile("importPack")
        }
    }

    StyledText {
        Layout.fillWidth: true
        visible: maker.statusText !== ""
        text: maker.statusText
        wrapMode: Text.WordWrap
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: maker.statusError ? Appearance.m3colors.m3error : Appearance.colors.colSubtext
    }

    HyprOptionNote {
        bare: true
        visible: maker.caps.pillow === false
        notes: [
            { "icon": "warning", "always": true, "text": Translation.tr("Pillow is missing in Python, so image conversion cannot run yet. Install python-pillow or run the shell setup venv.") }
        ]
    }

    // ------------------------------------------------------------------ Processes & dialogs

    Process {
        id: capsProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    maker.caps = JSON.parse(String(text));
                    if (!maker.caps.hyprcursorUtil) maker.buildHyprcursor = false;
                } catch (_err) {}
            }
        }
    }

    Process {
        id: pickProc
        stdout: StdioCollector {
            id: pickStdout
        }
        onExited: code => {
            if (code === 0) {
                maker.handlePickedPaths(String(pickStdout.text).split("\n"));
            } else if (code === 2) {
                if (fallbackDialogLoader.active) fallbackDialogLoader.item.open();
                else fallbackDialogLoader.active = true;
            }
        }
    }

    Loader {
        id: fallbackDialogLoader
        active: false
        sourceComponent: FileDialog {
            currentFolder: Directories.home
            fileMode: (maker._pickTarget === "winFiles" || maker._pickTarget === "importPack")
                ? FileDialog.OpenFiles : FileDialog.OpenFile
            nameFilters: (maker._pickTarget === "normal" || maker._pickTarget === "pointer" || maker._pickTarget.startsWith("packRole:"))
                ? [Translation.tr("Images & cursors (*.png *.jpg *.jpeg *.webp *.svg *.gif *.bmp *.cur *.ani)"), Translation.tr("All files (*)")]
                : [Translation.tr("Cursor packs & files (*.zip *.tar.gz *.tgz *.tar.xz *.tar *.cur *.ani *.inf *.json)"), Translation.tr("All files (*)")]
            onAccepted: {
                const picked = (maker._pickTarget === "winFiles" || maker._pickTarget === "importPack")
                    ? Array.from(selectedFiles).map(u => decodeURIComponent(String(u).replace(/^file:\/\//, "")))
                    : [decodeURIComponent(String(selectedFile).replace(/^file:\/\//, ""))];
                maker.handlePickedPaths(picked);
            }
        }
        onLoaded: item.open()
    }

    Loader {
        id: exportDialogLoader
        active: false
        sourceComponent: FileDialog {
            fileMode: FileDialog.SaveFile
            defaultSuffix: "zip"
            currentFolder: Directories.home
            selectedFile: `file://${maker.homeDir}/${maker.sanitizedName || "CustomCursor"}.zip`
            nameFilters: [Translation.tr("Cursor pack zip (*.zip)"), Translation.tr("All files (*)")]
            onAccepted: maker.runExportPack(decodeURIComponent(String(selectedFile).replace(/^file:\/\//, "")))
        }
        onLoaded: item.open()
    }

    Process {
        id: slotInspectProc
        property string slot: ""
        stdout: StdioCollector {
            id: slotInspectOut
        }
        onExited: code => {
            let data = null;
            try { data = JSON.parse(String(slotInspectOut.text)); } catch (_err) {}
            if (code !== 0 || !data || !data.ok || !data.items || data.items.length === 0) {
                maker.setStatus(data?.error ?? Translation.tr("Could not read that file."), "error", true);
                return;
            }
            const info = data.items[0];
            const isWin = info.format === "cur" || info.format === "ani";
            if (slotInspectProc.slot === "normal") {
                maker.normalPath = info.path;
                maker.normalRawPreview = info.previewPng;
                maker.normalFxPreview = "";
                maker.normalShowingFx = false;
                maker.normalHotspotX = isWin ? info.hotspotX : 0.0;
                maker.normalHotspotY = isWin ? info.hotspotY : 0.0;
                maker.normalFrames = info.frames;
                maker.normalFormat = info.format;
                maker.normalKeepEmbedded = isWin;
            } else if (slotInspectProc.slot === "pointer") {
                maker.pointerPath = info.path;
                maker.pointerRawPreview = info.previewPng;
                maker.pointerFxPreview = "";
                maker.pointerShowingFx = false;
                maker.pointerHotspotX = isWin ? info.hotspotX : 0.25;
                maker.pointerHotspotY = isWin ? info.hotspotY : 0.05;
                maker.pointerFrames = info.frames;
                maker.pointerFormat = info.format;
                maker.pointerKeepEmbedded = isWin;
            } else if (slotInspectProc.slot.startsWith("packRole:")) {
                const roleId = slotInspectProc.slot.slice("packRole:".length);
                const roleMeta = maker.essentialRoles.concat(maker.extraRoles).find(r => r.id === roleId);
                maker.updatePackSlot(roleId, {
                    "name": info.name,
                    "path": info.path,
                    "previewPng": info.previewPng,
                    "format": info.format,
                    "frames": info.frames,
                    "width": info.width,
                    "height": info.height,
                    "hotspotX": isWin ? info.hotspotX : (roleMeta?.hx ?? 0.0),
                    "hotspotY": isWin ? info.hotspotY : (roleMeta?.hy ?? 0.0),
                    "keepHotspot": isWin
                });
                maker.activePackRole = roleId;
            }
            maker.setStatus(Translation.tr("Loaded %1 (%2×%3). Click inside the preview to set the click tip.")
                .arg(info.name).arg(info.width).arg(info.height), "check_circle", false);
        }
    }

    Process {
        id: packInspectProc
        property bool autoRoute: true
        stdout: StdioCollector {
            id: packInspectOut
        }
        onExited: code => {
            maker.busy = false;
            let data = null;
            try { data = JSON.parse(String(packInspectOut.text)); } catch (_err) {}
            if (code !== 0 || !data || !data.ok) {
                maker.setStatus(data?.error ?? Translation.tr("Could not inspect cursor pack."), "error", true);
                return;
            }
            maker.applyInspectedResult(data, packInspectProc.autoRoute, false);
        }
    }

    Process {
        id: fetchProc
        stdout: StdioCollector {
            id: fetchOut
        }
        onExited: code => {
            maker.busy = false;
            let data = null;
            try { data = JSON.parse(String(fetchOut.text)); } catch (_err) {}
            if (code !== 0 || !data || !data.ok) {
                maker.setStatus(data?.error ?? Translation.tr("Could not fetch that link."), "error", true);
                return;
            }
            maker.applyInspectedResult(data, true, true);
        }
    }

    Process {
        id: previewProc
        stdout: StdioCollector {
            id: previewOut
        }
        onExited: code => {
            const slot = maker._previewSlotActive;
            maker._previewSlotActive = "";
            if (code === 0) {
                try {
                    const res = JSON.parse(String(previewOut.text));
                    if (res.ok) {
                        if (slot === "normal") {
                            maker.normalFxPreview = res.previewPng;
                            maker.normalFxHotspotX = res.hotspotX;
                            maker.normalFxHotspotY = res.hotspotY;
                            maker.normalShowingFx = true;
                        } else if (slot === "pointer") {
                            maker.pointerFxPreview = res.previewPng;
                            maker.pointerFxHotspotX = res.hotspotX;
                            maker.pointerFxHotspotY = res.hotspotY;
                            maker.pointerShowingFx = true;
                        }
                    }
                } catch (_err) {}
            }
            maker._drainPreviewQueue();
        }
    }

    Process {
        id: buildProc
        onRunningChanged: {
            if (running && maker._pendingBuildJson !== "") {
                write(maker._pendingBuildJson + "\n");
                maker._pendingBuildJson = "";
                stdinEnabled = false;
            }
        }
        stdout: StdioCollector {
            id: buildOut
        }
        onExited: code => {
            maker.busy = false;
            let data = null;
            try { data = JSON.parse(String(buildOut.text)); } catch (_err) {}
            if (code !== 0 || !data || !data.ok) {
                maker.setStatus(data?.error ?? Translation.tr("Build failed."), "error", true);
                return;
            }
            const fmtLabel = data.hyprcursor ? Translation.tr("XCursor + Hyprcursor") : Translation.tr("XCursor");
            maker.setStatus(
                maker.applyAfterBuild
                    ? Translation.tr("Installed and applied %1 (%2 shapes, %3 aliases, %4).")
                        .arg(data.theme).arg(data.shapesBuilt).arg(data.aliasesCreated).arg(fmtLabel)
                    : Translation.tr("Installed %1 (%2 shapes, %3 aliases, %4). Pick it in Change theme.")
                        .arg(data.theme).arg(data.shapesBuilt).arg(data.aliasesCreated).arg(fmtLabel),
                "check_circle",
                false
            );
            HyprlandEnv.refreshAfterCursorInstall(String(data.theme), maker.applyAfterBuild);
        }
    }

    Process {
        id: exportProc
        onRunningChanged: {
            if (running && maker._pendingExportJson !== "") {
                write(maker._pendingExportJson + "\n");
                maker._pendingExportJson = "";
                stdinEnabled = false;
            }
        }
        stdout: StdioCollector {
            id: exportOut
        }
        onExited: code => {
            maker.busy = false;
            let data = null;
            try { data = JSON.parse(String(exportOut.text)); } catch (_err) {}
            if (code !== 0 || !data || !data.ok) {
                maker.setStatus(data?.error ?? Translation.tr("Export failed."), "error", true);
                return;
            }
            const kb = Math.max(1, Math.round((data.sizeBytes ?? 0) / 1024));
            maker.setStatus(
                Translation.tr("Exported shareable pack to %1 (%2 cursors, %3 KB). Upload or share it like a preset.")
                    .arg(data.path).arg(data.itemCount).arg(kb),
                "check_circle",
                false
            );
        }
    }

    // ------------------------------------------------------------------ Sub-components

    component ToggleChip: RippleButton {
        id: chip
        property string label: ""
        property bool chipSelected: false
        signal chipToggled

        implicitHeight: 34
        horizontalPadding: 12
        buttonRadius: Appearance.rounding.full
        colBackground: chip.chipSelected ? Appearance.colors.colSecondaryContainer : "transparent"
        colBackgroundHover: chip.chipSelected ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer3Hover
        onClicked: chip.chipToggled()

        contentItem: RowLayout {
            spacing: 6
            MaterialSymbol {
                text: chip.chipSelected ? "check_circle" : "radio_button_unchecked"
                iconSize: 16
                color: chip.chipSelected ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
            }
            StyledText {
                text: chip.label
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: chip.chipSelected ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
            }
        }
    }

    component PackRoleTile: Rectangle {
        id: tile
        property var roleInfo: ({})
        property var entry: null
        property bool isEditing: false
        signal pickRequested
        signal clearRequested
        signal editToggle

        Layout.fillWidth: true
        implicitHeight: 56
        radius: Appearance.rounding.large
        color: tile.isEditing ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2

        RowLayout {
            anchors {
                fill: parent
                leftMargin: 10
                rightMargin: 8
            }
            spacing: 10

            Rectangle {
                implicitWidth: 36
                implicitHeight: 36
                radius: Appearance.rounding.small
                color: Appearance.colors.colLayer3

                Image {
                    anchors.centerIn: parent
                    visible: tile.entry !== null
                    width: 28
                    height: 28
                    source: tile.entry?.previewPng ? `file://${tile.entry.previewPng}` : ""
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: tile.entry === null
                    text: "add"
                    iconSize: 18
                    color: Appearance.colors.colSubtext
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                StyledText {
                    Layout.fillWidth: true
                    text: String(tile.roleInfo.label ?? "")
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: tile.isEditing ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                }

                StyledText {
                    Layout.fillWidth: true
                    text: tile.entry
                        ? `${tile.entry.name ?? ""}${tile.entry.frames > 1 ? " · " + tile.entry.frames + "f" : ""}`
                        : String(tile.roleInfo.hint ?? "")
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: tile.isEditing ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
                }
            }

            RippleButton {
                visible: tile.entry !== null
                implicitWidth: 28
                implicitHeight: 28
                buttonRadius: Appearance.rounding.full
                colBackground: "transparent"
                colBackgroundHover: Appearance.colors.colLayer3Hover
                onClicked: tile.editToggle()
                contentItem: MaterialSymbol {
                    text: "my_location"
                    iconSize: 16
                    color: tile.isEditing ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colPrimary
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }

            RippleButton {
                implicitWidth: 28
                implicitHeight: 28
                buttonRadius: Appearance.rounding.full
                colBackground: "transparent"
                colBackgroundHover: Appearance.colors.colLayer3Hover
                onClicked: tile.pickRequested()
                contentItem: MaterialSymbol {
                    text: tile.entry ? "edit" : "add_photo_alternate"
                    iconSize: 16
                    color: tile.isEditing ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }

            RippleButton {
                visible: tile.entry !== null
                implicitWidth: 28
                implicitHeight: 28
                buttonRadius: Appearance.rounding.full
                colBackground: "transparent"
                colBackgroundHover: Appearance.colors.colLayer3Hover
                onClicked: tile.clearRequested()
                contentItem: MaterialSymbol {
                    text: "close"
                    iconSize: 16
                    color: tile.isEditing ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }

    component CursorSlotCard: Rectangle {
        id: card
        property string slotLabel: ""
        property string slotHint: ""
        property string sourcePath: ""
        property string previewPath: ""
        property bool showingFx: false
        property real hotspotX: 0.0
        property real hotspotY: 0.0
        property int frameCount: 1
        property string fileFormat: ""
        property string backdrop: "checker"
        property bool hasFx: false
        property int rotateDeg: 0

        signal pickRequested
        signal clearRequested
        signal previewFxRequested
        signal exitFxRequested
        signal hotspotPicked(real hx, real hy)
        signal rotateRequested(int deg)

        readonly property bool loaded: card.sourcePath !== ""
        readonly property string shownImage: card.previewPath !== "" ? card.previewPath : card.sourcePath

        Layout.fillWidth: true
        implicitHeight: cardCol.implicitHeight + 24
        radius: Appearance.rounding.large
        color: Appearance.colors.colLayer2

        ColumnLayout {
            id: cardCol
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: 12
            }
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    StyledText {
                        Layout.fillWidth: true
                        text: card.slotLabel
                        elide: Text.ElideRight
                        font.family: Appearance.font.family.title
                        font.pixelSize: Appearance.font.pixelSize.normal
                        color: Appearance.colors.colOnLayer1
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: card.slotHint
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                }

                RippleButton {
                    visible: card.loaded
                    implicitWidth: 32
                    implicitHeight: 32
                    buttonRadius: Appearance.rounding.full
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colLayer3Hover
                    onClicked: card.pickRequested()
                    contentItem: MaterialSymbol {
                        text: "edit"
                        iconSize: 18
                        color: Appearance.colors.colOnLayer1
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                RippleButton {
                    visible: card.loaded
                    implicitWidth: 32
                    implicitHeight: 32
                    buttonRadius: Appearance.rounding.full
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colLayer3Hover
                    onClicked: card.clearRequested()
                    contentItem: MaterialSymbol {
                        text: "close"
                        iconSize: 18
                        color: Appearance.colors.colSubtext
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }

            Rectangle {
                id: stage
                Layout.fillWidth: true
                implicitHeight: 168
                radius: Appearance.rounding.normal
                clip: true
                color: card.backdrop === "light" ? "#ECE9E2" : "#151517"
                border.width: 1
                border.color: Appearance.colors.colOutlineVariant

                Canvas {
                    anchors.fill: parent
                    visible: card.backdrop === "checker" && card.loaded
                    onPaint: {
                        const ctx = getContext("2d");
                        const cell = 12;
                        ctx.fillStyle = "#242428";
                        ctx.fillRect(0, 0, width, height);
                        ctx.fillStyle = "#313136";
                        for (let y = 0; y < height; y += cell) {
                            for (let x = 0; x < width; x += cell) {
                                if (((x / cell) + (y / cell)) % 2 === 0)
                                    ctx.fillRect(x, y, cell, cell);
                            }
                        }
                    }
                }

                RippleButton {
                    anchors.fill: parent
                    visible: !card.loaded
                    buttonRadius: Appearance.rounding.normal
                    colBackground: Appearance.colors.colLayer3
                    colBackgroundHover: Appearance.colors.colLayer3Hover
                    onClicked: card.pickRequested()
                    contentItem: ColumnLayout {
                        spacing: 6
                        Item { Layout.fillHeight: true }
                        MaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            text: "add_photo_alternate"
                            iconSize: 28
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: Translation.tr("Choose image")
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colOnLayer1
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: Translation.tr("PNG, JPG, WebP, SVG, GIF, .cur, .ani")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                        Item { Layout.fillHeight: true }
                    }
                }

                Item {
                    id: imgBox
                    visible: card.loaded
                    width: Math.min(stage.width - 24, stage.height - 24)
                    height: width
                    anchors.centerIn: parent
                    rotation: card.showingFx ? 0 : card.rotateDeg

                    Image {
                        id: previewImg
                        anchors.fill: parent
                        source: card.shownImage !== "" ? `file://${card.shownImage}` : ""
                        fillMode: Image.PreserveAspectFit
                        cache: false
                        smooth: true
                        mipmap: true
                    }

                    Item {
                        id: paintedBounds
                        width: previewImg.paintedWidth > 0 ? previewImg.paintedWidth : imgBox.width
                        height: previewImg.paintedHeight > 0 ? previewImg.paintedHeight : imgBox.height
                        anchors.centerIn: parent

                        Item {
                            x: Math.round(card.hotspotX * paintedBounds.width)
                            y: Math.round(card.hotspotY * paintedBounds.height)

                            Rectangle { x: -9; y: -1; width: 18; height: 2; color: Appearance.colors.colPrimary }
                            Rectangle { x: -1; y: -9; width: 2; height: 18; color: Appearance.colors.colPrimary }
                            Rectangle {
                                x: -4; y: -4; width: 8; height: 8; radius: 4
                                color: "transparent"
                                border.width: 2
                                border.color: Appearance.colors.colPrimary
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: card.showingFx ? Qt.PointingHandCursor : Qt.CrossCursor
                            function emitPos(mx: real, my: real) {
                                const nx = Math.max(0, Math.min(1, mx / Math.max(1, width)));
                                const ny = Math.max(0, Math.min(1, my / Math.max(1, height)));
                                card.hotspotPicked(Math.round(nx * 1000) / 1000, Math.round(ny * 1000) / 1000);
                            }
                            onPressed: mouse => {
                                if (card.showingFx) {
                                    card.exitFxRequested();
                                    return;
                                }
                                emitPos(mouse.x, mouse.y);
                            }
                            onPositionChanged: mouse => {
                                if (pressed && !card.showingFx) emitPos(mouse.x, mouse.y);
                            }
                        }
                    }
                }
            }

            RowLayout {
                visible: card.loaded
                Layout.fillWidth: true
                spacing: 6

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        const px = Math.round(card.hotspotX * 31);
                        const py = Math.round(card.hotspotY * 31);
                        const anim = card.frameCount > 1 ? ` · ${card.frameCount}f` : "";
                        const tag = card.showingFx ? Translation.tr(" (FX)") : "";
                        return Translation.tr("Tip (%1, %2)%3%4").arg(px).arg(py).arg(anim).arg(tag);
                    }
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }

                RippleButton {
                    implicitHeight: 26
                    horizontalPadding: 8
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colLayer3
                    colBackgroundHover: Appearance.colors.colLayer3Hover
                    onClicked: card.hotspotPicked(0.0, 0.0)
                    contentItem: StyledText {
                        text: Translation.tr("Top-left")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnLayer1
                    }
                }

                RippleButton {
                    implicitHeight: 26
                    horizontalPadding: 8
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colLayer3
                    colBackgroundHover: Appearance.colors.colLayer3Hover
                    onClicked: card.hotspotPicked(0.5, 0.5)
                    contentItem: StyledText {
                        text: Translation.tr("Center")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnLayer1
                    }
                }

                RippleButton {
                    visible: card.hasFx || card.showingFx
                    implicitHeight: 26
                    horizontalPadding: 8
                    buttonRadius: Appearance.rounding.full
                    colBackground: card.showingFx ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
                    colBackgroundHover: card.showingFx ? Appearance.colors.colPrimaryHover : Appearance.colors.colSecondaryContainerHover
                    onClicked: card.previewFxRequested()
                    contentItem: StyledText {
                        text: card.showingFx ? Translation.tr("Raw") : Translation.tr("FX")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: card.showingFx ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                    }
                }
            }

            RowLayout {
                visible: card.loaded
                Layout.fillWidth: true
                spacing: 6

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Rotate")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }

                RippleButton {
                    implicitWidth: 28
                    implicitHeight: 26
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colLayer3
                    colBackgroundHover: Appearance.colors.colLayer3Hover
                    onClicked: card.rotateRequested((card.rotateDeg + 270) % 360)
                    contentItem: MaterialSymbol {
                        text: "rotate_left"
                        iconSize: 16
                        color: Appearance.colors.colOnLayer1
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                RippleButton {
                    implicitHeight: 26
                    horizontalPadding: 8
                    buttonRadius: Appearance.rounding.full
                    colBackground: card.rotateDeg !== 0 ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer3
                    colBackgroundHover: card.rotateDeg !== 0 ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer3Hover
                    onClicked: card.rotateRequested(0)
                    contentItem: StyledText {
                        text: `${card.rotateDeg}°`
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: card.rotateDeg !== 0 ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                    }
                }

                RippleButton {
                    implicitWidth: 28
                    implicitHeight: 26
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colLayer3
                    colBackgroundHover: Appearance.colors.colLayer3Hover
                    onClicked: card.rotateRequested((card.rotateDeg + 90) % 360)
                    contentItem: MaterialSymbol {
                        text: "rotate_right"
                        iconSize: 16
                        color: Appearance.colors.colOnLayer1
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
        }
    }

    component WinItemRow: ColumnLayout {
        id: rowRoot
        required property var item
        property bool expanded: false
        signal toggleExpand
        signal roleSelected(string role)

        Layout.fillWidth: true
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Rectangle {
                implicitWidth: 36
                implicitHeight: 36
                radius: Appearance.rounding.small
                color: Appearance.colors.colLayer3

                Image {
                    anchors.centerIn: parent
                    width: 28
                    height: 28
                    source: rowRoot.item.previewPng ? `file://${rowRoot.item.previewPng}` : ""
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                StyledText {
                    Layout.fillWidth: true
                    text: String(rowRoot.item.name ?? "")
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnLayer1
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        const frames = rowRoot.item.frames > 1 ? ` · ${rowRoot.item.frames}f` : "";
                        return `${rowRoot.item.format ?? ""} · ${rowRoot.item.width ?? 0}×${rowRoot.item.height ?? 0}${frames}`;
                    }
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }

            HyprPill {
                materialIcon: rowRoot.item.role === "skip" ? "block" : "arrow_selector_tool"
                mainText: maker.roleLabel(String(rowRoot.item.role ?? "skip"))
                prominent: rowRoot.item.role !== "skip" && rowRoot.expanded
                onClicked: rowRoot.toggleExpand()
            }
        }

        Flow {
            visible: rowRoot.expanded
            Layout.fillWidth: true
            Layout.leftMargin: 46
            spacing: 4

            Repeater {
                model: maker.roleChoices

                delegate: RippleButton {
                    id: roleChip
                    required property var modelData
                    readonly property bool chosen: rowRoot.item.role === modelData.value
                    implicitHeight: 28
                    horizontalPadding: 10
                    buttonRadius: Appearance.rounding.full
                    colBackground: roleChip.chosen ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer3
                    colBackgroundHover: Appearance.colors.colLayer3Hover
                    onClicked: rowRoot.roleSelected(roleChip.modelData.value)
                    contentItem: StyledText {
                        text: roleChip.modelData.label
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: roleChip.chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                    }
                }
            }
        }
    }
}
