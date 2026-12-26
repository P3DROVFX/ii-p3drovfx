pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import "../../../../common/functions/packGlyph.js" as PackGlyph
import "stockSymbols.js" as StockSymbols

/**
 * A notification's app as a flat, single-colour glyph, like Android's status bar.
 *
 * The logo comes from the installed ii-icon-pack, whatever the desktop's icon theme is.
 * Without one there: the theme's symbolic icon, then the app icon tinted. A sender that is no
 * app - a script, the shell - gets a filled Material symbol, also when it names a stock icon
 * of the theme: those are thin outlines next to the bar's own symbols.
 */
Item {
    id: root

    /** The wrapper from services/Notifications.qml. */
    property var notif: null
    property real iconSize: 18
    property color color: Appearance.colors.colOnLayer1

    readonly property string appIcon: String(root.notif?.appIcon ?? "")
    readonly property string appName: String(root.notif?.appName ?? "")
    readonly property string image: String(root.notif?.image ?? "")
    // `notify-send -i name` arrives as an image; it may name a Material symbol instead of an icon.
    readonly property string imageIcon: root.image.startsWith("image://icon/") ? root.image.slice(13).split("?")[0] : ""
    readonly property string iconName: root.appIcon || root.imageIcon

    // Null for a sender that is no installed app, and until the first paint.
    readonly property var entry: {
        if (!PanelSchedule.afterFirstPaint)
            return null;
        DesktopEntries.applications.values.length; // entries can still be loading
        return DesktopEntries.heuristicLookup(root.notif?.notification?.desktopEntry || root.appName);
    }
    readonly property string stockSymbol: StockSymbols.forIcon(root.iconName)
    // Stands in for the logo without looking for one.
    readonly property string forcedSymbol: StockSymbols.forApp([root.appName, root.entry?.icon, root.entry?.id])
        || (root.entry ? "" : root.stockSymbol)

    readonly property string packDir: `${FileUtils.trimFileProtocol(Directories.home)}/.local/share/icons/ii-icon-pack/apps/scalable`

    // One name per line, best first. A string, so an unrelated change to the list is no change here.
    readonly property string candidates: {
        const names = [];
        const add = name => {
            const base = String(name ?? "").split("/").pop().replace(/\.(png|svg|xpm|desktop)$/i, "");
            for (const variant of [base, base.toLowerCase(), base.toLowerCase().replace(/\s+/g, "-")]) {
                if (variant !== "" && !names.includes(variant))
                    names.push(variant);
            }
        };
        if (root.forcedSymbol !== "")
            return "";
        // An app's stock icon says what happened, not who: its own logo comes first.
        if (root.stockSymbol === "")
            add(root.iconName);
        add(root.entry?.icon);
        add(root.entry?.id);
        // A bare name is only trusted from a sender that is an app: the pack has 33k names,
        // and one of them is bound to match "Shell" or "notify-send".
        if (root.entry || root.appIcon !== "")
            add(root.appName);
        return names.join("\n");
    }
    property int candidateIndex: 0
    property string packSvg: ""
    readonly property string candidate: root.candidates.split("\n")[root.candidateIndex] ?? ""
    readonly property bool searching: root.packSvg === "" && root.candidate !== ""

    function restart(): void {
        root.packSvg = "";
        root.candidateIndex = 0;
    }

    onCandidatesChanged: root.restart()

    FileView {
        path: root.searching ? `${root.packDir}/${root.candidate}.svg` : ""
        printErrors: false
        onLoaded: {
            const svg = text();
            if (PackGlyph.extract(svg, "#000000") !== "")
                root.packSvg = svg;
            else
                root.candidateIndex++;
        }
        onLoadFailed: {
            if (root.searching)
                Qt.callLater(() => root.candidateIndex++);
        }
    }

    // The pack may have just been installed.
    Connections {
        target: TaskbarApps
        function onIconThemeRevisionChanged() {
            if (root.packSvg === "")
                root.restart();
        }
    }

    readonly property string symbolicSource: root.iconName === "" || root.iconName.startsWith("/")
        ? "" : Quickshell.iconPath(`${root.iconName}-symbolic`, true)
    readonly property string themedSource: {
        if (root.iconName.startsWith("/"))
            return `file://${root.iconName}`;
        if (root.iconName !== "")
            return Quickshell.iconPath(root.iconName, true);
        const guess = root.candidate || root.candidates.split("\n")[0];
        return guess ? Quickshell.iconPath(guess, true) : "";
    }

    implicitWidth: root.iconSize
    implicitHeight: root.iconSize

    Loader {
        anchors.fill: parent
        active: !root.searching
        sourceComponent: root.forcedSymbol !== "" ? symbolGlyph
            : root.packSvg !== "" ? packGlyph
            : root.stockSymbol !== "" ? symbolGlyph
            : root.symbolicSource !== "" ? symbolicIcon
            : root.themedSource !== "" ? tintedIcon
            : symbolGlyph
    }

    Component {
        id: packGlyph
        Image {
            readonly property string opaque: Qt.rgba(root.color.r, root.color.g, root.color.b, 1).toString()
            source: "data:image/svg+xml;utf8," + encodeURIComponent(PackGlyph.extract(root.packSvg, opaque))
            sourceSize: Qt.size(Math.ceil(root.iconSize * Screen.devicePixelRatio), Math.ceil(root.iconSize * Screen.devicePixelRatio))
            fillMode: Image.PreserveAspectFit
            opacity: root.color.a
        }
    }

    Component {
        id: symbolicIcon
        IconImage {
            source: root.symbolicSource
            layer.enabled: true
            layer.effect: ColorOverlay {
                color: root.color
            }
        }
    }

    // Keeps the icon's own light and dark, or a logo on a solid plate would be a blank tile.
    Component {
        id: tintedIcon
        IconImage {
            source: root.themedSource
            layer.enabled: true
            layer.effect: MultiEffect {
                colorization: 1
                colorizationColor: root.color
            }
        }
    }

    Component {
        id: symbolGlyph
        MaterialSymbol {
            text: root.forcedSymbol || root.stockSymbol || root.imageIcon
                || NotificationUtils.findSuitableMaterialSymbol(String(root.notif?.summary ?? ""))
            iconSize: root.iconSize
            fill: 1
            color: root.color
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
}
