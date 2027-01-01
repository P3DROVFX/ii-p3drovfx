#!/usr/bin/env bash
# ii Text Editor — Reversible desktop & MIME system integration (§10.1).
#
# Subcommands:
#   status
#   install-desktop [--hidden]
#   uninstall-desktop
#   enable-default <markdown|text>
#   disable-default <markdown|text>
#
# Every subcommand prints a single JSON line to stdout.

set -euo pipefail

SELF_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(cd "$(dirname "$SELF_PATH")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
LAUNCH_SCRIPT="$SCRIPT_DIR/launch.sh"
ICON_SRC="$REPO_ROOT/assets/icons/ii-texteditor.svg"

XDG_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
XDG_STATE="${XDG_STATE_HOME:-$HOME/.local/state}"

BIN_LINK="$HOME/.local/bin/ii-texteditor"
DESKTOP_DIR="$XDG_DATA/applications"
DESKTOP_FILE="$DESKTOP_DIR/ii-texteditor.desktop"
ICON_DIR="$XDG_DATA/icons/hicolor/scalable/apps"
ICON_DST="$ICON_DIR/ii-texteditor.svg"
STATE_DIR="$XDG_STATE/quickshell/user/apps"
STATE_FILE="$STATE_DIR/texteditor-integration.json"
MIMEAPPS="$XDG_CONFIG/mimeapps.list"

DESKTOP_ID="ii-texteditor.desktop"
MD_MIMES=("text/markdown" "text/x-markdown")
TXT_MIMES=("text/plain")

has_xdg_mime() {
    command -v xdg-mime >/dev/null 2>&1
}

query_default() {
    local mime="$1"
    if has_xdg_mime; then
        xdg-mime query default "$mime" 2>/dev/null | tr -d '\r\n' || true
    fi
}

emit_status() {
    local xdg_ok=true
    if ! has_xdg_mime; then
        xdg_ok=false
    fi

    local desktop_installed=false
    local show_in_launcher=false
    if [[ -f "$DESKTOP_FILE" ]]; then
        desktop_installed=true
        if ! grep -qiE '^NoDisplay=true' "$DESKTOP_FILE"; then
            show_in_launcher=true
        fi
    fi

    local cur_md=""
    local cur_txt=""
    if [[ "$xdg_ok" == "true" ]]; then
        cur_md="$(query_default "text/markdown")"
        cur_txt="$(query_default "text/plain")"
    fi

    local def_md=false
    local def_txt=false
    [[ "$cur_md" == "$DESKTOP_ID" ]] && def_md=true
    [[ "$cur_txt" == "$DESKTOP_ID" ]] && def_txt=true

    python3 - "$STATE_FILE" "$xdg_ok" "$desktop_installed" "$show_in_launcher" "$def_md" "$def_txt" "$cur_md" "$cur_txt" <<'PY'
import json, os, sys
state_file, xdg_ok, installed, show, def_md, def_txt, cur_md, cur_txt = sys.argv[1:9]
prev_md = ""
prev_txt = ""
if os.path.isfile(state_file):
    try:
        st = json.load(open(state_file, "r", encoding="utf-8"))
        prev_md = str(st.get("previous", {}).get("text/markdown", ""))
        prev_txt = str(st.get("previous", {}).get("text/plain", ""))
    except Exception:
        pass
print(json.dumps({
    "ok": True,
    "xdgMimeAvailable": xdg_ok == "true",
    "desktopInstalled": installed == "true",
    "showInLauncher": show == "true",
    "defaultMarkdown": def_md == "true",
    "defaultText": def_txt == "true",
    "currentMarkdown": cur_md,
    "currentText": cur_txt,
    "previousMarkdown": prev_md,
    "previousText": prev_txt,
}))
PY
}

do_install_desktop() {
    local hidden=0
    if [[ "${1:-}" == "--hidden" ]]; then
        hidden=1
    fi

    mkdir -p "$HOME/.local/bin" "$DESKTOP_DIR" "$ICON_DIR"
    ln -sfn "$LAUNCH_SCRIPT" "$BIN_LINK"

    # The one in the colours of the wallpaper once it was drawn; the bundled one until then.
    local tinted="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/user/generated/apps/ii-texteditor.svg"
    if [[ -f "$tinted" ]]; then
        cp -f "$tinted" "$ICON_DST"
    elif [[ -f "$ICON_SRC" ]]; then
        cp -f "$ICON_SRC" "$ICON_DST"
    fi

    ICON_NAME="$(jq -r '.appIcons.texteditor // empty' "${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json" 2>/dev/null || true)"
    cat > "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Type=Application
Version=1.0
Name=Text Editor
GenericName=Markdown Editor
Comment=Markdown editor with Write, Split and Read
Exec=${BIN_LINK} %F
TryExec=${BIN_LINK}
Icon=${ICON_NAME:-ii-texteditor}
Terminal=false
Categories=Utility;TextEditor;
MimeType=text/markdown;text/x-markdown;text/plain;
Keywords=markdown;md;text;notes;editor;
StartupNotify=true
StartupWMClass=org.quickshell
Actions=new-document;
$( [[ $hidden -eq 1 ]] && printf 'NoDisplay=true\n' )
[Desktop Action new-document]
Name=New Document
Exec=${BIN_LINK} --new
EOF

    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database "$DESKTOP_DIR" >/dev/null 2>&1 || true
    fi
    if command -v gtk-update-icon-cache >/dev/null 2>&1; then
        gtk-update-icon-cache -q -t "$XDG_DATA/icons/hicolor" >/dev/null 2>&1 || true
    fi
}

save_previous_handler() {
    local mime="$1"
    local prev="$2"
    [[ -z "$prev" || "$prev" == "$DESKTOP_ID" ]] && return 0
    mkdir -p "$STATE_DIR"
    python3 - "$STATE_FILE" "$mime" "$prev" <<'PY'
import json, os, sys
sf, mime, prev = sys.argv[1:4]
data = {}
if os.path.isfile(sf):
    try:
        data = json.load(open(sf, "r", encoding="utf-8"))
    except Exception:
        data = {}
if not isinstance(data.get("previous"), dict):
    data["previous"] = {}
data["previous"][mime] = prev
tmp = sf + ".tmp"
open(tmp, "w", encoding="utf-8").write(json.dumps(data, indent=2) + "\n")
os.replace(tmp, sf)
PY
}

get_previous_handler() {
    local mime="$1"
    python3 - "$STATE_FILE" "$mime" <<'PY'
import json, os, sys
sf, mime = sys.argv[1:3]
if os.path.isfile(sf):
    try:
        data = json.load(open(sf, "r", encoding="utf-8"))
        print(data.get("previous", {}).get(mime, ""), end="")
    except Exception:
        pass
PY
}

clear_previous_handler() {
    local mime="$1"
    [[ -f "$STATE_FILE" ]] || return 0
    python3 - "$STATE_FILE" "$mime" <<'PY'
import json, os, sys
sf, mime = sys.argv[1:3]
try:
    data = json.load(open(sf, "r", encoding="utf-8"))
    if isinstance(data.get("previous"), dict) and mime in data["previous"]:
        del data["previous"][mime]
    tmp = sf + ".tmp"
    open(tmp, "w", encoding="utf-8").write(json.dumps(data, indent=2) + "\n")
    os.replace(tmp, sf)
except Exception:
    pass
PY
}

clean_mimeapps_for_mime() {
    local mime="$1"
    [[ -f "$MIMEAPPS" ]] || return 0
    python3 - "$MIMEAPPS" "$mime" "$DESKTOP_ID" <<'PY'
import os, sys
path, mime, did = sys.argv[1:4]
lines = open(path, "r", encoding="utf-8").read().splitlines(True)
out = []
for line in lines:
    stripped = line.strip()
    if stripped.startswith(mime + "="):
        key, _, val = stripped.partition("=")
        parts = [p for p in val.split(";") if p and p != did]
        if parts:
            out.append(f"{key}={';'.join(parts)};\n")
        # else drop empty line
    else:
        out.append(line)
tmp = path + ".tmp"
open(tmp, "w", encoding="utf-8").write("".join(out))
os.replace(tmp, path)
PY
}

do_enable_default() {
    local kind="${1:-}"
    if ! has_xdg_mime; then
        printf '{"ok":false,"xdgMimeAvailable":false,"error":"xdg-mime is not installed"}\n'
        exit 1
    fi
    if [[ ! -f "$DESKTOP_FILE" ]]; then
        do_install_desktop
    fi

    local mimes=()
    if [[ "$kind" == "markdown" ]]; then
        mimes=("${MD_MIMES[@]}")
    elif [[ "$kind" == "text" ]]; then
        mimes=("${TXT_MIMES[@]}")
    else
        printf '{"ok":false,"error":"Unknown default kind: %s"}\n' "$kind"
        exit 2
    fi

    local m
    for m in "${mimes[@]}"; do
        local cur
        cur="$(query_default "$m")"
        save_previous_handler "$m" "$cur"
    done
    xdg-mime default "$DESKTOP_ID" "${mimes[@]}"
}

do_disable_default() {
    local kind="${1:-}"
    if ! has_xdg_mime; then
        printf '{"ok":false,"xdgMimeAvailable":false,"error":"xdg-mime is not installed"}\n'
        exit 1
    fi

    local mimes=()
    if [[ "$kind" == "markdown" ]]; then
        mimes=("${MD_MIMES[@]}")
    elif [[ "$kind" == "text" ]]; then
        mimes=("${TXT_MIMES[@]}")
    else
        printf '{"ok":false,"error":"Unknown default kind: %s"}\n' "$kind"
        exit 2
    fi

    local m
    for m in "${mimes[@]}"; do
        local prev
        prev="$(get_previous_handler "$m")"
        if [[ -n "$prev" && "$prev" != "$DESKTOP_ID" ]]; then
            xdg-mime default "$prev" "$m" >/dev/null 2>&1 || true
        else
            clean_mimeapps_for_mime "$m"
        fi
        clear_previous_handler "$m"
    done
}

do_uninstall_desktop() {
    if has_xdg_mime; then
        if [[ "$(query_default "text/markdown")" == "$DESKTOP_ID" || "$(query_default "text/x-markdown")" == "$DESKTOP_ID" ]]; then
            do_disable_default "markdown"
        fi
        if [[ "$(query_default "text/plain")" == "$DESKTOP_ID" ]]; then
            do_disable_default "text"
        fi
    fi
    rm -f "$DESKTOP_FILE" "$BIN_LINK" "$ICON_DST"
    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database "$DESKTOP_DIR" >/dev/null 2>&1 || true
    fi
}

cmd="${1:-status}"
shift || true

case "$cmd" in
    status)
        emit_status
        ;;
    install-desktop)
        do_install_desktop "${1:-}"
        emit_status
        ;;
    uninstall-desktop)
        do_uninstall_desktop
        emit_status
        ;;
    enable-default)
        do_enable_default "${1:-}"
        emit_status
        ;;
    disable-default)
        do_disable_default "${1:-}"
        emit_status
        ;;
    *)
        printf '{"ok":false,"error":"Unknown subcommand: %s"}\n' "$cmd"
        exit 2
        ;;
esac
