#!/usr/bin/env bash
# Keep stdin/stdout for sysmon's live protocol. Setup progress goes to stderr.
set -eu
dir="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
helpers=(bash "$dir/../cpp-helpers.sh" --out-dir "$dir/../..")
action="$1"
shift

install_sysmon() {
    # The recorder and the app can arrive at the same time on a fresh checkout.
    flock -x 9
    if [[ "$action" == auto ]]; then
        state="$("${helpers[@]}" status sysmon)"
        case "$state" in
            "sysmon ok"|"sysmon unknown") return 0 ;;
        esac
        if [[ -n "$("${helpers[@]}" built-here sysmon)" ]]; then
            try_install build || try_install fetch
        else
            try_install fetch || try_install build
        fi
    else
        try_install "$action"
    fi
}

try_install() {
    echo "sysmon-setup:$1" >&2
    # A stalled transfer must eventually give the local compiler a turn.
    local -a prefix=()
    if [[ "$1" == fetch ]]; then
        prefix=(timeout 90)
    fi
    "${prefix[@]}" "${helpers[@]}" "$1" sysmon </dev/null >&2
}

case "$action" in
    auto|fetch|build) install_sysmon 9<"$dir" ;;
    run) ;; # Retry the installed binary without another download.
    *) exit 2 ;;
esac
exec "$dir/sysmon" "$@"
