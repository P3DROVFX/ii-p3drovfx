.pragma library

var KB = 1024;
var MB = KB * 1024;
var GB = MB * 1024;
var TB = GB * 1024;

var KIND_MAP = {
    folder:   { icon: "folder",          label: "Folder",            hue: "primary"   },
    image:    { icon: "image",           label: "Image",             hue: "tertiary"  },
    video:    { icon: "movie",           label: "Video",             hue: "violet"    },
    audio:    { icon: "music_note",      label: "Audio",             hue: "rose"      },
    pdf:      { icon: "picture_as_pdf",  label: "PDF document",      hue: "rose"      },
    doc:      { icon: "description",     label: "Document",          hue: "blue"      },
    sheet:    { icon: "table_chart",     label: "Spreadsheet",       hue: "primary"   },
    slides:   { icon: "slideshow",       label: "Presentation",      hue: "amber"     },
    code:     { icon: "code",            label: "Source code",       hue: "secondary" },
    archive:  { icon: "folder_zip",      label: "Archive",           hue: "amber"     },
    app:      { icon: "deployed_code",   label: "Application",       hue: "blue"      },
    text:     { icon: "article",         label: "Text",              hue: "secondary" },
    design:   { icon: "design_services", label: "Design",            hue: "violet"    },
    iso:      { icon: "album",           label: "Disk image",        hue: "secondary" },
    markdown: { icon: "markdown",        label: "Markdown",          hue: "secondary" },
    font:     { icon: "font_download",   label: "Font",              hue: "amber"     },
    model:    { icon: "view_in_ar",      label: "3D model",          hue: "blue"      },
    ebook:    { icon: "menu_book",       label: "E-book",            hue: "rose"      },
    calendar: { icon: "event",           label: "Calendar event",    hue: "rose"      },
    contact:  { icon: "contact_page",    label: "Contact card",      hue: "blue"      },
    database: { icon: "database",        label: "Database",          hue: "tertiary"  },
    log:      { icon: "receipt_long",    label: "Log file",          hue: "secondary" },
    key:      { icon: "key",             label: "Key / certificate", hue: "violet"    },
    subtitle: { icon: "closed_caption",  label: "Subtitles",         hue: "amber"     },
    vector:   { icon: "draw",            label: "Vector image",      hue: "violet"    },
    rom:      { icon: "videogame_asset", label: "Game ROM",          hue: "violet"    }
};

var ROM_PLATFORM = {
    nsp: "Switch",
    xci: "Switch",
    rvz: "GameCube",
    gcm: "GameCube",
    chd: "PS2",
    cso: "PSP",
    gba: "GBA",
    gb:  "Game Boy",
    gbc: "Game Boy",
    sfc: "SNES",
    smc: "SNES",
    z64: "N64",
    nds: "DS"
};

function romPlatform(name) {
    var s = String(name || "");
    var dot = s.lastIndexOf(".");
    if (dot < 0 || dot + 1 >= s.length)
        return "ROM";
    var e = s.slice(dot + 1).toLowerCase();
    return ROM_PLATFORM[e] || "ROM";
}

function baseName(name) {
    return String(name || "").replace(/\.[^.]+$/, "").replace(/[-_]/g, " ");
}

var SPECIAL_FOLDERS = {
    Desktop:   { icon: "desktop_windows", hue: "secondary" },
    Documents: { icon: "description",     hue: "amber"     },
    Downloads: { icon: "download",        hue: "blue"      },
    Pictures:  { icon: "image",           hue: "tertiary"  },
    Music:     { icon: "music_note",      hue: "rose"      },
    Videos:    { icon: "movie",           hue: "violet"    },
    Projects:  { icon: "code_blocks",     hue: "secondary" }
};

