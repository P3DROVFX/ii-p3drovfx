pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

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
        const ctx = s.context;
        if (ctx === "queue") {
            g1.push({ icon: "play_arrow", label: Translation.tr("Play now"), run: () => MusicPlayer.selectTrack(s.index) });
            g1.push({ icon: "radio", label: Translation.tr("Start radio"), run: () => MusicStore.startRadio(it) });
        } else if (track) {
            g1.push({ icon: "play_arrow", label: Translation.tr("Play"), shortcut: "Enter", run: () => MusicPlayer.playCollection([it], 0, "") });
            g1.push({ icon: "queue_play_next", label: Translation.tr("Play next"), run: () => MusicPlayer.enqueue(it, true) });
            g1.push({ icon: "add_to_queue", label: Translation.tr("Add to queue"), run: () => MusicPlayer.enqueue(it, false) });
            if (ctx !== "playlistOwn" && it.type !== "episode")
                g1.push({ icon: "radio", label: Translation.tr("Start radio"), run: () => MusicStore.startRadio(it) });
        } else {
            g1.push({ icon: "play_arrow", label: Translation.tr("Play"), run: () => MusicStore.playContainer(it, it.title) });
            g1.push({ icon: "open_in_new", label: Translation.tr("Open"), run: () => MusicStore.activate(it, null, 0, it.title) });
        }
        if (track && MusicStore.signedIn && it.type !== "episode")
            g2.push({ icon: "playlist_add", label: Translation.tr("Add to playlist"), run: () => MusicStore.openSheet("addToPlaylist", { item: it }) });
        if (track && MusicStore.caps.like) {
            const liked = MusicStore.likeState(it) === "yes";
            g2.push({ icon: liked ? "heart_minus" : "favorite", label: liked ? Translation.tr("Remove like") : Translation.tr("Like"), run: () => MusicStore.toggleLike(it) });
        }
        if (!track && it.type === "album" && MusicStore.caps.saveAlbum && it.browseId)
            g2.push({ icon: "library_add", label: Translation.tr("Save to library"), run: () => MusicStore.toggleSaved(it.browseId) });
        if (MusicStore.caps.dismiss && it.feedbackId)
            g2.push({ icon: "thumb_down", label: Translation.tr("Don't recommend"), run: () => MusicStore.dismiss(it) });
        const artists = artistsOf(it).slice(0, 3);
        for (const a of artists)
            g3.push({ icon: "person", label: artists.length > 1 ? a.name : Translation.tr("Go to artist"), run: () => MusicNav.go("artist", { id: a.id, title: a.name }) });
        const albumId = it.albumId || it.album?.id;
        if (track && albumId)
            g3.push({ icon: "album", label: Translation.tr("Go to album"), run: () => MusicNav.go("album", { id: albumId, title: it.album?.name || it.album || "" }) });
        if (ctx === "playlistOwn" && it.setVideoId && it.ownPlaylistId)
            g3.push({ icon: "playlist_remove", label: Translation.tr("Remove from this playlist"), danger: true, run: () => MusicStore.removeFromPlaylist(it) });
        if (ctx === "queue" && s.index >= 0)
            g3.push({ icon: "remove_circle", label: Translation.tr("Remove from queue"), danger: true, run: () => MusicPlayer.queueRemove(s.index) });
        if (ctx === "player") {
            g4.push({ icon: MusicPlayer.muted ? "volume_up" : "volume_off", label: MusicPlayer.muted ? Translation.tr("Unmute") : Translation.tr("Mute"), shortcut: "M", run: () => MusicPlayer.toggleMute() });
            g4.push({ icon: "stop", label: Translation.tr("Stop"), run: () => MusicPlayer.clear() });
        }
        return [g1, g2, g3, g4].filter(g => g.length);
    }

    function show(s) {
        spec = s;
        if (!groups.length) return;
        let px = s.x, py = s.y;
        originX = s.x;
        originY = s.y;
        if (s.anchor) {
            const c = s.anchor.mapToItem(root, s.anchor.width / 2, s.anchor.height / 2);
            originX = c.x;
            originY = c.y;
            const p = s.anchor.mapToItem(root, s.anchor.width, s.anchor.height);
            px = p.x - MusicStyle.menuWidth;
            py = p.y;
        }
        returnFocus = s.anchor || Window.activeFocusItem;
        opened = true;
        const h = panel.implicitHeight;
        panel.x = Math.max(MusicStyle.gapSmall, Math.min(px, width - panel.width - MusicStyle.gapSmall));
        panel.y = py + h > height - MusicStyle.gapSmall ? Math.max(MusicStyle.gapSmall, py - h - (s.anchor ? s.anchor.height : 0)) : py;
        panel.forceActiveFocus();
    }
    function close() {
        opened = false;
        if (returnFocus) returnFocus.forceActiveFocus();
        returnFocus = null;
    }

    anchors.fill: parent
    visible: opened || panel.opacity > 0
    z: 30

    // Outside press closes, without passing the press through.
    MouseArea {
        anchors.fill: parent
        enabled: root.opened
        acceptedButtons: Qt.AllButtons
        onPressed: root.close()
    }

    Rectangle {
        id: panel
        width: MusicStyle.menuWidth
        implicitHeight: content.implicitHeight + MusicStyle.menuPad * 2
        height: implicitHeight
        radius: MusicStyle.cardCoverRadius
        color: MusicStyle.colFloatingSurface
        opacity: root.opened ? 1 : 0
        transform: Scale {
            origin.x: root.originX - panel.x
            origin.y: root.originY - panel.y
            xScale: root.opened || !MusicStyle.animate ? 1 : MusicStyle.menuClosedScale
            yScale: xScale
            Behavior on xScale {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: root.opened ? MusicStyle.motionEnter.duration : MusicStyle.motionExit.duration
                    easing.type: root.opened ? MusicStyle.motionEnter.type : MusicStyle.motionExit.type
                    easing.bezierCurve: root.opened ? MusicStyle.motionEnter.bezierCurve : MusicStyle.motionExit.bezierCurve
                }
            }
        }
        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: root.opened ? MusicStyle.motionFast.duration : MusicStyle.motionExit.duration }
        }
        Keys.onEscapePressed: root.close()
        Keys.onUpPressed: nextItemInFocusChain(false).forceActiveFocus()
        Keys.onDownPressed: nextItemInFocusChain(true).forceActiveFocus()
        // Swallow clicks on the panel's own padding.
        MouseArea { anchors.fill: parent }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: MusicStyle.menuPad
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
                MusicText {
                    Layout.fillWidth: true
                    text: MusicStore.cardSubtitle(root.item)
                    visible: text.length > 0
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.textSmallSize
                }
            }
        }
        Repeater {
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
                            hoverEnabled: true
                            focusPolicy: Qt.StrongFocus
                            Accessible.name: modelData.label
                            readonly property color tint: modelData.danger ? MusicStyle.colError : MusicStyle.colOnSurface
                            onClicked: {
                                root.close();
                                modelData.run();
                            }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: MusicStyle.pill(height)
                                color: entry.hovered || entry.visualFocus ? MusicStyle.colSurfaceHighest : "transparent"
                                MusicFocusRing {
                                    active: entry.visualFocus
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
