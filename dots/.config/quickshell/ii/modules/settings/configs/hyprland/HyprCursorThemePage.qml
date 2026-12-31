pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * Pick the pointer.
 *
 * Themes are found the way XCursor finds them - XCURSOR_PATH, then ~/.icons, then the data home,
 * then /usr/share/icons - and the first theme of a given name wins, which is what would really
 * happen. Bibata-Modern-Classic exists three times over on this machine and only one of them is
 * ever used, so listing all three would be a lie.
 */
HyprSubPage {
    id: page

    title: Translation.tr("Cursor theme")
    subtitle: Translation.tr("Changes as soon as you pick one.")

    property string confirmDeleteName: ""

    property string confirmDeleteDir: ""
    property string deleteError: ""

    readonly property string homeDir: FileUtils.trimFileProtocol(String(Directories.home ?? ""))
    readonly property string scriptPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/hyprland/cursor_studio.py`)
    readonly property string query: search.text.trim().toLowerCase()
    readonly property var shown: Array.from(HyprlandEnv.themes)
        .filter(theme => page.query === ""
            || theme.title.toLowerCase().indexOf(page.query) >= 0
            || theme.name.toLowerCase().indexOf(page.query) >= 0)
        .map(theme => theme.name)

    /// Fresh from disk each time the picker opens, so a theme installed since the shell
    /// started still shows up - the walk no longer runs on every config reload.
    Component.onCompleted: HyprlandEnv.refreshThemes()

    function shortDir(dir: string): string {
        return page.homeDir !== "" && dir.startsWith(page.homeDir) ? "~" + dir.slice(page.homeDir.length) : dir;
    }

    function themeFullPath(dir: string, name: string): string {
        const base = String(dir ?? "").replace(/\/+$/, "");
        const n = String(name ?? "");
        if (base === "" || n === "") return base;
        if (base.endsWith("/" + n)) return base;
        return `${base}/${n}`;
    }

    function isUserOwned(dir: string): bool {
        if (page.homeDir === "") return false;
        return dir.startsWith(page.homeDir + "/.local/share/icons")
            || dir.startsWith(page.homeDir + "/.icons");
    }

    function removeTheme(name: string, dir: string) {
        if (removeProc.running) return;
        const fullDir = page.themeFullPath(dir, name);
        page.confirmDeleteName = "";
        page.confirmDeleteDir = "";
        page.deleteError = "";
        removeProc.command = ["python3", page.scriptPath, "remove", name, "--dir", fullDir];
        removeProc.running = true;
    }

    Process {
        id: removeProc
        stdout: StdioCollector {
            id: removeOut
        }
        onExited: code => {
            if (code === 0) {
                page.deleteError = "";
                HyprlandEnv.refreshThemes();
                CursorStore.refreshInstalled();
                CursorStore.checkUpdates();
            } else {
                let msg = Translation.tr("Could not delete cursor theme.");
                try {
                    const data = JSON.parse(String(removeOut.text));
                    if (data?.error) msg = String(data.error);
                } catch (_err) {}
                page.deleteError = msg;
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        visible: page.deleteError !== ""
        text: page.deleteError
        wrapMode: Text.WordWrap
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.m3colors.m3error
    }

    HyprSearchField {
        id: search
        placeholderText: Translation.tr("Search themes")
    }

    StyledText {
        Layout.fillWidth: true
        Layout.margins: 12
        visible: HyprlandEnv.themesReady && page.shown.length === 0
        horizontalAlignment: Text.AlignHCenter
        text: HyprlandEnv.themes.length === 0
            ? Translation.tr("No cursor themes were found. They live in ~/.icons, ~/.local/share/icons or /usr/share/icons, in a folder holding a cursors or hyprcursors directory.")
            : Translation.tr("Nothing matches \"%1\".").arg(search.text.trim())
        font.pixelSize: Appearance.font.pixelSize.small
        color: Appearance.colors.colSubtext
        wrapMode: Text.WordWrap
    }

    // Placed by hand, and the tiles hide rather than being rebuilt: a letter typed into the
    // search box would otherwise load every picture again.
    Item {
        id: grid

        readonly property int columns: Math.max(2, Math.min(4, Math.floor(width / 240)))
        readonly property real cellWidth: (width - (columns - 1) * 12) / columns
        readonly property real cellHeight: 128

        Layout.fillWidth: true
        implicitHeight: Math.ceil(page.shown.length / columns) * (cellHeight + 12) - 12
        visible: page.shown.length > 0

        Repeater {
            model: HyprlandEnv.themes

            delegate: ThemeTile {
                required property var modelData
                readonly property int place: page.shown.indexOf(modelData.name)

                theme: modelData
                visible: place >= 0
                x: (place % grid.columns) * (grid.cellWidth + 12)
                y: Math.floor(place / grid.columns) * (grid.cellHeight + 12)
                width: grid.cellWidth
                height: grid.cellHeight
            }
        }
    }

    HyprOptionNote {
        notes: [
            { "icon": "bolt", "text": Translation.tr("Picking one tells the compositor straight away and brings every other copy of the setting along: GTK, KDE apps, the X11 fallback Steam reads, and flatpaks. With xsettingsd installed, running X11 apps follow at once; the rest keep the old pointer until they are restarted.") },
            { "icon": "layers", "text": Translation.tr("A theme with both formats is drawn by hyprcursor, which scales without blurring. X11 windows always use the older format.") }
        ]
    }

    component ThemeTile: RippleButton {
        id: tile

        required property var theme

        readonly property bool current: tile.theme.name === HyprlandEnv.cursorTheme
        readonly property bool removable: !tile.current && page.isUserOwned(String(tile.theme.dir ?? ""))
        readonly property bool confirming: page.confirmDeleteName === tile.theme.name && page.confirmDeleteDir === String(tile.theme.dir ?? "")
        readonly property color ink: tile.current ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1

        buttonRadius: Appearance.rounding.large
        colBackground: tile.current ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer1
        colBackgroundHover: tile.current ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer1Hover
        colRipple: tile.current ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer1Active

        onClicked: HyprlandEnv.applyCursor(tile.theme.name, HyprlandEnv.cursorSize)

        contentItem: ColumnLayout {
            spacing: 2

            RowLayout {
                Layout.topMargin: 8
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                Layout.fillHeight: true

                HyprCursorShapes {
                    Layout.fillHeight: true
                    theme: tile.theme.name
                    shapes: ["left_ptr", "hand2", "xterm", "watch"]
                    size: 36
                    spacing: 8
                }

                Item { Layout.fillWidth: true }

                RippleButton {
                    visible: page.isUserOwned(String(tile.theme.dir ?? ""))
                    implicitWidth: 28
                    implicitHeight: 28
                    buttonRadius: Appearance.rounding.full
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colLayer3Hover
                    onClicked: {
                        const baseDir = String(tile.theme.dir ?? "").replace(/\/+$/, "");
                        const tName = String(tile.theme.name ?? "");
                        const fullPath = (baseDir !== "" && tName !== "" && !baseDir.endsWith("/" + tName))
                            ? `${baseDir}/${tName}`
                            : baseDir;
                        CursorStore.pendingPublishTheme = {
                            "dir": fullPath,
                            "name": tName,
                            "title": String(tile.theme.title ?? tName)
                        };
                        HyprNavigation.open(page, Qt.resolvedUrl("HyprCursorStorePage.qml"));
                    }
                    contentItem: MaterialSymbol {
                        text: "share"
                        iconSize: 16
                        color: tile.current ? tile.ink : Appearance.colors.colSubtext
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                RippleButton {
                    visible: tile.removable
                    implicitHeight: 28
                    horizontalPadding: tile.confirming ? 8 : 6
                    buttonRadius: Appearance.rounding.full
                    colBackground: tile.confirming ? Appearance.m3colors.m3error : "transparent"
                    colBackgroundHover: tile.confirming ? Appearance.m3colors.m3error : Appearance.colors.colLayer3Hover
                    onClicked: {
                        if (tile.confirming) {
                            page.removeTheme(tile.theme.name, String(tile.theme.dir ?? ""));
                        } else {
                            page.confirmDeleteName = tile.theme.name;
                            page.confirmDeleteDir = String(tile.theme.dir ?? "");
                        }
                    }
                    contentItem: RowLayout {
                        spacing: 4
                        MaterialSymbol {
                            text: tile.confirming ? "delete_forever" : "delete"
                            iconSize: 16
                            color: tile.confirming ? Appearance.m3colors.m3onError : Appearance.colors.colSubtext
                        }
                        StyledText {
                            visible: tile.confirming
                            text: Translation.tr("Delete?")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.m3colors.m3onError
                        }
                    }
                }
            }

            RowLayout {
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                spacing: 6

                StyledText {
                    Layout.fillWidth: true
                    text: tile.theme.title
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: tile.ink
                }

                MaterialSymbol {
                    visible: tile.current
                    text: "check"
                    iconSize: Appearance.font.pixelSize.larger
                    color: tile.ink
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                Layout.bottomMargin: 6
                text: {
                    const parts = [tile.theme.hypr && tile.theme.xcursor ? Translation.tr("hyprcursor and X11")
                        : tile.theme.hypr ? Translation.tr("hyprcursor only") : Translation.tr("X11 only")];
                    // Two themes can share a title; the folder tells them apart.
                    if (Config.options.hyprland.advancedSettings)
                        parts.push(page.shortDir(tile.theme.dir));
                    return parts.join(" · ");
                }
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: tile.current ? tile.ink : Appearance.colors.colSubtext
            }
        }
    }
}