// Complete catalog of prototype folder icon + hue designs (from fs.ts),
// ready for the upcoming Custom Folder Icon & Hue Picker feature.
var FOLDER_ICON_PRESETS = [
    { id: "folder",      icon: "folder",             hue: "primary",   label: "Default" },
    { id: "projects",    icon: "code_blocks",        hue: "secondary", label: "Projects" },
    { id: "terminal",    icon: "terminal",           hue: "primary",   label: "Terminal" },
    { id: "android",     icon: "android",            hue: "tertiary",  label: "Android" },
    { id: "science",     icon: "science",            hue: "violet",    label: "Science / ML" },
    { id: "web",         icon: "language",           hue: "amber",     label: "Web" },
    { id: "config",      icon: "settings_suggest",   hue: "blue",      label: "Config" },
    { id: "school",      icon: "school",             hue: "blue",      label: "College" },
    { id: "finance",     icon: "account_balance",    hue: "amber",     label: "Finance" },
    { id: "contracts",   icon: "contract",           hue: "rose",      label: "Contracts" },
    { id: "work",        icon: "work",               hue: "amber",     label: "Work" },
    { id: "phone",       icon: "smartphone",         hue: "tertiary",  label: "Phone" },
    { id: "travel",      icon: "beach_access",       hue: "tertiary",  label: "Travel" },
    { id: "screenshots", icon: "screenshot_monitor", hue: "secondary", label: "Screenshots" },
    { id: "wallpapers",  icon: "wallpaper",          hue: "violet",    label: "Wallpapers" },
    { id: "camera",      icon: "photo_camera",       hue: "amber",     label: "RAW Photos" },
    { id: "playlists",   icon: "queue_music",        hue: "rose",      label: "Playlists" },
    { id: "movies",      icon: "theaters",           hue: "rose",      label: "Movies" },
    { id: "videocam",    icon: "videocam",           hue: "violet",    label: "Raw Footage" },
    { id: "games",       icon: "sports_esports",     hue: "violet",    label: "Games" },
    { id: "backup",      icon: "backup",             hue: "tertiary",  label: "Backups" },
    { id: "archive",     icon: "inventory_2",        hue: "primary",   label: "Packages" },
    { id: "vm",          icon: "computer",           hue: "blue",      label: "Virtual Machines" },
    { id: "shared",      icon: "folder_shared",      hue: "blue",      label: "Shared" },
    { id: "print",       icon: "print",              hue: "amber",     label: "To Print" },
    { id: "iso",         icon: "album",              hue: "secondary", label: "ISOs" },
    { id: "installers",  icon: "install_desktop",    hue: "blue",      label: "Installers" },
    { id: "apps",        icon: "apps",               hue: "violet",    label: "Apps" },
    // General
    { id: "pinned",      icon: "push_pin",           hue: "primary",   label: "Pinned" },
    { id: "starred",     icon: "star",               hue: "amber",     label: "Starred" },
    { id: "favorites",   icon: "favorite",           hue: "rose",      label: "Favorites" },
    { id: "home",        icon: "home",               hue: "primary",   label: "Home" },
    { id: "private",     icon: "lock",               hue: "secondary", label: "Private" },
    { id: "cloud",       icon: "cloud",              hue: "blue",      label: "Cloud" },
    { id: "archived",    icon: "archive",            hue: "secondary", label: "Archive" },
    { id: "ideas",       icon: "lightbulb",          hue: "amber",     label: "Ideas" },
    { id: "quick",       icon: "bolt",               hue: "amber",     label: "Quick access" },
    { id: "launch",      icon: "rocket_launch",      hue: "tertiary",  label: "Launch" },
    { id: "tools",       icon: "build",              hue: "secondary", label: "Tools" },
    // Documents
    { id: "downloads",   icon: "download",           hue: "blue",      label: "Downloads" },
    { id: "documents",   icon: "description",        hue: "blue",      label: "Documents" },
    { id: "pdfs",        icon: "picture_as_pdf",     hue: "rose",      label: "PDFs" },
    { id: "receipts",    icon: "receipt_long",       hue: "amber",     label: "Receipts" },
    { id: "notes",       icon: "edit_note",          hue: "secondary", label: "Notes" },
    { id: "reading",     icon: "menu_book",          hue: "tertiary",  label: "Reading" },
    { id: "books",       icon: "book_2",             hue: "tertiary",  label: "Books" },
    { id: "library",     icon: "library_books",      hue: "blue",      label: "Library" },
    { id: "planning",    icon: "calendar_month",     hue: "primary",   label: "Planning" },
    { id: "mail",        icon: "mail",               hue: "blue",      label: "Mail" },
    // Development
    { id: "data",        icon: "data_object",        hue: "secondary", label: "Data" },
    { id: "databases",   icon: "database",           hue: "blue",      label: "Databases" },
    { id: "builds",      icon: "deployed_code",      hue: "tertiary",  label: "Builds" },
    { id: "javascript",  icon: "javascript",         hue: "amber",     label: "JavaScript" },
    { id: "network",     icon: "hub",                hue: "violet",    label: "Network" },
    { id: "keys",        icon: "key",                hue: "amber",     label: "Keys" },
    { id: "security",    icon: "shield",             hue: "rose",      label: "Security" },
    { id: "hardware",    icon: "memory",             hue: "secondary", label: "Hardware" },
    // Creative
    { id: "art",         icon: "palette",            hue: "violet",    label: "Art" },
    { id: "drawings",    icon: "brush",              hue: "rose",      label: "Drawings" },
    { id: "design",      icon: "design_services",    hue: "violet",    label: "Design" },
    { id: "models3d",    icon: "view_in_ar",         hue: "tertiary",  label: "3D Models" },
    { id: "photos",      icon: "photo_library",      hue: "amber",     label: "Photos" },
    { id: "editing",     icon: "movie_edit",         hue: "rose",      label: "Video Editing" },
    { id: "music",       icon: "music_note",         hue: "rose",      label: "Music" },
    { id: "audio",       icon: "headphones",         hue: "violet",    label: "Audio" },
    { id: "recordings",  icon: "mic",                hue: "secondary", label: "Recordings" },
    { id: "podcasts",    icon: "podcasts",           hue: "violet",    label: "Podcasts" },
    { id: "fonts",       icon: "font_download",      hue: "primary",   label: "Fonts" },
    // Life
    { id: "savings",     icon: "savings",            hue: "amber",     label: "Savings" },
    { id: "shopping",    icon: "shopping_cart",      hue: "blue",      label: "Shopping" },
    { id: "recipes",     icon: "restaurant",         hue: "amber",     label: "Recipes" },
    { id: "fitness",     icon: "fitness_center",     hue: "tertiary",  label: "Fitness" },
    { id: "health",      icon: "medical_services",   hue: "rose",      label: "Health" },
    { id: "family",      icon: "family_restroom",    hue: "primary",   label: "Family" },
    { id: "pets",        icon: "pets",               hue: "amber",     label: "Pets" },
    { id: "flights",     icon: "flight",             hue: "blue",      label: "Flights" },
    { id: "events",      icon: "celebration",        hue: "violet",    label: "Events" }
];

