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
 * Defaults to a two-image flow (normal pointer + hover/link pointer) so anyone can drop in
 * two images, click where each tip lands, and install a complete XCursor + Hyprcursor theme
 * without leaving this page. A second mode imports Windows .cur/.ani/.zip packs or folders.
 */
HyprPane {
    id: maker

    property bool wide: true

    // "two" (normal + hover/link images) | "win" (Windows .cur/.ani/.zip/folder)
    property string mode: "two"
    property bool adjustmentsOpen: false
    property string backdrop: "checker" // "checker" | "dark" | "light"

    readonly property string scriptPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/hyprland/cursor_studio.py`)
    readonly property string portalScript: FileUtils.trimFileProtocol(`${Directories.scriptPath}/portal_pick.py`)
    readonly property string homeDir: FileUtils.trimFileProtocol(String(Directories.home ?? ""))
    readonly property string pythonBin: {
        const venv = String(Quickshell.env("ILLOGICAL_IMPULSE_VIRTUAL_ENV") ?? "").trim();
        if (venv !== "")
            return venv.replace(/^~\//, maker.homeDir + "/") + "/bin/python";
        return "python3";
    }

    // Tool capabilities reported by cursor_studio.py capabilities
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

    // Windows pack state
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
        ? [16, 24, 32, 48, 64, 96, 128]
        : [16, 24, 32, 48, 64]

    readonly property bool hasTransformFx: maker.bgRemove !== "none"
        || maker.trimAlpha || maker.paddingPct > 0
        || maker.dropShadow || maker.outlineEnabled
        || maker.rotateDeg !== 0 || maker.flipX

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
        return maker.mappedWinCount > 0;
    }

    readonly property var roleChoices: [
        { "label": Translation.tr("Skip"), "value": "skip" },
        { "label": Translation.tr("Normal"), "value": "default" },
        { "label": Translation.tr("Hover / Link"), "value": "pointer" },
        { "label": Translation.tr("Help"), "value": "help" },
        { "label": Translation.tr("Progress"), "value": "progress" },
        { "label": Translation.tr("Busy / Wait"), "value": "wait" },
        { "label": Translation.tr("Crosshair"), "value": "crosshair" },
        { "label": Translation.tr("Text"), "value": "text" },
        { "label": Translation.tr("Pencil"), "value": "pencil" },
        { "label": Translation.tr("No / Forbidden"), "value": "not-allowed" },
        { "label": Translation.tr("V-Resize"), "value": "ns-resize" },
        { "label": Translation.tr("H-Resize"), "value": "ew-resize" },
        { "label": Translation.tr("Diag ↘"), "value": "nwse-resize" },
        { "label": Translation.tr("Diag ↙"), "value": "nesw-resize" },
        { "label": Translation.tr("Move"), "value": "move" },
        { "label": Translation.tr("Up arrow"), "value": "up-arrow" },
        { "label": Translation.tr("Pin"), "value": "pin" },
        { "label": Translation.tr("Person"), "value": "person" },
        { "label": Translation.tr("Grab"), "value": "grab" },
        { "label": Translation.tr("Grabbing"), "value": "grabbing" },
        { "label": Translation.tr("Zoom in"), "value": "zoom-in" },
        { "label": Translation.tr("Zoom out"), "value": "zoom-out" }
    ]

    function roleLabel(roleId: string): string {
        const hit = maker.roleChoices.find(c => c.value === roleId);
        return hit ? hit.label : roleId;
    }

    function setStatus(text: string, icon: string, isError: bool) {
        maker.statusText = text;
        maker.statusIcon = icon;
        maker.statusError = isError;
    }

    function pickFile(target: string) {
        if (pickProc.running) return;
        maker._pickTarget = target;
        let cmd = ["python3", maker.portalScript, "--folder", maker.homeDir];
        if (target === "normal") {
            cmd = cmd.concat([
                "--title", Translation.tr("Pick normal pointer image"),
                "--filter", Translation.tr("Images & cursors") + "|*.png;*.jpg;*.jpeg;*.webp;*.svg;*.gif;*.bmp;*.cur;*.ani",
                "--filter", Translation.tr("All files") + "|*"
            ]);
        } else if (target === "pointer") {
            cmd = cmd.concat([
                "--title", Translation.tr("Pick hover / link pointer image"),
                "--filter", Translation.tr("Images & cursors") + "|*.png;*.jpg;*.jpeg;*.webp;*.svg;*.gif;*.bmp;*.cur;*.ani",
                "--filter", Translation.tr("All files") + "|*"
            ]);
        } else if (target === "winFiles") {
            cmd = cmd.concat([
                "--title", Translation.tr("Pick Windows cursor files or zip pack"),
                "--multiple",
                "--filter", Translation.tr("Windows cursor packs") + "|*.cur;*.ani;*.zip;*.inf",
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
        if (maker._pickTarget === "normal" || maker._pickTarget === "pointer") {
            maker._inspectSlot(maker._pickTarget, list[0]);
        } else {
            maker.mode = "win";
            maker.winSourceLabel = list.length === 1 ? list[0].split("/").pop() : Translation.tr("%1 items").arg(list.length);
            maker._inspectPack(list);
        }
    }

    function _runPy(args: var): var {
        // Prefer the shell venv when present and able to import PIL; fall back to python3.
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

    function _inspectSlot(slot: string, path: string) {
        slotInspectProc.slot = slot;
        slotInspectProc.command = maker._runPy(["inspect", path]);
        slotInspectProc.running = true;
        if (maker.themeName.trim() === "" && slot === "normal") {
            const base = path.split("/").pop().replace(/\.[^.]+$/, "");
            maker.themeName = base.replace(/[^A-Za-z0-9._\-]+/g, "-").replace(/^[-._]+|[-._]+$/g, "").slice(0, 32) || "MyCursor";
        }
    }

    function _inspectPack(paths: var) {
        maker.busy = true;
        maker.setStatus(Translation.tr("Scanning Windows cursor files…"), "hourglass_top", false);
        packInspectProc.command = maker._runPy(["inspect"].concat(paths));
        packInspectProc.running = true;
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
        }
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
        const args = [
            "preview", path,
            "--size", "192",
            "--scaling", maker.scaling,
            "--bg-remove", maker.bgRemove,
            "--bg-tolerance", String(Math.round(maker.bgTolerance)),
            "--padding", String(Math.round(maker.paddingPct)),
            "--rotate", String(maker.rotateDeg),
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
                // Keep role assignments unique to prevent silent overwrites.
                next.push(Object.assign({}, item, { "role": "skip", "confidence": "cleared" }));
            } else {
                next.push(item);
            }
        }
        maker.winItems = next;
    }

    function buildCursor() {
        if (!maker.canBuild) return;
        const name = maker.sanitizedName;
        const formats = (maker.buildHyprcursor && maker.caps.hyprcursorUtil)
            ? ["xcursor", "hyprcursor"]
            : ["xcursor"];

        const items = [];
        if (maker.mode === "two") {
            items.push({
                "role": "default",
                "path": maker.normalPath,
                "keepHotspot": maker.normalKeepEmbedded && !maker.hasTransformFx,
                "hotspotX": maker.normalHotspotX,
                "hotspotY": maker.normalHotspotY,
                "bgRemove": maker.bgRemove,
                "bgTolerance": maker.bgTolerance,
                "trimAlpha": maker.trimAlpha,
                "paddingPct": maker.paddingPct,
                "rotateDeg": maker.rotateDeg,
                "flipX": maker.flipX,
                "shadow": maker.dropShadow,
                "outlineWidth": maker.outlineEnabled ? 2 : 0,
                "outlineColor": maker.outlineColor
            });
            if (maker.pointerPath !== "") {
                items.push({
                    "role": "pointer",
                    "path": maker.pointerPath,
                    "keepHotspot": maker.pointerKeepEmbedded && !maker.hasTransformFx,
                    "hotspotX": maker.pointerHotspotX,
                    "hotspotY": maker.pointerHotspotY,
                    "bgRemove": maker.bgRemove,
                    "bgTolerance": maker.bgTolerance,
                    "trimAlpha": maker.trimAlpha,
                    "paddingPct": maker.paddingPct,
                    "rotateDeg": maker.rotateDeg,
                    "flipX": maker.flipX,
                    "shadow": maker.dropShadow,
                    "outlineWidth": maker.outlineEnabled ? 2 : 0,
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

        const spec = {
            "name": name,
            "title": maker.themeName.trim() || name,
            "inherits": maker.inheritsTheme,
            "sizes": maker.targetSizes,
            "scaling": maker.scaling,
            "formats": formats,
            "overwrite": true,
            "twoImageExtraPointerAliases": maker.mode === "two" && maker.extraPointerAliases,
            "items": items
        };

        maker.busy = true;
        maker.setStatus(Translation.tr("Building %1…").arg(name), "build", false);
        maker._pendingBuildJson = JSON.stringify(spec);
        buildProc.stdinEnabled = true;
        buildProc.command = maker._runPy(["build", "--spec", "-"]);
        buildProc.running = true;
    }

    symbol: "add_photo_alternate"
    shape: MaterialShape.Shape.Cookie7Sided
    title: Translation.tr("Make a custom cursor")
    subtitle: maker.mode === "two"
        ? Translation.tr("Pick 2 images: normal pointer and hover / link pointer")
        : Translation.tr("Import Windows .cur, .ani, .zip packs or folders")

    actions: RowLayout {
        spacing: 6

        HyprPill {
            materialIcon: "collections"
            mainText: Translation.tr("2 images")
            prominent: maker.mode === "two"
            onClicked: maker.mode = "two"
        }

        HyprPill {
            materialIcon: "folder_zip"
            mainText: Translation.tr("Windows pack")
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
            hasFx: maker.hasTransformFx
            onPickRequested: maker.pickFile("normal")
            onClearRequested: maker.clearSlot("normal")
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
            hasFx: maker.hasTransformFx
            onPickRequested: maker.pickFile("pointer")
            onClearRequested: maker.clearSlot("pointer")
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

    // ------------------------------------------------------------------ Windows pack mode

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
                    visible: maker.mode === "two"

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
                spacing: 16

                ToggleChip {
                    visible: maker.mode === "two"
                    label: Translation.tr("Also use hover image for grab & link")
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
                    visible: maker.mode === "two"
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
                    visible: maker.mode === "two"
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
                    visible: maker.mode === "two"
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
                    visible: maker.mode === "two"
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
                        { "label": Translation.tr("Standard (16–64 px)"), "value": "standard" },
                        { "label": Translation.tr("HiDPI (16–128 px)"), "value": "hidpi" }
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

    RowLayout {
        Layout.fillWidth: true
        spacing: 10

        HyprPill {
            prominent: true
            enabled: maker.canBuild
            materialIcon: maker.busy ? "hourglass_top" : "check"
            mainText: maker.busy
                ? Translation.tr("Building…")
                : maker.mode === "two"
                    ? (maker.applyAfterBuild ? Translation.tr("Create & apply cursor") : Translation.tr("Create cursor"))
                    : (maker.applyAfterBuild ? Translation.tr("Convert & apply pack") : Translation.tr("Convert pack"))
            onClicked: maker.buildCursor()
        }

        StyledText {
            Layout.fillWidth: true
            visible: maker.statusText !== ""
            text: maker.statusText
            wrapMode: Text.WordWrap
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: maker.statusError ? Appearance.m3colors.m3error : Appearance.colors.colSubtext
        }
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
            fileMode: maker._pickTarget === "winFiles" ? FileDialog.OpenFiles : FileDialog.OpenFile
            nameFilters: maker._pickTarget === "normal" || maker._pickTarget === "pointer"
                ? [Translation.tr("Images & cursors (*.png *.jpg *.jpeg *.webp *.svg *.gif *.bmp *.cur *.ani)"), Translation.tr("All files (*)")]
                : [Translation.tr("Windows cursors (*.cur *.ani *.zip *.inf)"), Translation.tr("All files (*)")]
            onAccepted: {
                const picked = maker._pickTarget === "winFiles"
                    ? Array.from(selectedFiles).map(u => decodeURIComponent(String(u).replace(/^file:\/\//, "")))
                    : [decodeURIComponent(String(selectedFile).replace(/^file:\/\//, ""))];
                maker.handlePickedPaths(picked);
            }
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
            } else {
                maker.pointerPath = info.path;
                maker.pointerRawPreview = info.previewPng;
                maker.pointerFxPreview = "";
                maker.pointerShowingFx = false;
                maker.pointerHotspotX = isWin ? info.hotspotX : 0.25;
                maker.pointerHotspotY = isWin ? info.hotspotY : 0.05;
                maker.pointerFrames = info.frames;
                maker.pointerFormat = info.format;
                maker.pointerKeepEmbedded = isWin;
            }
            maker.setStatus(Translation.tr("Loaded %1 (%2×%3). Click inside the preview to set the click tip.")
                .arg(info.name).arg(info.width).arg(info.height), "check_circle", false);
        }
    }

    Process {
        id: packInspectProc
        stdout: StdioCollector {
            id: packInspectOut
        }
        onExited: code => {
            maker.busy = false;
            let data = null;
            try { data = JSON.parse(String(packInspectOut.text)); } catch (_err) {}
            if (code !== 0 || !data || !data.ok) {
                maker.setStatus(data?.error ?? Translation.tr("Could not inspect Windows cursor pack."), "error", true);
                return;
            }
            maker.winItems = data.items ?? [];
            maker.winInfFound = data.infFound === true;
            if (maker.themeName.trim() === "" && data.suggestedName)
                maker.themeName = String(data.suggestedName);
            maker.setStatus(Translation.tr("Found %1 cursor files (%2 mapped automatically).")
                .arg(maker.winItems.length).arg(maker.mappedWinCount), "check_circle", false);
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
                    ? Translation.tr("Built and applied %1 (%2 shapes, %3 aliases, %4).")
                        .arg(data.theme).arg(data.shapesBuilt).arg(data.aliasesCreated).arg(fmtLabel)
                    : Translation.tr("Built %1 (%2 shapes, %3 aliases, %4). Pick it in Change theme.")
                        .arg(data.theme).arg(data.shapesBuilt).arg(data.aliasesCreated).arg(fmtLabel),
                "check_circle",
                false
            );
            HyprlandEnv.refreshAfterCursorInstall(String(data.theme), maker.applyAfterBuild);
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

        signal pickRequested
        signal clearRequested
        signal previewFxRequested
        signal exitFxRequested
        signal hotspotPicked(real hx, real hy)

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

            // Interactive hotspot canvas (or pick prompt when empty)
            Rectangle {
                id: stage
                Layout.fillWidth: true
                implicitHeight: 168
                radius: Appearance.rounding.normal
                clip: true
                color: card.backdrop === "light" ? "#ECE9E2" : "#151517"
                border.width: 1
                border.color: Appearance.colors.colOutlineVariant

                // Subtle checkerboard for transparent images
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

                // Empty state prompt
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

                // Square image stage matching exported cursor proportions
                Item {
                    id: imgBox
                    visible: card.loaded
                    width: Math.min(stage.width - 24, stage.height - 24)
                    height: width
                    anchors.centerIn: parent

                    Image {
                        id: previewImg
                        anchors.fill: parent
                        source: card.shownImage !== "" ? `file://${card.shownImage}` : ""
                        fillMode: Image.PreserveAspectFit
                        cache: false
                        smooth: true
                        mipmap: true
                    }

                    // Hotspot crosshair reticle locked to the actual painted image bounds
                    Item {
                        id: paintedBounds
                        width: previewImg.paintedWidth > 0 ? previewImg.paintedWidth : imgBox.width
                        height: previewImg.paintedHeight > 0 ? previewImg.paintedHeight : imgBox.height
                        anchors.centerIn: parent

                        Item {
                            x: Math.round(card.hotspotX * paintedBounds.width)
                            y: Math.round(card.hotspotY * paintedBounds.height)

                            Rectangle {
                                x: -9
                                y: -1
                                width: 18
                                height: 2
                                color: Appearance.colors.colPrimary
                            }
                            Rectangle {
                                x: -1
                                y: -9
                                width: 2
                                height: 18
                                color: Appearance.colors.colPrimary
                            }
                            Rectangle {
                                x: -4
                                y: -4
                                width: 8
                                height: 8
                                radius: 4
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

            // Hotspot coordinates + quick snap controls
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
