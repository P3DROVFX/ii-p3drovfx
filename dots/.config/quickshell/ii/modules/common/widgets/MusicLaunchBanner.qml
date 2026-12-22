pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions

/**
 * Settings → About & updates: the ii Music launch banner. The art, copy included, is
 * drawn in the live palette by scripts/apps/render_music_banner.py; the repo PNG
 * stands in when it cannot be.
 */
ClippingRectangle {
    id: root
    signal clicked()

    property bool rendered: false
    property int revision: 0
    readonly property string renderedPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/music-launch-banner.png`

    implicitHeight: Math.round(width * 780 / 1920)   // text up to its margins: never crop it
    radius: Appearance.rounding.large
    color: Appearance.colors.colLayer1

    Timer {
        id: debounce
        interval: 350
        onTriggered: {
            if (renderer.running)
                restart();
            else
                renderer.running = true;
        }
    }

    Connections {
        target: Appearance.colors
        function onColPrimaryChanged() { debounce.restart(); }
    }

    Process {
        id: renderer
        running: true
        command: ["python3", `${FileUtils.trimFileProtocol(Directories.scriptPath)}/apps/render_music_banner.py`]
        onExited: code => {
            root.rendered = code === 0;
            root.revision += 1;
        }
    }

    Image {
        anchors.fill: parent
        source: root.revision === 0 ? ""
            : root.rendered ? `file://${root.renderedPath}?r=${root.revision}`
            : `file://${Quickshell.shellPath("assets/banners/music-launch-banner.png")}`
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        retainWhileLoading: true
        cache: false
        smooth: true
        mipmap: true
    }

    RippleButton {
        anchors.fill: parent
        buttonRadius: root.radius
        colBackground: "transparent"
        colBackgroundHover: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.08)
        colRipple: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.18)
        onClicked: root.clicked()

        StyledToolTip {
            text: Translation.tr("Open ii Music")
        }
    }
}
