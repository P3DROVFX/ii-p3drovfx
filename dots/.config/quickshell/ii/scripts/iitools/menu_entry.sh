#!/usr/bin/env bash
# The .desktop file of ii tools: puts it in every launcher, or takes it out again.
# Usage: menu_entry.sh status|install|uninstall. Prints {"installed": true|false}.
set -eu
base=$(cd "$(dirname "$(readlink -f "$0")")" && pwd -P)
data="${XDG_DATA_HOME:-$HOME/.local/share}"
entry="$data/applications/ii-iitools.desktop"
icon="$data/icons/hicolor/scalable/apps/ii-iitools.svg"

refresh() {
    ! command -v update-desktop-database >/dev/null || update-desktop-database "$data/applications" >/dev/null 2>&1 || true
}

case ${1:-status} in
    status) ;;
    install)
        launcher="$HOME/.config/quickshell/ii/scripts/iitools/launch.sh"
        [[ -x $launcher ]] || launcher="$base/launch.sh"
        chosen=$(jq -r '.appIcons.iitools // empty' "${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json" 2>/dev/null || true)
        # Quoted twice when it has to be: as an argument, then as a value of the file.
        exec_path=${launcher//%/%%}
        if [[ ! $exec_path =~ ^[A-Za-z0-9_@%+:,./-]+$ ]]; then
            exec_path=$(sed 's/["`$\\]/\\&/g; s/\\/\\\\/g' <<<"$exec_path")
            exec_path="\"$exec_path\""
        fi
        mkdir -p "${entry%/*}" "${icon%/*}"
        # render_app_icons.py paints this one in the wallpaper's colors; the plain one until then.
        [[ -e $icon ]] || cp "$base/../../assets/icons/ii-iitools.svg" "$icon"
        cat >"$entry.tmp" <<EOF
[Desktop Entry]
Type=Application
Version=1.0
Name=ii tools
GenericName=Phone
GenericName[pt_BR]=Celular
Comment=Your phone's notifications, screen, apps, camera and photos
Comment[pt_BR]=Notificações, tela, apps, câmera e fotos do seu celular
Exec=$exec_path
Icon=${chosen:-ii-iitools}
Terminal=false
Categories=Utility;
Keywords=phone;android;mirror;scrcpy;kdeconnect;webcam;celular;telefone;espelhar;
StartupWMClass=org.quickshell
Actions=screen;camera;gallery;

[Desktop Action screen]
Name=Screen and apps
Name[pt_BR]=Tela e apps
Exec=$exec_path screen

[Desktop Action camera]
Name=Camera and mic
Name[pt_BR]=Câmera e mic
Exec=$exec_path camera

[Desktop Action gallery]
Name=Gallery
Name[pt_BR]=Galeria
Exec=$exec_path gallery
EOF
        mv "$entry.tmp" "$entry"
        refresh
        ;;
    uninstall)
        rm -f -- "$entry"
        refresh
        ;;
    *)
        echo "Usage: ${0##*/} status|install|uninstall" >&2
        exit 2
        ;;
esac
if [[ -f $entry ]]; then echo '{"installed": true}'; else echo '{"installed": false}'; fi
