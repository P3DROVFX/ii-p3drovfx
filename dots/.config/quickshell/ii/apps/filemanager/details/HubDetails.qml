pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Contextual Details views for Workspaces, Rules, and Games (Details.tsx:Hubs).
 * Hosted lazily inside DetailsPanel's Loader so hidden details consume 0 RAM.
 */
ColumnLayout {
    id: root

    required property var store
    required property string hubKind      // "workspaces" | "rules" | "games"

    spacing: 0

    // ── WORKSPACES DETAILS ──────────────────────────────────────────────
    ColumnLayout {
        id: wsCol
        visible: root.hubKind === "workspaces"
        Layout.fillWidth: true
        spacing: 0

        readonly property var wsList: root.store?.workspaces ?? []
        readonly property var selWs: {
            const sid = String(root.store?.wsSel ?? "");
            for (let i = 0; i < wsList.length; i++)
                if (wsList[i] && wsList[i].id === sid) return wsList[i];
            return null;
        }
        readonly property var hue: FileManagerStyle.hueTokens(String(selWs?.hue ?? "blue"))

        // Overview mode
        Rectangle {
            visible: !wsCol.selWs
            Layout.fillWidth: true
            implicitHeight: wsOvCol.implicitHeight + 40
            radius: Math.round(28 * Appearance.rounding.scale)
            color: FileManagerStyle.colSurfaceHighest

            ColumnLayout {
                id: wsOvCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 20
                spacing: 4

                StyledText { text: Translation.tr("WORKSPACES"); font.pixelSize: 11; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: FileManagerStyle.colSubtext }
                StyledText { text: String(wsCol.wsList.length); font.pixelSize: 64; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesDigits; color: FileManagerStyle.colOnSurface }
                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: Translation.tr("Linked files stay in their original folders.")
                    font.pixelSize: 13
                    color: FileManagerStyle.colSubtext
                }
            }
        }

        // Selected workspace progress card
        Rectangle {
            id: wsProgressCard
            visible: !!wsCol.selWs
            Layout.fillWidth: true
            implicitHeight: wsSelCol.implicitHeight + 40
            radius: Math.round(28 * Appearance.rounding.scale)
            color: wsCol.hue.container

            readonly property int totalCards: {
                let c = 0;
                const cols = wsCol.selWs?.columns ?? [];
                for (let i = 0; i < cols.length; i++) c += (cols[i]?.cards ?? []).length;
                return c;
            }
            readonly property int doneCards: {
                let d = 0;
                const cols = wsCol.selWs?.columns ?? [];
                for (let i = 0; i < cols.length; i++) {
                    const cs = cols[i]?.cards ?? [];
                    for (let j = 0; j < cs.length; j++) if (cs[j]?.done) d++;
                }
                return d;
            }

            ColumnLayout {
                id: wsSelCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 20
                spacing: 4

                StyledText { text: Translation.tr("PROGRESS"); font.pixelSize: 11; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: wsCol.hue.onContainer; opacity: 0.75 }
                StyledText {
                    text: `${wsProgressCard.totalCards > 0 ? Math.round((wsProgressCard.doneCards / wsProgressCard.totalCards) * 100) : 0}%`
                    font.pixelSize: 68
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: wsCol.hue.onContainer
                }
                StyledText {
                    text: `${wsProgressCard.doneCards} ${Translation.tr("of")} ${wsProgressCard.totalCards} ${Translation.tr("cards done")}`
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: wsCol.hue.onContainer
                }
            }
        }

        RippleButton {
            visible: !!wsCol.selWs
            Layout.fillWidth: true
            Layout.topMargin: 14
            implicitHeight: 44
            buttonRadius: 22
            colBackground: FileManagerStyle.colPrimaryContainer
            colBackgroundHover: FileManagerStyle.colPrimaryContainerHover
            onClicked: if (wsCol.selWs) root.store.openWorkspaceFoldersInTabs(wsCol.selWs.id)
            contentItem: Row {
                anchors.centerIn: parent
                spacing: 8
                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "tab"; iconSize: 18; color: FileManagerStyle.colOnPrimaryContainer }
                StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Open folders in tabs"); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnPrimaryContainer }
            }
        }

        // Export workspace .zip CTA (always visible when a workspace is open, matching Details.tsx)
        Item {
            visible: !!wsCol.selWs
            Layout.fillWidth: true
            Layout.topMargin: 10
            implicitHeight: 44

            DashedBorder {
                anchors.fill: parent
                radius: 22
                borderWidth: 1
                color: Qt.alpha(FileManagerStyle.colOutline, 0.55)
            }

            RippleButton {
                anchors.fill: parent
                buttonRadius: 22
                colBackground: "transparent"
                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                onClicked: {
                    const ws = wsCol.selWs;
                    if (!ws) return;
                    if (!(ws.items?.length > 0)) {
                        root.store.showToast(Translation.tr("Link at least one file before exporting"), "info", "", null);
                        return;
                    }
                    const dest = `${FileManagerService.homeDir || "/tmp"}/${String(ws.name || "workspace").replace(/[^a-zA-Z0-9_-]/g, "_")}.zip`;
                    FileManagerService.compressItems(ws.items, dest, res => {
                        root.store.showToast(
                            res && res.ok ? Translation.tr("Exported %1").arg(dest) : Translation.tr("Export failed"),
                            "folder_zip", "", null
                        );
                    });
                }
                contentItem: Item {
                    anchors.fill: parent
                    Row {
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "folder_zip"; iconSize: 18; color: FileManagerStyle.colOnSurface }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Export workspace"); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnSurface }
                    }
                }
            }
        }
    }

    // ── RULES DETAILS ───────────────────────────────────────────────────
    ColumnLayout {
        id: rulesCol
        visible: root.hubKind === "rules"
        Layout.fillWidth: true
        spacing: 0

        readonly property var rules: root.store?.rules ?? []
        readonly property var selRule: {
            const sid = String(root.store?.ruleSel ?? "");
            for (let i = 0; i < rules.length; i++)
                if (rules[i] && rules[i].id === sid) return rules[i];
            return rules.length > 0 ? rules[0] : null;
        }
        readonly property var hue: FileManagerStyle.hueTokens(String(selRule?.hue ?? "violet"))

        Rectangle {
            visible: !!rulesCol.selRule
            Layout.fillWidth: true
            implicitHeight: rHeroCol.implicitHeight + 40
            radius: Math.round(28 * Appearance.rounding.scale)
            color: rulesCol.hue.container

            ColumnLayout {
                id: rHeroCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 20
                spacing: 4

                StyledText { text: Translation.tr("TODAY"); font.pixelSize: 11; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: rulesCol.hue.onContainer; opacity: 0.75 }
                StyledText { text: String(rulesCol.selRule?.runsToday ?? 0); font.pixelSize: 68; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesDigits; color: rulesCol.hue.onContainer }
                StyledText {
                    text: `${Translation.tr("runs")} · ${rulesCol.selRule?.total ?? 0} ${Translation.tr("files all-time")}`
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    color: rulesCol.hue.onContainer
                }
            }
        }

        DetailsSectionTitle {
            visible: !!rulesCol.selRule
            title: Translation.tr("History")
            trailing: String((rulesCol.selRule?.history ?? []).length)
        }

        StyledText {
            visible: !!rulesCol.selRule && (rulesCol.selRule?.history ?? []).length === 0
            text: Translation.tr("Hasn't run yet.")
            font.pixelSize: 13
            color: FileManagerStyle.colSubtext
        }

        ColumnLayout {
            visible: !!rulesCol.selRule && (rulesCol.selRule?.history ?? []).length > 0
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: (rulesCol.selRule?.history ?? []).slice(0, 8)
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        width: 30
                        height: 30
                        radius: 15
                        color: FileManagerStyle.colSurfaceHighest
                        MaterialSymbol { anchors.centerIn: parent; text: "check"; iconSize: 16; color: FileManagerStyle.colPrimary }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        StyledText { Layout.fillWidth: true; elide: Text.ElideRight; text: String(modelData.file || ""); font.pixelSize: 13; font.weight: Font.DemiBold; color: FileManagerStyle.colOnSurface }
                        StyledText { Layout.fillWidth: true; elide: Text.ElideRight; text: `${modelData.note || ""} · ${Fmt.fmtAgo(modelData.when)}`; font.pixelSize: 11; color: FileManagerStyle.colSubtext }
                    }
                }
            }
        }
    }

    // ── GAMES DETAILS (Details.tsx:GameDetails) ─────────────────────────
    ColumnLayout {
        id: gamesCol
        visible: root.hubKind === "games"
        Layout.fillWidth: true
        spacing: 0

        readonly property var games: root.store?.games ?? []
        readonly property var selGame: {
            const sid = String(root.store?.gameSel ?? "");
            for (let i = 0; i < games.length; i++)
                if (games[i] && games[i].id === sid) return games[i];
            return null;
        }
        readonly property var hue: FileManagerStyle.hueTokens(String(selGame?.hue ?? "violet"))
        readonly property int totalPlayMins: {
            let m = 0;
            for (let i = 0; i < games.length; i++)
                m += Number(games[i]?.playtime || 0);
            return m;
        }
        readonly property var mostPlayed: {
            const arr = (games ?? []).slice();
            arr.sort((a, b) => Number(b.playtime || 0) - Number(a.playtime || 0));
            return arr.slice(0, 6);
        }
        readonly property int maxPlayMins: mostPlayed.length > 0 ? Math.max(1, Number(mostPlayed[0]?.playtime || 1)) : 1

        function fmtPt(mins: int): string {
            const m = Math.max(0, Math.round(Number(mins || 0)));
            return m >= 60 ? `${Math.round(m / 60)} h` : `${m} min`;
        }

        function countSource(src: string): int {
            let n = 0;
            for (let i = 0; i < games.length; i++)
                if (games[i]?.source === src) n++;
            return n;
        }

        // Library overview (All-time playtime + Most played + Sources)
        ColumnLayout {
            visible: !gamesCol.selGame
            Layout.fillWidth: true
            spacing: 0

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: gOvCol.implicitHeight + 40
                radius: Math.round(28 * Appearance.rounding.scale)
                color: FileManagerStyle.colVioletContainer

                ColumnLayout {
                    id: gOvCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 20
                    spacing: 4

                    StyledText { text: Translation.tr("ALL-TIME PLAYTIME"); font.pixelSize: 11; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: FileManagerStyle.colOnVioletContainer; opacity: 0.78 }
                    StyledText { text: String(Math.round(gamesCol.totalPlayMins / 60)); font.pixelSize: 70; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesDigits; color: FileManagerStyle.colOnVioletContainer }
                    StyledText { text: `${Translation.tr("hours across")} ${gamesCol.games.length} ${Translation.tr("games")}`; font.pixelSize: 14; font.weight: Font.Bold; color: FileManagerStyle.colOnVioletContainer }
                }
            }

            DetailsSectionTitle {
                visible: gamesCol.mostPlayed.length > 0
                title: Translation.tr("Most played")
            }

            ColumnLayout {
                visible: gamesCol.mostPlayed.length > 0
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: gamesCol.mostPlayed
                    delegate: RippleButton {
                        id: mpRow
                        required property var modelData
                        required property int index
                        readonly property var h: FileManagerStyle.hueTokens(String(modelData.hue || "violet"))
                        Layout.fillWidth: true
                        implicitHeight: 42
                        buttonRadius: 14
                        padding: 0
                        colBackground: "transparent"
                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                        onClicked: root.store.selectGame(String(mpRow.modelData.id))

                        contentItem: Item {
                            anchors.fill: parent
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 4
                                anchors.rightMargin: 6
                                spacing: 10

                                StyledText {
                                    Layout.preferredWidth: 22
                                    horizontalAlignment: Text.AlignHCenter
                                    text: String(mpRow.index + 1)
                                    font.pixelSize: 20
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesDigits
                                    color: FileManagerStyle.colSubtext
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    RowLayout {
                                        Layout.fillWidth: true
                                        StyledText { Layout.fillWidth: true; elide: Text.ElideRight; text: String(mpRow.modelData.title || ""); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnSurface }
                                        StyledText {
                                            text: Number(mpRow.modelData.playtime || 0) > 0
                                                ? gamesCol.fmtPt(mpRow.modelData.playtime)
                                                : Fmt.fmtSize(mpRow.modelData.size || 0, 0)
                                            font.pixelSize: 12
                                            font.variableAxes: FileManagerStyle.axesCondensed
                                            color: FileManagerStyle.colSubtext
                                        }
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 6
                                        radius: 3
                                        color: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                                        Rectangle {
                                            height: parent.height
                                            width: Math.max(8, parent.width * Math.min(1, Number(mpRow.modelData.playtime || 0) / gamesCol.maxPlayMins))
                                            radius: 3
                                            color: mpRow.h.accent
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            DetailsSectionTitle {
                title: Translation.tr("Sources")
            }

            DetailsInfoRows {
                rows: {
                    const out = [
                        { icon: "cloud", label: "Steam", value: `${gamesCol.countSource("steam")} ${Translation.tr("games")}` }
                    ];
                    const hCnt = gamesCol.countSource("heroic");
                    const lCnt = gamesCol.countSource("lutris");
                    const oCnt = gamesCol.countSource("omikuji");
                    if (hCnt > 0) out.push({ icon: "shield", label: "Heroic", value: `${hCnt} ${Translation.tr("games")}` });
                    if (lCnt > 0) out.push({ icon: "sports_esports", label: "Lutris", value: `${lCnt} ${Translation.tr("games")}` });
                    if (oCnt > 0) out.push({ icon: "auto_awesome", label: "Omikuji", value: `${oCnt} ${Translation.tr("games")}` });
                    out.push({ icon: "terminal", label: Translation.tr("Executables"), value: `${gamesCol.countSource("exe")} ${Translation.tr("games")}` });
                    out.push({ icon: "stadia_controller", label: Translation.tr("Emulators"), value: `${gamesCol.countSource("emu")} ${Translation.tr("games")}` });
                    return out;
                }
            }
        }

        // Selected game details (Details.tsx:786-865)
        ColumnLayout {
            visible: !!gamesCol.selGame
            Layout.fillWidth: true
            spacing: 0

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: gSelCol.implicitHeight + 36
                radius: Math.round(26 * Appearance.rounding.scale)
                color: gamesCol.hue.container

                ColumnLayout {
                    id: gSelCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 18
                    spacing: 4

                    StyledText { text: String(gamesCol.selGame?.platform || "PC"); font.pixelSize: 11; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesCaption; color: gamesCol.hue.onContainer; opacity: 0.8 }
                    StyledText { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: String(gamesCol.selGame?.title || ""); font.family: FileManagerStyle.fontTitle; font.pixelSize: 24; font.weight: Font.Bold; color: gamesCol.hue.onContainer }
                    StyledText { text: `${gamesCol.selGame?.runner || ""} · ${gamesCol.selGame?.genre || ""}`; font.pixelSize: 12; color: gamesCol.hue.onContainer; opacity: 0.8 }
                }
            }

            // Full-width Play CTA
            RippleButton {
                Layout.fillWidth: true
                Layout.topMargin: 12
                implicitHeight: 50
                buttonRadius: 25
                colBackground: FileManagerStyle.colPrimary
                colBackgroundHover: FileManagerStyle.colPrimaryHover
                onClicked: {
                    if (!gamesCol.selGame) return;
                    const script = `${Directories.scriptPath}/filemanager/games_helper.py`;
                    Quickshell.execDetached([
                        "python3", "-c",
                        "import sys,subprocess; subprocess.run(['python3',sys.argv[1],'launch'],input=sys.argv[2],text=True)",
                        script, JSON.stringify(gamesCol.selGame)
                    ]);
                    root.store.patchGame(gamesCol.selGame.id, { last: Date.now() });
                    root.store.showToast(Translation.tr("Launching %1…").arg(String(gamesCol.selGame.title || "")), "sports_esports", "", null);
                }
                contentItem: Item {
                    anchors.fill: parent
                    Row {
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "play_arrow"; iconSize: 22; color: FileManagerStyle.colOnPrimary }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Play"); font.pixelSize: 15; font.weight: Font.Bold; color: FileManagerStyle.colOnPrimary }
                    }
                }
            }

            // Split Played / Last session cards
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 10
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 78
                    topLeftRadius: 20
                    bottomLeftRadius: 20
                    topRightRadius: 6
                    bottomRightRadius: 6
                    color: FileManagerStyle.colSurfaceHighest

                    Column {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 2
                        StyledText { text: Translation.tr("Played"); font.pixelSize: 11; font.weight: Font.Bold; color: FileManagerStyle.colOnSurfaceVariant }
                        StyledText { text: gamesCol.fmtPt(gamesCol.selGame?.playtime || 0); font.pixelSize: 28; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesDigits; color: FileManagerStyle.colOnSurface }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 78
                    topLeftRadius: 6
                    bottomLeftRadius: 6
                    topRightRadius: 20
                    bottomRightRadius: 20
                    color: FileManagerStyle.colSurfaceHighest

                    Column {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 6
                        StyledText { text: Translation.tr("Last session"); font.pixelSize: 11; font.weight: Font.Bold; color: FileManagerStyle.colOnSurfaceVariant }
                        StyledText { width: parent.width; elide: Text.ElideRight; text: Fmt.fmtAgo(gamesCol.selGame?.last || 0); font.pixelSize: 14; font.weight: Font.Bold; font.variableAxes: FileManagerStyle.axesRound; color: FileManagerStyle.colOnSurface }
                    }
                }
            }

            DetailsSectionTitle { title: Translation.tr("Setup") }

            DetailsInfoRows {
                rows: {
                    const g = gamesCol.selGame;
                    if (!g) return [];
                    const r = [
                        { icon: "sports_esports", label: g.source === "emu" ? Translation.tr("Emulator") : Translation.tr("Runner"), value: String(g.runner || "—") },
                        { icon: "devices", label: Translation.tr("Platform"), value: String(g.platform || "PC") },
                        { icon: "straighten", label: Translation.tr("Size"), value: Fmt.fmtSize(g.size || 0) }
                    ];
                    if (g.developer)
                        r.push({ icon: "code", label: Translation.tr("Developer"), value: String(g.developer) });
                    if (g.year)
                        r.push({ icon: "calendar_today", label: Translation.tr("Year"), value: String(g.year) });
                    if (Array.isArray(g.alsoIn) && g.alsoIn.length > 0)
                        r.push({ icon: "hub", label: Translation.tr("Also in"), value: g.alsoIn.join(", ") });
                    if (g.folder)
                        r.push({ icon: "location_on", label: Translation.tr("Location"), value: String(g.folder), condensed: true });
                    if (g.launch)
                        r.push({ icon: "terminal", label: Translation.tr("Launch options"), value: String(g.launch), condensed: true });
                    return r;
                }
            }

            StyledText {
                visible: String(gamesCol.selGame?.description || "").length > 0
                Layout.fillWidth: true
                Layout.topMargin: 10
                text: String(gamesCol.selGame?.description || "")
                wrapMode: Text.WordWrap
                maximumLineCount: 4
                elide: Text.ElideRight
                font.pixelSize: 12
                color: FileManagerStyle.colOnSurfaceVariant
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 14
                spacing: 8

                RippleButton {
                    Layout.fillWidth: true
                    implicitHeight: 40
                    buttonRadius: 20
                    colBackground: FileManagerStyle.colSecondaryContainer
                    colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                    onClicked: if (gamesCol.selGame) root.store.patchGame(gamesCol.selGame.id, { fav: !gamesCol.selGame.fav })
                    contentItem: Item {
                        anchors.fill: parent
                        Row {
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: gamesCol.selGame?.fav ? "heart_minus" : "favorite"; iconSize: 18; color: FileManagerStyle.colOnSecondaryContainer }
                            StyledText { anchors.verticalCenter: parent.verticalCenter; text: gamesCol.selGame?.fav ? Translation.tr("Unfavorite") : Translation.tr("Favorite"); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnSecondaryContainer }
                        }
                    }
                }

                RippleButton {
                    visible: String(gamesCol.selGame?.folder || "").length > 0
                    Layout.fillWidth: true
                    implicitHeight: 40
                    buttonRadius: 20
                    colBackground: FileManagerStyle.colSecondaryContainer
                    colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                    onClicked: if (gamesCol.selGame?.folder) root.store.navigate(String(gamesCol.selGame.folder))
                    contentItem: Item {
                        anchors.fill: parent
                        Row {
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "folder_open"; iconSize: 18; color: FileManagerStyle.colOnSecondaryContainer }
                            StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Files"); font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnSecondaryContainer }
                        }
                    }
                }
            }

            RippleButton {
                Layout.fillWidth: true
                Layout.topMargin: 8
                implicitHeight: 38
                buttonRadius: 19
                colBackground: "transparent"
                colBackgroundHover: FileManagerStyle.colErrorContainer
                onClicked: if (gamesCol.selGame) root.store.removeGame(gamesCol.selGame.id)
                contentItem: Item {
                    anchors.fill: parent
                    Row {
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "bookmark_remove"; iconSize: 17; color: FileManagerStyle.colOnSurfaceVariant }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Remove from library"); font.pixelSize: 12; font.weight: Font.Bold; color: FileManagerStyle.colOnSurfaceVariant }
                    }
                }
            }
        }
    }
}
