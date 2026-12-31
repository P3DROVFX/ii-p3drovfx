#!/bin/sh
# The phones' wallpapers in the link's state, for services/PhoneWallService.qml:
#
#   <root>/<dev>/index.json   {"home":"<file>","lock":"<file>","why":""}
#   <root>/<dev>/<md5>.jpg    the images it names
#
# index.json is replaced only once every image it names is there, so whoever watches it
# (the ii tools app, another process) never finds a missing or half written one.
#
#   add  <dir> <file> <md5>            files a received image; exits 1 (not that image) or 2 (too large)
#   set  <dir> <home> <lock> <why>     points index.json at these images, or prints the ones missing
#   drop <dir>                         forgets one phone, or with <root> all of them
#   keep <root> [<dev>...]             forgets every phone but these

max_bytes=8388608 # the phone sends well under 1 MiB (PROTOCOL.md, "Phone wallpaper")

write_index() { # <dir> <home file> <lock file> <why>
    printf '{"home":"%s","lock":"%s","why":"%s"}\n' "$2" "$3" "$4" >"$1/.index.part" &&
        mv -f -- "$1/.index.part" "$1/index.json"
}

action="$1"
dir="$2"
[ -n "$dir" ] || exit 64
umask 077

case "$action" in
add)
    [ "$(stat -c %s -- "$3")" -le "$max_bytes" ] || exit 2
    [ "$(head -c 3 -- "$3" | od -An -tx1 | tr -d ' \n')" = ffd8ff ] || exit 1
    [ "$(md5sum <"$3" | cut -d ' ' -f 1)" = "$4" ] || exit 1
    mkdir -p -- "$dir" && mv -f -- "$3" "$dir/$4.jpg"
    ;;
set)
    home="$3" lock="$4" why="$5"
    mkdir -p -- "$dir" || exit 1
    # Without the permission the phone cannot say what changed: the last images stay.
    if [ "$why" = permission ] && [ -s "$dir/index.json" ]; then
        sed 's/"why":"[^"]*"/"why":"permission"/' "$dir/index.json" >"$dir/.index.part" &&
            mv -f -- "$dir/.index.part" "$dir/index.json"
        exit
    fi
    missing=""
    for key in "$home" "$lock"; do
        [ -z "$key" ] || [ -s "$dir/$key.jpg" ] || missing="$missing $key"
    done
    if [ -n "$missing" ]; then
        printf '%s\n' "${missing# }"
        exit 0
    fi
    write_index "$dir" "${home:+$home.jpg}" "${lock:+$lock.jpg}" "$why" || exit 1
    find "$dir" -type f ! -name index.json ! -name "$home.jpg" ! -name "$lock.jpg" -delete
    ;;
drop)
    rm -rf -- "$dir"
    ;;
keep)
    shift 2
    paired=" $* "
    for phone in "$dir"/*/; do
        [ -d "$phone" ] || continue
        case "$paired" in
        *" $(basename -- "$phone") "*) ;;
        *) rm -rf -- "$phone" ;;
        esac
    done
    ;;
*)
    exit 64
    ;;
esac
