//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
//@ pragma Env QSG_RHI_BACKEND=opengl

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.video
import qs.video
import "video"

VideoWindow {
    id: root

    IpcHandler {
        target: "video"

        function open(): void {
            root.bringToFront();
        }

        function openPath(path: string): void {
            root.bringToFront();
            if (path && path.length > 0)
                VideoStore.open([path], { play: true });
        }

        function openFiles(listFile: string): void {
            root.bringToFront();
            if (listFile && listFile.length > 0)
                VideoStore.takeOpenRequest(listFile, false);
        }

        function enqueueFiles(listFile: string): void {
            if (listFile && listFile.length > 0)
                VideoStore.takeOpenRequest(listFile, true);
        }

        function page(id: string): void {
            root.bringToFront();
            root.goToPage(id);
        }

        function toggle(): void {
            if (root.visible)
                root.close();
            else
                root.bringToFront();
        }

        function quit(): void {
            root.close();
        }
    }
}
