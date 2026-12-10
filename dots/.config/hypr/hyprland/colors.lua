-- Boot fallback colors only. Live wallpaper palette updates are pushed by
-- Quickshell (Appearance.qml) via `hyprctl eval` so Hyprland never reloads on
-- wallpaper changes (which would reset scrolling layout window widths).
hl.config({
    general = {
        col = {
            active_border   = "rgba(44464f77)",
            inactive_border = "rgba(1a1b2033)",
        },
    },
    misc = {
        background_color = "rgba(121318FF)",
    },
})

hl.window_rule({
    name         = "ii:colors:pinned-border",
    match        = { pin = true },
    border_color = "rgba(afc6ffAA) rgba(afc6ff77)",
})
