pragma Singleton
pragma ComponentBehavior: Bound
import QtCore
import QtQuick
import Quickshell
import qs.modules.common.functions

/**
 * Paths for standalone apps. Same names and values as the shell's Directories,
 * without its startup work: that one runs `rm -rf` on shell caches (cover art,
 * cliphist, previews) and mkdirs a dozen folders, which an app must never do
 * while the shell is using them.
 */
Singleton {
    // XDG dirs, with "file://"
    readonly property string home: StandardPaths.standardLocations(StandardPaths.HomeLocation)[0] || ""
    readonly property string config: StandardPaths.standardLocations(StandardPaths.ConfigLocation)[0] || ""
    readonly property string state: StandardPaths.standardLocations(StandardPaths.StateLocation)[0] || ""
    readonly property string cache: StandardPaths.standardLocations(StandardPaths.CacheLocation)[0] || ""
    readonly property string genericCache: StandardPaths.standardLocations(StandardPaths.GenericCacheLocation)[0] || ""
    readonly property string documents: StandardPaths.standardLocations(StandardPaths.DocumentsLocation)[0] || ""
    readonly property string downloads: StandardPaths.standardLocations(StandardPaths.DownloadLocation)[0] || ""
    readonly property string pictures: StandardPaths.standardLocations(StandardPaths.PicturesLocation)[0] || ""
    readonly property string music: StandardPaths.standardLocations(StandardPaths.MusicLocation)[0] || ""
    readonly property string videos: StandardPaths.standardLocations(StandardPaths.MoviesLocation)[0] || ""
    readonly property string desktop: StandardPaths.standardLocations(StandardPaths.DesktopLocation)[0] || (home + "/Desktop")

    // Plain paths
    readonly property string shellConfig: FileUtils.trimFileProtocol(`${config}/illogical-impulse`)
    readonly property string generatedMaterialThemePath: FileUtils.trimFileProtocol(`${state}/user/generated/colors.json`)
    // apps/ links these back to the shell's folders.
    readonly property string assetsPath: Quickshell.shellPath("assets")
    readonly property string scriptPath: FileUtils.trimFileProtocol(Quickshell.shellPath("scripts"))
    // Per-app state, e.g. `${appsState}/files.json`.
    readonly property string appsState: FileUtils.trimFileProtocol(`${state}/user/apps`)
    // Shared shell state/cache paths read by standalone apps (no mkdir/rm side effects).
    readonly property string todoPath: FileUtils.trimFileProtocol(`${state}/user/todo.json`)
    readonly property string studyPath: FileUtils.trimFileProtocol(`${state}/user/study.json`)
    readonly property string specialDatesPath: FileUtils.trimFileProtocol(`${state}/user/special-dates.json`)
    readonly property string todoRemoteCachePath: FileUtils.trimFileProtocol(`${state}/user/generated/todo_remote.json`)
    // Lyrics providers in utils/ (the Music app): the shell's caches, so a song
    // already looked up there is a hit here. The shell creates the folder.
    readonly property string lyricsPath: FileUtils.trimFileProtocol(`${cache}/lyrics/lyrics.json`)
    readonly property string lyricsCacheDir: FileUtils.trimFileProtocol(`${cache}/lyrics`)
    readonly property string betterlyricsCachePath: FileUtils.trimFileProtocol(`${cache}/lyrics/betterlyrics.json`)
    readonly property string geniusLyricsScriptPath: FileUtils.trimFileProtocol(`${scriptPath}/lyrics/genius-lyrics.js`)
    readonly property string ytmusicLyricsScriptPath: FileUtils.trimFileProtocol(`${scriptPath}/lyrics/ytmusic-lyrics-wrapper.sh`)
    readonly property string persistentStatesPath: FileUtils.trimFileProtocol(`${state}/states.json`)
    readonly property string remindersPath: FileUtils.trimFileProtocol(`${state}/user/reminders.json`)
    readonly property string notesPath: FileUtils.trimFileProtocol(`${state}/user/notes.json`)
    readonly property string notesDir: FileUtils.trimFileProtocol(`${state}/user/notes`)
    readonly property string notesIndexPath: `${notesDir}/index.json`
    readonly property string notesDocsDir: `${notesDir}/docs`
    readonly property string notesAssetsDir: `${notesDir}/assets`
    readonly property string notesRevisionsDir: `${notesDir}/revisions`
    readonly property string notesLegacyBackupPath: `${notesPath}.migrated`
    readonly property string notesLinkPreviewsCacheDir: FileUtils.trimFileProtocol(`${cache}/media/link_previews`)
    readonly property string latexOutput: FileUtils.trimFileProtocol(`${cache}/media/latex`)
    readonly property string tempImages: `/tmp/quickshell-${Quickshell.env("USER") || "user"}/media/images`
    readonly property string holidaysCachePath: FileUtils.trimFileProtocol(`${state}/user/generated/holidays.json`)
    readonly property string googleCalendarColorsPath: FileUtils.trimFileProtocol(`${state}/user/generated/google_calendar_colors.json`)
    readonly property string weatherCachePath: FileUtils.trimFileProtocol(`${state}/user/generated/weather.json`)
    readonly property string phoneContactsPath: FileUtils.trimFileProtocol(`${state}/user/iilink/contacts.json`)
    // The shell's IiLinkService caches the phone's last calendar feed here; apps
    // read it instead of booting the `ii_link` helper (see apps/services/CalendarService.qml).
    readonly property string phoneCalendarPath: FileUtils.trimFileProtocol(`${state}/user/iilink/calendar.json`)
    readonly property string phonePeersPath: FileUtils.trimFileProtocol(`${state}/user/iilink/peers.json`)
}
