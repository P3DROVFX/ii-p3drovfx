.pragma library

function validId(value) {
    return typeof value === "string" && /^[a-zA-Z0-9_-]+$/.test(value);
}

function urls(text) {
    return Array.from(new Set(String(text || "").trim().split(/\s+/).filter(Boolean)));
}

function validUrl(value) {
    return /^https?:\/\/[^\s/?#@]+(?:[/?#][^\s]*)?$/i.test(value);
}

function valid(p) {
    return !!p && (!p.files || validId(p.files)) && Array.isArray(p.notes) && p.notes.every(validId)
        && (!p.project || (typeof p.project === "string" && p.project.startsWith("/") && !p.project.includes("\0")))
        && Array.isArray(p.tabs) && p.tabs.every(validUrl)
        && Number.isInteger(p.workspace) && p.workspace >= 0 && p.workspace <= 100
        && ["normal","quiet","noPopups"].includes(p.profile)
        && (!p.pomodoro || (Number.isInteger(p.minutes) && p.minutes >= 1 && p.minutes <= 180));
}

function summary(session, tasks, now) {
    const done = tasks.filter(t => t.done && !session.alreadyDone.includes(t.id)).map(t => t.content);
    return { id: session.id, start: session.start, end: now, completed: done,
        minutes: Math.max(0, Math.floor((now - session.start) / 60000)) };
}
