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
    { id: "apps",        icon: "apps",               hue: "violet",    label: "Apps" }
];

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
