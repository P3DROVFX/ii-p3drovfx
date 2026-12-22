import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Create / edit a playlist (§10.2, quadro PlaylistEditar). Creation is always private.
// Cancel with unsaved changes asks for a second click ("Discard changes", 4 s).
MusicSideSheet {
    id: root
    property var args: ({})
    readonly property bool isSourcePlaylist: !MusicSources.online || (!!args.source && args.source !== "online")
    readonly property string playlistSource: args.source || MusicSources.current
    readonly property bool editing: !!args.playlistId
    readonly property string initialTitle: args.title || ""
    readonly property string initialDescription: args.description || ""
    readonly property bool dirty: titleField.text !== initialTitle || descriptionField.text !== initialDescription
    property bool saving: false
    property string error: ""
    property bool confirmDiscard: false
    signal done()

    title: editing ? Translation.tr("Edit playlist") : Translation.tr("New playlist")
    owner: editing ? initialTitle : (isSourcePlaylist ? MusicSources.name : Translation.tr("Created as private"))
    symbol: editing ? "edit" : "playlist_add"
    onCloseRequested: done()
    Component.onCompleted: titleField.focusField()
    Keys.onEscapePressed: done()

    function cancel() {
        if (dirty && !confirmDiscard) {
            confirmDiscard = true;
            discardTimer.restart();
            return;
        }
        done();
    }
    Timer {
        id: discardTimer
        interval: MusicStyle.sheetDiscardDelay
        onTriggered: root.confirmDiscard = false
    }
    function save() {
        const t = titleField.text.trim();
        if (!t) {
            titleField.errorText = Translation.tr("The title is required");
            titleField.focusField();
            return;
        }
        saving = true;
        error = "";
        const d = descriptionField.text.trim();
        const finish = (result, playlistId) => {
            saving = false;
            if (!result.ok) {
                error = Translation.tr("Could not save. Your changes are still here.");
                return;
            }
            if (!isSourcePlaylist) MusicStore.loadPlaylists();
            MusicStore.forget(k => k.includes("library") || (playlistId && k.includes(playlistId)));
            MusicStore.playlistChanged(playlistId);
            MusicStore.toast(editing ? Translation.tr("Playlist saved") : Translation.tr("Playlist created"), "check", "info", "", null);
            if (!editing && typeof args.onCreated === "function") args.onCreated({ playlistId: playlistId, title: t });
            done();
            if (!editing && playlistId && typeof args.onCreated !== "function") MusicNav.openPlaylist(t, playlistId);
        };
        if (isSourcePlaylist) {
            const beforeIds = (MusicSources.playlists || []).map(p => p.id || p.playlistId);
            MusicSources.mutate({ op: "sourcePlaylist", source: root.playlistSource, action: "create", title: t }, result => {
                if (!result.ok) {
                    finish(result, "");
                    return;
                }
                const after = (MusicSources.playlists || []).find(p => !beforeIds.includes(p.id || p.playlistId) && p.title === t)
                    || (MusicSources.playlists || []).find(p => p.title === t);
                finish(result, after?.id || after?.playlistId || "");
            });
        } else if (editing) {
            MusicStore.backend.playlistEdit(args.playlistId, t, d, result => finish(result, args.playlistId));
        } else {
            MusicStore.backend.createPlaylist(t, result => finish(result, result.data?.playlistId || ""), d);
        }
    }

    MusicField {
        fill: MusicStyle.colFieldOnSheet
        id: titleField
        Layout.fillWidth: true
        label: Translation.tr("Title")
        text: root.initialTitle
        maxLength: MusicStyle.playlistTitleMax
        onTextEdited: errorText = ""
        onAccepted: root.save()
    }
    MusicField {
        fill: MusicStyle.colFieldOnSheet
        id: descriptionField
        visible: !root.isSourcePlaylist
        Layout.fillWidth: true
        label: Translation.tr("Description (optional)")
        text: root.initialDescription
        multiline: true
        maxLength: MusicStyle.playlistDescriptionMax
    }
    Rectangle {
        visible: !root.isSourcePlaylist
        Layout.fillWidth: true
        implicitHeight: note.implicitHeight + MusicStyle.gap * 2
        radius: MusicStyle.radiusSmall
        color: MusicStyle.colSurfaceHighest
        RowLayout {
            id: note
            anchors.fill: parent
            anchors.leftMargin: MusicStyle.explainCardPad
            anchors.rightMargin: MusicStyle.explainCardPad
            spacing: MusicStyle.gap
            MusicIcon {
                symbol: "lock"
                size: MusicStyle.iconSmall
                color: MusicStyle.colSubtext
            }
            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Private. Cover and privacy cannot be changed in this version.")
                wrapMode: Text.Wrap
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
    }

    footer: [
        MusicText {
            Layout.fillWidth: true
            visible: root.error.length > 0
            text: root.error
            wrapMode: Text.Wrap
            color: MusicStyle.colError
            font.pixelSize: MusicStyle.textSmallSize
        },
        MusicDashedButton {
            Layout.fillWidth: true
            label: root.confirmDiscard ? Translation.tr("Discard changes") : Translation.tr("Cancel")
            isEnabled: !root.saving
            onClicked: root.cancel()
        },
        MusicButton {
            Layout.fillWidth: true
            kind: "filled"
            size: MusicStyle.heroActionSize
            symbol: "check"
            label: root.editing ? Translation.tr("Save") : Translation.tr("Create")
            busy: root.saving
            onClicked: root.save()
        }
    ]
}
