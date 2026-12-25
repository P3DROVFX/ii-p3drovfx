.pragma library

// Names a notification carries that are not an app's logo, as Material symbols.

// Freedesktop stock icons. "battery-low-charging" also answers to "battery-low" and "battery".
const STOCK = {
    "appointment": "event",
    "appointment-missed": "event_busy",
    "appointment-soon": "alarm",
    "audio": "music_note",
    "audio-headphones": "headphones",
    "audio-headset": "headphones",
    "audio-input-microphone": "mic",
    "audio-volume": "volume_up",
    "audio-volume-muted": "volume_off",
    "battery": "battery_full",
    "battery-caution": "battery_alert",
    "battery-empty": "battery_alert",
    "battery-low": "battery_alert",
    "bluetooth": "bluetooth",
    "call": "call",
    // What the shell's own screenshots are sent with.
    "camera-photo": "screenshot_monitor",
    "camera-video": "videocam",
    "camera-web": "videocam",
    "computer": "computer",
    "dialog-error": "error",
    "dialog-information": "info",
    "dialog-ok": "check_circle",
    "dialog-password": "key",
    "dialog-question": "help",
    "dialog-warning": "warning",
    "document": "description",
    "document-print": "print",
    "drive": "hard_drive",
    "drive-removable-media": "usb",
    "edit-copy": "content_copy",
    "edit-paste": "content_paste",
    "emblem-default": "check_circle",
    "emblem-important": "error",
    "emblem-ok": "check_circle",
    "emblem-synchronizing": "sync",
    "folder": "folder",
    "folder-download": "download",
    "image": "image",
    "image-loading": "image",
    "image-missing": "image",
    "input-gaming": "sports_esports",
    "input-keyboard": "keyboard",
    "input-mouse": "mouse",
    "mail": "mail",
    "media-optical": "album",
    "media-removable": "usb",
    "multimedia-player": "music_note",
    "network-error": "wifi_off",
    "network-offline": "wifi_off",
    "network-vpn": "vpn_key",
    "network-wired": "lan",
    "network-wireless": "wifi",
    "package-x-generic": "package_2",
    "preferences-system": "settings",
    "printer": "print",
    "process-stop": "cancel",
    "security-high": "shield",
    "security-low": "gpp_maybe",
    "security-medium": "shield",
    "software-update": "update",
    "system-file-manager": "folder",
    "system-lock-screen": "lock",
    "system-reboot": "restart_alt",
    "system-shutdown": "power_settings_new",
    "system-software-install": "download",
    "system-software-update": "update",
    "system-suspend": "bedtime",
    "task-due": "task_alt",
    "text-x-generic": "description",
    "user-trash": "delete",
    "video": "movie",
    "video-display": "desktop_windows",
    "weather": "partly_cloudy_day",
    "x-office-calendar": "calendar_month",
};

// Material names the shell itself sends. One plain word can just as well be an app or an
// icon of the pack, so these are listed; a name with an underscore is taken as it is.
const MATERIAL = ["alarm", "bedtime", "chat", "error", "extension", "info", "keyboard", "mic", "warning"];

// Logos too detailed to read in one colour at the bar's size.
const APPS = {
    "kitty": "terminal",
};

/** The Material symbol a stock or Material icon name stands for. Empty for anything else. */
function forIcon(name) {
    const base = String(name ?? "").toLowerCase().replace(/-symbolic$/, "");
    if (/^[a-z0-9]+(_[a-z0-9]+)+$/.test(base) || MATERIAL.includes(base))
        return base;
    if (base === "phone")
        return "smartphone";
    for (let part = base; part !== ""; part = part.slice(0, Math.max(0, part.lastIndexOf("-")))) {
        if (STOCK[part])
            return STOCK[part];
    }
    return "";
}

/** The symbol that replaces an app's logo. `names` are its icon, id or name, any case. */
function forApp(names) {
    for (const name of names) {
        const symbol = APPS[String(name ?? "").toLowerCase()];
        if (symbol)
            return symbol;
    }
    return "";
}
