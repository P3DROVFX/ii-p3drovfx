// Keep stored placement independent of the active locale.
function resolve(mode, fallback) {
    return mode === "rtl" || (mode !== "ltr" && fallback);
}

function sidebar(position, rtl) {
    if (position === "standard")
        return "default";
    return position === "default" && rtl ? "inverted" : position;
}

function isArabic(locale) {
    return /^ar(?:[_-]|$)/i.test(locale);
}

// Keep a Latin phrase together, including spaces, paths and shortcuts.
// Never inject controls into markup or into the underlying action data.
function menuLabel(value, rtl) {
    if (!rtl || !value)
        return value;
    const label = String(value);
    if (/<\/?[a-zA-Z][^>]*>/.test(label))
        return label;
    return "\u200f" + label.replace(/[A-Za-z0-9](?:[A-Za-z0-9 .+_:@/\u002d]*[A-Za-z0-9])?/g, "\u2066$&\u2069");
}
