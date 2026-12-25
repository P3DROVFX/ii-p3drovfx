#!/usr/bin/env bash
# set_default_viewer.sh {status|enable|disable|toggle} [image|video]
# Keep image as the default for existing callers and their saved associations.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OPEN_SCRIPT="$(realpath "$SCRIPT_DIR/open_in_gallery.sh")"
APPS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
DESKTOP_ID="ii-gallery.desktop"
DESKTOP_FILE="$APPS_DIR/$DESKTOP_ID"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/user/generated/apps"
IMAGE_BACKUP="$STATE_DIR/gallery-prev-mime.json"
VIDEO_BACKUP="$STATE_DIR/gallery-prev-video-mime.json"

IMAGE_MIMES=(
    "image/jpeg"
    "image/png"
    "image/webp"
    "image/gif"
    "image/bmp"
    "image/avif"
    "image/heic"
    "image/heif"
    "image/x-portable-pixmap"
)

VIDEO_MIMES=(
    video/mp4 video/x-matroska video/webm video/quicktime video/vnd.avi
    video/x-msvideo video/x-m4v video/3gpp video/ogg video/mp2t video/x-flv video/x-ms-wmv
)

IMAGE_CHECK=(image/png image/jpeg)
VIDEO_CHECK=(video/mp4 video/webm video/x-matroska)

case "${2:-image}" in
    image) BACKUP_FILE="$IMAGE_BACKUP"; MIMES=("${IMAGE_MIMES[@]}"); CHECK=("${IMAGE_CHECK[@]}") ;;
    video) BACKUP_FILE="$VIDEO_BACKUP"; MIMES=("${VIDEO_MIMES[@]}"); CHECK=("${VIDEO_CHECK[@]}") ;;
    *) echo "Expected image or video" >&2; exit 1 ;;
esac

is_default() {
    local mime
    for mime in "$@"; do
        [[ "$(xdg-mime query default "$mime" 2>/dev/null)" == "$DESKTOP_ID" ]] || return 1
    done
}

cmd_status() {
    local image=false video=false current
    current="$(xdg-mime query default image/png 2>/dev/null || true)"
    [[ "$current" == "$DESKTOP_ID" ]] && is_default image/jpeg && image=true
    is_default "${VIDEO_CHECK[@]}" && video=true
    printf '{"ok":true,"isDefault":%s,"isDefaultVideo":%s,"current":"%s"}\n' "$image" "$video" "${current//\"/}"
}

# Both kinds share one launcher. Only advertise enabled types so Gallery
# cannot become the fallback for a disabled category without a prior handler.
sync_desktop() {
    local -a advertised=()
    if [[ -f "$IMAGE_BACKUP" ]]; then advertised+=("${IMAGE_MIMES[@]}"); fi
    if [[ -f "$VIDEO_BACKUP" ]]; then advertised+=("${VIDEO_MIMES[@]}"); fi
    if (( ${#advertised[@]} )); then
        write_desktop "${advertised[@]}"
    else
        rm -f "$DESKTOP_FILE"
    fi
    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
    fi
}

write_desktop() {
    ICON_NAME="$(jq -r '.appIcons.gallery // empty' "${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json" 2>/dev/null || true)"
    cat > "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Type=Application
Name=Gallery
GenericName=Photo and Video Viewer
Comment=View photos and videos in ii Gallery
Exec="$OPEN_SCRIPT" %f
Icon=${ICON_NAME:-ii-gallery}
Terminal=false
NoDisplay=true
StartupNotify=false
Categories=Graphics;Viewer;
MimeType=$(IFS=';'; echo "$*");
EOF
    chmod 644 "$DESKTOP_FILE"
}

cmd_enable() {
    mkdir -p "$APPS_DIR" "$STATE_DIR"

    # Save previous default handlers once (so 1-click remove restores them cleanly)
    if [ ! -f "$BACKUP_FILE" ]; then
        python3 - "$BACKUP_FILE" "$DESKTOP_ID" "${MIMES[@]}" <<'PY'
import json, subprocess, sys
out_file, self_id = sys.argv[1], sys.argv[2]
mimes = sys.argv[3:]
prev = {}
for m in mimes:
    try:
        r = subprocess.run(["xdg-mime", "query", "default", m], capture_output=True, text=True, timeout=3)
        val = r.stdout.strip()
        if val and val != self_id:
            prev[m] = val
    except Exception:
        pass
with open(out_file, "w", encoding="utf-8") as f:
    json.dump(prev, f, indent=2)
PY
    fi

    sync_desktop
    xdg-mime default "$DESKTOP_ID" "${MIMES[@]}"
    cmd_status
}

cmd_disable() {
    # Restore previous defaults if we saved them, and strip ii-gallery.desktop from mimeapps.list
    python3 - "$BACKUP_FILE" "$DESKTOP_ID" "${MIMES[@]}" <<'PY'
import json, os, subprocess, sys
backup_file, self_id = sys.argv[1], sys.argv[2]
mimes = sys.argv[3:]

prev = {}
if os.path.isfile(backup_file):
    try:
        with open(backup_file, "r", encoding="utf-8") as f:
            prev = json.load(f)
    except Exception:
        prev = {}

for m in mimes:
    handler = prev.get(m)
    if handler and handler != self_id:
        try:
            current = subprocess.check_output(["xdg-mime", "query", "default", m], text=True, timeout=3).strip()
            if current == self_id:
                subprocess.run(["xdg-mime", "default", handler, m], capture_output=True, timeout=3)
        except Exception:
            pass

# Clean any leftover references to ii-gallery.desktop in ~/.config/mimeapps.list
mimeapps = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "mimeapps.list")
if os.path.isfile(mimeapps):
    try:
        lines = open(mimeapps, "r", encoding="utf-8", errors="ignore").splitlines()
        out = []
        for line in lines:
            if line.partition("=")[0].strip() in mimes and self_id in line:
                k, v = line.split("=", 1)
                parts = [p for p in v.split(";") if p and p != self_id]
                if parts:
                    out.append(f"{k}={';'.join(parts)};")
                # if empty, drop the line so system defaults apply
            else:
                out.append(line)
        with open(mimeapps, "w", encoding="utf-8") as f:
            f.write("\n".join(out) + "\n")
    except Exception:
        pass
PY

    rm -f "$BACKUP_FILE"
    sync_desktop
    cmd_status
}

ACTION="${1:-status}"
case "$ACTION" in
    status)  cmd_status ;;
    enable)  cmd_enable ;;
    disable) cmd_disable ;;
    toggle)
        if is_default "${CHECK[@]}"; then
            cmd_disable
        else
            cmd_enable
        fi
        ;;
    *)
        echo "Usage: $0 {status|enable|disable|toggle} [image|video]" >&2
        exit 1
        ;;
esac
