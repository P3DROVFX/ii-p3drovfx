#!/usr/bin/env bash
# Opens the trash in the user's default file manager: the application set for
# trash: links when there is one, else the one set for folders.
for mime in x-scheme-handler/trash inode/directory; do
    app="$(xdg-mime query default "$mime" 2>/dev/null)"
    if [[ -n "$app" ]] && gtk-launch "$app" trash:/// 2>/dev/null; then
        exit 0
    fi
done
exec gio open trash:///
