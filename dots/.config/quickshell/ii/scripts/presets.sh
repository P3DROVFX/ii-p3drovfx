#!/usr/bin/env bash

PRESETS_DIR="$HOME/.config/illogical-impulse/presets"
CONFIG_FILE="$HOME/.config/illogical-impulse/config.json"
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/ii/preset-backups"
BACKUP_KEEP=10
# Which preset the running config came from. Nothing else records this, and
# an update is only worth applying on the spot when it is the one in use.
ACTIVE_FILE="$PRESETS_DIR/.active"
mkdir -p "$PRESETS_DIR"

notify_export() {
    local urgency="$1"
    local title="$2"
    local body="$3"
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -a "II Presets" -u "$urgency" "$title" "$body" >/dev/null 2>&1 &
    fi
}

fail_export() {
    local message="$1"
    printf '[presets.sh] Export failed: %s\n' "$message" >&2
    notify_export critical "Preset export failed" "$message"
    exit 1
}

# Snapshot config.json before anything rewrites it. Applying a preset is the
# one action here the user cannot undo by hand, so every apply leaves a way
# back.
atomic_copy_file() {
    local source="$1" destination="$2" temporary
    # The config watcher must see the complete old or new file, never cp's
    # partially-written destination. mktemp also keeps raw backups private.
    temporary=$(mktemp "${destination}.tmp.XXXXXX") || return 1
    if ! cp -- "$source" "$temporary" || ! mv -f -- "$temporary" "$destination"; then
        rm -f -- "$temporary"
        return 1
    fi
}

LAST_BACKUP=""
backup_config() {
    LAST_BACKUP=""
    [[ -f "$CONFIG_FILE" ]] || return 1
    mkdir -p -m 700 -- "$BACKUP_DIR" || return 1
    local stamp snapshot previous_active
    stamp=$(date +%Y%m%d-%H%M%S%N)
    snapshot="$BACKUP_DIR/$stamp-config.json"
    previous_active=/dev/null
    [[ -f "$ACTIVE_FILE" ]] && previous_active="$ACTIVE_FILE"
    atomic_copy_file "$previous_active" "$snapshot.active" || return 1
    if ! atomic_copy_file "$CONFIG_FILE" "$snapshot"; then
        rm -f -- "$snapshot.active"
        return 1
    fi
    LAST_BACKUP="$snapshot"
}

prune_backups() {
    local old_backup
    while IFS= read -r old_backup; do
        [[ -n "$old_backup" ]] && rm -f -- "$old_backup" "$old_backup.active"
    done < <(newest_backups | tail -n +$((BACKUP_KEEP + 1)))
}

