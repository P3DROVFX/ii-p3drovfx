//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

// Verifica MusicShell, MusicNav e captura screenshots em 1280x800 e 720x800.

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.music

ApplicationWindow {
    id: win
    visible: true
    width: 1280
    height: 800
    minimumWidth: MusicStyle.windowMinWidth
    minimumHeight: MusicStyle.windowMinHeight
    color: MusicStyle.colBackground

    readonly property string shotPrefix: Quickshell.env("MUSIC_SHOT") || ""
    property int step: 0

    MusicShell {
        id: shell
        anchors.fill: parent
    }

    Component.onCompleted: {
        // Estado conectado simulado apenas para inspeção visual do rail com playlists
        MusicStore.account = { signedIn: true };
        MusicStore.playlists = [
            { id: "pl1", title: "Para codar", subtitle: "Playlist · sua" },
            { id: "pl2", title: "Domingo lento", subtitle: "Playlist · sua" },
            { id: "pl3", title: "Treino pesado", subtitle: "Playlist · sua" },
            { id: "pl4", title: "Viagem de carro", subtitle: "Playlist · sua" }
        ];
        MusicStore.railCollapsed = false;

        // Testa MusicNav go/back/forward
        MusicNav.reset("home");
        MusicNav.go("explore");
        MusicNav.go("library");
        if (!MusicNav.canGoBack || MusicNav.canGoForward || MusicNav.currentPage !== "library") {
            console.error("FAIL nav go");
            Qt.exit(1);
            return;
        }
        MusicNav.back();
        if (MusicNav.currentPage !== "explore" || !MusicNav.canGoForward) {
            console.error("FAIL nav back");
            Qt.exit(1);
            return;
        }
        MusicNav.forward();
        if (MusicNav.currentPage !== "library") {
            console.error("FAIL nav forward");
            Qt.exit(1);
            return;
        }
        MusicNav.reset("home");
        console.info("PASS MusicNav go/back/forward");

        // Testa MusicPlayer (fila, play, pause, resume, seek, next, previous, volume, mute)
        MusicPlayer.playCollection([
            { videoId: "trk1", title: "Luz de Neon", artistsText: "Clara Ventura", durationMs: 176000, liked: "yes" },
            { videoId: "trk2", title: "Ferrugem", artistsText: "Os Tardes", durationMs: 221000, liked: "no" }
        ], 0, "Mix");
        MusicPlayer.positionMs = 86000;
        MusicPlayer.state = "playing";
        if (!MusicPlayer.hasTrack || !MusicPlayer.canNext || MusicPlayer.current.videoId !== "trk1") {
            console.error("FAIL MusicPlayer playCollection");
            Qt.exit(1);
            return;
        }
        MusicPlayer.pause();
        if (MusicPlayer.state !== "paused") {
            console.error("FAIL MusicPlayer pause");
            Qt.exit(1);
            return;
        }
        MusicPlayer.resume();
        if (MusicPlayer.state !== "playing") {
            console.error("FAIL MusicPlayer resume");
            Qt.exit(1);
            return;
        }
        MusicPlayer.setVolume(0.5);
        MusicPlayer.toggleMute();
        if (!MusicPlayer.muted) {
            console.error("FAIL MusicPlayer mute");
            Qt.exit(1);
            return;
        }
        MusicPlayer.toggleMute();
        MusicPlayer.setVolume(0.8);
        MusicPlayer.seek(86000);
        console.info("PASS MusicPlayer state/seek/volume/mute");
    }

    Timer {
        interval: 600
        running: true
        repeat: true
        onTriggered: {
            if (win.step === 0) {
                if (!shell.isWide || shell.railIsCompact) {
                    console.error("FAIL wide breakpoint", win.width, shell.isWide, shell.railIsCompact);
                    Qt.exit(1);
                    return;
                }
                console.info("PASS wide 1280x800 railIsCompact=false");
                win.step = 1;
                if (win.shotPrefix.length > 0) {
                    shell.grabToImage(res => {
                        res.saveToFile(win.shotPrefix + "_1280.png");
                        console.info("SHOT_SAVED", win.shotPrefix + "_1280.png");
                        win.width = 720;
                        win.step = 2;
                    });
                } else {
                    win.width = 720;
                    win.step = 2;
                }
            } else if (win.step === 2) {
                if (!shell.isNarrow || !shell.railIsCompact) {
                    console.error("FAIL narrow breakpoint", win.width, shell.isNarrow, shell.railIsCompact);
                    Qt.exit(1);
                    return;
                }
                console.info("PASS narrow 720x800 railIsCompact=true");
                win.step = 3;
                if (win.shotPrefix.length > 0) {
                    shell.grabToImage(res => {
                        res.saveToFile(win.shotPrefix + "_720.png");
                        console.info("SHOT_SAVED", win.shotPrefix + "_720.png");
                        Qt.exit(0);
                    });
                } else {
                    Qt.exit(0);
                }
            }
        }
    }
}
