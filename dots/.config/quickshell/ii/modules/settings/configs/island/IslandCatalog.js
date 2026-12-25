.pragma library

/**
 * Every activity the Activities page offers, in the order the page lists them.
 *
 *   id      the activity's id in IslandRegistry: the preview loads its real files from it
 *   key     the floatingNotch flag that switches it off (the legacy schema stores the inverse)
 *   widget  dynamicIsland.widgets entry that mirrors the flag, where one exists
 *   group   placement when auxiliary bubbles are off
 *   shape   the icon's shape while it is on; off is always a circle
 *   tip     what it does, said once on the stage (the old switch's tooltip)
 *
 * Strings are English keys: the page passes them through Translation.tr.
 */
const groups = [
    { id: "rest", label: "Always visible", icon: "visibility",
      hint: "Beside the clock when the island is at rest" },
    { id: "bubble", label: "Auxiliary bubbles", icon: "bubble_chart",
      hint: "Open in a separate bubble next to the island" },
    { id: "active", label: "While active", icon: "bolt",
      hint: "Stay on the island while an activity is in progress" },
    { id: "temporary", label: "Temporary", icon: "campaign",
      hint: "Appear briefly in the centre after an event" },
    { id: "alert", label: "Calls & alerts", icon: "notification_important",
      hint: "Take priority in the centre until you respond or the alert ends" }
];