// Files "Extract here" works on (scripts/filemanager/archive_extract.py).
function isArchive(name) {
    return isPlainArchive(name) || /\.(jar|apk|xpi|epub|cbz|cbr)$/i.test(String(name || ""));
}

// Archives with no other use, so opening one extracts it. Packages, comics and
// books that happen to be archives still open in their own app.
function isPlainArchive(name) {
    return /\.(zip|7z|rar|tar|tgz|tbz2?|txz|tzst|tlz|gz|bz2|xz|zst|lz4|lzma|lz|z|cab|lzh|lha|r\d\d|z\d\d|(7z|zip|rar|tar)\.\d{3})$/i.test(String(name || ""));
}

function kindInfo(kind) {
    return KIND_MAP[kind] || KIND_MAP.text;
}

function iconForItem(item) {
    if (!item)
        return "draft";
    if (item.isDir || item.kind === "folder") {
        var sp = SPECIAL_FOLDERS[item.name];
        return sp ? sp.icon : "folder";
    }
    return kindInfo(item.kind).icon;
}

function hueForItem(item) {
    if (!item)
        return "secondary";
    if (item.isDir || item.kind === "folder") {
        var sp = SPECIAL_FOLDERS[item.name];
        return sp ? sp.hue : "primary";
    }
    return kindInfo(item.kind).hue;
}

