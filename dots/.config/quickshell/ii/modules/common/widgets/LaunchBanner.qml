pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions

/**
 * Settings → About & updates: a launch banner. The art, copy included, is drawn in the
 * live palette by a script of scripts/apps; the repo PNG stands in when it cannot be.
 */
ClippingRectangle {
    id: root
    signal clicked()

    /// The script in scripts/apps, and the PNG it makes (the same name in assets/banners).
    required property string script
    required property string art
    property string tip: ""

    property bool rendered: false
    property int revision: 0
    readonly property string renderedPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/${root.art}`

    implicitHeight: Math.round(width * 780 / 1920)   // text up to its margins: never crop it
    radius: Appearance.rounding.large
    color: Appearance.colors.colLayer1
    // The press moves the art with it, not just the ripple on top of it.
    scale: press.interactionScale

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
        command: ["python3", `${FileUtils.trimFileProtocol(Directories.scriptPath)}/apps/${root.script}`]
        onExited: code => {
            root.rendered = code === 0;
            root.revision += 1;
        }
    }

    Image {
        anchors.fill: parent
        source: root.revision === 0 ? ""
            : root.rendered ? `file://${root.renderedPath}?r=${root.revision}`
            : `file://${Quickshell.shellPath("assets/banners/" + root.art)}`
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        retainWhileLoading: true
        cache: false
        smooth: true
        mipmap: true
    }

    RippleButton {
        id: press
        anchors.fill: parent
        visualScale: 1 / interactionScale // the banner scales as a whole
        buttonRadius: root.radius
        colBackground: "transparent"
        colBackgroundHover: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.08)
        colBackgroundActive: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.12)
        colRipple: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.18)
        onClicked: root.clicked()

        StyledToolTip {
            text: root.tip
        }
    }
}
