.pragma library

// The link types of study.json (IMPLEMENTATION_PROMPT §10.3): one fixed icon
// per type, the shape its badge uses, the label (translated by the caller)
// and the app that opens it.

var TYPES = {
    event:    { icon: "event",                 shape: "Cookie9Sided",  label: "Event",    owner: "calendar" },
    task:     { icon: "task_alt",              shape: "Circle",        label: "Task",     owner: "dashboard" },
    note:     { icon: "description",           shape: "Cookie6Sided",  label: "Note",     owner: "notes" },
    file:     { icon: "draft",                 shape: "Square",        label: "File",     owner: "system" },
    folder:   { icon: "folder",                shape: "Square",        label: "Folder",   owner: "filemanager" },
    email:    { icon: "mail",                  shape: "Pill",          label: "Email",    owner: "email" },
    reminder: { icon: "alarm",                 shape: "Clover4Leaf",   label: "Reminder", owner: "clock" },
    habit:    { icon: "local_fire_department", shape: "Cookie7Sided",  label: "Habit",    owner: "dashboard" },
    space:    { icon: "auto_stories",          shape: "Sunny",         label: "Space",    owner: "dashboard" },
    focus:    { icon: "timer",                 shape: "Burst",         label: "Focus",    owner: "clock" }
};

var ORDER = ["event", "task", "note", "file", "folder", "email", "reminder", "habit", "space", "focus"];

function info(type) {
    return TYPES[type] || { icon: "link", shape: "Circle", label: "Link", owner: "" };
}

function icon(type) {
    return info(type).icon;
}

function baseName(path) {
    var clean = String(path || "").replace(/\/+$/, "");
    var slash = clean.lastIndexOf("/");
    return slash >= 0 ? clean.slice(slash + 1) : clean;
}

// "Cálculo II/Listas": the last two segments of a folder, as the design shows.
function shortFolder(path) {
    var parts = String(path || "").replace(/\/+$/, "").split("/").filter(function (part) { return part.length > 0; });
    return parts.slice(-2).join("/");
}

// Email ids are "<accountId>|<messageId or threadId>".
function emailParts(id) {
    var text = String(id || "");
    var bar = text.indexOf("|");
    return bar < 0 ? { account: "", message: text } : { account: text.slice(0, bar), message: text.slice(bar + 1) };
}
