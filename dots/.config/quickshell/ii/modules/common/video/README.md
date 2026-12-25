# qs.modules.common.video

Shared playback component for **ii Video** and **Gallery**. Loads `libmpv` (`MpvEngine.qml`) on demand by URL and falls back to `QtMultimedia` (`QtEngine.qml`) only if the plugin is missing or fails to initialize.

## Embedding

```qml
import QtQuick
import qs.modules.common.video

Item {
    VideoPlayer {
        id: player
        anchors.fill: parent
        active: root.visible
        settings: ({
            volume: 80,
            hwdec: "auto",
            source: "/path/to/video.mp4"
        })
    }

    CompactControls {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 20
        player: player
        fullscreen: root.isFullscreen
        canOpenExternally: true
        previewSource: player.engine?.source ?? ""
        onFullscreenRequested: root.toggleFullscreen()
        onOpenExternallyRequested: root.openInVideoApp()
    }

    VideoOsd {
        id: osd
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 20
    }
}
```

## Notes
- Set `active: false` when closing to destroy the playback engine and free memory.
- Do not import `MpvPlayer` or `QtMultimedia` outside `MpvEngine.qml`, `QtEngine.qml`, and `VideoSeekPreview.qml`.
- Pass all settings through `settings` or `applySettings(map)` instead of many per-property bindings.
- Keyboard mapping lives in `VideoShortcuts.js` (`actionFor(event)` and `list()`).
