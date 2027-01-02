import QtQuick
import qs.services

/**
 * The art of a game behind everything, and the veil that lets the text over it be read.
 * At most two pictures are in memory, and only while one turns into the other.
 */
Item {
    id: root

    property var game: null
    /// From 0 to 1, how much the art gives way to the lists.
    property real dim: 0
    readonly property string wanted: root.game?.art?.hero ?? ""
    /// The picture that is in front, or on its way there.
    property Item latest: front

    onWantedChanged: wait.restart()
    Component.onCompleted: root.turn()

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
        root.latest.source = source;
    }

    // Holding an arrow goes over many games, and reading the art of each would be for nothing.
    Timer {
        id: wait
        interval: 150
        onTriggered: root.turn()
    }

    component Art: Image {
        anchors.fill: parent
        sourceSize.width: root.width
        fillMode: Image.PreserveAspectCrop
        verticalAlignment: Image.AlignTop
        asynchronous: true
        cache: false
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity {
            NumberAnimation {
                duration: HubTheme.slow
            }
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

    Rectangle {
        z: 2
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: HubTheme.alpha(HubTheme.m3background, 0.94) }
            GradientStop { position: 0.3; color: HubTheme.alpha(HubTheme.m3background, 0.8) }
            GradientStop { position: 0.66; color: HubTheme.alpha(HubTheme.m3background, 0.1) }
            GradientStop { position: 1; color: HubTheme.alpha(HubTheme.m3background, 0.1) }
        }
    }
    Rectangle {
        z: 2
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: HubTheme.alpha(HubTheme.m3background, 0.6) }
            GradientStop { position: 0.12; color: HubTheme.alpha(HubTheme.m3background, 0.1) }
            GradientStop { position: 0.28; color: HubTheme.alpha(HubTheme.m3background, 0.1) }
            GradientStop { position: 0.52; color: HubTheme.alpha(HubTheme.m3background, 0.9) }
            GradientStop { position: 1; color: HubTheme.m3background }
        }
    }
    Rectangle {
        z: 2
        anchors.fill: parent
        color: HubTheme.m3background
        opacity: root.dim
    }
}
