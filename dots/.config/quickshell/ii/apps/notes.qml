//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// Notes: standalone shell app ported from modules/ii/notes.
// Runs in its own qs -p process so closing it returns 100% of its RAM to the OS,
// while NotesService remains active in the main shell for desktop widgets,
// game overlay, launcher search, IPC capture/trash/list, reminders, and AI tools.
//   qs -p ~/.config/quickshell/ii/apps/notes.qml [ipc call notes open [noteId]]

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.notes

ApplicationWindow {
    id: root

    readonly property var notesState: Persistent.states.notes
    readonly property real screenWidth: Screen.width || 1920
    readonly property real screenHeight: Screen.height || 1080
    readonly property real rememberedWidth: Number(root.notesState?.width ?? 1500)
    readonly property real rememberedHeight: Number(root.notesState?.height ?? 940)

    visible: true
    title: "ii Notes"
    width: Math.round(Math.min(root.screenWidth * 0.85, root.rememberedWidth * root.screenWidth / 1920))
    height: Math.round(Math.min(root.screenHeight * 0.85, root.rememberedHeight * root.screenHeight / 1080))
    minimumWidth: Math.min(720, Math.round(root.screenWidth * 0.6))
    minimumHeight: Math.min(480, Math.round(root.screenHeight * 0.6))
    color: Appearance.windowColor(Appearance.colors.colLayer0)

    property bool _quitting: false
    property int _quitWaitTicks: 0

    function flushAndQuit(): void {
        if (root._quitting)
            return;
        root._quitting = true;
        root._quitWaitTicks = 0;
        content.flushPendingEdits();
        NotesService.flush();
        Persistent.flushNotesState();
        // Wait for async FileView writes to finish on disk before exiting.
        quitTimer.restart();
    }

    onClosing: close => {
        if (!root._quitting) {
            close.accepted = false;
            root.flushAndQuit();
        }
    }

    Timer {
        id: quitTimer
        interval: 25
        repeat: true
        onTriggered: {
            root._quitWaitTicks++;
            if (!NotesService.writing && root._quitWaitTicks >= 2) {
                quitTimer.stop();
                Qt.quit();
            } else if (root._quitWaitTicks >= 24) {
                quitTimer.stop();
                Qt.quit();
            }
        }
    }

    Component.onCompleted: {
        NotesService.activate();
        Ai.refreshInfo();
        const initNote = String(Quickshell.env("II_NOTES_INITIAL_NOTE") ?? "").trim();
        if (initNote.length > 0)
            GlobalStates.notesAppPendingNote = initNote;
    }

    IpcHandler {
        target: "notes"

        function open(noteId: string): void {
            const requested = String(noteId ?? "").trim();
            if (requested.length > 0)
                GlobalStates.notesAppPendingNote = requested;
            Ai.refreshInfo();
            root.raise();
            root.requestActivate();
        }

        function openNote(noteId: string): void {
            open(noteId);
        }

        function quit(): void {
            root.flushAndQuit();
        }
    }

    ScreenFitScale {
        anchors.fill: parent
        focus: true
        screen: root.screen

        NotesAppContent {
            id: content
            anchors.fill: parent
            focus: true
            onCloseRequested: root.flushAndQuit()
        }
    }
}