function fmtSize(bytes, digits) {
    var b = Number(bytes || 0);
    var d = digits === undefined ? 1 : digits;
    if (b < KB)
        return Math.round(b) + " B";
    var units = ["KB", "MB", "GB", "TB"];
    var v = b / KB;
    var i = 0;
    while (v >= 1024 && i < units.length - 1) {
        v /= 1024;
        i++;
    }
    var prec = v >= 100 ? 0 : d;
    return v.toFixed(prec).replace(/\.0$/, "") + " " + units[i];
}

function fmtAgo(mtimeMs) {
    var ms = Number(mtimeMs || 0);
    if (ms <= 0)
        return "";
    var min = Math.max(0, (Date.now() - ms) / 60000);
    if (min < 1)
        return "just now";
    if (min < 60)
        return Math.round(min) + " min ago";
    if (min < 60 * 24)
        return Math.round(min / 60) + " h ago";
    var days = Math.round(min / (60 * 24));
    if (days === 1)
        return "yesterday";
    if (days < 30)
        return days + " days ago";
    if (days < 365)
        return Math.round(days / 30) + " months ago";
    return Math.round(days / 365) + " years ago";
}

function fmtDate(mtimeMs) {
    var ms = Number(mtimeMs || 0);
    if (ms <= 0)
        return "—";
    var d = new Date(ms);
    var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    return months[d.getMonth()] + " " + d.getDate() + ", " + d.getFullYear();
}

function fmtClock(mtimeMs) {
    var ms = Number(mtimeMs || 0);
    if (ms <= 0)
        return "";
    var d = new Date(ms);
    var hh = String(d.getHours()).padStart(2, "0");
    var mm = String(d.getMinutes()).padStart(2, "0");
    return hh + ":" + mm;
}

function hashStr(s) {
    var h = 7;
    var str = String(s || "");
    for (var i = 0; i < str.length; i++)
        h = ((h * 31) + str.charCodeAt(i)) >>> 0;
    return h;
}

// Quantized thumbnail resolution buckets so dragging TileSlider never churns GPU textures.
function quantizedThumbSize(tilePx) {
    if (tilePx <= 128)
        return 128;
    if (tilePx <= 192)
        return 256;
    return 320;
}

// Group partition/device roots by physical drive so callers render Drive -> Partitions consistently.
function groupStorageDrives(roots, includeDevices) {
    var list = Array.isArray(roots) ? roots : [];
    var out = [];
    var byKey = {};
    for (var i = 0; i < list.length; i++) {
        var r = list[i];
        if (!r || r.type === "cloud" || r.type === "network")
            continue;
        if (!includeDevices && r.type !== "disk")
            continue;
        var hasDisk = String(r.diskDevice || "").length > 0;
        var key = hasDisk ? String(r.diskDevice) : String(r.device || r.id || r.mount || i);
        if (!byKey[key]) {
            var grp = {
                key: key,
                type: String(r.type || "disk"),
                model: String(hasDisk ? (r.diskModel || r.model || key) : (r.label || r.model || key)),
                device: hasDisk ? String(r.diskDevice) : String(r.device || ""),
                diskSize: Number(r.diskSize || 0),
                mountedTotal: 0,
                mountedUsed: 0,
                mountedFree: 0,
                unmountedTotal: 0,
                mountedCount: 0,
                unmountedCount: 0,
                primaryMount: "",
                partitions: []
            };
            byKey[key] = grp;
            out.push(grp);
        }
        var g = byKey[key];
        g.partitions.push(r);
        var isMounted = r.mounted !== false && String(r.mount || "").length > 0;
        var tot = Number(r.total || 0);
        if (isMounted && tot > 0) {
            var used = Math.max(0, Number(r.used || 0));
            var freeB = Number(r.free || 0);
            if (freeB <= 0 && tot > used)
                freeB = tot - used;
            g.mountedTotal += tot;
            g.mountedUsed += used;
            g.mountedFree += freeB;
            g.mountedCount += 1;
            if (!g.primaryMount)
                g.primaryMount = String(r.mount);
        } else if (!isMounted) {
            g.unmountedCount += 1;
            g.unmountedTotal += tot;
        } else if (!g.primaryMount) {
            g.primaryMount = String(r.mount);
        }
    }
    return out;
}

