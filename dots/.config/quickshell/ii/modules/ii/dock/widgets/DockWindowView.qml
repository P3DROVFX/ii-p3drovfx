import QtQuick
import Quickshell.Wayland

/**
 * A window's picture at its true proportions: whole inside the item (`fit`), or
 * filling it around a point of the window at a zoom. The compositor hands over
 * the window at full size, so a small view samples it through mipmaps: plain
 * filtering skips most of the pixels, and text turns to flicker.
 */
Item {
    id: root

    property var toplevel: null
    property bool live: true
    property bool paintCursor: false

    /** Show the whole window instead of filling the item. */
    property bool fit: false
    /** 1 fills the item with as much of the window as fits. */
    property real zoom: 1
    /** The point of the window in the middle, 0–1. */
    property real focusX: 0.5
    property real focusY: 0.5

    readonly property bool hasContent: view.hasContent && view.sourceSize.width > 0
    readonly property real aspect: root.hasContent ? view.sourceSize.width / view.sourceSize.height : 16 / 9
    /** Where the whole window lies, in this item. */
    readonly property rect picture: {
        const inside = Math.min(root.width, root.height * root.aspect);
        const over = Math.max(root.width, root.height * root.aspect) * Math.max(1, root.zoom);
        const w = root.fit ? inside : over;
        const h = w / root.aspect;
        if (root.fit)
            return Qt.rect((root.width - w) / 2, (root.height - h) / 2, w, h);
        return Qt.rect(Math.max(root.width - w, Math.min(0, root.width / 2 - root.focusX * w)),
            Math.max(root.height - h, Math.min(0, root.height / 2 - root.focusY * h)), w, h);
    }
    signal stopped()
    function refresh(): void {
        if (!root.live && view.captureSource)
            view.captureFrame();
    }

    clip: !root.fit

    ScreencopyView {
        id: view
        x: root.picture.x
        y: root.picture.y
        width: root.picture.width
        height: root.picture.height
        captureSource: root.toplevel
        live: root.live
        paintCursor: root.paintCursor
        onStopped: root.stopped()

        readonly property real density: Screen.devicePixelRatio
        // Only below half size: above it, the half-size layer would blur.
        layer.enabled: root.hasContent && width * density <= sourceSize.width / 2
        layer.smooth: true
        layer.mipmap: true
        layer.textureSize: Qt.size(Math.ceil(sourceSize.width / 2), Math.ceil(sourceSize.height / 2))
    }
}