const activities = [
    { id: "workspaces", key: "disableWorkspaces", group: "temporary", icon: "tab", shape: "Cookie4Sided",
      label: "Workspaces", tip: "Show the workspace strip when the workspace changes" },
    { id: "keyboard", key: "disableKeyboard", group: "temporary", icon: "keyboard", shape: "Square",
      label: "Keyboard layout", tip: "Show the layout switcher when the keyboard layout changes" },
    { id: "wifi", key: "disableWifi", group: "temporary", icon: "wifi", shape: "Fan",
      label: "Wi-Fi", tip: "Show the network name when Wi-Fi connects" },
    { id: "bluetooth", key: "disableBluetooth", group: "temporary", icon: "bluetooth", shape: "Gem",
      label: "Bluetooth", tip: "Show the device and its battery when Bluetooth connects. Off hands the connection popup back to the bar" },
    { id: "battery", key: "disableBattery", group: "temporary", icon: "battery_charging_full", shape: "Pill",
      label: "Battery charging", tip: "The laptop charging: with bubbles on, a bubble with its level, when it will be full and a button to pass the charge limit once; otherwise a moment in the centre when the charger is plugged in" },
    { id: "clipboard", key: "disableClipboard", group: "temporary", icon: "content_paste", shape: "Slanted",
      label: "Clipboard", tip: "What was just copied: with bubbles on, a bubble that opens links, converts colours, edits pictures, translates text or turns it into a QR code; otherwise a moment in the centre" },
    { id: "vpn", key: "disableVpn", group: "temporary", icon: "vpn_key", shape: "Pentagon",
      label: "VPN", tip: "Say when a VPN or Tailscale connects or drops, including connections started outside the shell" },

    { id: "media", key: "disableMedia", group: "active", icon: "music_note", shape: "Cookie12Sided",
      label: "Media", tip: "Show the playing track, its cover and the visualizer" },
    { id: "ai", key: "disableAiStatus", group: "active", icon: "auto_awesome", shape: "SoftBurst",
      label: "AI agent status", tip: "Show agents working, waiting or finished" },
    { id: "timer", key: "disableTimer", group: "active", icon: "timer", shape: "Cookie9Sided",
      label: "Timer & stopwatch", tip: "Show a running Pomodoro, countdown or stopwatch" },
    { id: "recording", key: "disableRecording", group: "active", icon: "screen_record", shape: "Burst",
      label: "Screen recording", tip: "Show the recording indicator while the screen is captured" },
    { id: "privacy", key: "disablePrivacy", group: "active", icon: "privacy_tip", shape: "Clover4Leaf",
      label: "Privacy indicator", tip: "A microphone, camera or screen share in use: named once in the centre, then a pill beside the island - in the auxiliary bubble - for as long as it is held" },
    { id: "dictation", key: "disableDictation", group: "active", icon: "mic", shape: "Oval",
      label: "Dictation", tip: "Show the waveform while dictating" },
    { id: "songRec", key: "disableSongRec", group: "active", icon: "music_cast", shape: "Flower",
      label: "Song recognition", tip: "Show that a song is being listened for, then the song it found" },
    { id: "sports", key: "disableSports", group: "active", icon: "sports_soccer", shape: "Sunny",
      label: "Live sports", tip: "A live game of your teams: with bubbles on, a bubble with the score, the scorers and the other games being played; otherwise the score beside the clock. Follows the bar's sports team filter" },
    { id: "event", key: "disableEvent", widget: "event", group: "active", icon: "event_upcoming", shape: "Cookie7Sided",
      label: "Next event", tip: "The next calendar event from 15 minutes before it starts, with a button to join its call. Needs auxiliary bubbles" },
    { id: "phoneLive", key: "disablePhoneLive", group: "active", icon: "electric_moped", shape: "Pentagon",
      label: "Phone live updates", tip: "Live notifications from the phone - an order on its way, a ride arriving - in a bubble with the app on its way, when it arrives and what changed; beside the clock without bubbles. Needs the ii tools app on the phone" },
    { id: "progress", key: "disableProgress", group: "active", icon: "progress_activity", shape: "Arch",
      label: "Live progress", tip: "Show background transfers and builds while they run" },
    { id: "localSend", key: "disableLocalSend", group: "active", icon: "share", shape: "Arrow",
      label: "LocalSend sharing", tip: "The drop target, transfers and the incoming request card. Off hands them back to the floating popups" },
    { id: "mode", key: "disableMode", widget: "mode", group: "active", icon: "tune", shape: "Cookie7Sided",
      label: "Modes & Routines", tip: "Show the active mode beside the clock and as an auxiliary bubble" },
    { id: "update", key: "disableUpdate", widget: "update", group: "active", icon: "deployed_code_update", shape: "Diamond",
      label: "Shell update", tip: "Announce a waiting shell update once, then keep it beside the clock or in an auxiliary bubble until it is installed" },
    { id: "systemTray", key: "disableSystemTray", widget: "systemTray", group: "active", icon: "apps", shape: "Puffy",
      label: "System tray", tip: "The tray's programs as a bubble beside the island: its first icon contracted, every program aligned in the card, with the bar tray's activate, context menus and drag-to-pin. Off by default" },
    { id: "easyEffects", key: "disableEasyEffects", widget: "easyEffects", group: "active", icon: "graphic_eq", shape: "Clover8Leaf",
      label: "EasyEffects", tip: "EasyEffects' preset as a bubble beside the island while it runs: scroll it to switch presets, rest on it for the device's presets, bypass and the app",
      needs: "easyEffects" },

    { id: "earbuds", key: "disableEarbuds", group: "active", icon: "headphones", shape: "Bun",
      label: "Earbuds battery", tip: "The connected headset: with bubbles on, a bubble whose ring is its battery, opening into each bud's battery and the noise control; otherwise its battery beside the clock" },
    { id: "weather", key: "disableWeather", group: "rest", icon: "partly_cloudy_day", shape: "VerySunny",
      label: "Weather", tip: "The weather icon and temperature beside the clock, kept fresh on the service's fetch interval" },
    { id: "batteryGlance", key: "disableBatteryGlance", group: "rest", icon: "battery_android_full", shape: "Pill",
      label: "Battery level", tip: "The laptop battery beside the clock, with a bolt while it charges. Separate from the charging announcement" },
    { id: "date", key: "disableDate", group: "rest", icon: "calendar_today", shape: "Cookie9Sided",
      label: "Date", tip: "Today's date beside the clock, in the date format chosen in Language & time" },
    { id: "discordVoice", key: "disableDiscordVoice", group: "active", icon: "headset_mic", shape: "Ghostish",
      label: "Discord voice", tip: "Name the channel when you join a Discord call, then show who is talking and whether you are muted. Click it to mute. Only starts watching once Discord or Vesktop has opened a window" },
    { id: "phoneLink", key: "disablePhoneLink", group: "active", icon: "phonelink", shape: "ClamShell",
      label: "Phone camera & mic", tip: "The phone as this computer's webcam or microphone, with its lenses, mirror, rotation and mute, and a way to stop it" },
    { id: "phoneMirror", key: "disablePhoneMirror", group: "active", icon: "mobile_screen_share", shape: "Square",
      label: "Phone mirror", tip: "Show while the phone's screen or one of its apps is mirrored into a window, with its keys, screen recording and a way to stop it" },

    { id: "phoneCall", key: "disablePhoneCall", group: "alert", icon: "call", shape: "Cookie6Sided",
      label: "Phone calls", tip: "A call ringing on the paired phone, with Decline, Silence and Answer, then a bubble with the call in progress and where its sound is. When off, calls come as notifications" },
    { id: "fingerprint", key: "disableFingerprint", group: "alert", icon: "fingerprint", shape: "PixelCircle",
      label: "Fingerprint prompt", tip: "Ask for a touch whenever anything waits on the fingerprint reader: sudo in a terminal, polkit, pkexec. The lock screen keeps its own prompt" },
    { id: "alarm", key: "disableAlarm", group: "alert", icon: "alarm", shape: "SoftBoom",
      label: "Alarms", tip: "A ringing alarm, with Stop and Snooze, instead of the fullscreen alarm popup" },

    { id: "notification", key: "disableNotification", group: "temporary", icon: "notifications", shape: "Cookie9Sided",
      label: "Notifications", tip: "Incoming notifications open inside the island instead of as floating toasts" },
    { id: "osd", key: "disableOsd", group: "temporary", icon: "volume_up", shape: "Cookie12Sided",
      label: "OSD", tip: "Volume, brightness and input feedback inside the island instead of the floating indicators" }
];

