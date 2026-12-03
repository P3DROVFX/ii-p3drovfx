pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common

/**
 * Standalone cloud backup, export and Takeout import bridge for the Notes app.
 *
 * Google Drive folder synchronization is owned by the main shell (`qs -c ii`);
 * toggling Drive backup forwards via IPC to the shell so `states.json` and
 * `config.json` stay authoritative, while export/import scripts run directly.
 */
Singleton {
    id: root

    readonly property string notesFolder: Directories.notesDir
    readonly property bool driveEnabled: (Persistent.ready ? Persistent.states.googleDrive?.enabled : null)
        ?? (Config.options?.googleDrive?.enabled ?? false)
    readonly property bool autoDrive: Persistent.ready ? (Persistent.states.notes?.driveBackup ?? false) : false

    function toggleDriveBackup(): void {
        const next = !root.autoDrive;
        Persistent.setNotesState("driveBackup", next);
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "notes", "toggleDriveBackup"]);
    }

    function syncDriveNow(): void {
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "googleDriveBackup", "sync"]);
    }

    // ── Export Dispatcher ─────────────────────────────────────────────────

    signal exportFinished(bool success, string message, string outputPath)

    function exportNotes(format, destPath, noteId = "", isAll = false): void {
        const script = `${Directories.scriptPath}/notes/notes_export.py`;
        const args = ["python3", script, "--store", root.notesFolder, "--format", format, "--output", destPath];
        if (noteId && !isAll) {
            args.push("--note-id", noteId);
        } else if (isAll) {
            args.push("--all");
        }
        exportProcess.command = args;
        exportProcess.running = true;
    }

    Process {
        id: exportProcess
        stdout: StdioCollector {
            id: exportOutput
            onStreamFinished: {
                try {
                    const res = JSON.parse(exportOutput.text.trim());
                    root.exportFinished(res.ok === true, res.message || "", res.output || "");
                } catch (e) {
                    root.exportFinished(false, `The exporter answered with something unreadable: ${exportOutput.text}`, "");
                }
            }
        }
        stderr: StdioCollector {
            id: exportErr
        }
    }

    // ── Takeout Import Dispatcher ─────────────────────────────────────────

    signal importFinished(bool success, string message, int importedCount)

    function importTakeout(takeoutPath): void {
        const script = `${Directories.scriptPath}/notes/keep_import.py`;
        importProcess.command = ["python3", script, "--takeout", takeoutPath, "--store", root.notesFolder];
        importProcess.running = true;
    }

    Process {
        id: importProcess
        stdout: StdioCollector {
            id: importOutput
            onStreamFinished: {
                try {
                    const res = JSON.parse(importOutput.text.trim());
                    if (res.ok) {
                        NotesService.reload();
                        root.importFinished(true, `Importadas com sucesso: ${res.imported} notas (${res.updated} atualizadas).`, res.imported);
                    } else {
                        root.importFinished(false, res.message || Translation.tr("The import failed."), 0);
                    }
                } catch (e) {
                    root.importFinished(false, `The importer answered with something unreadable: ${importOutput.text}`, 0);
                }
            }
        }
    }
}