// A plain JS array from any list value. Lists of strings kept in a `var` (a group's
// order/hiddenRows/pins, a root's subvolumes) can reach QML as a QStringList-style
// sequence wrapper depending on the Qt version: `Array.isArray` is false for it, so
// checking with it silently drops the data (hidden rows never hid, issue #203).
function asList(v) {
    if (v === undefined || v === null || typeof v === "string")
        return [];
    if (Array.isArray(v))
        return v;
    var n = Number(v.length);
    if (!(n >= 0))
        return [];
    var out = [];
    for (var i = 0; i < n; i++)
        out.push(v[i]);
    return out;
}

// What tells one network server from another: the same for a saved address and for a mounted
// one, whatever the user name, a default port or a final slash in it.
function serverKey(uri) {
    var clean = String(uri === undefined || uri === null ? "" : uri).trim().replace(/\/+$/, "").toLowerCase();
    var m = clean.match(/^(smb|sftp|ftps|ftpis|ftp):\/\/([^\/]+)(\/.*)?$/);
    if (!m)
        return clean;
    var scheme = m[1] === "ftpis" ? "ftps" : m[1];
    var hostPort = m[2].replace(/^[^@]*@/, "");
    if (scheme === "smb")
        return scheme + "://" + hostPort + (m[3] || "");
    return scheme + "://" + hostPort
        .replace(/:21$/, scheme === "ftp" || scheme === "ftps" ? "" : ":21")
        .replace(/:22$/, scheme === "sftp" ? "" : ":22");
}

// The group of a date: "today", "yesterday", a day ("2026-12-28") of the last week, or a month
// ("2026-12"). `today` is the first millisecond of today.
function dateGroup(mtimeMs, today) {
    var ms = Number(mtimeMs || 0);
    if (ms <= 0)
        return "never";
    var d = new Date(ms);
    var day = new Date(d.getFullYear(), d.getMonth(), d.getDate());
    // Rounded: a day is 23 or 25 hours long when the clocks change.
    var ago = Math.round((today - day.getTime()) / 86400000);
    if (ago < 0)
        return "later";
    if (ago === 0)
        return "today";
    if (ago === 1)
        return "yesterday";
    var month = d.getFullYear() + "-" + ("0" + (d.getMonth() + 1)).slice(-2);
    return ago < 7 ? month + "-" + ("0" + d.getDate()).slice(-2) : month;
}

// A number that is the same inside a group and higher in a newer one.
function dateGroupRank(mtimeMs, today) {
    var key = dateGroup(mtimeMs, today);
    if (key === "never")
        return 0;
    if (key === "later")
        return 1e9;
    if (key === "today" || key === "yesterday")
        return key === "today" ? 1e9 - 1 : 1e9 - 2;
    var p = key.split("-");
    // Days of a month stand over the rest of it, which is older than them.
    return (Number(p[0]) * 12 + Number(p[1])) * 100 + (p.length > 2 ? Number(p[2]) : 0);
}
