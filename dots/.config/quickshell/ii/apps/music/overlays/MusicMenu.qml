pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music
import qs.modules.ii.contextMenu

// MusicMenu (§10.1): hst container r23, grouped items (hi, r18), 48 px pill items.
// Opened through MusicStore.openMenu(context, item, anchor, x, y).
Item {
    id: root
    property var spec: null
    property bool opened: false
    property Item returnFocus: null
    // Grows from and shrinks back into the control that opened it (or the click point).
    property real originX: 0
    property real originY: 0
    property real anchorX: 0
    property real anchorY: 0
    property real anchorHeight: 0
    property bool anchored: false
    property bool originRight: false
    property bool originBottom: false
    readonly property var item: spec?.item ?? null
    readonly property var groups: buildGroups(spec)

    function artistsOf(it) {
        const names = Array.isArray(it?.artists) ? it.artists : [];
        const ids = Array.isArray(it?.artistIds) ? it.artistIds : [];
        return names.map((a, i) => ({ name: typeof a === "string" ? a : a?.name || "", id: ids[i] || a?.id || "" })).filter(a => a.id);
    }

    function buildGroups(s) {
        if (s?.groups) return s.groups.filter(g => g.length);
        const it = s?.item;
        if (!it) return [];
        const g1 = [], g2 = [], g3 = [], g4 = [];
        const track = !!it.videoId;
        const itId = String(it.videoId || it.id || it.browseId || it.playlistId || "");
        const itKind = (track || itId.startsWith("local:") || itId.startsWith("jf-"))
            ? MusicSources.sourceKindOf(itId)
            : (MusicSources.online ? "online" : MusicSources.current);
        const isOnlineItem = itKind === "online";
        const isLocalItem = itKind === "local";
        const isServerItem = !isOnlineItem && !isLocalItem;
        const sameSource = itKind === MusicSources.current;
        const canRemoteMutate = MusicSources.canRemoteMutate(itKind);
        const serverOffline = isServerItem && !canRemoteMutate;
        const itemUnavailable = track && (it.available === false || it.missing === true);
        const canPlayItem = track
            ? (it.missing !== true && MusicSources.isTrackPlayable(it))
            : !serverOffline;
        const canMutateItem = !itemUnavailable && canRemoteMutate;
        const canStartMix = canPlayItem && ((isServerItem && canRemoteMutate) || (isOnlineItem && sameSource));
        const radioLabel = isServerItem ? Translation.tr("Instant Mix") : Translation.tr("Start radio");
        const ctx = s.context;
        if (ctx === "queue") {
            if (canPlayItem)
                g1.push({ icon: "play_arrow", label: Translation.tr("Play now"), run: () => MusicPlayer.selectTrack(s.index) });
            if (canStartMix)
                g1.push({ icon: "radio", label: radioLabel, run: () => MusicStore.startRadio(it) });
        } else if (track) {
            if (canPlayItem) {
                g1.push({ icon: "play_arrow", label: Translation.tr("Play"), shortcut: "Enter", run: () => MusicPlayer.playRadio(it, "") });
                g1.push({ icon: "queue_play_next", label: Translation.tr("Play next"), run: () => MusicPlayer.enqueue(it, true) });
                g1.push({ icon: "add_to_queue", label: Translation.tr("Add to queue"), run: () => MusicPlayer.enqueue(it, false) });
            }
            if (ctx !== "playlistOwn" && it.type !== "episode" && canStartMix)
                g1.push({ icon: "radio", label: radioLabel, run: () => MusicStore.startRadio(it) });
        } else {
            if (canPlayItem)
                g1.push({ icon: "play_arrow", label: Translation.tr("Play"), run: () => MusicStore.playContainer(it, it.title) });
            g1.push({ icon: "open_in_new", label: Translation.tr("Open"), run: () => MusicStore.activate(it, null, 0, it.title) });
            if (MusicDownloads.canDownloadCollection(it))
                g1.push({
                    icon: "download",
                    label: it.type === "album" ? Translation.tr("Download album") : Translation.tr("Download playlist"),
                    badge: MusicDownloads.isDownloading ? Translation.tr("Queue") : "",
                    run: () => MusicDownloads.requestDownload(it)
                });
        }
        if (track && sameSource && canMutateItem && (!isOnlineItem || MusicStore.signedIn) && it.type !== "episode")
            g2.push({ icon: "playlist_add", label: Translation.tr("Add to playlist"), run: () => MusicStore.openSheet("addToPlaylist", { item: it }) });
        if (track && sameSource && canMutateItem && (isOnlineItem ? MusicStore.caps.like : true)) {
            const liked = MusicStore.likeState(it) === "yes";
            g2.push({ icon: liked ? "heart_minus" : "favorite", label: liked ? Translation.tr("Remove like") : Translation.tr("Like"), run: () => MusicStore.toggleLike(it) });
        }
        if (ctx === "player" && track && isOnlineItem && sameSource && MusicStore.caps.saveSong && it.type !== "episode" && !it.isEpisode) {
            const kept = MusicStore.songSavedState(it.videoId) === "yes";
            g2.push({ icon: kept ? "library_add_check" : "library_add", label: kept ? Translation.tr("Remove from library") : Translation.tr("Save to library"), run: () => MusicStore.toggleSongSaved(it) });
        }
        if (track && MusicDownloads.canDownloadTrack(it)) {
            g2.push({
                icon: "download",
                label: Translation.tr("Download song"),
                badge: MusicDownloads.isDownloading ? Translation.tr("Queue") : "",
                run: () => MusicDownloads.requestDownload(it)
            });
        }
        if (!track && isOnlineItem && sameSource && it.type === "album" && MusicStore.caps.saveAlbum && it.browseId)
            g2.push({ icon: "library_add", label: Translation.tr("Save to library"), run: () => MusicStore.toggleSaved(it.browseId) });
        if (isOnlineItem && sameSource && canMutateItem && MusicStore.caps.dismiss && it.feedbackId)
            g2.push({ icon: "thumb_down", label: Translation.tr("Don't recommend"), run: () => MusicStore.dismiss(it) });
        if (sameSource && !itemUnavailable) {
            const artists = artistsOf(it).slice(0, 3);
            for (const a of artists)
                g3.push({ icon: "person", label: artists.length > 1 ? a.name : Translation.tr("Go to artist"), run: () => MusicNav.openArtist(a.name, a.id) });
            const albumId = it.albumId || it.album?.id;
            if (track && albumId)
                g3.push({ icon: "album", label: Translation.tr("Go to album"), run: () => MusicNav.openAlbum(it.album?.name || it.album || "", albumId) });
        } else if (!sameSource && track) {
            const srcLabel = MusicNav.sourceLabelFor(itKind);
            if (srcLabel)
                g3.push({ icon: "open_in_new", label: Translation.tr("Open in %1").arg(srcLabel), run: () => MusicNav.openPlayingSource(it) });
        }
        const ownPid = String(it.ownPlaylistId || "");
        const isReadOnlyLocalM3u = ownPid.startsWith("m3u:") || ownPid.includes(":m3u:");
        const isSourceOwnPlaylist = ownPid.length > 0 && !isReadOnlyLocalM3u && MusicStore.isSourcePlaylistId(ownPid);
        const ownPlaylistCanMutate = MusicSources.canRemoteMutate(ownPid ? MusicSources.sourceKindOf(ownPid) : itKind);
        if (ctx === "playlistOwn" && ownPid && !isReadOnlyLocalM3u && ownPlaylistCanMutate && (it.setVideoId || isSourceOwnPlaylist))
            g3.push({ icon: "playlist_remove", label: Translation.tr("Remove from this playlist"), danger: true, run: () => MusicStore.removeFromPlaylist(it) });
        if (ctx === "queue" && s.index >= 0)
            g3.push({ icon: "remove_circle", label: Translation.tr("Remove from queue"), danger: true, run: () => MusicPlayer.queueRemove(s.index) });
        if (track && ctx !== "player" && ctx !== "queue" && !MusicStore.nowPlayingOpen)
            g4.push({ icon: "checklist", label: MusicSelection.has(it) ? Translation.tr("Remove from the selection") : Translation.tr("Select"), shortcut: "Ctrl", run: () => MusicSelection.toggle(it) });
        if (ctx === "player") {
            // The full-page players have no Music/Video switch on the stage.
            if (MusicStore.npFullPage && isOnlineItem && MusicSources.online)
                g4.push({ icon: "smart_display", label: MusicPlayer.videoState === "off" ? Translation.tr("Show video") : Translation.tr("Hide video"), run: () => MusicPlayer.setVideo(MusicPlayer.videoState === "off") });
            g4.push({ icon: "picture_in_picture_alt", label: Translation.tr("Mini player"), shortcut: "Ctrl M", run: () => MusicStore.miniOpen = true });
            g4.push({ icon: "minimize", label: Translation.tr("Minimize to the tray"), shortcut: "Ctrl B", run: () => MusicStore.background = true });
            g4.push({ icon: "fullscreen", label: Translation.tr("Ambient mode"), shortcut: "F", run: () => MusicStore.ambientOpen = true });
            g4.push({ icon: "bedtime", label: MusicStore.sleepAtTrackEnd ? Translation.tr("Keep playing after this track") : Translation.tr("Stop at the end of this track"), run: () => MusicStore.setSleepTimer(MusicStore.sleepAtTrackEnd ? 0 : -1) });
            if (MusicDownloads.isDownloading) {
                g4.push({
                    icon: "cancel",
                    label: Translation.tr("Cancel download"),
                    danger: true,
                    run: () => MusicDownloads.cancel()
                });
            }
            g4.push({ icon: MusicPlayer.muted ? "volume_up" : "volume_off", label: MusicPlayer.muted ? Translation.tr("Unmute") : Translation.tr("Mute"), shortcut: "M", run: () => MusicPlayer.toggleMute() });
            g4.push({ icon: "stop", label: Translation.tr("Stop"), run: () => MusicPlayer.clear() });
        }
        return [g1, g2, g3, g4].filter(g => g.length);
    }

    function menuButtons() {
        const list = [];
        for (let i = 0; i < groupRepeater.count; i++) {
            const g = groupRepeater.itemAt(i);
            if (!g) continue;
            const col = g.children[0];
            if (!col) continue;
            for (let j = 0; j < col.children.length; j++) {
                const c = col.children[j];
                if (c && c.enabled && c.visible && typeof c.clicked === "function")
                    list.push(c);
            }
        }
        return list;
    }

    function isOverEnabledEntry(sourceItem, x, y) {
        const fp = menuFlick.mapFromItem(sourceItem, x, y);
        if (fp.x < 0 || fp.x > menuFlick.width || fp.y < 0 || fp.y > menuFlick.height)
            return false;
        const btns = menuButtons();
        for (let i = 0; i < btns.length; i++) {
            const btn = btns[i];
            const p = btn.mapFromItem(sourceItem, x, y);
            if (p.x >= 0 && p.x <= btn.width && p.y >= 0 && p.y <= btn.height)
                return true;
        }
        return false;
    }

    function ensureVisible(item) {
        const p = item.mapToItem(content, 0, 0);
        if (p.y < menuFlick.contentY)
            menuFlick.contentY = p.y;
        else if (p.y + item.height > menuFlick.contentY + menuFlick.height)
            menuFlick.contentY = p.y + item.height - menuFlick.height;
    }

    function moveFocus(delta) {
        const btns = menuButtons();
        if (!btns.length) return;
        const cur = btns.findIndex(b => b.activeFocus);
        const next = cur < 0
            ? (delta >= 0 ? 0 : btns.length - 1)
            : (cur + delta + btns.length) % btns.length;
        btns[next].forceActiveFocus();
        ensureVisible(btns[next]);
    }

    function focusEdge(first) {
        const btns = menuButtons();
        if (!btns.length) return;
        const btn = first ? btns[0] : btns[btns.length - 1];
        btn.forceActiveFocus();
        ensureVisible(btn);
    }

    function reposition() {
        const pad = MusicStyle.gapSmall;
        const h = panel.height;
        const maxX = Math.max(pad, width - panel.width - pad);
        const px = Math.max(pad, Math.min(anchorX, maxX));
        const flipY = anchorY + h > height - pad && anchorY - h - anchorHeight >= pad;
        const rawY = flipY ? anchorY - h - anchorHeight : anchorY;
        const maxY = Math.max(pad, height - h - pad);
        const py = Math.max(pad, Math.min(rawY, maxY));
        panel.x = px;
        panel.y = py;
        originRight = anchored ? (originX >= px + panel.width / 2) : (px < anchorX - 1);
        originBottom = flipY;
    }

    function show(s) {
        spec = s;
        if (!groups.length) {
            opened = false;
            motion.stop();
            spec = null;
            return;
        }
        const sx = s.x ?? 0;
        const sy = s.y ?? 0;
        anchored = !!s.anchor;
        anchorX = sx;
        anchorY = sy;
        anchorHeight = 0;
        originX = sx;
        originY = sy;
        if (s.anchor) {
            const c = s.anchor.mapToItem(root, s.anchor.width / 2, s.anchor.height / 2);
            originX = c.x;
            originY = c.y;
            const p = s.anchor.mapToItem(root, s.anchor.width, s.anchor.height);
            anchorX = p.x - MusicStyle.menuWidth;
            anchorY = p.y;
            anchorHeight = s.anchor.height;
        }
        returnFocus = s.anchor || Window.activeFocusItem;
        dismissGuard.armed = !anchored;
        const wasVisible = root.visible;
        menuFlick.contentY = 0;
        opened = true;
        reposition();
        if (!wasVisible)
            motion.playEnter(true);
        panel.forceActiveFocus();
        Qt.callLater(() => { if (root.opened) root.reposition(); });
    }
    function close() {
        if (!opened) return;
        opened = false;
        dismissGuard.armed = false;
        const target = returnFocus;
        returnFocus = null;
        if (target && typeof target.forceActiveFocus === "function")
            target.forceActiveFocus();
    }

    ContextMenuMotion {
        id: motion
        closing: !root.opened
        onExitFinished: {
            if (!root.opened)
                root.spec = null;
        }
    }

    anchors.fill: parent
    visible: opened || motion.reveal > 0
    z: 30

    // Outside press closes, without passing the press through.
    MouseArea {
        anchors.fill: parent
        visible: root.opened
        enabled: root.opened
        acceptedButtons: Qt.AllButtons
        onPressed: root.close()
    }

    // Mirrors DesktopMenu's dismiss guard: when opened under the pointer, a second
    // click before moving past moveThreshold dismisses instead of choosing row 0.
    MouseArea {
        id: dismissGuard
        anchors.fill: parent
        z: 2
        readonly property real moveThreshold: 6
        property bool armed: false
        visible: root.opened && armed
        enabled: root.opened && armed
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: root.isOverEnabledEntry(dismissGuard, mouseX, mouseY)
            ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPositionChanged: mouse => {
            if (Math.abs(mouse.x - root.originX) <= moveThreshold
                && Math.abs(mouse.y - root.originY) <= moveThreshold)
                return;
            armed = false;
        }
        onPressed: mouse => {
            if (Math.abs(mouse.x - root.originX) > moveThreshold
                || Math.abs(mouse.y - root.originY) > moveThreshold) {
                armed = false;
                mouse.accepted = false;
                return;
            }
            root.close();
        }
    }

    Rectangle {
        id: panel
        z: 1
        width: MusicStyle.menuWidth
        readonly property real maxHeight: Math.max(0, root.height - MusicStyle.gapSmall * 2)
        implicitHeight: content.implicitHeight + MusicStyle.menuPad * 2
        height: Math.min(implicitHeight, maxHeight)
        radius: MusicStyle.cardCoverRadius
        color: MusicStyle.colFloatingSurface
        enabled: root.opened
        opacity: motion.reveal
        scale: motion.scale
        transformOrigin: root.originBottom
            ? (root.originRight ? Item.BottomRight : Item.BottomLeft)
            : (root.originRight ? Item.TopRight : Item.TopLeft)
        onHeightChanged: if (root.opened) root.reposition()
        onImplicitHeightChanged: if (root.opened) root.reposition()
        Keys.onEscapePressed: event => {
            event.accepted = true;
            root.close();
        }
        Keys.onUpPressed: event => {
            event.accepted = true;
            root.moveFocus(-1);
        }
        Keys.onDownPressed: event => {
            event.accepted = true;
            root.moveFocus(1);
        }
        Keys.onTabPressed: event => {
            event.accepted = true;
            root.moveFocus(1);
        }
        Keys.onBacktabPressed: event => {
            event.accepted = true;
            root.moveFocus(-1);
        }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Home) {
                event.accepted = true;
                root.focusEdge(true);
            } else if (event.key === Qt.Key_End) {
                event.accepted = true;
                root.focusEdge(false);
            }
        }
        // Swallow clicks on the panel's own padding.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }

        Flickable {
            id: menuFlick
            anchors.fill: parent
            anchors.margins: MusicStyle.menuPad
            clip: true
            contentWidth: width
            contentHeight: content.implicitHeight
            interactive: contentHeight > height
            boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            ScrollBar.vertical: MusicScrollBar {
                visible: menuFlick.contentHeight > menuFlick.height
            }
            TouchpadScrollHandler {
                flickable: menuFlick
                forceEnabled: true
                bounce: MusicStyle.scrollBounce
            }

            ColumnLayout {
                id: content
                width: menuFlick.width
                spacing: MusicStyle.menuGroupGap
                // Track header: cover 44 + title + subtitle. Action menus without an item have none.
                RowLayout {
                    visible: !!root.item
                    Layout.fillWidth: true
                    Layout.margins: MusicStyle.gapSmall
                    spacing: MusicStyle.gap
                    MusicCover {
                        size: MusicStyle.trackCover
                        radius: MusicStyle.radiusSmall
                        url: root.item?.thumbnail || root.item?.coverUrl || ""
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        MusicText {
                            Layout.fillWidth: true
                            text: root.item?.title || ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: MusicStyle.colOnSurface
                            font.pixelSize: MusicStyle.textLabelSize
                            font.weight: MusicStyle.textSectionWeight
                        }
                        MusicArtistLinks {
                            Layout.fillWidth: true
                            readonly property bool sameSource: !root.item?.videoId || MusicSources.sourceKindOf(root.item.videoId) === MusicSources.current
                            readonly property var albumLink: MusicNav.albumOf(root.item)
                            readonly property bool isTrack: !!(root.item?.videoId)
                            artists: sameSource ? MusicNav.artistsOf(root.item) : []
                            albumName: sameSource && isTrack ? albumLink.name : ""
                            albumId: sameSource && isTrack ? albumLink.id : ""
                            fallbackText: MusicStore.cardSubtitle(root.item)
                            visible: hasLinks || fallbackText.length > 0
                            color: MusicStyle.colSubtext
                            pixelSize: MusicStyle.textSmallSize
                            onNavigated: root.close()
                        }
                    }
                }
                Repeater {
                    id: groupRepeater
                    model: root.groups
                    Rectangle {
                        id: group
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: groupCol.implicitHeight + MusicStyle.gapTiny * 2
                        radius: MusicStyle.menuGroupRadius
                        color: MusicStyle.colSurfaceHigh
                        ColumnLayout {
                            id: groupCol
                            anchors.fill: parent
                            anchors.margins: MusicStyle.gapTiny
                            spacing: 0
                            Repeater {
                                model: group.modelData
                                AbstractButton {
                                    id: entry
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: MusicStyle.menuItemHeight
                                    leftPadding: MusicStyle.menuItemPadLeft
                                    rightPadding: MusicStyle.menuItemPadRight
                                    enabled: !modelData.disabled
                                    opacity: enabled ? 1 : MusicStyle.disabledOpacity
                                    hoverEnabled: true
                                    focusPolicy: Qt.StrongFocus
                                    Accessible.name: modelData.label
                                    readonly property color tint: modelData.danger ? MusicStyle.colError : MusicStyle.colOnSurface
                                    Keys.onReturnPressed: event => {
                                        event.accepted = true;
                                        entry.clicked();
                                    }
                                    Keys.onEnterPressed: event => {
                                        event.accepted = true;
                                        entry.clicked();
                                    }
                                    onClicked: {
                                        root.close();
                                        modelData.run();
                                    }
                                    // Claim the pointing hand by z so child content and focus rings never revert to the arrow.
                                    MouseArea {
                                        z: 9999
                                        anchors.fill: parent
                                        enabled: entry.enabled
                                        acceptedButtons: Qt.NoButton
                                        hoverEnabled: false
                                        cursorShape: Qt.PointingHandCursor
                                    }
                                    background: Rectangle {
                                        id: entryBg
                                        radius: MusicStyle.pill(height)
                                        color: "transparent"
                                        readonly property bool isPressed: entry.enabled && entry.down
                                        readonly property bool isHighlighted: entry.enabled
                                            && (entry.down || entry.hovered || entry.visualFocus || (entry.activeFocus && MusicStore.keyboardNav))
                                        Rectangle {
                                            id: entryFill
                                            anchors.fill: parent
                                            radius: parent.radius
                                            color: entryBg.isPressed ? MusicStyle.colSurfaceHighestActive : MusicStyle.colSurfaceHighest
                                            opacity: entryBg.isHighlighted ? 1 : 0
                                            Behavior on opacity {
                                                enabled: MusicStyle.animate
                                                NumberAnimation {
                                                    duration: MusicStyle.motionFast.duration
                                                    easing.type: MusicStyle.motionFast.type
                                                    easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                                                }
                                            }
                                            Behavior on color {
                                                enabled: MusicStyle.animate
                                                ColorAnimation {
                                                    duration: MusicStyle.motionFast.duration
                                                    easing.type: MusicStyle.motionFast.type
                                                    easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                                                }
                                            }
                                        }
                                        MusicFocusRing {
                                            active: entry.visualFocus || (entry.activeFocus && MusicStore.keyboardNav)
                                            inset: true
                                            radiusValue: parent.radius
                                        }
                                    }
                                    contentItem: RowLayout {
                                        spacing: MusicStyle.menuItemGap
                                        MusicIcon {
                                            symbol: entry.modelData.icon
                                            size: MusicStyle.iconNormal
                                            color: entry.tint
                                        }
                                        MusicText {
                                            Layout.fillWidth: true
                                            text: entry.modelData.label
                                            textFormat: Text.PlainText
                                            elide: Text.ElideRight
                                            color: entry.tint
                                            font.pixelSize: MusicStyle.textLabelSize
                                            font.weight: MusicStyle.menuItemTextWeight
                                        }
                                        MusicText {
                                            visible: !!entry.modelData.shortcut
                                            text: entry.modelData.shortcut || ""
                                            color: MusicStyle.colSubtext
                                            font.pixelSize: MusicStyle.textCaptionSize
                                            font.weight: MusicStyle.textCaptionWeight
                                        }
                                        MusicText {
                                            visible: !!entry.modelData.badge
                                            text: entry.modelData.badge || ""
                                            color: entry.modelData.danger ? MusicStyle.colError : MusicStyle.colSubtext
                                            font.pixelSize: MusicStyle.textCaptionSize
                                            font.weight: Font.Medium
                                        }
                                        // Choice menus (lyrics source): the chosen entry carries a check.
                                        MusicIcon {
                                            visible: entry.modelData.checked !== undefined
                                            opacity: entry.modelData.checked ? 1 : 0
                                            symbol: "check"
                                            size: MusicStyle.iconNormal
                                            color: MusicStyle.colPrimary
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
