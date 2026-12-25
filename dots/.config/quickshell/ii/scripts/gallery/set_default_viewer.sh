#!/usr/bin/env bash
# set_default_viewer.sh {status|enable|disable|toggle} [image|video]
# Keep image as the default for existing callers and their saved associations.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DESKTOP_ID="ii-gallery.desktop"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/user/generated/apps"
IMAGE_BACKUP="$STATE_DIR/gallery-prev-mime.json"
DEFAULT_PLAYER="$(realpath "$SCRIPT_DIR/../video/default_player.py")"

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

IMAGE_CHECK=(image/png image/jpeg)

case "${2:-image}" in
    image) KIND=image; BACKUP_FILE="$IMAGE_BACKUP"; MIMES=("${IMAGE_MIMES[@]}"); CHECK=("${IMAGE_CHECK[@]}") ;;
    video) KIND=video ;;
    *) echo "Expected image or video" >&2; exit 1 ;;
esac

is_default() {
    local mime
    for mime in "$@"; do
        [[ "$(xdg-mime query default "$mime" 2>/dev/null)" == "$DESKTOP_ID" ]] || return 1
    done
}

gallery_video_enabled() {
    python3 "$DEFAULT_PLAYER" status 2>/dev/null | jq -e '.gallery.isDefault == true' >/dev/null 2>&1
}

cmd_status() {
    local image=false video=false current
    current="$(xdg-mime query default image/png 2>/dev/null || true)"
    [[ "$current" == "$DESKTOP_ID" ]] && is_default image/jpeg && image=true
    if gallery_video_enabled; then
        video=true
    fi
    printf '{"ok":true,"isDefault":%s,"isDefaultVideo":%s,"current":"%s"}\n' "$image" "$video" "${current//\"/}"
}

# Delegate ii-gallery.desktop generation to default_player.py so MIME lists stay in one place.
sync_desktop() {
    python3 "$DEFAULT_PLAYER" refresh >/dev/null
}

cmd_enable() {
    mkdir -p "$STATE_DIR"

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
if [[ "$KIND" == video ]]; then
    case "$ACTION" in
        status) cmd_status ;;
        enable)
            python3 "$DEFAULT_PLAYER" enable gallery >/dev/null
            cmd_status
            ;;
        disable)
            python3 "$DEFAULT_PLAYER" disable gallery >/dev/null
            cmd_status
            ;;
        toggle)
            if gallery_video_enabled; then
                python3 "$DEFAULT_PLAYER" disable gallery >/dev/null
            else
                python3 "$DEFAULT_PLAYER" enable gallery >/dev/null
            fi
            cmd_status
            ;;
        *)
            echo "Usage: $0 {status|enable|disable|toggle} [image|video]" >&2
            exit 1
            ;;
    esac
    exit 0
fi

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
