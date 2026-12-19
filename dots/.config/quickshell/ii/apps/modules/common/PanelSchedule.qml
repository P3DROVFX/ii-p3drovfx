pragma Singleton
import QtQuick
import Quickshell

/**
 * Standalone apps build one window, so there is no panel queue to wait for.
 * Shared code that defers work until the shell's boot settles (the lyrics
 * caches in utils/) reads it as already settled here.
 */
Singleton {
    readonly property bool bootSettled: true
    readonly property bool afterFirstPaint: true
}
