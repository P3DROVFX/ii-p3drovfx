//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QSG_RHI_BACKEND=opengl

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.video
import qs.video
import "video"

ShellRoot {
    id: test
    readonly property var shots: JSON.parse(Quickshell.env("VIDEO_SHOTS") || "[]")
    property int at: 0
    property var window: null

    Component.onCompleted: {
        const c = Qt.createComponent("apps/video.qml");
        if (c.status !== Component.Ready) {
            console.error("SHOT-ERROR " + c.errorString());
            Qt.quit();
            return;
        }
        test.window = c.createObject(test);
        if (!test.window) {
            console.error("SHOT-ERROR failed to create window");
            Qt.quit();
            return;
        }
        begin.start();
    }

    Timer {
        id: begin
        interval: 300
        repeat: false
        onTriggered: test.next()
    }

    function _findFlickable(item) {
        if (!item)
            return null;
        if (item.contentY !== undefined && item.contentHeight !== undefined && item.height > 0 && item.contentHeight > item.height)
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const f = test._findFlickable(kids[i]);
            if (f)
                return f;
        }
        return null;
    }

    function _findTileMenu(item) {
        if (!item)
            return null;
        if (typeof item.openTileMenu === "function")
            return item;
        if (typeof item.openFor === "function")
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const m = test._findTileMenu(kids[i]);
            if (m)
                return m;
        }
        return null;
    }

    function _findSortOpener(item) {
        if (!item)
            return null;
        if (typeof item.openSortMenu === "function")
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const m = test._findSortOpener(kids[i]);
            if (m)
                return m;
        }
        return null;
    }

    function next(): void {
        const s = test.shots[test.at];
        if (!s) {
            Qt.quit();
            return;
        }
        test.window.width = s.width || 1320;
        test.window.height = s.height || 800;

        if (s.railOpen !== undefined)
            VideoStore.set("railOpen", Boolean(s.railOpen));
        if (s.grid !== undefined)
            VideoStore.set("grid", Boolean(s.grid));
        if (s.filter !== undefined)
            VideoLibrary.filter = s.filter;
        else
            VideoLibrary.filter = "all";
        if (s.openFolderPath !== undefined)
            VideoLibrary.openFolder(s.openFolderPath);
        else
            VideoLibrary.currentFolder = "";
        if (s.query !== undefined)
            VideoLibrary.query = s.query;
        else
            VideoLibrary.query = "";
        if (s.view)
            VideoStore.view = s.view;
        if (s.page)
            VideoStore.page = s.page;
        if (s.urlSheet !== undefined)
            test.window.urlSheetOpen = Boolean(s.urlSheet);
        else
            test.window.urlSheetOpen = false;
        if (s.emptyPlaylists === true)
            VideoQueue.playlists = [];
        else if (s.restorePlaylists === true)
            VideoQueue.listPlaylists();
        if (s.seedFixtures && s.seedFixtures.length > 0 && VideoStore.continueWatching(1).length === 0) {
            for (let i = 0; i < s.seedFixtures.length; i++) {
                const f = s.seedFixtures[i];
                VideoStore.saveProgress(f.path, f.pos, f.dur, f.title);
                if (f.fav)
                    VideoStore.toggleFavorite(f.path);
            }
        }
        if (s.empty === true) {
            VideoLibrary.items = [];
            VideoLibrary.results = [];
            VideoLibrary.folders = [];
            VideoStore.clearHistory();
        }
        if (s.scan) {
            VideoLibrary.scan(true);
        }
        if (s.synthetic > 0) {
            const arr = [];
            for (let i = 0; i < s.synthetic; i++) {
                arr.push({
                    path: "/fake/Videos/Synthetic/clip_" + i + ".mp4",
                    title: "Synthetic Video " + (i + 1),
                    folder: "/fake/Videos/Synthetic",
                    mtime: Date.now() - i * 1000,
                    size: 1024 * 1024 * (10 + (i % 80)),
                    dur: 60 + (i % 7200),
                    w: (i % 2 === 0) ? 1920 : 1280,
                    h: (i % 2 === 0) ? 1080 : 720,
                    thumb: ""
                });
            }
            VideoLibrary.items = arr;
            VideoLibrary._recomputeResults();
        }

        if (s.scrollRatio !== undefined) {
            scrollTimer.ratio = Number(s.scrollRatio);
            scrollTimer.restart();
        } else {
            scrollTimer.stop();
        }

        if (s.openTileMenu === true) {
            menuTimer.restart();
        } else {
            menuTimer.stop();
            const openM = test._findTileMenu(test.window.contentItem);
            if (openM && typeof openM.close === "function")
                openM.close();
        }

        if (s.openSortMenu === true) {
            sortMenuTimer.restart();
        } else {
            sortMenuTimer.stop();
        }

        if (s.tooltipTarget) {
            tooltipTimer.targetKind = String(s.tooltipTarget);
            tooltipTimer.restart();
        } else {
            tooltipTimer.stop();
            test._clearShotTip();
        }

        if (s.hoverTile === true) {
            hoverTileTimer.restart();
        } else {
            hoverTileTimer.stop();
        }

        if (s.midPageChange === true) {
            midPageTimer.restart();
        } else {
            midPageTimer.stop();
        }

        if (s.midFolderChange) {
            midFolderTimer.folderPath = String(s.midFolderChange);
            midFolderTimer.restart();
        } else {
            midFolderTimer.stop();
        }

        if (s.midMenuOpen === true) {
            midMenuTimer.restart();
        } else {
            midMenuTimer.stop();
        }

        take.interval = s.wait || 1200;
        take.start();
    }

    function _findFirstVideoTile(item) {
        if (!item)
            return null;
        if (item.forceHovered !== undefined && item.videoPath !== undefined && item.visible && item.width > 40)
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const f = test._findFirstVideoTile(kids[i]);
            if (f)
                return f;
        }
        return null;
    }

    Timer {
        id: hoverTileTimer
        interval: 600
        repeat: false
        onTriggered: {
            const t = test._findFirstVideoTile(test.window.contentItem);
            if (t)
                t.forceHovered = true;
            else
                console.warn("SHOT-WARN hover tile not found");
        }
    }

    Timer {
        id: midPageTimer
        interval: 500
        repeat: false
        onTriggered: {
            VideoStore.page = "settings";
        }
    }

    Timer {
        id: midFolderTimer
        property string folderPath: ""
        interval: 500
        repeat: false
        onTriggered: {
            VideoLibrary.openFolder(midFolderTimer.folderPath);
        }
    }

    Timer {
        id: midMenuTimer
        interval: 500
        repeat: false
        onTriggered: {
            const m = test._findTileMenu(test.window.contentItem);
            const items = VideoLibrary.results || [];
            if (m && items.length > 0) {
                if (typeof m.openTileMenu === "function")
                    m.openTileMenu(items[0], 140, 220);
                else
                    m.openFor(items[0], 140, 220);
            }
        }
    }

    property var _shotTip: null

    function _clearShotTip(): void {
        if (test._shotTip) {
            test._shotTip.destroy();
            test._shotTip = null;
        }
    }

    function _findTopFolderBtn(item) {
        if (!item)
            return null;
        if (item.iconName === "folder_open" && item.visible && item.width > 0)
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const f = test._findTopFolderBtn(kids[i]);
            if (f)
                return f;
        }
        return null;
    }

    function _findRailBtn(item) {
        if (!item)
            return null;
        if (item.entry && item.entry.id === "library" && item.visible && item.width > 0)
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const f = test._findRailBtn(kids[i]);
            if (f)
                return f;
        }
        return null;
    }

    Timer {
        id: tooltipTimer
        property string targetKind: ""
        interval: 600
        repeat: false
        onTriggered: {
            test._clearShotTip();
            const isRail = tooltipTimer.targetKind === "rail";
            const isTile = tooltipTimer.targetKind === "tile";
            const target = isTile
                ? test._findFirstVideoTile(test.window.contentItem)
                : (isRail
                    ? test._findRailBtn(test.window.contentItem)
                    : test._findTopFolderBtn(test.window.contentItem));
            if (!target) {
                console.warn("SHOT-WARN tooltip target not found: " + tooltipTimer.targetKind);
                return;
            }
            const c = Qt.createQmlObject(
                'import QtQuick; import qs.modules.common.video; VideoToolTip { delay: 0; maxTextWidth: 420; }',
                test.window.contentItem,
                "shot_tip"
            );
            c.target = target;
            if (isTile) {
                const fn = String(target.videoPath || "").split("/").pop();
                c.text = fn || String(target.title || "");
                c.side = "auto";
            } else {
                c.text = isRail ? "Library" : "Open folder";
                c.side = isRail ? "right" : "auto";
            }
            c.active = true;
            test._shotTip = c;
        }
    }

    Timer {
        id: scrollTimer
        property real ratio: 0
        interval: 600
        repeat: false
        onTriggered: {
            const f = test._findFlickable(test.window.contentItem);
            if (f) {
                const maxY = Math.max(0, f.contentHeight - f.height);
                f.contentY = Math.round(maxY * scrollTimer.ratio);
            }
        }
    }

    Timer {
        id: menuTimer
        interval: 600
        repeat: false
        onTriggered: {
            const m = test._findTileMenu(test.window.contentItem);
            const items = VideoLibrary.results || [];
            if (m && items.length > 0) {
                if (typeof m.openTileMenu === "function")
                    m.openTileMenu(items[0], 120, 220);
                else
                    m.openFor(items[0], 120, 220);
            }
        }
    }

    Timer {
        id: sortMenuTimer
        interval: 600
        repeat: false
        onTriggered: {
            const p = test._findSortOpener(test.window.contentItem);
            if (p)
                p.openSortMenu();
        }
    }

    function _findOpenPopupItem(item) {
        if (!item)
            return null;
        if (item.visible && item.opened === true && item.contentItem && item.background) {
            return { item: item.background.parent || item.contentItem, x: item.x, y: item.y };
        }
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const p = test._findOpenPopupItem(kids[i]);
            if (p)
                return p;
        }
        return null;
    }

    function _findOpenPopupInOverlay() {
        const ov = test.window && test.window.Overlay ? test.window.Overlay.overlay : null;
        if (!ov)
            return null;
        const kids = ov.children || [];
        for (let i = kids.length - 1; i >= 0; i--) {
            const k = kids[i];
            if (k && k.visible && k.width > 10 && k.height > 10) {
                const pt = k.mapToItem(test.window.contentItem, 0, 0);
                // Popup's wrapper item may lack a QML engine; walk children for a QML-owned item
                if (k.children && k.children.length > 0) {
                    const inner = k.children[0];
                    if (inner && inner.visible)
                        return { item: inner, x: Math.round(pt.x + inner.x), y: Math.round(pt.y + inner.y) };
                }
                return { item: k, x: Math.round(pt.x), y: Math.round(pt.y) };
            }
        }
        return null;
    }

    Timer {
        id: take
        onTriggered: {
            const out = test.shots[test.at].out;
            const kids = test.window.contentItem.children || [];
            const base = kids[0];
            if (!base) {
                test.at++;
                test.next();
                return;
            }
            const finishShot = function () {
                console.warn("SHOT " + (out || "done"));
                test.at++;
                test.next();
            };
            const grabOverlay = function () {
                // URL sheet loader (index 2 in VideoWindow.qml)
                if (test.window.urlSheetOpen && kids.length > 2 && kids[2] && kids[2].item) {
                    const us = kids[2].item;
                    const pt = us.mapToItem(test.window.contentItem, 0, 0);
                    us.grabToImage(function (ur) {
                        if (out)
                            ur.saveToFile(out + ".overlay.png");
                        console.warn("SHOT_OVERLAY " + out + " " + Math.round(pt.x) + " " + Math.round(pt.y));
                        finishShot();
                    });
                    return;
                }
                // Check Overlay.overlay for open Popup (VideoTileMenu, sortPopup)
                const ov = test.window.Overlay ? test.window.Overlay.overlay : null;
                if (ov && ov.children) {
                    for (let i = ov.children.length - 1; i >= 0; i--) {
                        const k = ov.children[i];
                        if (k && k.visible && k.width > 10 && k.height > 10 && typeof k.grabToImage === "function") {
                            const pt = k.mapToItem(test.window.contentItem, 0, 0);
                            k.grabToImage(function (pr) {
                                if (out)
                                    pr.saveToFile(out + ".overlay.png");
                                console.warn("SHOT_OVERLAY " + out + " " + Math.round(pt.x) + " " + Math.round(pt.y));
                                finishShot();
                            });
                            return;
                        }
                    }
                }
                // Also check VideoTileMenu or sortPopup owned inside homeLoader
                const found = test._findOpenPopupItem(base);
                if (found && found.item && typeof found.item.grabToImage === "function") {
                    const pt = found.item.mapToItem(test.window.contentItem, 0, 0);
                    found.item.grabToImage(function (pr) {
                        if (out)
                            pr.saveToFile(out + ".overlay.png");
                        console.warn("SHOT_OVERLAY " + out + " " + Math.round(pt.x) + " " + Math.round(pt.y));
                        finishShot();
                    });
                    return;
                }
                finishShot();
            };

            if (test.shots[test.at].tooltipTarget) {
                base.grabToImage(function (r) {
                    if (out)
                        r.saveToFile(out);
                    if (test._shotTip && test._shotTip._tipItem && typeof test._shotTip._tipItem.grabToImage === "function") {
                        const ti = test._shotTip._tipItem;
                        const pt = ti.mapToItem(test.window.contentItem, 0, 0);
                        ti.grabToImage(function (tr) {
                            if (out)
                                tr.saveToFile(out + ".overlay.png");
                            console.warn("SHOT_OVERLAY " + out + " " + Math.round(pt.x) + " " + Math.round(pt.y));
                            finishShot();
                        });
                        return;
                    }
                    finishShot();
                });
                return;
            }

            base.grabToImage(function (r) {
                if (out)
                    r.saveToFile(out);
                grabOverlay();
            });
        }
    }
}
