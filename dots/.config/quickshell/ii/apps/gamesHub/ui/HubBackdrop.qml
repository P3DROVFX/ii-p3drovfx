import QtQuick
import qs.modules.common
import qs.services

/**
 * The art of a game behind everything, and the veil that lets the text over it be read.
 * At most two pictures are in memory, and only while one turns into the other.
 */
Item {
    id: root

    property var game: null
    /// From 0 to 1, how much the art gives way to what is over it.
    property real dim: 0
    readonly property bool launcher: root.game?.source === "launcher"
    /// Under a launcher the art of before stays, for when it goes.
    property var art: null
    onGameChanged: root.keep()
    // Not by `launcher`: at this moment it may still be of the game of before.
    function keep(): void {
        if (root.game?.source !== "launcher")
            root.art = root.game?.art ?? null;
    }
    readonly property string wanted: root.art?.hero ?? root.art?.header ?? root.art?.cover ?? root.art?.snap ?? ""
    /// It is not a banner, and as large as the screen it would be seen that it is not. Read in
    /// the size of a stamp it is only its colours, which also weighs nothing.
    readonly property bool soft: !(root.art?.hero)
    /// The picture that is in front, or on its way there.
    property Item latest: front

    onWantedChanged: wait.restart()
    Component.onCompleted: {
        root.keep();
        root.turn();
    }

    function turn(): void {
        const source = root.wanted ? `file://${root.wanted}` : "";
        if (root.latest.source.toString() === source)
            return;
        // One that was still on its way is not worth fading from.
        if (root.latest.opacity === 1 && source !== "") {
            root.latest.z = 0;
            root.latest = root.latest === front ? back : front;
            root.latest.z = 1;
        } else if (source === "") {
            front.source = "";
            back.source = "";
        }
        root.latest.soft = root.soft;
        root.latest.source = source;
    }

    Behavior on dim {
        HubMove {}
    }

    // Holding an arrow goes over many games, and reading the art of each would be for nothing.
    Timer {
        id: wait
        interval: 150
        onTriggered: root.turn()
    }

    component Art: Image {
        property bool soft: false
        anchors.fill: parent
        sourceSize.width: soft ? 24 : root.width
        // It settles as it appears.
        scale: 1.05 - 0.05 * opacity
        fillMode: Image.PreserveAspectCrop
        verticalAlignment: Image.AlignTop
        asynchronous: true
        cache: false
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity {
            HubMove {
                motion: Appearance.animation.elementMoveEnter
            }
        }
    }

    // For a game that has no picture at all.
    Rectangle {
        z: -1
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.3; color: HubTheme.m3background }
            GradientStop { position: 1; color: HubTheme.alpha(HubTheme.m3primaryContainer, 0.5) }
        }
    }

    Art {
        id: front
        onOpacityChanged: if (opacity === 1 && root.latest === front)
            back.source = ""
    }
    Art {
        id: back
        onOpacityChanged: if (opacity === 1 && root.latest === back)
            front.source = ""
    }

    // Over the picture, which stays for when the game is another one.
    Loader {
        id: film
        /// The last one, while it goes.
        property string file: ""
        readonly property bool shown: HubVideo.file !== "" && HubVideo.file === film.file && (film.item?.ready ?? false)
        z: 1
        anchors.fill: parent
        active: film.file !== ""
        opacity: film.shown ? 1 : 0
        Behavior on opacity {
            HubMove {
                motion: film.shown ? Appearance.animation.elementMoveEnter : Appearance.animation.elementMoveFast
            }
        }
        function change(): void {
            if (HubVideo.file !== "")
                film.file = HubVideo.file;
            else if (film.opacity === 0)
                film.file = "";
        }
        onOpacityChanged: if (opacity === 0)
            film.change()
        onActiveChanged: {
            if (film.active)
                film.setSource("BackdropVideo.qml", { file: film.file });
            else
                Qt.callLater(gc);
        }
        Connections {
            target: HubVideo
            function onFileChanged(): void {
                film.change();
            }
        }
    }

    Loader {
        id: banner
        z: 1
        anchors.fill: parent
        active: opacity > 0
        opacity: root.launcher ? 1 : 0
        Behavior on opacity {
            HubMove {
                motion: Appearance.animation.elementMoveEnter
            }
        }
        sourceComponent: LauncherArt {
            property var last: root.game
            wide: true
            launcher: root.launcher ? root.game : last
            onLauncherChanged: last = launcher
        }
    }

    Rectangle {
        z: 2
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: HubTheme.alpha(HubTheme.m3background, 0.9) }
            GradientStop { position: 0.28; color: HubTheme.alpha(HubTheme.m3background, 0.72) }
            GradientStop { position: 0.62; color: HubTheme.alpha(HubTheme.m3background, 0.06) }
            GradientStop { position: 1; color: HubTheme.alpha(HubTheme.m3background, 0.06) }
        }
    }
    Rectangle {
        z: 2
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: HubTheme.alpha(HubTheme.m3background, 0.5) }
            GradientStop { position: 0.12; color: HubTheme.alpha(HubTheme.m3background, 0.06) }
            GradientStop { position: 0.45; color: HubTheme.alpha(HubTheme.m3background, 0.06) }
            GradientStop { position: 0.8; color: HubTheme.alpha(HubTheme.m3background, 0.5) }
            GradientStop { position: 1; color: HubTheme.alpha(HubTheme.m3background, 0.72) }
        }
    }
    Rectangle {
        z: 2
        anchors.fill: parent
        color: HubTheme.m3background
        opacity: root.dim
    }
}
