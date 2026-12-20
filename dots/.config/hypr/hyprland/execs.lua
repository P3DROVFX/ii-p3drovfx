-- put former exec-once commands inside the func and former exec commands outside
hl.on("hyprland.start", function()

    -- Tray watcher: holds org.kde.StatusNotifierWatcher across shell restarts, so
    -- tray icons survive one. Started before the shell, which then uses it
    -- instead of registering a watcher of its own. See
    -- ~/.config/quickshell/ii/scripts/tray/README.md; a no-op until the helper
    -- is installed (scripts/rust-helpers.sh install sni_watcher).
    hl.exec_cmd("$HOME/.config/quickshell/$qsConfig/scripts/tray/sni_watcher")

    -- Bar, wallpaper
    -- jemalloc defaults to 4 arenas per CPU, and the shell's ~50 threads each leave
    -- half-filled pages in their own: one arena measured ~100 MB less RAM with no
    -- change in startup time. It is read before main(), so it has to be in the
    -- environment here (and at every other place that starts the shell) - a
    -- `//@ pragma Env` in shell.qml is applied too late to reach the allocator.
    -- Started through qs-guard.sh: the shell is the notification daemon, so when it
    -- cannot start (a Qt update it was not rebuilt for, most often) the guard says
    -- so with Hyprland's own notifications and opens a terminal to rebuild it.
    -- Plain qs when the guard is missing.
    hl.exec_cmd("g=$HOME/.config/quickshell/$qsConfig/scripts/quickshell-guard/qs-guard.sh; "
        .. "if [ -x \"$g\" ]; then MALLOC_CONF=narenas:1 exec \"$g\" -c $qsConfig; "
        .. "else MALLOC_CONF=narenas:1 exec qs -c $qsConfig; fi")
    hl.exec_cmd("$HOME/.config/hypr/custom/scripts/__restore_video_wallpaper.sh")
    hl.exec_cmd("sleep 1.5 && exec \"$HOME/.config/hypr/hyprland/scripts/start_geoclue_agent.sh\"")

    -- Core components (authentication, lock screen, notification daemon)
    hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")
    -- An enabled hypridle.service is started by hyprland-session.target below. A second
    -- daemon runs every hook twice, and a duplicate `lock sleep` landing after a quick
    -- wake puts the sleep shade back up and blocks the fingerprint reader for 20 s.
    hl.exec_cmd("systemctl --user -q is-enabled hypridle.service || hypridle")
    hl.exec_cmd("dbus-update-activation-environment --all")
    hl.exec_cmd("sleep 1 && dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE && systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE && systemctl --user start hyprland-session.target")


    -- Audio (wait for Quickshell's tray watcher so EasyEffects registers its tray icon successfully).
    -- Then 10 s more: the Flatpak reads ~340 MB off a cold disk, and at login that
    -- starved the shell while it built its screen corners and desktop widgets.
    -- Which build runs follows Settings > Overlays (easyEffects.preferFlatpak), as in
    -- services/EasyEffects.qml: the Flatpak when asked for or when it is the only one.
    hl.exec_cmd(
        "until busctl --user status org.kde.StatusNotifierWatcher >/dev/null 2>&1; do sleep 0.2; done; sleep 10; "
        .. "pgrep -x easyeffects >/dev/null 2>&1 && exit 0; "
        .. "pf=$(jq -r '.easyEffects.preferFlatpak // false' ~/.config/illogical-impulse/config.json 2>/dev/null); "
        .. "if flatpak info com.github.wwmm.easyeffects >/dev/null 2>&1 && { [ \"$pf\" = true ] || ! command -v easyeffects >/dev/null 2>&1; }; "
        .. "then flatpak run --env=TMPDIR=$XDG_RUNTIME_DIR/app/com.github.wwmm.easyeffects com.github.wwmm.easyeffects --hide-window --service-mode; "
        .. "else easyeffects --hide-window --service-mode; fi")

    -- Clipboard: history
    -- Kill existing instances
    hl.exec_cmd("killall wl-paste wl-clip-persist 2>/dev/null")
    -- Start wl-clip-persist to retain clipboard contents after apps exit (with delay for Wayland display readiness).
    -- Ignore selections carrying x-kde-passwordManagerHint so password managers can auto-clear copied secrets.
    hl.exec_cmd(
        "sleep 1.5 && if wl-clip-persist --help 2>&1 | grep -q -- '--all-mime-type-regex'; then "
        .. "wl-clip-persist --clipboard both --all-mime-type-regex '^(?!x-kde-passwordManagerHint).+'; "
        .. "else wl-clip-persist --clipboard both; fi")
    -- Start cliphist watchers with quickshell integration
    hl.exec_cmd(
        "sleep 1.5 && wl-paste --type text --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'")
    hl.exec_cmd(
        "sleep 1.5 && wl-paste --type image --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'")
    hl.exec_cmd(
        "sleep 1.5 && wl-paste --type text/uri-list --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'")

    -- Cursor: reapply the theme and size env.lua exported, so a size saved in Settings survives a relogin
    hl.exec_cmd(
        'hyprctl setcursor "${HYPRCURSOR_THEME:-${XCURSOR_THEME:-Bibata-Modern-Classic}}" "${HYPRCURSOR_SIZE:-${XCURSOR_SIZE:-24}}"')

    -- Optional ii Liquid Glass plugin autoload (no-op unless built & enabled in Settings).
    local homeDir = os.getenv("HOME") or ""
    local dataRoot = os.getenv("XDG_DATA_HOME") or (homeDir .. "/.local/share")
    local configRoot = os.getenv("XDG_CONFIG_HOME") or (homeDir .. "/.config")
    local enabledMarker = dataRoot .. "/ii/hyprglass/enabled"
    local glassScript = configRoot .. "/quickshell/ii/scripts/hyprglass/build-hyprglass-plugin.sh"
    if is_file_exists(enabledMarker) and is_file_exists(glassScript) then
        hl.exec_cmd("sleep 2 && exec bash '" .. glassScript .. "' --autoload")
    end

    -- Optional ii Hyprimate physics plugin autoload (no-op unless built & enabled in Settings).
    local hyprimateMarker = dataRoot .. "/ii/hyprimate/enabled"
    local hyprimateScript = configRoot .. "/quickshell/ii/scripts/hyprimate/build-hyprimate-plugin.sh"
    if is_file_exists(hyprimateMarker) and is_file_exists(hyprimateScript) then
        hl.exec_cmd("sleep 2 && exec bash '" .. hyprimateScript .. "' --autoload")
    end
end)

hl.on("hyprland.shutdown", function()
    os.execute("systemctl --user stop hyprland-session.target && sleep 0.1")
end)
