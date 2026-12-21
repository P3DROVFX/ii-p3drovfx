pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt
import "../FileManagerLangs.js" as Langs

/**
 * Type-aware contextual floating SelectionBar matching Actions.tsx:SelectionBar.
 *
 * Classifies the active selection into one of 21 file families, displays a
 * contextual primary action + up to 3 secondary actions wired to real Linux
 * commands, followed by the grouped generic actions pill and rounded-square Close.
 */
Item {
    id: root

    required property var store
    required property var items      // array of selected item objects
    required property var selList    // array of selected paths
    property bool isTrash: false
    property bool compact: false
    property int paneIndex: 0
    property bool canCopyOther: false
    property real maxWidth: 960

    signal copyOtherRequested()
    signal trashRequested()
    signal restoreRequested()
    signal deleteForeverRequested()
    signal clearRequested()

    implicitWidth: Math.min(Math.max(240, root.maxWidth), barRow.implicitWidth + 16)
    implicitHeight: 54

    property bool _entered: FileManagerStyle.reducedMotion

    Component.onCompleted: {
        if (!FileManagerStyle.reducedMotion)
            Qt.callLater(() => { root._entered = true; });
    }

    opacity: _entered ? 1.0 : 0.0
    transform: Translate {
        y: root._entered ? 0 : 20
        Behavior on y {
            enabled: !FileManagerStyle.reducedMotion
            NumberAnimation {
                duration: 420
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
            }
        }
    }
    Behavior on opacity {
        enabled: !FileManagerStyle.reducedMotion
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }

    // ── Family classification (Actions.tsx:36-76) ───────────────────────
    function familyOf(it): string {
        if (!it) return "mixed";
        if (it.isDir || it.kind === "folder") return "folder";
        const k = String(it.kind ?? "text");
        if (k === "pdf" || k === "doc" || k === "sheet" || k === "slides" || k === "text" || k === "markdown")
            return "doc";
        return k;
    }

    function pluralLabel(fam): string {
        const map = {
            image: Translation.tr("images"),
            video: Translation.tr("videos"),
            audio: Translation.tr("tracks"),
            doc: Translation.tr("documents"),
            ebook: Translation.tr("books"),
            archive: Translation.tr("archives"),
            code: Translation.tr("source files"),
            iso: Translation.tr("disk images"),
            app: Translation.tr("apps"),
            folder: Translation.tr("folders"),
            font: Translation.tr("fonts"),
            model: Translation.tr("3D models"),
            calendar: Translation.tr("events"),
            contact: Translation.tr("contacts"),
            database: Translation.tr("databases"),
            log: Translation.tr("logs"),
            key: Translation.tr("keys"),
            subtitle: Translation.tr("subtitle files"),
            vector: Translation.tr("vectors"),
            design: Translation.tr("design files"),
            rom: Translation.tr("ROMs"),
            mixed: Translation.tr("items")
        };
        return map[fam] || Translation.tr("items");
    }

    function shQuote(s): string {
        return "'" + String(s || "").replace(/'/g, "'\\''") + "'";
    }

    function dirOf(p): string {
        const s = String(p || "");
        const idx = s.lastIndexOf("/");
        return idx <= 0 ? "/" : s.slice(0, idx);
    }

    function stemOf(p): string {
        const s = String(p || "");
        const dot = s.lastIndexOf(".");
        const sl = s.lastIndexOf("/");
        return (dot > sl + 1) ? s.slice(0, dot) : s;
    }

    function runShellBg(cmd, toastMsg, toastIcon): void {
        Quickshell.execDetached(["bash", "-lc", cmd]);
        if (toastMsg && root.store)
            root.store.showToast(toastMsg, toastIcon || "check", "", null);
    }

    function runInTerminal(dirPath, shellCmd): void {
        FileManagerService.openTerminalWithCommand(dirPath, shellCmd);
    }

    function compressSelected(): void {
        const paths = root.selList ?? [];
        if (paths.length === 0) return;
        const loc = root.store.currentLocation;
        const destDir = root.store.isVirtual(loc) ? root.store.homePath : loc;
        const destZip = destDir + "/Archive.zip";
        FileManagerService.compressItems(paths, destZip, res => {
            if (res && res.ok) {
                FileManagerService.directoryMutated(destDir);
                root.store.showToast(Translation.tr("Created Archive.zip"), "folder_zip", "", null);
            } else {
                root.store.showToast(String(res?.error ?? Translation.tr("Compression failed")), "error", "", null);
            }
        });
    }

    readonly property var one: (root.items && root.items.length === 1) ? root.items[0] : null
    readonly property string family: {
        const list = root.items ?? [];
        if (list.length === 0) return "mixed";
        const first = root.familyOf(list[0]);
        for (let i = 1; i < list.length; i++) {
            if (root.familyOf(list[i]) !== first)
                return "mixed";
        }
        return first;
    }
    readonly property real totalBytes: {
        let sum = 0;
        const list = root.items ?? [];
        for (let i = 0; i < list.length; i++)
            sum += Number(list[i]?.size ?? 0);
        return sum;
    }
    readonly property var oneLang: root.one ? Langs.langOf(root.one.name) : null
    readonly property string oneRepoPath: {
        if (!root.one || !(root.one.isDir || root.one.kind === "folder")) return "";
        const repos = root.store?.trackedRepos ?? [];
        const p = String(root.one.path ?? "");
        for (let i = 0; i < repos.length; i++) {
            if (String(repos[i]) === p)
                return p;
        }
        return "";
    }

    readonly property string kindIcon: {
        if (root.family === "mixed") return "stacks";
        if (root.family === "doc") return "description";
        if (root.family === "folder") return "folder";
        if (root.items && root.items.length > 0)
            return Fmt.kindInfo(root.items[0].kind).icon;
        return "draft";
    }

    readonly property string summaryLabel: {
        if (root.one) {
            if (root.one.isDir || root.one.kind === "folder")
                return Translation.tr("folder");
            if (root.oneLang)
                return root.oneLang.name;
            return Translation.tr(Fmt.kindInfo(root.one.kind).label);
        }
        return root.pluralLabel(root.family);
    }

    readonly property var ctxSpec: {
        const fam = root.family;
        const list = root.items ?? [];
        const it = root.one;
        const p = it ? String(it.path ?? "") : (list.length > 0 ? String(list[0].path ?? "") : "");
        const dir = root.dirOf(p);
        const q = root.shQuote(p);

        if (fam === "image") {
            const primary = it
                ? {
                    i: "open_in_new",
                    l: Translation.tr("Open image"),
                    on: () => FileManagerService.openFile(p)
                }
                : {
                    i: "slideshow",
                    l: Translation.tr("Open all"),
                    on: () => {
                        for (let i = 0; i < Math.min(8, list.length); i++)
                            FileManagerService.openFile(list[i].path);
                    }
                };
            const extra = [];
            if (it) {
                extra.push({
                    i: "wallpaper",
                    l: Translation.tr("Set as wallpaper"),
                    on: () => {
                        const sw = Quickshell.shellPath("scripts/colors/switchwall.sh");
                        root.runShellBg(
                            `if [ -x ${root.shQuote(sw)} ]; then ${root.shQuote(sw)} --image ${q}; elif command -v swww >/dev/null 2>&1; then swww img ${q}; else xdg-open ${q}; fi`,
                            Translation.tr("Setting wallpaper…"), "wallpaper"
                        );
                    }
                });
                extra.push({
                    i: "account_circle",
                    l: Translation.tr("Use as profile picture"),
                    on: () => {
                        root.runShellBg(
                            `if qs -c ii ipc call gallery setAvatar ${q} >/dev/null 2>&1; then true; else cp -f ${q} "$HOME/.face" && cp -f ${q} "$HOME/.face.icon"; fi`,
                            Translation.tr("Profile picture updated"), "account_circle"
                        );
                    }
                });
            }
            extra.push({
                i: "rotate_right",
                l: Translation.tr("Rotate 90°"),
                on: () => {
                    const cmds = list.map(x => `magick ${root.shQuote(x.path)} -rotate 90 ${root.shQuote(x.path)}`).join(" && ");
                    root.runShellBg(cmds, Translation.tr("Rotating…"), "rotate_right");
                }
            });
            extra.push({
                i: "photo_size_select_large",
                l: Translation.tr("Convert to WebP"),
                on: () => {
                    const cmds = list.map(x => `magick ${root.shQuote(x.path)} ${root.shQuote(root.stemOf(x.path) + ".webp")}`).join(" && ");
                    root.runShellBg(cmds, Translation.tr("Converting to WebP…"), "photo_size_select_large");
                }
            });
            return {
                primary: primary,
                extra: extra
            };
        }

        if (fam === "video") {
            return {
                primary: { i: "play_arrow", l: Translation.tr("Play"), on: () => FileManagerService.openFile(p) },
                extra: [
                    {
                        i: "audio_file",
                        l: Translation.tr("Extract audio"),
                        on: () => {
                            const out = root.shQuote(root.stemOf(p) + ".opus");
                            root.runShellBg(`ffmpeg -y -i ${q} -vn -c:a libopus ${out}`, Translation.tr("Extracting audio…"), "audio_file");
                        }
                    }
                ]
            };
        }

        if (fam === "audio") {
            return {
                primary: { i: "play_arrow", l: Translation.tr("Play"), on: () => FileManagerService.openFile(p) },
                extra: [
                    {
                        i: "graphic_eq",
                        l: Translation.tr("Normalize volume"),
                        on: () => {
                            const ext = String(it?.ext || "mp3").toLowerCase();
                            const out = root.shQuote(root.stemOf(p) + "_norm." + ext);
                            root.runShellBg(`ffmpeg -y -i ${q} -af loudnorm ${out}`, Translation.tr("Normalizing audio…"), "graphic_eq");
                        }
                    }
                ]
            };
        }

        if (fam === "archive") {
            return {
                primary: {
                    i: "unarchive",
                    l: Translation.tr("Extract here"),
                    on: () => {
                        for (let i = 0; i < list.length; i++) {
                            const ap = list[i].path;
                            const d = root.dirOf(ap);
                            FileManagerService.extractArchive(ap, d, res => {
                                if (res && res.ok) {
                                    FileManagerService.directoryMutated(d);
                                    root.store.showToast(Translation.tr("Extracted %1").arg(list[i].name), "unarchive", "", null);
                                } else {
                                    root.store.showToast(String(res?.error ?? Translation.tr("Extraction failed")), "error", "", null);
                                }
                            });
                        }
                    }
                },
                extra: [
                    {
                        i: "verified",
                        l: Translation.tr("Test integrity"),
                        on: () => root.runInTerminal(dir, `if command -v bsdtar >/dev/null 2>&1; then bsdtar -tf ${q}; else unzip -t ${q} || tar -tf ${q}; fi; read -n1 -r -p "Press any key..."`)
                    }
                ]
            };
        }

        if (fam === "code") {
            const extra = [];
            const lang = root.oneLang;
            if (it && lang) {
                const runners = {
                    Python: "python3",
                    Bash: "bash",
                    Zsh: "zsh",
                    JavaScript: "node",
                    TypeScript: "npx tsx",
                    Go: "go run",
                    Ruby: "ruby",
                    Lua: "lua"
                };
                if (runners[lang.name]) {
                    const cmd = runners[lang.name] + " " + q + "; echo; read -n1 -r -p 'Press any key...'";
                    extra.push({
                        i: "play_circle",
                        l: Translation.tr("Run with %1").arg(lang.name),
                        on: () => root.runInTerminal(dir, cmd)
                    });
                }
            }
            extra.push({
                i: "terminal",
                l: Translation.tr("Open terminal here"),
                on: () => FileManagerService.openTerminal(dir)
            });
            if (list.length === 2) {
                extra.push({
                    i: "difference",
                    l: Translation.tr("Compare"),
                    on: () => root.runInTerminal(dir, `diff -u --color=always ${root.shQuote(list[0].path)} ${root.shQuote(list[1].path)} | less -R`)
                });
            }
            return {
                primary: {
                    i: "code",
                    l: Translation.tr("Open in editor"),
                    on: () => root.runShellBg(
                        `if command -v code >/dev/null 2>&1; then code ${q}; elif command -v zed >/dev/null 2>&1; then zed ${q}; else xdg-open ${q}; fi`,
                        Translation.tr("Opening in editor…"), "code"
                    )
                },
                extra: extra
            };
        }

        if (fam === "iso") {
            return {
                primary: {
                    i: "album",
                    l: Translation.tr("Mount"),
                    on: () => root.runShellBg(`udisksctl loop-setup -f ${q}`, Translation.tr("Mounting disk image…"), "album")
                },
                extra: [
                    {
                        i: "verified",
                        l: Translation.tr("Verify SHA-256"),
                        on: () => root.runInTerminal(dir, `sha256sum ${q}; echo; read -n1 -r -p "Press any key..."`)
                    }
                ]
            };
        }

        if (fam === "folder") {
            const extra = [];
            if (it) {
                extra.push({
                    i: "push_pin",
                    l: Translation.tr("Pin to sidebar"),
                    on: () => {
                        root.store.pinFolder(p);
                        root.store.showToast(Translation.tr("Pinned %1").arg(it.name), "push_pin", "", null);
                    }
                });
                if (root.oneRepoPath.length > 0) {
                    extra.push({
                        i: "commit",
                        l: Translation.tr("Open repository"),
                        on: () => {
                            root.store.repoSel = root.oneRepoPath;
                            root.store.navigate("repos", root.paneIndex);
                        }
                    });
                } else {
                    extra.push({
                        i: "commit",
                        l: Translation.tr("Track with git"),
                        on: () => {
                            root.store.repoSel = "";
                            root.store.navigate("repos", root.paneIndex);
                        }
                    });
                }
            }
            extra.push({
                i: "terminal",
                l: Translation.tr("Open in terminal"),
                on: () => FileManagerService.openTerminal(it ? p : dir)
            });
            return {
                primary: it
                    ? { i: "tab", l: Translation.tr("Open in new tab"), on: () => root.store.newTab(p) }
                    : { i: "folder_zip", l: Translation.tr("Compress"), on: () => root.compressSelected() },
                extra: extra
            };
        }

        if (fam === "font") {
            return {
                primary: {
                    i: "font_download",
                    l: Translation.tr("Install font"),
                    on: () => {
                        const cpCmds = list.map(x => `cp -f ${root.shQuote(x.path)} "$HOME/.local/share/fonts/"`).join(" && ");
                        root.runShellBg(`mkdir -p "$HOME/.local/share/fonts" && ${cpCmds} && fc-cache -f`, Translation.tr("Font installed"), "font_download");
                    }
                },
                extra: [{ i: "open_in_new", l: Translation.tr("Preview"), on: () => FileManagerService.openFile(p) }]
            };
        }

        if (fam === "model") {
            return {
                primary: {
                    i: "view_in_ar",
                    l: Translation.tr("Open in Blender"),
                    on: () => root.runShellBg(`if command -v blender >/dev/null 2>&1; then blender ${q}; else xdg-open ${q}; fi`, "", "")
                },
                extra: []
            };
        }

        if (fam === "database") {
            return {
                primary: {
                    i: "table_view",
                    l: Translation.tr("Browse tables"),
                    on: () => root.runShellBg(`if command -v sqlitebrowser >/dev/null 2>&1; then sqlitebrowser ${q}; else xdg-open ${q}; fi`, "", "")
                },
                extra: [
                    {
                        i: "terminal",
                        l: Translation.tr("Open SQL shell"),
                        on: () => root.runInTerminal(dir, `sqlite3 ${q}`)
                    }
                ]
            };
        }

        if (fam === "log") {
            return {
                primary: {
                    i: "receipt_long",
                    l: Translation.tr("Follow (tail -f)"),
                    on: () => root.runInTerminal(dir, `tail -f ${q}`)
                },
                extra: [
                    {
                        i: "filter_alt",
                        l: Translation.tr("Only errors"),
                        on: () => root.runInTerminal(dir, `grep -niE "err|fail|crit|fatal|warn" ${q} | less -R`)
                    }
                ]
            };
        }

        if (fam === "key") {
            return {
                primary: {
                    i: "key",
                    l: Translation.tr("Add to ssh-agent"),
                    on: () => root.runShellBg(`ssh-add ${q}`, Translation.tr("Identity sent to ssh-agent"), "key")
                },
                extra: [
                    {
                        i: "content_copy",
                        l: Translation.tr("Copy key"),
                        on: () => root.runShellBg(`wl-copy < ${q}`, Translation.tr("Key copied to clipboard"), "content_copy")
                    }
                ]
            };
        }

        if (fam === "vector") {
            return {
                primary: {
                    i: "draw",
                    l: Translation.tr("Edit in Inkscape"),
                    on: () => root.runShellBg(`if command -v inkscape >/dev/null 2>&1; then inkscape ${q}; else xdg-open ${q}; fi`, "", "")
                },
                extra: [
                    {
                        i: "image",
                        l: Translation.tr("Export @2x PNG"),
                        on: () => {
                            const out = root.shQuote(root.stemOf(p) + "@2x.png");
                            root.runShellBg(
                                `if command -v rsvg-convert >/dev/null 2>&1; then rsvg-convert -z 2 ${q} -o ${out}; elif command -v inkscape >/dev/null 2>&1; then inkscape ${q} --export-dpi=192 --export-filename=${out}; fi`,
                                Translation.tr("Exported @2x PNG"), "image"
                            );
                        }
                    }
                ]
            };
        }

        if (fam === "doc" || fam === "ebook" || fam === "calendar" || fam === "contact" || fam === "subtitle" || fam === "design" || fam === "app" || fam === "rom") {
            return {
                primary: { i: "open_in_new", l: Translation.tr("Open"), on: () => FileManagerService.openFile(p) },
                extra: []
            };
        }

        // mixed / fallback
        return {
            primary: { i: "folder_zip", l: Translation.tr("Compress"), on: () => root.compressSelected() },
            extra: []
        };
    }

    readonly property var extraActions: {
        const list = root.ctxSpec?.extra ?? [];
        return root.compact ? list.slice(0, 1) : list.slice(0, 4);
    }

    readonly property var genericActions: {
        if (root.isTrash) {
            return [
                { i: "restore_from_trash", l: Translation.tr("Restore"), on: () => root.restoreRequested() },
                { i: "delete_forever", l: Translation.tr("Delete permanently"), on: () => root.deleteForeverRequested() }
            ];
        }
        const btns = [
            { i: "content_copy", l: Translation.tr("Copy"), on: () => root.store.setClip(root.selList, "copy") }
        ];
        if (!root.compact) {
            btns.push({ i: "content_cut", l: Translation.tr("Cut"), on: () => root.store.setClip(root.selList, "cut") });
            btns.push({ i: "star", l: Translation.tr("Star"), on: () => root.store.toggleStar(root.selList) });
        }
        if (root.canCopyOther)
            btns.push({ i: "arrow_split", l: Translation.tr("Copy to other pane"), on: () => root.copyOtherRequested() });
        btns.push({ i: "delete", l: Translation.tr("Move to trash"), on: () => root.trashRequested() });
        return btns;
    }

    // Soft, tight drop shadow so it never clips against the pane's 16px bottom margin
    RectangularShadow {
        anchors.fill: barBg
        radius: barBg.radius
        blur: 14
        spread: 0
        offset: Qt.vector2d(0, 4)
        color: Qt.rgba(0, 0, 0, 0.22)
        cached: true
    }

    Rectangle {
        id: barBg
        anchors.fill: parent
        radius: 30
        color: FileManagerStyle.colPrimaryContainer

        RowLayout {
            id: barRow
            anchors.centerIn: parent
            spacing: 4

            // Family icon badge (40x40 circle)
            Rectangle {
                implicitWidth: 40
                implicitHeight: 40
                radius: 20
                color: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.10)

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.kindIcon
                    iconSize: 20
                    fill: 1
                    color: FileManagerStyle.colOnPrimaryContainer
                }
            }

            // 30px expressive count digits
            StyledText {
                Layout.leftMargin: 4
                text: String(root.selList.length)
                font.family: FileManagerStyle.fontDigits
                font.pixelSize: 30
                font.weight: Font.Bold
                font.variableAxes: FileManagerStyle.axesDigits
                color: FileManagerStyle.colOnPrimaryContainer
            }

            // Family / Language + total size
            ColumnLayout {
                Layout.leftMargin: 4
                Layout.rightMargin: 8
                spacing: 0

                StyledText {
                    Layout.maximumWidth: 112
                    elide: Text.ElideRight
                    text: root.summaryLabel
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: FileManagerStyle.colOnPrimaryContainer
                }
                StyledText {
                    text: Fmt.fmtSize(root.totalBytes)
                    font.pixelSize: 11
                    font.variableAxes: FileManagerStyle.axesCondensed
                    opacity: 0.72
                    color: FileManagerStyle.colOnPrimaryContainer
                }
            }

            // Contextual primary action pill (inverted onPrimaryContainer / primaryContainer)
            RippleButton {
                visible: !root.isTrash && !!root.ctxSpec?.primary
                implicitHeight: 40
                implicitWidth: root.compact ? 40 : (primRow.implicitWidth + 26)
                buttonRadius: 20
                padding: 0
                colBackground: FileManagerStyle.colOnPrimaryContainer
                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.88)
                onClicked: {
                    if (root.ctxSpec?.primary?.on)
                        root.ctxSpec.primary.on();
                }

                contentItem: Item {
                    anchors.fill: parent
                    Row {
                        id: primRow
                        anchors.centerIn: parent
                        spacing: 7

                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(root.ctxSpec?.primary?.i ?? "open_in_new")
                            iconSize: 19
                            fill: 1
                            color: FileManagerStyle.colPrimaryContainer
                        }
                        StyledText {
                            visible: !root.compact
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(root.ctxSpec?.primary?.l ?? "")
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesRoundBold
                            color: FileManagerStyle.colPrimaryContainer
                        }
                    }
                }
                StyledToolTip { text: String(root.ctxSpec?.primary?.l ?? "") }
            }

            // Contextual extra icon actions (up to 3, or 1 in compact)
            Repeater {
                model: root.isTrash ? [] : root.extraActions
                delegate: RippleButton {
                    id: extraBtn
                    required property var modelData
                    implicitWidth: 40
                    implicitHeight: 40
                    buttonRadius: 20
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.12)
                    onClicked: modelData.on()

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: extraBtn.modelData.i
                        iconSize: 20
                        fill: 1
                        color: FileManagerStyle.colOnPrimaryContainer
                    }
                    StyledToolTip { text: extraBtn.modelData.l }
                }
            }

            // Grouped generic actions pill
            Rectangle {
                Layout.leftMargin: 4
                implicitHeight: 44
                implicitWidth: genRow.implicitWidth + 4
                radius: 22
                color: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.08)

                Row {
                    id: genRow
                    anchors.centerIn: parent
                    spacing: 0

                    Repeater {
                        model: root.genericActions
                        delegate: RippleButton {
                            id: genBtn
                            required property var modelData
                            implicitWidth: 40
                            implicitHeight: 40
                            buttonRadius: 20
                            padding: 0
                            colBackground: "transparent"
                            colBackgroundHover: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.12)
                            onClicked: modelData.on()

                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: genBtn.modelData.i
                                iconSize: 20
                                fill: 1
                                color: FileManagerStyle.colOnPrimaryContainer
                            }
                            StyledToolTip { text: genBtn.modelData.l }
                        }
                    }
                }
            }

            // Circular Clear Selection button
            RippleButton {
                Layout.leftMargin: 2
                implicitWidth: 40
                implicitHeight: 40
                buttonRadius: 20
                padding: 0
                colBackground: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.10)
                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.18)
                onClicked: root.clearRequested()

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "close"
                    iconSize: 20
                    color: FileManagerStyle.colOnPrimaryContainer
                }
                StyledToolTip { text: Translation.tr("Clear selection") }
            }
        }
    }
}