# Newest first. Sorted by name rather than mtime because the name is the
# timestamp, which survives copying, restoring and touching the files.
newest_backups() {
    ls -1 "$BACKUP_DIR"/*-config.json 2>/dev/null | sort -r
}

# Re-run the colour pipeline against whatever config.json now says.
#
# matugen writes only the shell's colors.json in this path. The wallpaper is
# already selected by the preset merge, so presets must not start mpvpaper,
# generate previews, or fan out into terminal/GTK/KDE/browser integrations while
# the staged transition is painting its first frame. Once the transition has
# settled, a plain --noswitch pass themes the apps (GTK/KDE, Discord, browsers,
# terminals). A newer apply/revert bumps the token so a stale pass is skipped.
#
# The shell's palette for a given wallpaper and palette setting never changes,
# yet producing it decodes the full-size wallpaper (matugen, ~1 s) while the
# shell holds its transition waiting for it. The colors.json of every pass is
# kept, keyed by everything that pass reads, and an apply that hits the cache
# hands the shell its palette at once; the full pass still runs afterwards.
COLORS_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/user/generated/colors.json"
COLORS_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/quickshell-ii/preset-colors"
# Touched by the shell (PresetTransition) once a preset's transition is over.
# The full pass re-themes KDE, whose icon-theme signal makes the shell reload
# its icons — a stall that must not land inside the transition's animations.
SETTLED_FLAG="${XDG_RUNTIME_DIR:-/tmp}/ii-preset-settled"

colors_cache_key() {
    local inputs wallpaper stamp mode
    inputs=$(jq -c '{
        palette: .appearance.palette,
        theming: .appearance.wallpaperTheming,
        wallpaper: (.background | {wallpaperPath, useWallpaperEngine, wallpaperEngineAssetsPath, videoFrameTimes, videoDownscale})
    }' "$CONFIG_FILE" 2>/dev/null) || return 1
    wallpaper=$(asset_source "$(jq -r '.background.wallpaperPath // ""' "$CONFIG_FILE" 2>/dev/null)")
    stamp=$(stat -c '%s:%Y' -- "$wallpaper" 2>/dev/null) || return 1
    mode=$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null)
    printf '%s\n%s\n%s\n' "$inputs" "$stamp" "$mode" | sha256sum | cut -c1-32
}

is_video_path() {
    local extension="${1##*.}"
    case "${extension,,}" in
        mp4|mkv|webm|avi|mov|m4v|ogv) return 0 ;;
    esac
    return 1
}

# $1: "transition" when the shell is animating this apply (load), so the full
# pass waits for it to settle; revert has no transition and keeps the delay.
# $2: the desktop wallpaper before this apply/revert.
apply_colors() {
    local wait_for_shell="$1" previous_wallpaper="$2"
    local nice_cmd token token_file cache_key cached cache_hit="" wallpaper switch_to=""
    rm -f -- "$SETTLED_FLAG"
    nice_cmd=()
    command -v nice >/dev/null 2>&1 && nice_cmd=(nice -n 10)
    command -v ionice >/dev/null 2>&1 && nice_cmd+=(ionice -c3)
    nice_cmd+=(env -u LD_LIBRARY_PATH -u PYTHONHOME -u PYTHONPATH PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH")
    # A --noswitch pass never starts, stops or re-posters a video: mpvpaper
    # kept playing the previous preset's video (or none started for this
    # one) and thumbnailPath kept the previous poster. Whenever a video comes
    # or goes, the full pass is a real switch to the wallpaper now in config.
    if [[ "$(jq -r '.background.useWallpaperEngine // false' "$CONFIG_FILE" 2>/dev/null)" != "true" ]]; then
        wallpaper=$(jq -r '.background.wallpaperPath // ""' "$CONFIG_FILE" 2>/dev/null)
        if [[ -n "$wallpaper" && "$wallpaper" != "$previous_wallpaper" ]] \
            && { is_video_path "$wallpaper" || is_video_path "$previous_wallpaper"; }; then
            switch_to=$(asset_source "$wallpaper")
        fi
    fi
    token_file="${XDG_RUNTIME_DIR:-/tmp}/presets_colors.token"
    token="$$-$(date +%s%N)"
    printf '%s\n' "$token" > "$token_file"
    cache_key=$(colors_cache_key)
    cached=""
    [[ -n "$cache_key" ]] && cached="$COLORS_CACHE_DIR/$cache_key.json"
    if [[ -n "$cached" && -s "$cached" ]] && mkdir -p "$(dirname "$COLORS_FILE")" \
        && atomic_copy_file "$cached" "$COLORS_FILE"; then
        cache_hit=1 # palette handed over; only the full pass is left
        touch -- "$cached"
    fi
    (
        if [[ -z "$cache_hit" ]]; then
            "${nice_cmd[@]}" "$SCRIPTS_DIR/colors/switchwall.sh" --colors-only --noswitch
            # Keep it only if no newer apply has started meanwhile.
            if [[ -n "$cached" && "$(cat "$token_file" 2>/dev/null)" == "$token" && -s "$COLORS_FILE" ]]; then
                mkdir -p "$COLORS_CACHE_DIR" && atomic_copy_file "$COLORS_FILE" "$cached"
                # Least recently applied palettes go first.
                ls -1t "$COLORS_CACHE_DIR"/*.json 2>/dev/null | tail -n +65 | xargs -r rm -f --
            fi
        fi
        if [[ "$wait_for_shell" == "transition" ]]; then
            for _ in $(seq 100); do
                [[ -e "$SETTLED_FLAG" ]] && break
                sleep 0.1
            done
        else
            sleep 2
        fi
        [[ "$(cat "$token_file" 2>/dev/null)" == "$token" ]] || exit 0
        if [[ -n "$switch_to" && -f "$switch_to" ]]; then
            "${nice_cmd[@]}" "$SCRIPTS_DIR/colors/switchwall.sh" --image "$switch_to"
        else
            "${nice_cmd[@]}" "$SCRIPTS_DIR/colors/switchwall.sh" --noswitch
        fi
    ) > /tmp/presets_switchwall.log 2>&1 &
}

# Turn a path out of config.json into something cp can take.
asset_source() {
    local path="${1#file://}"
    path="${path%%\?*}"
    printf '%s' "${path/#\$HOME/$HOME}"
}

# Bundle one asset next to the preset, dropping any stale copy that sits
# under an old extension (apply prefers the bundled copy, so a leftover would
# win). The preset json itself is kept.
#
# Applying a preset points config.json straight at the bundled file, so a
# later save reads its source back out of the presets folder: clearing first
# deleted the very file about to be copied and left the preset with no
# wallpaper at all. When the source already is this preset's bundled asset,
# keep it and clear only the other extensions.
bundle_asset() {
    local prefix="$1" source file
    source=$(asset_source "$2")
    for file in "$PRESETS_DIR/$prefix".*; do
        if [[ -f "$file" && "${file##*.}" != "json" && "$file" != "$source" ]]; then
            rm -f -- "$file"
        fi
    done
    [[ -f "$source" && "$source" != "$PRESETS_DIR/$prefix."* ]] || return 0
    cp -- "$source" "$PRESETS_DIR/$prefix.${source##*.}"
}

# Re-export the wallpaper, profile picture and sidebar banner the config
# currently points at.
bundle_preset_assets() {
    local preset_name="$1"
    bundle_asset "$preset_name" \
        "$(jq -r '.background.wallpaperPath // ""' "$CONFIG_FILE" 2>/dev/null)"
    bundle_asset "${preset_name}_profile" \
        "$(jq -r '.userProfile.imagePath // .sidebar.dashboardHeader.profileImagePath // ""' "$CONFIG_FILE" 2>/dev/null)"
    bundle_asset "${preset_name}_banner" \
        "$(jq -r '.sidebar.bannerImage // ""' "$CONFIG_FILE" 2>/dev/null)"
    # Edit Mode's per-screen wallpapers, as `{name}_screen<N>.<ext>`.
    python3 "$SCRIPTS_DIR/presets_helper.py" bundle-screens \
        "$PRESETS_DIR/$preset_name.json" "$PRESETS_DIR" "$preset_name"
    # Desktop photo widget images, as `{name}_photo<N>.<ext>`.
    python3 "$SCRIPTS_DIR/presets_helper.py" bundle-photos \
        "$PRESETS_DIR/$preset_name.json" "$PRESETS_DIR" "$preset_name"
    dedupe_assets
}

# Presets mostly share their banner, profile picture and photos; keep one copy
# of each on disk. Nothing depends on it, so a failure is not the save's.
dedupe_assets() {
    python3 "$SCRIPTS_DIR/presets_helper.py" dedupe "$PRESETS_DIR" || true
}

action=$1
name=$2

case $action in
    save)
        if [[ -z "$name" ]]; then exit 1; fi
        # Sanitize on the way in, not just on export: a preset that never holds
        # a token or a MAC address cannot leak one later. `snapshot` also caps
        # the schema version at this build's, which config.json can overshoot.
        python3 "$SCRIPTS_DIR/presets_helper.py" snapshot "$CONFIG_FILE" "$PRESETS_DIR/$name.json" || exit 1

        # Re-export replaces the bundled assets outright, including the
        # user's sidebar banner.
        bundle_preset_assets "$name"
        ;;
    update)
        if [[ -z "$name" ]]; then exit 1; fi
        if [[ ! -f "$PRESETS_DIR/$name.json" ]]; then exit 1; fi
        python3 "$SCRIPTS_DIR/presets_helper.py" snapshot "$CONFIG_FILE" "$PRESETS_DIR/$name.json" || exit 1
        bundle_preset_assets "$name"
        ;;
    load)
        # Said out loud, not just returned: the shell shows whatever comes back
        # on stderr, and "it did not answer" is a poor thing to tell someone
        # whose preset file simply is not there any more.
        if [[ -z "$name" ]]; then
            printf '[presets.sh] No preset name was given.\n' >&2
            exit 1
        fi
        if [[ ! -f "$PRESETS_DIR/$name.json" ]]; then
            printf '[presets.sh] There is no preset called "%s".\n' "$name" >&2
            exit 1
        fi
        # Migrate up, block newer. An older preset is carried forward by the
        # shell's own migrations; a newer one names settings this build has
        # never heard of, and merging it in would mangle them silently.
        compat=$(python3 "$SCRIPTS_DIR/presets_helper.py" compat "$PRESETS_DIR/$name.json" 2>/dev/null)
        if [[ -n "$compat" ]] && [[ "$(jq -r '.ok' <<<"$compat" 2>/dev/null)" == "false" ]]; then
            notify_export critical "Preset not applied" \
                "$(jq -r '.reason // "This preset is not compatible with this version of the shell."' <<<"$compat")"
            printf '[presets.sh] %s\n' "$(jq -r '.reason // "incompatible preset"' <<<"$compat")" >&2
            exit 1
        fi
        if ! backup_config; then
            notify_export critical "Preset not applied" "Could not back up the current config."
            printf '[presets.sh] Could not back up the current config.\n' >&2
            exit 1
        fi
        # Layer the preset over the current config instead of replacing it, so
        # API keys, search aliases and dock pins the preset does not carry are
        # left alone rather than erased.
        if ! python3 "$SCRIPTS_DIR/presets_helper.py" merge "$PRESETS_DIR/$name.json" "$CONFIG_FILE" "$CONFIG_FILE" "$PRESETS_DIR" "$name"; then
            # This snapshot was never applied, so it must not become an undo
            # step or evict a useful older backup.
            [[ -n "$LAST_BACKUP" ]] && rm -f -- "$LAST_BACKUP" "$LAST_BACKUP.active"
            notify_export critical "Preset not applied" "Could not merge preset: $name"
            exit 1
        fi
        printf '%s\n' "$name" > "$ACTIVE_FILE"
        previous_wallpaper=$(jq -r '.background.wallpaperPath // ""' "$LAST_BACKUP" 2>/dev/null)
        prune_backups
        apply_colors transition "$previous_wallpaper"
        ;;
    revert)
        # Pops the newest snapshot, so pressing revert twice steps back twice.
        latest=$(newest_backups | head -n1)
        if [[ -z "$latest" || ! -f "$latest" ]]; then
            notify_export normal "Nothing to revert" "No preset has been applied yet."
            exit 1
        fi
        if ! python3 -c 'import json, sys; data = json.load(open(sys.argv[1])); sys.exit(0 if isinstance(data, dict) else 1)' "$latest"; then
            printf '[presets.sh] The backup is not a valid config; nothing was restored.\n' >&2
            exit 1
        fi
        previous_wallpaper=$(jq -r '.background.wallpaperPath // ""' "$CONFIG_FILE" 2>/dev/null)
        if ! atomic_copy_file "$latest" "$CONFIG_FILE"; then
            notify_export critical "Revert failed" "Could not restore: $latest"
            exit 1
        fi
        # Restoring Blue after Green must also restore Blue's in-use marker,
        # so its detail page still offers the next undo step after reopening.
        if [[ -s "$latest.active" ]]; then
            atomic_copy_file "$latest.active" "$ACTIVE_FILE" || exit 1
        else
            # Legacy snapshots have no marker sidecar and remain restorable.
            rm -f -- "$ACTIVE_FILE" || exit 1
        fi
        rm -f -- "$latest" "$latest.active"
        apply_colors "" "$previous_wallpaper"
        notify_export normal "Settings restored" "Reverted to the config from before the last preset."
        ;;
    delete)
        if [[ -z "$name" ]]; then exit 1; fi
        rm -f "$PRESETS_DIR/$name.json"
        if [[ -f "$ACTIVE_FILE" && "$(cat "$ACTIVE_FILE" 2>/dev/null)" == "$name" ]]; then
            rm -f -- "$ACTIVE_FILE"
        fi
        # Delete any associated asset files
        for file in "$PRESETS_DIR/$name".* "$PRESETS_DIR/${name}_profile".* "$PRESETS_DIR/${name}_banner".* \
            "$PRESETS_DIR/${name}_screen"[0-9]*.*; do
            if [[ -f "$file" && "${file##*.}" != "json" ]]; then
                rm -f "$file"
            fi
        done
        python3 "$SCRIPTS_DIR/presets_helper.py" delete-photos "$PRESETS_DIR" "$name" "$CONFIG_FILE"
        ;;
    scan)
        # One JSON line describing what applying this preset would let run.
        # Always prints something the caller can show, even on failure.
        if [[ -z "$name" ]]; then
            echo '{"ok": false, "error": "No preset name was provided."}'
            exit 1
        fi
        if [[ ! -f "$PRESETS_DIR/$name.json" ]]; then
            echo '{"ok": false, "error": "That preset no longer exists."}'
            exit 1
        fi
        python3 "$SCRIPTS_DIR/presets_helper.py" scan "$PRESETS_DIR/$name.json" "$CONFIG_FILE"
        ;;
    list)
        python3 "$SCRIPTS_DIR/presets_helper.py" list "$PRESETS_DIR"
        ;;
    export)
        if [[ -z "$name" ]]; then
            fail_export "No preset name was provided."
        fi
        if [[ ! -f "$PRESETS_DIR/$name.json" ]]; then
            fail_export "Preset not found: $name"
        fi

        if ! command -v zip >/dev/null 2>&1; then
            fail_export "The 'zip' utility is not installed."
        fi
        
        dest_override="$3"
        if [[ -n "$dest_override" ]]; then
            DEST_ZIP="$dest_override"
        elif command -v zenity >/dev/null; then
            DEST_ZIP=$(zenity --file-selection --save --confirm-overwrite --filename="$HOME/${name}.zip" --file-filter="ZIP | *.zip" 2>/dev/null)
        else
            DEST_ZIP=$(kdialog --getsavefilename "$HOME/${name}.zip" "*.zip" 2>/dev/null)
        fi
        
        if [[ -n "$DEST_ZIP" ]]; then
            # If the user selected .zip but extension wasn't appended automatically:
            if [[ "$DEST_ZIP" != *.zip ]]; then
                DEST_ZIP="${DEST_ZIP}.zip"
            fi

            DEST_DIR=$(dirname -- "$DEST_ZIP")
            if [[ ! -d "$DEST_DIR" ]]; then
                fail_export "Destination directory does not exist: $DEST_DIR"
            fi
            if [[ ! -w "$DEST_DIR" ]]; then
                fail_export "Destination directory is not writable: $DEST_DIR"
            fi
            
            if ! TMP_DIR=$(mktemp -d /tmp/preset_export_XXXXXX); then
                fail_export "Could not create a temporary export directory."
            fi
            
            # Copy and sanitize JSON config
            if ! cp "$PRESETS_DIR/$name.json" "$TMP_DIR/config.json"; then
                rm -rf "$TMP_DIR"
                fail_export "Could not copy the preset configuration."
            fi
            if ! python3 "$SCRIPTS_DIR/presets_helper.py" sanitize "$TMP_DIR/config.json" "$TMP_DIR/config.json"; then
                rm -rf "$TMP_DIR"
                fail_export "Could not sanitize the preset configuration."
            fi
            
            # 1. Find and copy wallpaper if it exists
            for file in "$PRESETS_DIR/$name".*; do
                if [[ -f "$file" ]]; then
                    base=$(basename "$file")
                    ext="${file##*.}"
                    if [[ "$ext" != "json" && "$ext" != "zip" && "$base" != "${name}_profile."* && "$base" != "${name}_banner."* ]]; then
                        cp "$file" "$TMP_DIR/wallpaper.$ext"
                        break
                    fi
                fi
            done
            # Fallback if wallpaper is not in PRESETS_DIR but local path exists
            if ! ls "$TMP_DIR"/wallpaper.* >/dev/null 2>&1; then
                wall_path=$(jq -r '.background.wallpaperPath // ""' "$PRESETS_DIR/$name.json" 2>/dev/null)
                wall_path="${wall_path#file://}"
                wall_path="${wall_path%%\?*}"
                if [[ -f "$wall_path" ]]; then
                    ext="${wall_path##*.}"
                    cp "$wall_path" "$TMP_DIR/wallpaper.$ext"
                fi
            fi

            # 1b. Per-screen wallpapers keep their asset id as the file name.
            for file in "$PRESETS_DIR/${name}_screen"[0-9]*.*; do
                [[ -f "$file" ]] || continue
                base=$(basename "$file")
                cp "$file" "$TMP_DIR/${base#"${name}_"}"
            done

            # 1c. Desktop photo widget images keep their asset id as the file name.
            for file in "$PRESETS_DIR/${name}_photo"[0-9]*.*; do
                [[ -f "$file" ]] || continue
                base=$(basename "$file")
                cp "$file" "$TMP_DIR/${base#"${name}_"}"
            done
            python3 "$SCRIPTS_DIR/presets_helper.py" export-photos \
                "$TMP_DIR/config.json" "$TMP_DIR" "$PRESETS_DIR" "$name"

            # 2. The profile picture is deliberately not exported. It is the
            #    user's own avatar, it says nothing about the theme, and an
            #    exported preset is meant to be handed to other people.

            # 3. Find and copy sidebar dashboard banner image if it exists
            for file in "$PRESETS_DIR/${name}_banner".*; do
                if [[ -f "$file" ]]; then
                    ext="${file##*.}"
                    if [[ "$ext" != "json" && "$ext" != "zip" ]]; then
                        cp "$file" "$TMP_DIR/banner.$ext"
                        break
                    fi
                fi
            done
            # Fallback if banner is not in PRESETS_DIR but local path exists
            if ! ls "$TMP_DIR"/banner.* >/dev/null 2>&1; then
                banner_path=$(jq -r '.sidebar.bannerImage // ""' "$PRESETS_DIR/$name.json" 2>/dev/null)
                banner_path="${banner_path#file://}"
                banner_path="${banner_path%%\?*}"
                if [[ -f "$banner_path" ]]; then
                    ext="${banner_path##*.}"
                    cp "$banner_path" "$TMP_DIR/banner.$ext"
                fi
            fi
            
            # Zip everything
            if ! (cd "$TMP_DIR" && zip -r "$DEST_ZIP" .); then
                rm -rf "$TMP_DIR"
                fail_export "Could not write the archive to: $DEST_ZIP"
            fi

            if [[ ! -s "$DEST_ZIP" ]]; then
                rm -rf "$TMP_DIR"
                fail_export "The archive was not created: $DEST_ZIP"
            fi
            
            # Cleanup
            rm -rf "$TMP_DIR"
            printf '[presets.sh] Exported preset to: %s\n' "$DEST_ZIP"
            notify_export normal "Preset exported" "Saved to: $DEST_ZIP"
        else
            printf '[presets.sh] Export cancelled.\n' >&2
            notify_export low "Preset export cancelled" "No destination was selected."
        fi
        ;;
    import)
        file_override="$2"
        if [[ -n "$file_override" && -f "$file_override" ]]; then
            FILE="$file_override"
        elif command -v zenity >/dev/null; then
            FILE=$(zenity --file-selection --file-filter="Presets (*.zip *.json) | *.zip *.json" 2>/dev/null)
        else
            FILE=$(kdialog --getopenfilename "$HOME" "*.zip *.json" 2>/dev/null)
        fi
        
        if [[ -n "$FILE" && -f "$FILE" ]]; then
            preset_name=$(basename "$FILE" | sed 's/\.[^.]*$//')
            ext="${FILE##*.}"
            ext=$(echo "$ext" | tr '[:upper:]' '[:lower:]')
            
            if [[ "$ext" == "json" ]]; then
                # Clean/sanitize paths even on raw JSON import to be safe
                mkdir -p "$PRESETS_DIR"
                python3 "$SCRIPTS_DIR/presets_helper.py" sanitize "$FILE" "$PRESETS_DIR/$preset_name.json"
                echo 'success'
            elif [[ "$ext" == "zip" ]]; then
                TMP_DIR=$(mktemp -d /tmp/preset_import_XXXXXX)
                unzip -o "$FILE" -d "$TMP_DIR" >/dev/null
                
                # Check for config file
                config_json=""
                if [[ -f "$TMP_DIR/config.json" ]]; then
                    config_json="$TMP_DIR/config.json"
                else
                    # Fallback to any json in zip
                    for f in "$TMP_DIR"/*.json; do
                        if [[ -f "$f" ]]; then
                            config_json="$f"
                            break
                        fi
                    done
                fi
                
                if [[ -n "$config_json" ]]; then
                    mkdir -p "$PRESETS_DIR"
                    # Sanitize paths when importing config
                    python3 "$SCRIPTS_DIR/presets_helper.py" sanitize "$config_json" "$PRESETS_DIR/$preset_name.json"
                    
                    # Find and unpack assets (wallpaper, profile, banner)
                    # A bundled asset may be hard-linked to other presets' copies:
                    # replace it, never write into it.
                    for f in "$TMP_DIR"/*; do
                        if [[ -f "$f" ]]; then
                            fname=$(basename "$f")
                            f_ext="${fname##*.}"
                            f_ext=$(echo "$f_ext" | tr '[:upper:]' '[:lower:]')
                            if [[ "$f_ext" != "json" && "$f_ext" != "zip" ]]; then
                                fname_lower=$(echo "$fname" | tr '[:upper:]' '[:lower:]')
                                if [[ "$fname_lower" =~ ^screen[0-9]+\.[^.]+$ ]]; then
                                    cp --remove-destination "$f" "$PRESETS_DIR/${preset_name}_$fname_lower"
                                elif [[ "$fname_lower" =~ ^photo[0-9]+\.[^.]+$ ]]; then
                                    cp --remove-destination "$f" "$PRESETS_DIR/${preset_name}_$fname_lower"
                                elif [[ "$fname_lower" == profile.* || "$fname_lower" == *profile*.* ]]; then
                                    cp --remove-destination "$f" "$PRESETS_DIR/${preset_name}_profile.$f_ext"
                                elif [[ "$fname_lower" == banner.* || "$fname_lower" == *banner*.* ]]; then
                                    cp --remove-destination "$f" "$PRESETS_DIR/${preset_name}_banner.$f_ext"
                                elif [[ "$fname_lower" == wallpaper.* || "$fname_lower" == *wallpaper*.* || "$fname_lower" == "$preset_name".* ]]; then
                                    cp --remove-destination "$f" "$PRESETS_DIR/$preset_name.$f_ext"
                                else
                                    # Fallback to main preset wallpaper if no specific match
                                    if [[ ! -f "$PRESETS_DIR/$preset_name.$f_ext" ]]; then
                                        cp --remove-destination "$f" "$PRESETS_DIR/$preset_name.$f_ext"
                                    fi
                                fi
                            fi
                        fi
                    done
                    dedupe_assets
                    echo 'success'
                fi
                rm -rf "$TMP_DIR"
            fi
        fi
        ;;
esac