function byId(id) {
    for (let i = 0; i < activities.length; i++) {
        if (activities[i].id === id)
            return activities[i];
    }
    return null;
}

/**
 * Example data for the faces whose content arrives as an event, handed to the real
 * widgets. Faces that read a source walk up to the nearest `controller` and take
 * `controller.sources.<id>`; the few that read a service directly take `sample`.
 * The rest show what is really happening.
 */
const sources = {
    clipboard: { payload: "1\tMeeting notes for Friday", fromPhone: false },
    fingerprint: { phase: "scan", hint: "", requester: "sudo pacman -Syu" },
    phoneCall: { phase: "ringing", missedName: "" },
    phoneLink: { announcedKind: "camera" },
    phoneMirrorError: { payload: { reason: "device", title: "Phone disconnected", sessionId: "" } },
    health: { payload: { more: 0, finding: { id: "unit:user:example.service", kind: "unit", sev: "critical", since: 0, count: 1,
        data: { scope: "user", unit: "example.service", why: "exec-missing", exitStatus: 203, exitCode: "exited", result: "exit-code" } } } },
    privacy: { announcedKind: "microphone", announcedApps: "Firefox" },
    songRec: { phase: "listening", failureMessage: "", dismiss: function() {} },
    sports: { liveGame: null },
    vpn: { payload: { connected: true, provider: "Tailscale", detail: "exit node" } }
};

function samplesFor(nowSeconds) {
    const at = minutes => new Date((nowSeconds + minutes * 60) * 1000);
    return {
        event: {
            event: { content: "Design review", startDate: at(8), endDate: at(38), location: "Room 2", url: "" },
            meetingUrl: "https://meet.example.com/review",
            next: [{ content: "Lunch with Ana", startDate: at(150), endDate: at(210), location: "", url: "" }]
        },
        sports: {
            games: [{ id: "preview", state: "in", sport: "soccer", isLeaderboard: false, league: "Premier League", status: "67'", link: "",
                      home: { id: "1", name: "Harbour", score: "2", logo: "" }, away: { id: "2", name: "Northside", score: "1", logo: "" },
                      scorers: [{ teamId: "1", name: "J. Silva", minute: "12'" }, { teamId: "2", name: "T. Moore", minute: "31'" }, { teamId: "1", name: "J. Silva", minute: "55'" }] }]
        },
        alarm: { alarm: { time: "07:30", label: "Morning run" } },
        recording: { state: { active: true, paused: false, seconds: 83 } },
        progress: { jobs: [{ id: "preview", source: "shell", state: "running", percent: 62, message: "Holiday.mp4", appName: "Media downloader",
                             icon: "download", speedText: "8.4 MB/s", etaText: "00:41", cancel: () => {} }] },
        mode: { mode: { id: "", name: "Focus", icon: "target", color: "purple", shape: "Cookie9Sided" }, since: (nowSeconds - 2400) * 1000, endsAt: (nowSeconds + 3000) * 1000 },
        privacy: { items: [{ kind: "camera", app: "Firefox", since: (nowSeconds - 780) * 1000 }, { kind: "microphone", app: "Firefox", since: (nowSeconds - 780) * 1000 }] },
        update: { behind: 12, commits: [
            { type: "feat", summary: "open a stacked bubble with one click" },
            { type: "fix", summary: "even margins around the notification icons" }] },
        phoneCall: { displayName: "Ana Souza", number: "(11) 95555-0142", avatarPath: "", stateSince: (nowSeconds - 252) * 1000, onPc: true },
        phoneLive: { lives: [{ id: "preview", publicId: "", package: "", appName: "Food delivery", title: "Estimated arrival", text: "20:46 - 20:56", sub: "", critical: "",
                               lines: ["Your order is on its way"], progress: 0.62, indeterminate: false, chrono: 0, countdown: false, color: "", iconPath: "", posted: 0 }] },
        discordVoice: {
            channel: { name: "General" },
            participants: [
                { id: "", nick: "Ana", speaking: true, mute: false, deaf: false },
                { id: "", nick: "Leo", speaking: false, mute: true, deaf: false }
            ]
        },
        notification: {
            notificationId: -1, appName: "Messages", appIcon: "", image: "",
            summary: "Ana", body: "Are we still on for tonight?", urgency: "1",
            actions: [], time: nowSeconds * 1000, notification: null
        },
        ai: {
            agents: [{ pid: -1, name: "Claude", icon: "bootstrap_claude.svg", source: "cli",
                       state: "working", requiresAttention: false, startedAtEpoch: nowSeconds - 83 }]
        }
    };
}
