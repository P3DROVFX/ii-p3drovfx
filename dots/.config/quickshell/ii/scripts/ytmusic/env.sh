# shellcheck shell=bash
# Sourced by `music`: the language and the country asked of the service. The app passes the
# shell's language; the country is that of the time zone, which says where the computer is
# better than its locale does. Either can be set by hand before starting the app.
if [[ -z ${II_MUSIC_LANG:-} ]]; then
    II_MUSIC_LANG=${LC_ALL:-${LC_MESSAGES:-${LANG:-en_US}}}
fi
II_MUSIC_LANG=${II_MUSIC_LANG%%.*}
[[ $II_MUSIC_LANG =~ ^[a-z]{2,3}([_-][A-Za-z]{2,4})?$ ]] || II_MUSIC_LANG=en_US

ii_music_country() {
    local zone link tab
    for link in "${TZ:-}" "$(readlink /etc/localtime 2>/dev/null)" "$(readlink -f /etc/localtime 2>/dev/null)"; do
        zone=${link#:}
        zone=${zone##*zoneinfo/}
        [[ -n $zone ]] || continue
        for tab in /usr/share/zoneinfo/zone.tab /usr/share/zoneinfo/zone1970.tab /etc/zoneinfo/zone.tab; do
            [[ -r $tab ]] || continue
            awk -F'\t' -v z="$zone" '$3 == z { print substr($1,1,2); found=1; exit } END { exit !found }' "$tab" && return
        done
    done
    local tag=${LC_ALL:-${LANG:-}}
    tag=${tag%%.*}
    [[ $tag == *_?? ]] && echo "${tag##*_}" || echo US
}
[[ ${II_MUSIC_COUNTRY:-} =~ ^[A-Z]{2}$ ]] || II_MUSIC_COUNTRY=$(ii_music_country)
export II_MUSIC_LANG II_MUSIC_COUNTRY
