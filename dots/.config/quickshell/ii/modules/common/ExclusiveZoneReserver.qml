import QtQuick
import Quickshell
import Quickshell.Wayland

/**
 * Reserves a Wayland layer-shell exclusive zone on a screen edge.
 *
 * On patched quickshell-ii-git (patch 0011), instantiates a renderless
 * `WlrExclusiveZone` (bare wl_surface + 1x1 shared wl_shm buffer, zero EGL
 * context or render thread). On stock Quickshell, falls back transparently
 * to a standard invisible `PanelWindow` so the shell works identically without
 * patches.
 */
Scope {
    id: root

    property var screen: null
    property bool anchorTop: false
    property bool anchorBottom: false
    property bool anchorLeft: false
    property bool anchorRight: false
    property int exclusiveZone: 0
    property string namespace: "quickshell:exclusive-zone"
    property bool visible: true
    property int fallbackImplicitWidth: 1
    property int fallbackImplicitHeight: 1

    property var _native: null

    Component.onCompleted: {
        if (!PanelSchedule.hasWlrExclusiveZone)
            return;
        try {
            const obj = Qt.createQmlObject(
                'import QtQuick\n' +
                'import Quickshell.Wayland\n' +
                'WlrExclusiveZone {\n' +
                '    property QtObject host: null\n' +
                '    screen: host ? host.screen : null\n' +
                '    visible: host ? host.visible : false\n' +
                '    namespace: host ? host.namespace : "quickshell:exclusive-zone"\n' +
                '    exclusiveZone: host ? host.exclusiveZone : 0\n' +
                '    anchors {\n' +
                '        top: host ? host.anchorTop : false\n' +
                '        bottom: host ? host.anchorBottom : false\n' +
                '        left: host ? host.anchorLeft : false\n' +
                '        right: host ? host.anchorRight : false\n' +
                '    }\n' +
                '}\n',
                root,
                'ExclusiveZoneReserverNative'
            );
            if (obj) {
                obj.host = root;
                root._native = obj;
            }
        } catch (e) {}
    }

    Component.onDestruction: {
        if (root._native) {
            root._native.destroy();
            root._native = null;
        }
    }

    Loader {
        active: !PanelSchedule.hasWlrExclusiveZone
        sourceComponent: PanelWindow {
            screen: root.screen
            visible: root.visible
            WlrLayershell.namespace: root.namespace
            exclusionMode: ExclusionMode.Normal
            exclusiveZone: root.exclusiveZone
            implicitWidth: root.fallbackImplicitWidth
            implicitHeight: root.fallbackImplicitHeight
            color: "transparent"
            mask: Region {}
            anchors {
                top: root.anchorTop
                bottom: root.anchorBottom
                left: root.anchorLeft
                right: root.anchorRight
            }
        }
    }
}
