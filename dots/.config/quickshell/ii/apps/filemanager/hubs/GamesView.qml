pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Games Hub page matching Expressive File Manager's Games.tsx.
 * Discovers real installed Steam games (with real playtime & launch options from
 * localconfig.vdf) and local ROMs/emulators via `scripts/filemanager/games_helper.py`,
 * plus a slide-out Add Game sheet for custom executables and ROMs. Zero mock data.
 */
Item {
    id: root

    required property var store
    required property var menuHost
    property int paneIndex: 0

    function _sourceIcon(src: string): string {
        if (src === "steam") return "cloud";
        if (src === "heroic") return "shield";
        if (src === "lutris") return "sports_esports";
        if (src === "omikuji") return "auto_awesome";
        if (src === "emu") return "stadia_controller";
        return "terminal";
    }

    property string sourceFilter: "all"     // "all" | "steam" | "heroic" | "lutris" | "omikuji" | "exe" | "emu" | "fav"
    property string platformFilter: ""
    property string steamUser: ""
    property var tools: ({})
    property bool scanning: false
    property string sheetKind: ""           // "" | "exe" | "emu"

    // Add Game Sheet draft fields
    property string draftPath: ""
    property string draftTitle: ""
    property string draftPlatform: "PC"
    property string draftRunner: "Native"
    property string draftLaunch: "gamemoderun %command%"
    property string draftHue: "violet"

    readonly property var games: root.store?.games ?? []
    readonly property var recentGames: {
        const list = (root.games ?? []).slice();
        list.sort((a, b) => Number(b.last || 0) - Number(a.last || 0) || Number(b.added || 0) - Number(a.added || 0));
        return list;
    }
    readonly property var heroGame: recentGames.length > 0 ? recentGames[0] : null
    readonly property real totalBytes: {
        let s = 0;
        for (let i = 0; i < root.games.length; i++)
            s += Number(root.games[i]?.size || 0);
        return s;
    }
    readonly property var platforms: {
        const seen = {};
        const out = [];
        for (let i = 0; i < root.games.length; i++) {
            const p = String(root.games[i]?.platform || "");
            if (p && !seen[p]) {
                seen[p] = true;
                out.push(p);
            }
        }
        return out;
    }
    readonly property var shownGames: {
        const out = [];
        for (const g of root.recentGames) {
            if (!g) continue;
            if (root.sourceFilter === "fav" && !g.fav) continue;
            if (root.sourceFilter !== "all" && root.sourceFilter !== "fav" && g.source !== root.sourceFilter) continue;
            if (root.platformFilter && g.platform !== root.platformFilter) continue;
            out.push(g);
        }
        return out;
    }

    /// Under a game's name: when it was played, or what runs it, or what is wrong with it.
    function stateText(g): string {
        if (g?.missing)
            return Translation.tr("Files not found");
        if (Number(g?.last || 0) > 0)
            return `${Translation.tr("played")} ${Fmt.fmtAgo(g.last)}`;
        if (g?.source === "emu" && !g.runner)
            return Translation.tr("No emulator installed");
        return String(g?.runner || "");
    }
    function coverUrl(path: string): string {
        return path ? "file://" + path.split("/").map(encodeURIComponent).join("/") : "";
    }
    /// Its size is not known for every launcher.
    function amountText(g): string {
        return Number(g?.playtime || 0) > 0 ? root.fmtPlaytime(g.playtime) : Number(g?.size || 0) > 0 ? Fmt.fmtSize(g.size, 0) : "";
    }

    function fmtPlaytime(mins: int): string {
        const m = Math.max(0, Math.round(Number(mins || 0)));
        if (m >= 60)
            return `${Math.round(m / 60)} h`;
        return `${m} min`;
    }

    function openAddMenu(anchorItem: Item): void {
        if (!root.menuHost || !anchorItem)
            return;
        const g1 = [
            { icon: "sync", label: Translation.tr("Import from Steam & ROMs"), onClick: () => root.scanLibrary() }
        ];
        if (root.store.hiddenGames.length > 0)
            g1.push({ icon: "restore", label: Translation.tr("Bring back removed games"), onClick: () => { root.store.restoreGames(); root.scanLibrary(); } });
        const g2 = [
            {
                icon: "terminal",
                label: Translation.tr("Add executable…"),
                onClick: () => {
                    root.sheetKind = "exe";
                    root.draftPath = "";
                    root.draftTitle = "";
                    root.draftPlatform = "PC";
                    root.draftRunner = "Native";
                    root.draftLaunch = "gamemoderun %command%";
                    root.draftHue = "blue";
                }
            },
            {
                icon: "stadia_controller",
                label: Translation.tr("Add emulator / ROM game…"),
                onClick: () => {
                    root.sheetKind = "emu";
                    root.draftPath = "";
                    root.draftTitle = "";
                    root.draftPlatform = "Switch";
                    root.draftRunner = "citron";
                    root.draftLaunch = "";
                    root.draftHue = "amber";
                }
            }
        ];
        root.menuHost.openAtItem(anchorItem, [g1, g2], { width: 260, align: "right" });
    }

    function commitAddGame(): void {
        const typed = root.draftPath.trim().replace(/^(['"])(.*)\1$/, "$2");
        const p = typed.startsWith("file://") ? decodeURIComponent(typed.slice(7)) : typed.replace(/^~(?=\/)/, Quickshell.env("HOME"));
        const t = root.draftTitle.trim() || (p ? p.slice(p.lastIndexOf("/") + 1).replace(/\.[^.]+$/, "") : "");
        if (!t) {
            root.store.showToast(Translation.tr("Enter a game title or file path"), "info", "", null);
            return;
        }
        const slash = p.lastIndexOf("/");
        const folder = slash > 0 ? p.slice(0, slash) : "";
        root.store.addGame({
            id: `${root.sheetKind}:${Date.now().toString(36)}`,
            title: t,
            source: root.sheetKind,
            platform: root.draftPlatform || "PC",
            runner: root.draftRunner || (root.sheetKind === "emu" ? "RetroArch" : "Native"),
            launch: root.draftLaunch || "",
            file: p,
            folder: folder,
            size: 0,
            playtime: 0,
            last: Date.now(),
            hue: root.draftHue || "violet",
            genre: root.sheetKind === "emu" ? `${root.draftPlatform} ROM` : "Executable",
            fav: false
        });
        root.sheetKind = "";
        root.store.showToast(Translation.tr("Added %1 to library").arg(t), "sports_esports", "", null);
    }

    function scanLibrary(): void {
        if (discoverProc.running)
            return;
        root.scanning = true;
        discoverProc.command = ["python3", `${Directories.scriptPath}/filemanager/games_helper.py`, "discover"];
        discoverProc.running = true;
    }

    function launchGame(g): void {
        if (!g) return;
        root.store.launchGame(g);
    }

    Component.onCompleted: root.scanLibrary()

    Process {
        id: discoverProc
        stdout: SplitParser {
            onRead: line => root.take(line)
        }
        onExited: root.scanning = false
    }
    /// The library first, then the covers that were looked for elsewhere.
    function take(line: string): void {
        let parsed = null;
        try { parsed = JSON.parse(line); } catch (e) {}
        if (parsed?.ok) {
            if (parsed.covers)
                root.store.setGameCovers(parsed.covers);
            if (parsed.games) {
                root.steamUser = String(parsed.steamUser || "");
                root.tools = parsed.tools ?? {};
                const added = root.store.mergeImportedGames(parsed.games, parsed.reach);
                if (added > 0)
                    root.store.showToast(Translation.tr("Discovered %1 new %2").arg(added).arg(added === 1 ? Translation.tr("game") : Translation.tr("games")), "sports_esports", "", null);
            }
        }
    }

    // Typographic + Real Cover Art M3E Game Cover Card (with bottom blur gradient shader)
    component GameCoverCard: Item {
        id: cov
        required property var game
        property bool compact: false
        property bool selected: false
        signal clicked()
        signal playRequested()

        readonly property var hue: FileManagerStyle.hueTokens(String(game?.hue || "violet"))
        readonly property string coverPath: String(game?.cover || "")
        readonly property bool hasCover: coverPath.length > 0 && rawCoverImg.status === Image.Ready
        readonly property color fgText: hasCover ? "#ffffff" : hue.onContainer
        readonly property color pillBg: hasCover ? Qt.rgba(0, 0, 0, 0.52) : Qt.alpha(hue.onContainer, 0.14)
        readonly property real cardRadius: Math.round((cov.selected ? 32 : 24) * Appearance.rounding.scale)
        readonly property int voiceIdx: {
            const t = String(game?.title || "");
            let h = 7;
            for (let i = 0; i < t.length; i++) h = ((h * 31) + t.charCodeAt(i)) >>> 0;
            return h % 5;
        }
        readonly property string initialLetter: {
            const cleaned = String(game?.title || "G").replace(/[^A-Za-z0-9]/g, "");
            return cleaned.length > 0 ? cleaned[0].toUpperCase() : "G";
        }

        ClippingRectangle {
            id: covBg
            anchors.fill: parent
            radius: cov.cardRadius
            color: cov.hue.container

            Behavior on radius {
                enabled: !Appearance.reducedMotion
                NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
            }

            // Real game cover art (hardware-clipped to cardRadius by ClippingRectangle)
            Image {
                id: rawCoverImg
                anchors.fill: parent
                opacity: cov.hasCover ? 1 : 0
                Behavior on opacity {
                    enabled: !FileManagerStyle.reducedMotion
                    NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
                }
                source: root.coverUrl(cov.coverPath)
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: 320
                sourceSize.height: 440
                asynchronous: true
                cache: false
                mipmap: false
            }

            // Lightweight quantized texture for bottom progressive blur shader (avoids cyclic FBO)
            Image {
                id: blurSourceImg
                anchors.fill: parent
                visible: false
                source: root.coverUrl(cov.coverPath)
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: 96
                sourceSize.height: 128
                asynchronous: true
                cache: false
            }

            // Progressive bottom blur mask (transparent at top -> opaque at bottom)
            Rectangle {
                id: bottomBlurMask
                anchors.fill: parent
                visible: false
                layer.enabled: cov.hasCover
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#00000000" }
                    GradientStop { position: 0.44; color: "#00000000" }
                    GradientStop { position: 0.72; color: "#d8ffffff" }
                    GradientStop { position: 1.0; color: "#ffffffff" }
                }
            }

            // Progressive bottom blur gradient shader (QtQuick.Effects.MultiEffect)
            MultiEffect {
                anchors.fill: parent
                visible: cov.hasCover && blurSourceImg.status === Image.Ready
                source: blurSourceImg
                blurEnabled: true
                blur: 1.0
                blurMax: 32
                maskEnabled: true
                maskSource: bottomBlurMask
            }

            // Smooth dark gradient scrim over blurred bottom for crisp white text contrast
            Rectangle {
                anchors.fill: parent
                visible: cov.hasCover
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.16) }
                    GradientStop { position: 0.36; color: Qt.rgba(0, 0, 0, 0.02) }
                    GradientStop { position: 0.62; color: Qt.rgba(0, 0, 0, 0.56) }
                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.90) }
                }
            }

            // Giant faint watermark letter (fallback when no cover image)
            StyledText {
                visible: !cov.hasCover
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: -6
                anchors.bottomMargin: -22
                text: cov.initialLetter
                font.family: FileManagerStyle.fontTitle
                font.pixelSize: cov.compact ? 96 : 152
                font.weight: Font.Black
                color: cov.hue.onContainer
                opacity: 0.10
            }

            MouseArea {
                id: covMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: cov.clicked()
                onDoubleClicked: cov.playRequested()
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: cov.compact ? 10 : 14
                spacing: 6

                // Top badges
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        width: cov.compact ? 22 : 28
                        height: cov.compact ? 22 : 28
                        radius: width / 2
                        color: cov.pillBg
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: root._sourceIcon(String(cov.game?.source ?? ""))
                            iconSize: cov.compact ? 13 : 16
                            color: cov.fgText
                        }
                    }

                    Rectangle {
                        implicitHeight: 20
                        implicitWidth: platLbl.implicitWidth + 14
                        radius: 10
                        color: cov.pillBg
                        StyledText {
                            id: platLbl
                            anchors.centerIn: parent
                            text: String(cov.game?.platform || "PC")
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: cov.fgText
                        }
                    }

                    Item { Layout.fillWidth: true }

                    MaterialSymbol {
                        visible: !!cov.game?.fav && !cov.selected
                        text: "favorite"
                        iconSize: 16
                        color: cov.fgText
                    }
                }

                Item { Layout.fillHeight: true }

                // Expressive variable-axis game title
                StyledText {
                    Layout.fillWidth: true
                    text: String(cov.game?.title || "")
                    maximumLineCount: 3
                    wrapMode: Text.WordWrap
                    elide: Text.ElideRight
                    lineHeight: 0.96
                    font.family: FileManagerStyle.fontTitle
                    font.pixelSize: cov.compact ? 14 : (cov.voiceIdx === 0 ? 18 : 21)
                    font.weight: cov.voiceIdx === 2 ? Font.Normal : Font.Black
                    font.italic: cov.voiceIdx === 2
                    font.variableAxes: cov.voiceIdx === 1 ? FileManagerStyle.axesCondensed : (cov.voiceIdx === 0 ? FileManagerStyle.axesWide : FileManagerStyle.axesDisplay)
                    color: cov.fgText
                }

                // Footer: Playtime (or size if 0) + played ago + hover morph Play button
                RowLayout {
                    visible: !cov.compact
                    Layout.fillWidth: true
                    spacing: 6

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            visible: text.length > 0
                            text: root.amountText(cov.game)
                            font.family: FileManagerStyle.fontMain
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDigits
                            color: cov.fgText
                        }
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: root.stateText(cov.game)
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: cov.fgText
                            opacity: 0.85
                        }
                    }

                    RippleButton {
                        id: cardPlayBtn
                        visible: covMa.containsMouse || cardPlayBtn.hovered || cov.selected
                        implicitWidth: 42
                        implicitHeight: 42
                        width: 42
                        height: 42
                        buttonRadius: (covMa.containsMouse || cardPlayBtn.hovered) ? 14 : 21
                        padding: 0
                        colBackground: cov.hasCover ? FileManagerStyle.colPrimary : cov.hue.onContainer
                        colBackgroundHover: cov.hasCover ? FileManagerStyle.colPrimaryHover : Qt.alpha(cov.hue.onContainer, 0.88)
                        onClicked: cov.playRequested()
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "play_arrow"; iconSize: 22; color: cov.hasCover ? FileManagerStyle.colOnPrimary : cov.hue.container }
                    }
                }
            }

            // Selected checkmark badge (top-right)
            Rectangle {
                visible: cov.selected
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 10
                width: 24
                height: 24
                radius: 12
                color: cov.hasCover ? FileManagerStyle.colPrimary : cov.hue.onContainer
                MaterialSymbol { anchors.centerIn: parent; text: "check"; iconSize: 15; color: cov.hasCover ? FileManagerStyle.colOnPrimary : cov.hue.container }
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ── Main scrollable Games canvas ────────────────────────────────
        Flickable {
            id: gamesFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: gamesCol.implicitHeight + 80
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            TouchpadScrollHandler { flickable: gamesFlick }
            ScrollBar.vertical: StyledScrollBar {}

            ColumnLayout {
                id: gamesCol
                width: gamesFlick.width
                spacing: 0

                // Header
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 28
                    Layout.rightMargin: 28
                    Layout.topMargin: 24
                    spacing: 12

                    ColumnLayout {
                        spacing: 2
                        StyledText {
                            text: `${Translation.tr("LIBRARY")} · ${root.games.length} ${Translation.tr("GAMES")} · ${Fmt.fmtSize(root.totalBytes, 0)}`
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesCaption
                            color: FileManagerStyle.colSubtext
                        }
                        StyledText {
                            text: Translation.tr("Games")
                            font.family: FileManagerStyle.fontTitle
                            font.pixelSize: 40
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDisplay
                            color: FileManagerStyle.colOnSurface
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Steam account status pill (aligned flush-right with Add game button)
                    Rectangle {
                        visible: root.steamUser.length > 0
                        Layout.alignment: Qt.AlignVCenter
                        implicitHeight: 38
                        implicitWidth: stUserRow.implicitWidth + 24
                        radius: 19
                        color: FileManagerStyle.colSurfaceContainer

                        Row {
                            id: stUserRow
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "cloud"; iconSize: 16; color: FileManagerStyle.colPrimary }
                            StyledText { anchors.verticalCenter: parent.verticalCenter; text: `${root.steamUser} · Steam`; font.pixelSize: 12; font.weight: Font.DemiBold; color: FileManagerStyle.colOnSurfaceVariant }
                        }
                    }

                    // "+ Add game ▾" primary button (Games.tsx:150-170)
                    RippleButton {
                        id: addGameBtn
                        Layout.alignment: Qt.AlignVCenter
                        implicitHeight: 46
                        implicitWidth: Math.ceil(addGameRow.implicitWidth) + 34
                        width: implicitWidth
                        height: implicitHeight
                        buttonRadius: 18
                        padding: 0
                        colBackground: FileManagerStyle.colPrimary
                        colBackgroundHover: FileManagerStyle.colPrimaryHover
                        onClicked: root.openAddMenu(addGameBtn)

                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                id: addGameRow
                                anchors.centerIn: parent
                                spacing: 8
                                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: root.scanning ? "sync" : "library_add"; iconSize: 20; color: FileManagerStyle.colOnPrimary }
                                StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.scanning ? Translation.tr("Scanning…") : Translation.tr("Add game"); font.pixelSize: 14; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesRound; color: FileManagerStyle.colOnPrimary }
                                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "keyboard_arrow_down"; iconSize: 18; color: FileManagerStyle.colOnPrimary }
                            }
                        }
                    }
                }

                // Empty state when no Steam/ROMs found yet
                M3EEmptyState {
                    visible: root.games.length === 0 && !root.scanning
                    Layout.fillWidth: true
                    Layout.topMargin: 48
                    shape: MaterialShape.Shape.Cookie6Sided
                    icon: "sports_esports"
                    title: Translation.tr("No games discovered yet")
                    subtitle: Translation.tr("Install Steam games, place ROMs in ~/ROMs or ~/Games, or click Add game to register any executable.")
                    actionLabel: Translation.tr("Scan library")
                    actionIcon: "sync"
                    onActionTriggered: root.scanLibrary()
                }

                // Hero row: Continue playing + Recently played (Games.tsx:200-256)
                GridLayout {
                    visible: !!root.heroGame
                    Layout.fillWidth: true
                    Layout.leftMargin: 28
                    Layout.rightMargin: 28
                    Layout.topMargin: 20
                    columns: gamesFlick.width >= 900 ? 2 : 1
                    columnSpacing: 12
                    rowSpacing: 12

                    // Continue playing card
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredWidth: gamesFlick.width >= 900 ? Math.round((gamesFlick.width - 68) * 0.58) : (gamesFlick.width - 56)
                        implicitHeight: 236
                        radius: Math.round(28 * Appearance.rounding.scale)
                        color: FileManagerStyle.colSurfaceContainer

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 18

                            GameCoverCard {
                                Layout.preferredWidth: 152
                                Layout.fillHeight: true
                                game: root.heroGame
                                selected: root.store?.gameSel === root.heroGame?.id
                                onClicked: if (root.heroGame) root.store.selectGame(root.heroGame.id)
                                onPlayRequested: root.launchGame(root.heroGame)
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4

                                StyledText { text: Translation.tr("CONTINUE PLAYING"); font.pixelSize: 11; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: FileManagerStyle.colSubtext }
                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: String(root.heroGame?.title || "")
                                    font.family: FileManagerStyle.fontTitle
                                    font.pixelSize: 28
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnSurface
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: {
                                        const g = root.heroGame;
                                        if (!g) return "";
                                        const pt = Number(g.playtime || 0) > 0
                                            ? `${root.fmtPlaytime(g.playtime)} ${Translation.tr("total")}`
                                            : root.amountText(g);
                                        const when = Number(g.last || 0) > 0 && !g.missing ? `${Translation.tr("last played")} ${Fmt.fmtAgo(g.last)}` : root.stateText(g);
                                        return [g.genre || g.platform, when, pt].filter((x, i, all) => x && all.indexOf(x) === i).join(" · ");
                                    }
                                    font.pixelSize: 13
                                    color: FileManagerStyle.colSubtext
                                }

                                Item { Layout.fillHeight: true }

                                RippleButton {
                                    implicitHeight: 52
                                    implicitWidth: Math.ceil(playHeroRow.implicitWidth) + 46
                                    width: implicitWidth
                                    height: implicitHeight
                                    buttonRadius: 26
                                    padding: 0
                                    colBackground: FileManagerStyle.colPrimary
                                    colBackgroundHover: FileManagerStyle.colPrimaryHover
                                    onClicked: root.launchGame(root.heroGame)
                                    contentItem: Item {
                                        anchors.fill: parent
                                        Row {
                                            id: playHeroRow
                                            anchors.centerIn: parent
                                            spacing: 8
                                            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "play_arrow"; iconSize: 24; color: FileManagerStyle.colOnPrimary }
                                            StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Play"); font.pixelSize: 16; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesRound; color: FileManagerStyle.colOnPrimary }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Recently played list
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredWidth: gamesFlick.width >= 900 ? Math.round((gamesFlick.width - 68) * 0.42) : (gamesFlick.width - 56)
                        implicitHeight: 236
                        radius: Math.round(28 * Appearance.rounding.scale)
                        color: FileManagerStyle.colSurfaceContainer

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 4

                            StyledText {
                                Layout.leftMargin: 6
                                Layout.bottomMargin: 4
                                text: Translation.tr("Recently played")
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesRound
                                color: FileManagerStyle.colOnSurface
                            }

                            Repeater {
                                model: root.recentGames.slice(1, 5)
                                delegate: RippleButton {
                                    id: recBtn
                                    required property var modelData
                                    readonly property var h: FileManagerStyle.hueTokens(String(modelData.hue || "blue"))
                                    Layout.fillWidth: true
                                    implicitHeight: 42
                                    buttonRadius: 16
                                    padding: 0
                                    colBackground: root.store?.gameSel === modelData.id ? FileManagerStyle.colSurfaceHigh : "transparent"
                                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                                    onClicked: root.store.selectGame(String(modelData.id))

                                    contentItem: Item {
                                        anchors.fill: parent
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 6
                                            anchors.rightMargin: 10
                                            spacing: 10

                                            Rectangle {
                                                width: 36
                                                height: 36
                                                radius: 12
                                                color: recBtn.h.container
                                                MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: root._sourceIcon(String(recBtn.modelData.source ?? ""))
                                                    iconSize: 18
                                                    color: recBtn.h.onContainer
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 0
                                                StyledText { Layout.fillWidth: true; elide: Text.ElideRight; text: String(recBtn.modelData.title || ""); font.pixelSize: 13; font.weight: Font.DemiBold; color: FileManagerStyle.colOnSurface }
                                                StyledText { Layout.fillWidth: true; elide: Text.ElideRight; text: [recBtn.modelData.platform, root.stateText(recBtn.modelData)].filter(Boolean).join(" · "); font.pixelSize: 11; color: FileManagerStyle.colSubtext }
                                            }

                                            StyledText {
                                                text: root.amountText(recBtn.modelData)
                                                font.pixelSize: 18
                                                font.weight: Font.Bold
                                                font.variableAxes: FileManagerStyle.axesDigits
                                                color: FileManagerStyle.colOnSurfaceVariant
                                            }
                                        }
                                    }
                                }
                            }

                            Item { Layout.fillHeight: true }
                        }
                    }
                }

                // Filter chips (dashed outline when unselected, filled when selected — matching ui.tsx:Chip)
                Flow {
                    visible: root.games.length > 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 28
                    Layout.rightMargin: 28
                    Layout.topMargin: 22
                    spacing: 8

                    Repeater {
                        model: {
                            const list = [
                                { k: "all", l: Translation.tr("All"), i: "apps" },
                                { k: "steam", l: "Steam", i: "cloud" }
                            ];
                            const has = s => (root.games ?? []).some(g => g.source === s);
                            if (root.tools?.heroic || has("heroic"))
                                list.push({ k: "heroic", l: "Heroic", i: "shield" });
                            if (root.tools?.lutris || has("lutris"))
                                list.push({ k: "lutris", l: "Lutris", i: "sports_esports" });
                            if (root.tools?.omikuji || has("omikuji"))
                                list.push({ k: "omikuji", l: "Omikuji", i: "auto_awesome" });
                            list.push({ k: "exe", l: Translation.tr("Executables"), i: "terminal" });
                            list.push({ k: "emu", l: Translation.tr("Emulators"), i: "stadia_controller" });
                            list.push({ k: "fav", l: Translation.tr("Favorites"), i: "favorite" });
                            return list;
                        }
                        delegate: Item {
                            id: srcChipWrap
                            required property var modelData
                            readonly property bool sel: root.sourceFilter === modelData.k
                            implicitHeight: 34
                            implicitWidth: Math.ceil(scRow.implicitWidth) + 26
                            width: implicitWidth
                            height: implicitHeight

                            DashedBorder {
                                visible: !srcChipWrap.sel
                                anchors.fill: parent
                                radius: 17
                                borderWidth: 1
                                color: Qt.alpha(FileManagerStyle.colOutline, 0.55)
                            }

                            RippleButton {
                                anchors.fill: parent
                                buttonRadius: srcChipWrap.sel ? 12 : 17
                                padding: 0
                                colBackground: srcChipWrap.sel ? FileManagerStyle.colSecondaryContainer : "transparent"
                                colBackgroundHover: srcChipWrap.sel ? FileManagerStyle.colSecondaryContainerHover : Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                                onClicked: root.sourceFilter = srcChipWrap.modelData.k

                                contentItem: Item {
                                    anchors.fill: parent
                                    Row {
                                        id: scRow
                                        anchors.centerIn: parent
                                        spacing: 6
                                        MaterialSymbol {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: srcChipWrap.sel ? "check" : srcChipWrap.modelData.i
                                            iconSize: 16
                                            color: srcChipWrap.sel ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurfaceVariant
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: srcChipWrap.modelData.l
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            color: srcChipWrap.sel ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Subtle vertical divider
                    Rectangle {
                        visible: root.platforms.length > 0
                        width: 2
                        height: 22
                        radius: 1
                        y: 6
                        color: Qt.alpha(FileManagerStyle.colOnSurface, 0.12)
                    }

                    Repeater {
                        model: root.platforms
                        delegate: Item {
                            id: platChipWrap
                            required property var modelData
                            readonly property bool sel: root.platformFilter === String(modelData)
                            implicitHeight: 34
                            implicitWidth: Math.ceil(pcRow.implicitWidth) + 24
                            width: implicitWidth
                            height: implicitHeight

                            DashedBorder {
                                visible: !platChipWrap.sel
                                anchors.fill: parent
                                radius: 17
                                borderWidth: 1
                                color: Qt.alpha(FileManagerStyle.colOutline, 0.55)
                            }

                            RippleButton {
                                anchors.fill: parent
                                buttonRadius: platChipWrap.sel ? 12 : 17
                                padding: 0
                                colBackground: platChipWrap.sel ? FileManagerStyle.colPrimaryContainer : "transparent"
                                colBackgroundHover: platChipWrap.sel ? FileManagerStyle.colPrimaryContainerHover : Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                                onClicked: root.platformFilter = platChipWrap.sel ? "" : String(platChipWrap.modelData)

                                contentItem: Item {
                                    anchors.fill: parent
                                    Row {
                                        id: pcRow
                                        anchors.centerIn: parent
                                        spacing: 5
                                        MaterialSymbol {
                                            visible: platChipWrap.sel
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "check"
                                            iconSize: 15
                                            color: FileManagerStyle.colOnPrimaryContainer
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: String(platChipWrap.modelData)
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            color: platChipWrap.sel ? FileManagerStyle.colOnPrimaryContainer : FileManagerStyle.colOnSurface
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Cover Grid (3:4 aspect ratio cards). Placed by index: a layout keeps the order its
                // children were made in, and games come, go and change places.
                Item {
                    id: coverGrid
                    readonly property int columns: Math.max(2, Math.floor(width / 184))
                    readonly property real cellWidth: (width + 12) / columns
                    readonly property real cardHeight: Math.round(Math.max(170, cellWidth - 12) * 1.28)
                    visible: root.shownGames.length > 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 28
                    Layout.rightMargin: 28
                    Layout.topMargin: 16
                    implicitHeight: Math.ceil(root.shownGames.length / columns) * (cardHeight + 12) - 12

                    Repeater {
                        model: ScriptModel { values: root.shownGames; objectProp: "id" }
                        delegate: GameCoverCard {
                            id: gTile
                            required property var modelData
                            required property int index
                            property bool placed: false
                            x: index % coverGrid.columns * coverGrid.cellWidth
                            y: Math.floor(index / coverGrid.columns) * (coverGrid.cardHeight + 12)
                            width: coverGrid.cellWidth - 12
                            height: coverGrid.cardHeight
                            opacity: placed ? 1 : 0
                            scale: placed ? 1 : 0.92
                            game: gTile.modelData
                            selected: root.store?.gameSel === gTile.modelData.id
                            onClicked: root.store.selectGame(root.store?.gameSel === gTile.modelData.id ? "" : String(gTile.modelData.id))
                            onPlayRequested: root.launchGame(gTile.modelData)
                            Component.onCompleted: placed = true

                            Behavior on opacity {
                                enabled: !FileManagerStyle.reducedMotion
                                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                            }
                            Behavior on scale {
                                enabled: !FileManagerStyle.reducedMotion
                                animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                            }
                            Behavior on x {
                                enabled: !FileManagerStyle.reducedMotion && gTile.placed && !gridResize.running
                                animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                            }
                            Behavior on y {
                                enabled: !FileManagerStyle.reducedMotion && gTile.placed && !gridResize.running
                                animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                            }
                        }
                    }
                    // The cards follow the window as it is resized, and only glide when the games change.
                    onWidthChanged: gridResize.restart()
                    Timer { id: gridResize; interval: 200 }
                }
            }
        }

        // ── Slide-out Add Game Sheet (400px, Games.tsx:287-360) ─────────
        Rectangle {
            visible: root.sheetKind.length > 0
            Layout.fillHeight: true
            Layout.preferredWidth: root.sheetKind.length > 0 ? 380 : 0
            Layout.margins: 12
            Layout.leftMargin: 0
            radius: Math.round(28 * Appearance.rounding.scale)
            color: FileManagerStyle.colSurfaceContainer

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        Layout.fillWidth: true
                        text: root.sheetKind === "emu" ? Translation.tr("Add emulator game") : Translation.tr("Add executable")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 22
                        font.weight: Font.Bold
                        color: FileManagerStyle.colOnSurface
                    }
                    RippleButton {
                        implicitWidth: 34
                        implicitHeight: 34
                        buttonRadius: 17
                        colBackground: "transparent"
                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.1)
                        onClicked: root.sheetKind = ""
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 18; color: FileManagerStyle.colOnSurfaceVariant }
                    }
                }

                StyledText { text: Translation.tr("FILE PATH (EXECUTABLE OR ROM)"); font.pixelSize: 10; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: FileManagerStyle.colSubtext }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 42
                    radius: 14
                    color: FileManagerStyle.colSurfaceHigh
                    TextInput {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        verticalAlignment: Text.AlignVCenter
                        text: root.draftPath
                        onTextChanged: root.draftPath = text
                        font.family: FileManagerStyle.fontMain
                        font.pixelSize: 13
                        color: FileManagerStyle.colOnSurface
                        clip: true
                    }
                }

                StyledText { text: Translation.tr("TITLE"); font.pixelSize: 10; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: FileManagerStyle.colSubtext }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 42
                    radius: 14
                    color: FileManagerStyle.colSurfaceHigh
                    TextInput {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        verticalAlignment: Text.AlignVCenter
                        text: root.draftTitle
                        onTextChanged: root.draftTitle = text
                        font.family: FileManagerStyle.fontMain
                        font.pixelSize: 13
                        color: FileManagerStyle.colOnSurface
                        clip: true
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        StyledText { text: Translation.tr("PLATFORM"); font.pixelSize: 10; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: FileManagerStyle.colSubtext }
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: 14
                            color: FileManagerStyle.colSurfaceHigh
                            TextInput {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                verticalAlignment: Text.AlignVCenter
                                text: root.draftPlatform
                                onTextChanged: root.draftPlatform = text
                                font.family: FileManagerStyle.fontMain
                                font.pixelSize: 13
                                color: FileManagerStyle.colOnSurface
                                clip: true
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        StyledText { text: root.sheetKind === "emu" ? Translation.tr("EMULATOR") : Translation.tr("RUNNER"); font.pixelSize: 10; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: FileManagerStyle.colSubtext }
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: 14
                            color: FileManagerStyle.colSurfaceHigh
                            TextInput {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                verticalAlignment: Text.AlignVCenter
                                text: root.draftRunner
                                onTextChanged: root.draftRunner = text
                                font.family: FileManagerStyle.fontMain
                                font.pixelSize: 13
                                color: FileManagerStyle.colOnSurface
                                clip: true
                            }
                        }
                    }
                }

                StyledText { text: Translation.tr("LAUNCH OPTIONS"); font.pixelSize: 10; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: FileManagerStyle.colSubtext }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 40
                    radius: 14
                    color: FileManagerStyle.colSurfaceHigh
                    TextInput {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        verticalAlignment: Text.AlignVCenter
                        text: root.draftLaunch
                        onTextChanged: root.draftLaunch = text
                        font.family: FileManagerStyle.fontMain
                        font.pixelSize: 12
                        color: FileManagerStyle.colOnSurface
                        clip: true
                    }
                }

                StyledText { text: Translation.tr("COVER COLOR"); font.pixelSize: 10; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: FileManagerStyle.colSubtext }
                Row {
                    spacing: 8
                    Repeater {
                        model: ["primary", "tertiary", "blue", "violet", "rose", "amber"]
                        delegate: RippleButton {
                            id: hueSw
                            required property var modelData
                            readonly property var ht: FileManagerStyle.hueTokens(String(modelData))
                            implicitWidth: 32
                            implicitHeight: 32
                            buttonRadius: root.draftHue === String(modelData) ? 10 : 16
                            colBackground: ht.container
                            colBackgroundHover: ht.container
                            onClicked: root.draftHue = String(hueSw.modelData)
                            contentItem: MaterialSymbol {
                                visible: root.draftHue === String(hueSw.modelData)
                                anchors.centerIn: parent
                                text: "check"
                                iconSize: 16
                                color: hueSw.ht.onContainer
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                RippleButton {
                    Layout.fillWidth: true
                    implicitHeight: 46
                    buttonRadius: 23
                    colBackground: FileManagerStyle.colPrimary
                    colBackgroundHover: FileManagerStyle.colPrimaryHover
                    onClicked: root.commitAddGame()
                    contentItem: Item {
                        anchors.fill: parent
                        StyledText { anchors.centerIn: parent; text: Translation.tr("Add to library"); font.pixelSize: 14; font.weight: Font.Bold; color: FileManagerStyle.colOnPrimary }
                    }
                }
            }
        }
    }
}
