import QtQuick
import QtQuick.Window
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services
import "../functions/packGlyph.js" as PackGlyph

/**
 * An ii-icon-pack icon on glass: the pack's own plate and logo, repainted see-through with a
 * lit rim so the Liquid Glass of the dock shows behind the logo. It is one SVG, so it costs a
 * single image and follows any plate shape the pack was rendered with.
 *
 * `ready` stays false for an app the pack does not cover; the host keeps its normal icon.
 */
Item {
    id: root

    /** File path of a pack-style SVG (shell apps). Wins over `names`. */
    property string packFile: ""
    /** Icon names to look for in the pack, best first. */
    property var names: []
    property real renderScale: 1

    readonly property string packDir: `${FileUtils.trimFileProtocol(Directories.home)}/.local/share/icons/ii-icon-pack/apps/scalable`
    readonly property string shellDir: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps`
    // A string, so a list rebuilt with the same names starts nothing over.
    readonly property string candidates: {
        if (root.packFile !== "")
            return root.packFile;
        const paths = [];
        for (const name of root.names) {
            const base = String(name ?? "").split("/").pop().replace(/\.(png|svg|xpm|desktop)$/i, "");
            for (const variant of [base, base.toLowerCase()]) {
                if (variant === "")
                    continue;
                // The shell's own apps, drawn by the shell in the pack's style.
                for (const path of [`${root.packDir}/${variant}.svg`, `${root.shellDir}/${variant}-iipack.svg`]) {
                    if (!paths.includes(path))
                        paths.push(path);
                }
            }
        }
        return paths.join("\n");
    }
    readonly property int revision: TaskbarApps.iconThemeRevision
    property string svg: ""
    readonly property bool ready: root.svg !== ""

    readonly property var glass: Config.options.dock.glass
    readonly property string source: {
        if (root.svg === "")
            return "";
        const ink = root.hex(Appearance.dockGlassInk);
        const art = root.glass.iconPlates
            ? PackGlyph.glass(root.svg, ink, root.hex(Appearance.dockGlassBase), Appearance.dockGlassTint)
            : PackGlyph.extract(root.svg, ink);
        return "data:image/svg+xml;utf8," + encodeURIComponent(art);
    }

    function hex(value: color): string {
        return Qt.rgba(value.r, value.g, value.b, 1).toString();
    }
    // Set by hand, never bound: a file already in memory loads the moment it is asked for,
    // inside whatever binding asked.
    property var _queue: []
    function restart(): void {
        root.svg = PackGlyph.recall(`${root.revision}:${root.candidates}`);
        root._queue = root.svg !== "" || root.candidates === "" ? [] : root.candidates.split("\n");
        root._next();
    }
    function _next(): void {
        file.path = root._queue.shift() ?? "";
    }
    // Timers, not Qt.callLater: they die with the icon, so nothing runs on a removed one.
    function _later(): void {
        nextTimer.restart();
    }
    Timer {
        id: nextTimer
        interval: 0
        onTriggered: root._next()
    }
    Timer {
        id: restartTimer
        interval: 0
        onTriggered: root.restart()
    }
    onCandidatesChanged: restartTimer.restart()
    onRevisionChanged: restartTimer.restart()
    Component.onCompleted: root.restart()

    FileView {
        id: file
        printErrors: false
        onLoaded: {
            const content = text();
            if (!PackGlyph.split(content)) {
                root._later();
                return;
            }
            PackGlyph.remember(`${root.revision}:${root.candidates}`, content);
            root.svg = content;
        }
        onLoadFailed: {
            if (file.path !== "")
                root._later();
        }
    }

    Image {
        id: art
        // Bare logos keep the size they have on a plate, plus a little: nothing frames them.
        anchors.centerIn: parent
        width: Math.round(parent.width * (root.glass.iconPlates ? 1 : 0.66))
        height: width
        source: root.source
        sourceSize: Qt.size(Math.ceil(width * root.renderScale * Screen.devicePixelRatio),
            Math.ceil(height * root.renderScale * Screen.devicePixelRatio))
        fillMode: Image.PreserveAspectFit
        // The old picture stays until the new colours are drawn.
        retainWhileLoading: true
        smooth: true
        mipmap: root.renderScale > 1
    }

    // The plate's outline, never shown: the rim reads it.
    Image {
        id: plateShape
        anchors.fill: art
        visible: false
        source: root.svg !== "" && root.glass.iconPlates ? "data:image/svg+xml;utf8," + encodeURIComponent(PackGlyph.plateOnly(root.svg)) : ""
        sourceSize: art.sourceSize
    }
    ShaderEffect {
        anchors.fill: art
        visible: plateShape.status === Image.Ready
        readonly property var plate: plateShape
        readonly property vector2d resolution: Qt.vector2d(width, height)
        readonly property real cornerRadius: 0
        readonly property real edgeLight: Appearance.dockGlassEdgeLight
        readonly property real splay: Appearance.dockGlassSplay
        fragmentShader: Qt.resolvedUrl("shaders/plateLight.frag.qsb")
    }
}
