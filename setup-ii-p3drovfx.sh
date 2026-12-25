#!/usr/bin/env bash
#
# setup-ii-p3drovfx.sh — installer, updater and fork/branch manager for the
# ii-p3drovfx Quickshell configuration.
#
# Running it bare applies the Quickshell config only. Installing the base
# illogical-impulse dotfiles underneath it is always an explicit request.
#
# The same file is symlinked to ~/.local/bin/ii-p3drovfx (and II-P3DROVFX,
# the fork's written name) and every command below is reachable through
# either name too, with one difference: bare `ii-p3drovfx` prints help
# instead of applying.
#
# ── Commands ─────────────────────────────────────────────────────────────────
#
#   apply                   Apply the Quickshell config (the default)
#   install                 Install base illogical-impulse, then apply
#   update                  Refresh the fork and branch you are already on
#   switch                  Switch fork and/or branch
#   fork <x> [branch]       Shorthand for switch --fork <x> [--branch ...]
#   branch <name>           Shorthand for switch --branch <name>
#   list-forks              Show the fork presets
#   list-branches [fork]    Show a fork's remote branches
#   restart                 Restart Quickshell (alias: run)
#   doctor                  Report resolved paths, active state and tooling
#   deps [add|remove|list]  Show, install or remove optional feature packages
#   quickshell [action]     Install only the patched, fast-starting Quickshell
#                           (install, the default | rebuild | restore | status)
#   helpers <verb> [name...]
#                           The Rust and C++ helpers, all of them when none is
#                           named: install (download, or build when there is no
#                           download), download, or build here
#   hyprset <args>          Write a Hyprland key or animation
#   hyprmerge <args>        Merge a Hyprland config into the local one
#   remove-cli              Remove the ii-p3drovfx symlink
#   help                    Print the full surface (alias: -h, --help)
#   version                 Print the deployed fork, branch and commit
#                           (alias: -V, --version)
#   demo                    Render every UI primitive and exit
#
# ── Options ──────────────────────────────────────────────────────────────────
#
#   -f, --fork <preset|url>   Target fork
#   -b, --branch <name>       Target branch
#   -l, --local <path>        Deploy from a local checkout instead of GitHub
#   -y, --yes                 Skip every confirmation
#   -v, --verbose             Echo command output as it runs
#   -q, --quiet               Only errors on stdout
#       --backup              Keep the replaced config (default)
#       --no-backup           Discard the replaced config instead
#       --keep-config         Never reset ~/.config/illogical-impulse/config.json
#       --reset-config        Always reset it (a backup is kept)
#       --force               Redeploy even when already on the remote commit
#       --no-restart          Leave Quickshell alone when finished
#       --hypr                Install the fork's ~/.config/hypr files (recommended)
#       --no-hypr             Never install them, never ask
#       --rebuild-quickshell  Rebuild the patched Quickshell first
#       --local-qml           Deploy a file-based QML profile
#       --no-local-qml        Return to the classic QML layout
#       --build-helpers       Build the installed helpers here and keep those builds
#       --prebuilt-helpers    Download every installed helper, dropping local builds
#       --skip-base-check     Do not require illogical-impulse to be present
#       --ii-subdir <name>    Override ii* auto-detection in the clone
#       --add <ids>           deps: install these features ("core": the required set)
#       --remove <ids>        deps: uninstall what deps installed for them
#       --list                deps: print the table and exit
#       --log-file <path>     Write the run log elsewhere
#       --no-log              Do not write a run log
#       --ascii               ASCII glyphs only
#       --no-color            Strip ANSI colour
#
# --local takes either a fork checkout (with dots/.config/quickshell/ii*) or an
# ii config dir directly. `update` will not guess a local path back: it refuses
# and prints the --local line to re-run, so a stale checkout is never silently
# redeployed.
#
# `install` always takes the base from end-4's own ./setup (github.com/end-4/
# dots-hyprland), never from a copy in this repository, and then deploys the
# fork's config — or the --local one — on top.
#
# install and update (and every other deployment) finish by offering the core
# packages listed in defaults/dependencies.json. Optional ones, one group per
# feature, are only ever installed through `deps`; `deps --remove` uninstalls
# only what `deps` itself installed, recorded in ~/.local/state/ii-p3drovfx.
#
# `install` ends by replacing the base's Quickshell with quickshell-ii-git:
# upstream Quickshell at a pinned commit with the config's startup and memory
# patches (scripts/quickshell-build), built as a native package on Arch and
# Fedora. The stock build takes ~5 s to show the bar; the patched one under 2 s.
# Every later deployment rebuilds it when the patches or build options changed. Where it
# cannot be built, Arch falls back to the AUR's quickshell-git (the base pins an
# older one) and other distributions keep the base's. That happens before any
# config lands, and asks first unless -y. `quickshell` does only this step.
#
# Given neither --keep-config nor --reset-config, config.json is kept on
# updates and branch hops and reset on fork switches, where the schema changes.
#
# apply, install, update and switch offer to overlay the fork's Hyprland config
# on ~/.config/hypr, which is recommended: the shell is written against its
# binds and rules. Given neither --hypr nor --no-hypr it is a question, which
# -y answers "yes" like any other. The Settings update button passes one of the
# two from its toggle; --no-hypr is the way to keep it out of a script.
#
# The native helpers (scripts/rust-helpers.sh, scripts/cpp-helpers.sh) ship as
# source; the CI publishes a build of each per source hash, and every deployment
# downloads the ones that exist (and the nine default C++ ones) when their
# sources change. A helper built here is kept across every update and rebuilt
# when its sources change; a download that cannot be had is built here when the
# tools are there. Helpers that belong to a feature are installed by the
# feature's own page, not by an update. --build-helpers builds every installed
# helper here (needs cargo, a C++ compiler, pkg-config, glib2, libxkbcommon and
# Qt 6 headers); --prebuilt-helpers downloads them all again, dropping the local
# builds. Either flag redeploys even when already up to date.
#
# Every successful config deployment opens the in-shell Welcome over IPC except
# `update`. This does not depend on installing the fork's Hyprland files; their
# Welcome rule only controls whether the compositor floats the window.
#
# Remote sources are fetched into a shallow cache repo under
# ~/.cache/ii-p3drovfx/repos, so an update downloads only what changed. A cache
# that fails any check is deleted and fetched again once; it holds nothing that
# cannot be rebuilt. `update` compares the remote commit with the deployed one
# first and, when they match, asks before redeploying (-y declines, --force
# accepts).
#
# Options take --flag=value as well as --flag value, and everything after a
# bare -- is passed through to hyprset/hyprmerge.
#
# Aliases kept for muscle memory: --no-confirm/--noconfirm (-y),
# --preserve-config (--keep-config), --force-install (--skip-base-check),
# --no-colour (--no-color), and the flag spellings --apply, --install,
# --update, --switch, --list-forks, --list-branches, --helpers, --demo.

set -Eeuo pipefail

# ── Resolve this script's real directory (follows symlinks) ──────────────────
_source="${BASH_SOURCE[0]}"
while [[ -L "$_source" ]]; do
    _dir="$(cd -P "$(dirname "$_source")" >/dev/null 2>&1 && pwd)"
    _source="$(readlink "$_source")"
    [[ "$_source" != /* ]] && _source="$_dir/$_source"
done
SCRIPT_DIR="$(cd -P "$(dirname "$_source")" >/dev/null 2>&1 && pwd)"
SCRIPT_SELF="$(basename "$_source")"
INVOKED_AS="$(basename "${0}")"
# True when run through the installed CLI link, whichever spelling.
invoked_as_cli() { [[ "$INVOKED_AS" == "$CLI_NAME" || "$INVOKED_AS" == "$CLI_ALIAS" ]]; }
unset _source _dir

# ── Paths ────────────────────────────────────────────────────────────────────
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"

CACHE_DIR="$XDG_CACHE_HOME/ii-p3drovfx/repos" # shallow repos, one per remote
MIRROR_DIR="$XDG_DATA_HOME/ii-p3drovfx"       # installed copy of this script + libs
SETUP_STATE_DIR="$XDG_STATE_HOME/ii-p3drovfx" # logs and backups
BACKUP_BASE_DIR="$SETUP_STATE_DIR/backups"
DEFAULT_LOG_FILE="$SETUP_STATE_DIR/setup.log"
BASE_DIR="$XDG_CONFIG_HOME/illogical-impulse" # base dotfiles marker
BASE_CONFIG_FILE="$BASE_DIR/config.json"
QS_DIR="$XDG_CONFIG_HOME/quickshell"
TARGET_DIR="$QS_DIR/ii"
BIN_DIR="$HOME/.local/bin"
CLI_NAME="ii-p3drovfx"
CLI_ALIAS="II-P3DROVFX" # the fork's written name; same link, so both spellings work

# Paths this script used to write to, migrated on first run.
LEGACY_CLI_NAME="vynx"
LEGACY_MIRROR_DIR="$XDG_DATA_HOME/ii-vynx"
LEGACY_BACKUP_DIR="$XDG_DATA_HOME/ii-backups"
LEGACY_LOG_FILE="/tmp/ii-vynx-install.log"

BACKUPS_TO_KEEP=3

# ── Fork presets ─────────────────────────────────────────────────────────────
declare -A PRESET_URLS=(
    ["p3drovfx"]="https://github.com/P3DROVFX/ii-p3drovfx"
    ["mine"]="https://github.com/P3DROVFX/ii-p3drovfx"
    ["end4"]="https://github.com/end-4/dots-hyprland"
    ["vynx"]="https://github.com/vaguesyntax/ii-vynx"
    ["upstream"]="https://github.com/vaguesyntax/ii-vynx"
)
declare -A PRESET_BRANCHES=(
    ["p3drovfx"]="main"
    ["mine"]="main"
    ["end4"]="main"
    ["vynx"]="main"
    ["upstream"]="main"
)
# Canonical id per URL, so aliases collapse to one name in the UI and state files.
declare -A PRESET_CANONICAL=(
    ["https://github.com/P3DROVFX/ii-p3drovfx"]="p3drovfx"
    ["https://github.com/end-4/dots-hyprland"]="end4"
    ["https://github.com/vaguesyntax/ii-vynx"]="vynx"
)
FALLBACK_URL="https://github.com/P3DROVFX/ii-p3drovfx"
FALLBACK_BRANCH="main"

# Where `install` gets the base illogical-impulse dotfiles from. Always end-4's
# own installer: the fork only layers its Quickshell config on top.
BASE_INSTALLER_URL="${PRESET_URLS[end4]}"
BASE_INSTALLER_BRANCH="${PRESET_BRANCHES[end4]}"

# Files carried across a replace, relative to the Quickshell config dir.
PROTECTED_PATTERNS=(
    ".env"
    "*.env"
    "user/generated/*.json"
    "scripts/hyprland/workspace_arranger"
    "scripts/hyprland/workspace_profile_manager"
    "scripts/osk/osk_autoshow"
    "scripts/appStats/app_stats"
    "scripts/touchGestures/touch_gestures"
    "scripts/tray/sni_watcher"
    "scripts/health/health_watch"
    "scripts/iiLink/ii_link"
    # What each of those was built from. Carried for the same reason the binaries
    # are: without it every helper reads as "never verified" after every update,
    # and a warning that fires every time is one nobody reads.
    "scripts/*/.*.stamp"
)
# Their Cargo.lock is not carried on purpose: a fresh one on each rebuild picks
# up dependency fixes, and cargo's build cache (rust-helpers.sh) already limits
# the cost to the dependencies that actually changed.
# The C++ helpers are not in this list on purpose: native_helpers_step decides
# each one, carrying the live binary when its stamp matches the sources being
# deployed and downloading or rebuilding it otherwise.

# ── The fork's Hyprland config ───────────────────────────────────────────────
# Everything under dots/.config/hypr is overlaid on ~/.config/hypr except the
# paths below, matched against the path relative to that directory.

# The base installer owns custom/ and it is where your own edits are meant to
# live, so the fork never writes there.
HYPR_EXCLUDE_DIRS=("custom")

# Matugen rewrites hyprlock/colors.conf on every wallpaper change — see the
# [templates.hyprlock] block in matugen's config.toml. The repo's copy is a
# snapshot of whatever wallpaper was set at commit time, so it is seeded when
# missing and never overwritten afterwards. (hyprland/colors.lua is a static
# boot fallback; live Hyprland colors are pushed by Quickshell via hyprctl eval.)
HYPR_SEED_ONLY=("hyprlock/colors.conf")

# ── Options ──────────────────────────────────────────────────────────────────
COMMAND=""
OPT_FORK=""
OPT_BRANCH=""
OPT_LOCAL=""
OPT_VERBOSE=false
OPT_QUIET=false
OPT_ASSUME_YES=false
OPT_BACKUP=true
OPT_KEEP_CONFIG="" # "" = per-command default, true/false = explicit
OPT_REBUILD_QS=false
OPT_LOCAL_QML="" # "" = keep the deployed layout
OPT_II_SUBDIR=""
OPT_RESTART=true
OPT_FORCE=false
OPT_HYPR="" # "" = ask (and -y accepts), true/false = explicit
OPT_NATIVE="" # helpers: "" = keep what each one is, source | prebuilt = explicit
OPT_SKIP_BASE_CHECK=false
OPT_ASCII=false
OPT_NO_COLOR=false
OPT_LOG=true
LOG_FILE="$DEFAULT_LOG_FILE"
LOG_READY=false
PASSTHRU_ARGS=()
DEPS_ACTION=""       # deps: "" (table, then pick) | list | add | remove
DEPS_IDS=""          # deps: comma-separated feature ids
DEPS_PRECONFIRMED=false
QS_ACTION=""         # quickshell: install | rebuild | restore | status
HELPERS_VERB=""      # helpers: install | download | build
HELPERS_NAMES=()     # helpers: the helpers named, none = all

# ── Run state (used by the exit trap) ────────────────────────────────────────
STAGE_DIR=""
CLONE_DIR=""
LOCAL_SRC=""  # resolved --local path; empty means "clone from GitHub"
LOCAL_KIND="" # repo | ii
DISPLACED_DIR=""
SWAP_STATE="none" # none | moved-away | done
TARGET_SHA=""      # the commit a deployment is about to land, once resolved
HYPR_CHANGED=false # the Hyprland overlay wrote something, so reload once
CONFIRMED=false    # the run already asked for and got a yes to redeploy
CACHE_LOCK_FD=""
# Set by an older copy of this script that handed an update over to this one
# (self_update), after it had asked to redeploy. It holds that run's start time,
# its prompts left out, so the final time covers both halves. Taken out of the
# environment so the shell started at the end does not pass it on to the next
# update.
HANDED_OVER="${II_SETUP_HANDOFF:-}"
unset II_SETUP_HANDOFF
[[ -n "$HANDED_OVER" ]] && CONFIRMED=true

#══════════════════════════════════════════════════════════════════════════════
# UI layer
#══════════════════════════════════════════════════════════════════════════════

UI_TTY=false
UI_COLOR=true
UI_TRUECOLOR=false
UI_GLYPHS="unicode" # nerd | unicode | ascii
UI_WIDTH=52
UI_LABELCOL=11 # shared label column, so every row type lines up
UI_SPIN_I=0
UI_LIVE=false # a step line is currently held open on the terminal
UI_STEP_LABEL=""
UI_STEP_US=0       # start of the open step, in microseconds
UI_PIPE_MARK=0     # last milestone emitted by the non-TTY progress backend
UI_PROG_PCT=-1     # last percentage drawn by the TTY progress backend
START_US=0         # run start, in microseconds; set once main starts
PROMPT_US=0        # time spent waiting on the user, kept out of the elapsed
UI_ROW_FD=1        # stream ui_row writes to; ui_fail flips it to stderr
ERR_REPORTED=false # a failure has already been surfaced to the user

# ── Material palette ─────────────────────────────────────────────────────────
# Matugen regenerates this on every wallpaper change; the Settings panel watches
# the same file through MaterialThemeLoader.qml.
M3_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/user/generated/colors.json"
M3_PRIMARY="" M3_SECONDARY="" M3_TERTIARY="" M3_ERROR="" M3_OUTLINE=""

# Pull the handful of roles we colour with straight out of the generated JSON.
# Deliberately sed and not jq: this has to work mid-`install` on a bare machine,
# before either jq or matugen exists.
ui_m3_load() {
    [[ -r "$M3_FILE" ]] || return 1
    local k v
    while IFS=$'\t' read -r k v; do
        case "$k" in
            primary) M3_PRIMARY="$v" ;;
            secondary) M3_SECONDARY="$v" ;;
            tertiary) M3_TERTIARY="$v" ;;
            error) M3_ERROR="$v" ;;
            outline) M3_OUTLINE="$v" ;;
        esac
    done < <(sed -n 's/^[[:space:]]*"\([a-z_]*\)"[[:space:]]*:[[:space:]]*"\(#[0-9a-fA-F]\{6\}\)".*/\1\t\2/p' "$M3_FILE" 2>/dev/null)
    [[ -n "$M3_PRIMARY" && -n "$M3_SECONDARY" && -n "$M3_TERTIARY" &&
        -n "$M3_ERROR" && -n "$M3_OUTLINE" ]]
}

ui_fg() {
    printf '\033[38;2;%d;%d;%dm' "$((16#${1:1:2}))" "$((16#${1:3:2}))" "$((16#${1:5:2}))"
}

# Colours. Kept on even when piped: the Settings panel parses these SGR codes.
ui_palette() {
    if [[ "$UI_COLOR" != true ]]; then
        C_RST="" C_B="" C_DIM="" C_IT="" C_UL=""
        C_ERR="" C_OK="" C_WARN="" C_STEP="" C_ACC="" C_HEAD="" C_SUB=""
        return 0
    fi
    C_RST=$'\033[0m'
    C_B=$'\033[1m'
    C_DIM=$'\033[2m'
    C_IT=$'\033[3m'
    C_UL=$'\033[4m'
    C_ERR=$'\033[0;31m'
    C_OK=$'\033[0;32m'
    C_WARN=$'\033[1;33m'
    C_STEP=$'\033[0;34m'
    C_ACC=$'\033[0;35m'
    C_HEAD=$'\033[1;36m'
    C_SUB=$'\033[0;90m'

    # On a real 24-bit terminal, repaint from the live matugen palette. Piped
    # output keeps the basic codes above on purpose: AboutConfig.qml maps them
    # onto theme roles, so the Settings log box re-themes with the wallpaper
    # instead of freezing to whatever it was when the line was written.
    if [[ "$UI_TTY" == true && "$UI_TRUECOLOR" == true ]] && ui_m3_load; then
        C_ERR="$(ui_fg "$M3_ERROR")"
        C_OK="$(ui_fg "$M3_PRIMARY")"
        C_WARN="$(ui_fg "$M3_TERTIARY")"
        C_STEP="$(ui_fg "$M3_SECONDARY")"
        C_ACC="$(ui_fg "$M3_TERTIARY")"
        C_HEAD="$(ui_fg "$M3_PRIMARY")"
        C_SUB="$(ui_fg "$M3_OUTLINE")"
    fi
}

ui_glyphset() {
    BAR_P=()
    case "$UI_GLYPHS" in
        nerd)
            G_OK=$'' G_ERR=$'' G_WARN=$'' G_STEP=$''
            G_DOT=$'' G_ARROW=$'' G_SEP="·" G_W=1
            G_PART=$'\uf042'
            RULE="─" ELLIPSIS="…"
            BAR_L="▕" BAR_R="▏" BAR_F="█" BAR_E="░"
            BAR_P=(" " "▏" "▎" "▍" "▌" "▋" "▊" "▉")
            SPIN=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
            ;;
        unicode)
            G_OK="✓" G_ERR="✗" G_WARN="⚠" G_STEP="▸"
            G_DOT="●" G_ARROW="→" G_SEP="·" G_W=1
            G_PART="◐"
            RULE="─" ELLIPSIS="…"
            BAR_L="▕" BAR_R="▏" BAR_F="█" BAR_E="░"
            BAR_P=(" " "▏" "▎" "▍" "▌" "▋" "▊" "▉")
            SPIN=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
            ;;
        *)
            G_OK="ok" G_ERR="X" G_WARN="!" G_STEP=">"
            G_DOT="*" G_ARROW="->" G_SEP="-" G_W=2
            G_PART="~"
            RULE="-" ELLIPSIS="..."
            BAR_L="[" BAR_R="]" BAR_F="#" BAR_E="-"
            SPIN=(- \\ \| /)
            ;;
    esac
}

# Operation icons, nerd only. They replace the generic tick on a completed row:
# the row is already green and already in the success position, so the glyph is
# free to say *what* finished rather than *that* it finished.
ui_icon() {
    [[ "$UI_GLYPHS" == "nerd" ]] || {
        printf '%s' "$G_OK"
        return 0
    }
    case "$1" in
        Cloned | Fetched) printf '%s' $'' ;;          # cloud-download
        Copied | Staged | Sourced) printf '%s' $'' ;; # files
        Swapped) printf '%s' $'' ;;                   # exchange
        Mirrored) printf '%s' $'' ;;                  # clone
        Restarted) printf '%s' $'' ;;                 # refresh
        Removed) printf '%s' $'' ;;                   # trash
        Reset) printf '%s' $'' ;;                     # undo
        Queried) printf '%s' $'' ;;                   # git-branch
        Stopped) printf '%s' $'\uf04d' ;;             # stop
        Started) printf '%s' $'\uf04b' ;;             # play
        Hyprland) printf '%s' $'\uf2d2' ;;            # window-restore
        Current) printf '%s' $'\uf058' ;;             # check-circle
        Deps | Configured | Compiled | Installed)
            printf '%s' $'' # package
            ;;
        *) printf '%s' "$G_OK" ;;
    esac
}

ui_has_nerd_font() {
    command -v fc-list >/dev/null 2>&1 || return 1
    # In a subshell with pipefail off: grep -q exits on the first match and
    # SIGPIPEs fc-list, which pipefail reports as 141 — indistinguishable from
    # "no patched font installed", so the upgrade never fired.
    (
        set +o pipefail
        fc-list 2>/dev/null | grep -qiE 'nerd font|nerdfont'
    )
}

# Provisional defaults so anything that fails before ui_init still renders.
ui_palette
ui_glyphset

ui_init() {
    [[ -t 1 ]] && UI_TTY=true

    if [[ "$OPT_NO_COLOR" == true || -n "${NO_COLOR:-}" || "${TERM:-}" == "dumb" ]]; then
        UI_COLOR=false
    fi
    case "${COLORTERM:-}" in
        truecolor | 24bit) UI_TRUECOLOR=true ;;
    esac

    local loc="${LC_ALL:-${LC_CTYPE:-${LANG:-}}}"
    if [[ "$OPT_ASCII" == true ]] || [[ -n "${NO_UNICODE:-}" ]] ||
        [[ "$loc" == "C" || "$loc" == "POSIX" || -z "$loc" ]] ||
        [[ ! "$loc" =~ [Uu][Tt][Ff]-?8 ]]; then
        UI_GLYPHS="ascii"
    elif [[ "$UI_TTY" == true ]] && ui_has_nerd_font; then
        # Only upgrade on a real terminal: the Settings panel renders with the
        # theme's monospace family, which is not necessarily patched.
        UI_GLYPHS="nerd"
    else
        UI_GLYPHS="unicode"
    fi

    if [[ "$UI_TTY" == true ]]; then
        local cols
        cols="$( (tput cols 2>/dev/null || echo 80))"
        [[ "$cols" =~ ^[0-9]+$ ]] || cols=80
        UI_WIDTH=$((cols - 2))
        ((UI_WIDTH > 76)) && UI_WIDTH=76
        ((UI_WIDTH < 44)) && UI_WIDTH=44
    else
        # Fixed width so the layout survives the Settings log box at any panel size.
        UI_WIDTH=52
    fi

    ui_palette
    ui_glyphset
}

ui_repeat() {
    local ch="$1" n="${2:-0}" out=""
    ((n < 0)) && n=0
    while ((n-- > 0)); do out+="$ch"; done
    printf '%s' "$out"
}

ui_pad() { printf '%*s' "$(($1 > 0 ? $1 : 0))" ''; }

ui_trunc() {
    local s="$1" max="$2"
    ((max < 4)) && max=4
    if ((${#s} > max)); then
        printf '%s%s' "${s:0:max-${#ELLIPSIS}}" "$ELLIPSIS"
    else
        printf '%s' "$s"
    fi
}

# ui_wrap <text> <width> — the text as lines of at most <width>, broken at a
# space or after a slash where there is one. Paths, commands and URLs are what
# people copy out of this output, so they wrap instead of losing their end.
ui_wrap() {
    local text="$1" width="$2" i line
    ((width < 8)) && width=8
    while ((${#text} > width)); do
        for ((i = width; i > 0; i--)); do
            [[ "${text:i:1}" == " " || "${text:i-1:1}" == "/" ]] && break
        done
        ((i > 0)) || i=$width
        line="${text:0:i}"
        printf '%s\n' "${line%"${line##*[! ]}"}"
        text="${text:i}"
        text="${text#"${text%%[! ]*}"}"
    done
    printf '%s\n' "$text"
}

# ui_wrapped <indent> <colour> <text> — ui_wrap within the width, every line indented.
ui_wrapped() {
    local line
    while IFS= read -r line; do
        printf '%s%s%s%s\n' "$(ui_pad "$1")" "$2" "$line" "$C_RST"
    done < <(ui_wrap "$3" $((UI_WIDTH - $1)))
}

# Microseconds since the epoch. EPOCHREALTIME is bash 5; the decimal separator
# is locale-dependent, so strip it rather than assuming a dot.
ui_now_us() {
    local t="${EPOCHREALTIME:-}"
    if [[ -n "$t" ]]; then
        printf '%s' "${t/[.,]/}"
    else
        printf '%s000000' "$SECONDS"
    fi
}

ui_fmt_dur() {
    local us="$1" ms s
    ((us < 0)) && us=0
    ms=$((us / 1000))
    if ((ms < 60000)); then
        printf '%d.%ds' $((ms / 1000)) $(((ms % 1000) / 100))
    else
        s=$((ms / 1000))
        printf '%dm%02ds' $((s / 60)) $((s % 60))
    fi
}

# Append a plain, timestamped line to the log file. Never touches stdout, and
# stays silent until open_log has proven the file is actually writable.
ui_logline() {
    [[ "$LOG_READY" == true ]] || return 0
    printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >>"$LOG_FILE" 2>/dev/null || true
}

# Whether the last line printed was blank. Sections and frames open with ui_gap,
# so one blank line separates them from step rows above, never two after a frame.
UI_GAP=true

ui_gap() {
    [[ "$OPT_QUIET" == true ]] && return 0
    [[ "$UI_GAP" == true ]] || printf '\n'
    UI_GAP=true
}

# ui_section <title> — a heading over the step rows that follow it.
ui_section() {
    ui_logline "== $1"
    [[ "$OPT_QUIET" == true ]] && return 0
    ui_gap
    ui_rule "$1"
    UI_GAP=false
}

ui_out() {
    [[ "$OPT_QUIET" == true ]] && return 0
    UI_GAP=false
    printf '%s\n' "$1"
}

# ── Rules and headers ────────────────────────────────────────────────────────

ui_rule() {
    local title="${1:-}" col="${2:-$C_SUB}"
    [[ "$OPT_QUIET" == true ]] && return 0
    if [[ -z "$title" ]]; then
        printf '%s%s%s\n' "$col" "$(ui_repeat "$RULE" "$UI_WIDTH")" "$C_RST"
        return 0
    fi
    title="$(ui_trunc "$title" $((UI_WIDTH - 8)))"
    printf '%s%s%s %s%s%s %s%s%s\n' \
        "$col" "$RULE$RULE" "$C_RST" "$C_B$col" "$title" "$C_RST" \
        "$col" "$(ui_repeat "$RULE" $((UI_WIDTH - 4 - ${#title})))" "$C_RST"
}

ui_banner() {
    local title="$1" sub="${2:-}"
    ui_logline "== $title ${sub:+- $sub}"
    [[ "$OPT_QUIET" == true ]] && return 0
    # The right-hand label names what the run is about to land, when it knows.
    local right="${3:-}" left="$title"
    [[ -n "$sub" ]] && left="$title  $sub"
    left="$(ui_trunc "$left" $((UI_WIDTH - ${#right} - 2)))"
    printf '\n%s%s%s%s%s%s%s%s%s\n' \
        "$C_B$C_HEAD" "$title" "$C_RST" \
        "$C_SUB" "${left#"$title"}" "$C_RST" \
        "$(ui_pad $((UI_WIDTH - ${#left} - ${#right})))" \
        "$C_SUB$right" "$C_RST"
    ui_rule
    printf '\n'
    UI_GAP=true
}

# ── Buffered key/value sections ──────────────────────────────────────────────
# Rows are collected instead of printed so the key column can be sized to the
# widest key actually present, rather than to a hardcoded guess.

UI_SECTION_TITLE=""
UI_SECTION_ROWS=()

ui_frame_open() {
    UI_SECTION_TITLE="${1:-}"
    UI_SECTION_ROWS=()
}

ui_kv() {
    local key="$1" val="$2"
    ui_logline "$key: $val"
    [[ "$OPT_QUIET" == true ]] && return 0
    UI_SECTION_ROWS+=("k"$'\t'"$key"$'\t'"$val")
}

ui_frame_row() {
    [[ "$OPT_QUIET" == true ]] && return 0
    UI_SECTION_ROWS+=("r"$'\t'"$1")
}

ui_frame_close() {
    [[ "$OPT_QUIET" == true ]] && return 0
    ((${#UI_SECTION_ROWS[@]} == 0)) && {
        UI_SECTION_TITLE=""
        return 0
    }
    local keycol=0 entry kind key val
    for entry in "${UI_SECTION_ROWS[@]}"; do
        IFS=$'\t' read -r kind key val <<<"$entry"
        [[ "$kind" == "k" ]] && ((${#key} > keycol)) && keycol=${#key}
    done
    ((keycol > 0)) && keycol=$((keycol + 2))

    # No title: the rows continue a section whose heading is already on screen.
    if [[ -n "$UI_SECTION_TITLE" ]]; then
        ui_gap
        ui_rule "$UI_SECTION_TITLE"
    fi
    for entry in "${UI_SECTION_ROWS[@]}"; do
        IFS=$'\t' read -r kind key val <<<"$entry"
        if [[ "$kind" == "k" ]]; then
            # Continuation lines start under the value, not under the key.
            local line lead
            lead="  $C_SUB$key$(ui_pad $((keycol - ${#key})))$C_RST"
            while IFS= read -r line; do
                printf '%s%s\n' "$lead" "$line"
                lead="  $(ui_pad "$keycol")"
            done < <(ui_wrap "$val" $((UI_WIDTH - 2 - keycol)))
        else
            ui_wrapped 2 "" "$key"
        fi
    done
    printf '\n'
    UI_GAP=true
    UI_SECTION_TITLE=""
    UI_SECTION_ROWS=()
}

# ── Rows ─────────────────────────────────────────────────────────────────────

# One grammar for every message type, so glyph, label, detail and timing all
# land in the same columns no matter which of them printed the line.
# ui_row <colour> <glyph> <label> [detail] [timing]
ui_row() {
    local col="$1" glyph="$2" label="$3" detail="${4:-}" timing="${5:-}"
    local room used pad="" lblpad=""
    room=$((UI_WIDTH - 3 - G_W))
    [[ -n "$timing" ]] && room=$((room - ${#timing} - 2))
    ((room < 8)) && room=8
    if [[ -n "$detail" ]]; then
        ((${#label} < UI_LABELCOL)) && lblpad="$(ui_pad $((UI_LABELCOL - ${#label})))"
        detail="$(ui_trunc "$detail" $((room - ${#label} - ${#lblpad} - 1)))"
        used=$((${#label} + ${#lblpad} + 1 + ${#detail}))
    else
        label="$(ui_trunc "$label" "$room")"
        used=${#label}
    fi
    [[ -n "$timing" ]] && pad="$(ui_pad $((room + 2 - used)))"
    printf '  %s%-*s%s %s%s%s%s%s%s%s\n' \
        "$col" "$G_W" "$glyph" "$C_RST" \
        "$label" "$lblpad" "${detail:+ $C_SUB$detail$C_RST}" \
        "$pad" "$C_SUB" "$timing" "$C_RST" >&"$UI_ROW_FD"
    UI_GAP=false
}

# ── Steps and progress ───────────────────────────────────────────────────────

ui_spin_frame() {
    local f="${SPIN[UI_SPIN_I % ${#SPIN[@]}]}"
    UI_SPIN_I=$((UI_SPIN_I + 1))
    printf '%s' "$f"
}

ui_clear_line() {
    [[ "$UI_TTY" == true && "$UI_LIVE" == true ]] || return 0
    printf '\r\033[K'
    UI_LIVE=false
}

ui_step() {
    UI_STEP_LABEL="$1"
    UI_STEP_US="$(ui_now_us)"
    UI_PIPE_MARK=0
    UI_PROG_PCT=-1
    ui_logline "step: $1"
    [[ "$OPT_QUIET" == true ]] && return 0
    if [[ "$UI_TTY" == true ]]; then
        printf '  %s%-*s%s %s' "$C_STEP" "$G_W" "$(ui_spin_frame)" "$C_RST" "$1"
        UI_LIVE=true
    else
        printf '  %s%-*s%s %s\n' "$C_STEP" "$G_W" "$G_STEP" "$C_RST" "$1"
    fi
}

# ui_bar <pct> — sets UI_BAR to the progress bar for <pct> (a global, not
# printed: callers redraw often and a command substitution is a fork).
UI_BAR=""
ui_bar() {
    local pct="$1" cells=12
    # Eighth-blocks so the bar advances smoothly instead of in 8% jumps.
    local eighths=$((pct * cells * 8 / 100))
    local whole=$((eighths / 8)) rem=$((eighths % 8))
    UI_BAR="$(ui_repeat "$BAR_F" "$whole")"
    if ((rem > 0 && whole < cells && ${#BAR_P[@]} > 0)); then
        UI_BAR+="${BAR_P[rem]}"
        whole=$((whole + 1))
    fi
    UI_BAR="$BAR_L$UI_BAR$(ui_repeat "$BAR_E" $((cells - whole)))$BAR_R"
}

# ui_progress <current> <total> [detail]
ui_progress() {
    local cur="$1" total="$2" detail="${3:-}"
    [[ "$OPT_QUIET" == true ]] && return 0
    ((total <= 0)) && return 0
    local pct=$((cur * 100 / total))
    ((pct > 100)) && pct=100

    if [[ "$UI_TTY" == true ]]; then
        # Producers report far more often than the bar can change: rsync and git
        # emit thousands of lines, and every redraw costs a handful of forks.
        # Only a new percentage is worth drawing.
        ((pct == UI_PROG_PCT)) && return 0
        UI_PROG_PCT=$pct
        ui_bar "$pct"
        local line
        line="$(printf '%-*s %s/%s  %s %3s%%' "$UI_LABELCOL" "$UI_STEP_LABEL" "$cur" "$total" "$UI_BAR" "$pct")"
        printf '\r\033[K  %s%-*s%s %s' "$C_STEP" "$G_W" "$(ui_spin_frame)" "$C_RST" "$(ui_trunc "$line" $((UI_WIDTH - 3 - G_W)))"
        UI_LIVE=true
    else
        # Same milestones, one discrete line each, so a piped consumer sees
        # progress without needing to interpret carriage returns.
        local mark=$((pct / 25 * 25))
        if ((mark > UI_PIPE_MARK && mark > 0 && mark < 100)); then
            UI_PIPE_MARK=$mark
            ui_row "$C_SUB" "$G_DOT" "$UI_STEP_LABEL" "$mark%${detail:+ $G_SEP $detail}"
        fi
    fi
}

# ui_wait <pid> [progress_fn] — keep the current step's line moving until <pid>
# exits, and return its status. A turning spinner and the elapsed time are what
# says it has not hung, even through a long stretch with nothing to count (one
# compiler run, cargo linking). progress_fn, when given, is called every tick and
# prints "<done> <total>"; with a total, the line also carries the bar, and a
# piped run gets ui_progress's milestone lines.
ui_wait() {
    local pid="$1" progress="${2:-}" i=0 cur=0 total=0 pct line took
    while kill -0 "$pid" 2>/dev/null; do
        [[ -n "$progress" ]] && read -r cur total < <("$progress")
        if [[ "$UI_TTY" == true && "$OPT_QUIET" != true ]]; then
            line="$(printf '%-*s' "$UI_LABELCOL" "$UI_STEP_LABEL")"
            if ((total > 0)); then
                pct=$((cur * 100 / total))
                ((pct > 100)) && pct=100
                ui_bar "$pct"
                line+="$(printf ' %s/%s  %s %3s%%' "$cur" "$total" "$UI_BAR" "$pct")"
            fi
            took="$(ui_fmt_dur $(($(ui_now_us) - UI_STEP_US)))"
            printf '\r\033[K  %s%-*s%s %s %s%s%s' \
                "$C_STEP" "$G_W" "${SPIN[i % ${#SPIN[@]}]}" "$C_RST" \
                "$(ui_trunc "$line" $((UI_WIDTH - 4 - G_W - ${#took})))" \
                "$C_SUB" "$took" "$C_RST"
            UI_LIVE=true
        elif ((total > 0)); then
            ui_progress "$cur" "$total"
        fi
        i=$((i + 1))
        sleep 0.1
    done
    wait "$pid"
}

ui_ok() {
    local label="$1" detail="${2:-}" timing=""
    ui_logline "ok: $label${detail:+ — $detail}"
    if ((UI_STEP_US > 0)); then
        # Only steps worth timing: a column of 0.0s says nothing.
        local took=$(($(ui_now_us) - UI_STEP_US))
        ((took >= 500000)) && timing="$(ui_fmt_dur "$took")"
        UI_STEP_US=0
    fi
    [[ "$OPT_QUIET" == true ]] && return 0
    ui_clear_line
    ui_row "$C_OK" "$(ui_icon "$label")" "$label" "$detail" "$timing"
}

ui_fail() {
    local label="$1" detail="${2:-}"
    ERR_REPORTED=true
    UI_STEP_US=0
    ui_logline "fail: $label${detail:+ — $detail}"
    ui_clear_line
    UI_ROW_FD=2
    ui_row "$C_ERR" "$G_ERR" "$label" "$detail"
    UI_ROW_FD=1
}

ui_warn() {
    ui_logline "warn: $1"
    [[ "$OPT_QUIET" == true ]] && return 0
    ui_clear_line
    ui_row "$C_WARN" "$G_WARN" "$1"
}

# ui_info <label> [detail] — a fact, as a row: label column, then the detail.
ui_info() {
    ui_logline "info: $1${2:+ — $2}"
    [[ "$OPT_QUIET" == true ]] && return 0
    ui_clear_line
    ui_row "$C_STEP" "$G_STEP" "$1" "${2:-}"
}

ui_note() {
    ui_logline "note: $1"
    [[ "$OPT_QUIET" == true ]] && return 0
    ui_clear_line
    ui_wrapped 4 "$C_SUB" "$1"
    UI_GAP=false
}

ui_verbose() {
    [[ "$OPT_VERBOSE" == true ]] || {
        ui_logline "debug: $1"
        return 0
    }
    ui_clear_line
    printf '    %s%s%s\n' "$C_DIM" "$1" "$C_RST"
    UI_GAP=false
    ui_logline "debug: $1"
}

# ui_result <ok|fail> <headline> [extra lines...]
ui_result() {
    local kind="$1" headline="$2"
    shift 2
    local col="$C_OK" glyph="$G_OK"
    [[ "$kind" != "ok" ]] && {
        col="$C_ERR"
        glyph="$G_ERR"
    }
    ui_logline "result($kind): $headline"
    [[ "$OPT_QUIET" == true ]] && {
        for l in "$@"; do ui_logline "  $l"; done
        return 0
    }
    ui_clear_line
    ui_gap
    ui_rule "" "$col"
    ui_row "$col$C_B" "$glyph" "$headline"
    local line
    for line in "$@"; do
        ui_logline "  $line"
        ui_wrapped 4 "$C_SUB" "$line"
    done
    printf '\n'
    UI_GAP=true
}

# ui_finish — the closing line of a command that has no result of its own.
ui_finish() {
    ui_result ok "$COMMAND complete $G_SEP $(ui_elapsed)"
}

ui_die() {
    ui_fail "${1:-Failed}" "${2:-}"
    exit "${3:-1}"
}

# ui_confirm <question> [default] — honours --yes, refuses to hang on a
# non-interactive stdin. Pass "yes" as the second argument to make a bare Enter
# accept; anything else keeps the cautious no-by-default behaviour.
ui_confirm() {
    [[ "$OPT_ASSUME_YES" == true ]] && return 0
    if [[ ! -t 0 ]]; then
        ui_die "Confirmation required" "stdin is not a terminal — re-run with --yes"
    fi
    local default_yes=false hint='(y/N)'
    [[ "${2:-}" == "yes" ]] && { default_yes=true; hint='(Y/n)'; }
    ui_clear_line
    printf '  %s%-*s%s %s %s%s%s ' \
        "$C_WARN" "$G_W" "$G_WARN" "$C_RST" "$1" "$C_SUB" "$hint" "$C_RST"
    local reply asked_us
    asked_us="$(ui_now_us)"
    # The cursor is hidden for the spinner; show it while typing.
    [[ "$UI_TTY" == true ]] && printf '\033[?25h'
    read -r reply || reply=""
    [[ "$UI_TTY" == true ]] && printf '\033[?25l'
    PROMPT_US=$((PROMPT_US + $(ui_now_us) - asked_us))
    printf '\n'
    UI_GAP=false
    [[ -z "$reply" && "$default_yes" == true ]] && return 0
    [[ "$reply" =~ ^[Yy]$ ]]
}

# Working time only: seconds spent sitting at a prompt are not the script's.
ui_elapsed() {
    ui_fmt_dur $(($(ui_now_us) - START_US - PROMPT_US))
}

# ── Demo ─────────────────────────────────────────────────────────────────────
ui_demo() {
    ui_banner "ii-p3drovfx" "ui demo"
    ui_frame_open "Resolve"
    ui_kv "fork" "end4"
    ui_kv "remote" "github.com/end-4/dots-hyprland"
    ui_kv "branch" "main"
    ui_kv "target" "${TARGET_DIR/#$HOME/\~}"
    ui_frame_close
    ui_step "Cloning"
    local i
    for i in 3 25 50 75 99; do
        ui_progress "$((i * 1284 / 100))" 1284 "objects"
        [[ "$UI_TTY" == true ]] && sleep 0.12
    done
    ui_ok "Cloned" "1284 files $G_SEP 4.2 MB"
    ui_step "Staging"
    [[ "$UI_TTY" == true ]] && sleep 0.2
    ui_ok "Staged" "3 protected files carried"
    ui_step "Swapping"
    [[ "$UI_TTY" == true ]] && sleep 0.1
    ui_ok "Swapped" "backup $G_ARROW ii_end4_main_20260727-1412"
    printf '\n'
    ui_info "an informational step"
    ui_note "a dimmed aside"
    ui_warn "a warning"
    ui_fail "a failure" "with detail"
    ui_verbose "a verbose line (only with -v)"
    ui_result ok "demo complete $G_SEP $(ui_elapsed)" \
        "glyphs: $UI_GLYPHS $G_SEP width: $UI_WIDTH $G_SEP tty: $UI_TTY" \
        "palette: $([[ -n "$M3_PRIMARY" ]] && printf 'matugen %s' "$M3_PRIMARY" || printf 'ansi 16')"
    printf '%s  text styles:%s %sbold%s %sdim%s %sitalic%s %sunderline%s %saccent%s\n\n' \
        "$C_SUB" "$C_RST" "$C_B" "$C_RST" "$C_DIM" "$C_RST" \
        "$C_IT" "$C_RST" "$C_UL" "$C_RST" "$C_ACC" "$C_RST"
}

#══════════════════════════════════════════════════════════════════════════════
# Traps
#══════════════════════════════════════════════════════════════════════════════

on_err() {
    local rc=$1 line=$2 cmd=$3
    # Whatever went wrong has already been explained in the user's own terms.
    [[ "$ERR_REPORTED" == true ]] && return 0
    ui_clear_line
    ui_fail "Aborted" "line $line exited $rc"
    [[ "$OPT_VERBOSE" == true ]] && printf '%s  %s%s\n' "$C_DIM" "$cmd" "$C_RST" >&2
    ui_logline "error: line $line rc=$rc cmd=$cmd"
}

on_exit() {
    local rc=$?
    # Nothing this trap does is worth an error report, and its own `return $rc`
    # is itself a failing command on any non-zero exit — which is where the
    # spurious second "Aborted, line 1" after a clean ui_fail came from.
    trap - ERR
    [[ "$UI_TTY" == true ]] && {
        printf '\033[?25h'
        ui_clear_line
    }

    # Died between the two renames: put the previous tree back.
    if [[ "$SWAP_STATE" == "moved-away" && -n "$DISPLACED_DIR" && -d "$DISPLACED_DIR" && ! -e "$TARGET_DIR" ]]; then
        if mv "$DISPLACED_DIR" "$TARGET_DIR" 2>/dev/null; then
            ui_warn "Restored the previous config after a failed swap."
        fi
    fi

    [[ -n "$SUDO_KEEPALIVE_PID" ]] && kill "$SUDO_KEEPALIVE_PID" 2>/dev/null
    [[ -n "$STAGE_DIR" && -d "$STAGE_DIR" ]] && rm -rf "$STAGE_DIR"
    [[ -n "$CLONE_DIR" && -d "$CLONE_DIR" ]] && rm -rf "$CLONE_DIR"
    return "$rc"
}

on_signal() {
    ui_clear_line
    ui_fail "Interrupted" "cleaning up"
    exit 130
}

trap 'on_err $? $LINENO "$BASH_COMMAND"' ERR
trap on_exit EXIT
trap on_signal INT TERM

#══════════════════════════════════════════════════════════════════════════════
# Helpers
#══════════════════════════════════════════════════════════════════════════════

have() { command -v "$1" >/dev/null 2>&1; }

tilde() { printf '%s' "${1/#$HOME/\~}"; }

# Make a string safe as a single path component. Branch names legitimately
# contain '/' (refactor/setup-p3drovfx), which would otherwise turn a backup
# name into a nested path whose parent does not exist.
path_slug() {
    local s="${1//[^A-Za-z0-9._-]/-}"
    s="${s##-}"
    printf '%s' "${s:-unknown}"
}

# Run a command, tee its output to the log, echo it only when verbose.
run_logged() {
    local rc=0
    if [[ "$OPT_VERBOSE" == true ]]; then
        "$@" 2>&1 | tee -a "$LOG_FILE" || rc=${PIPESTATUS[0]}
    else
        "$@" >>"$LOG_FILE" 2>&1 || rc=$?
    fi
    return "$rc"
}

# sudo_prime — ask for the sudo password once, then keep it cached for the run.
#
# A full install calls sudo from the base installer, pacman, the AUR helper and
# the dependency step, and a long AUR build outlives sudo's five-minute cache
# between them — so without this the password is asked for again and again.
# The keepalive only refreshes a timestamp that already exists (sudo -n), and
# stops with this script.
SUDO_KEEPALIVE_PID=""
sudo_prime() {
    ((EUID == 0)) && return 0
    [[ -n "$SUDO_KEEPALIVE_PID" ]] && return 0
    have sudo || return 0
    if ! sudo -n true 2>/dev/null; then
        # No terminal, no password prompt: let each command fail on its own terms.
        [[ -t 0 ]] || return 0
        ui_clear_line
        ui_info "sudo is needed; asking once for the whole run."
        local asked_us
        asked_us="$(ui_now_us)"
        [[ "$UI_TTY" == true ]] && printf '\033[?25h'
        local rc=0
        sudo -v || rc=$?
        [[ "$UI_TTY" == true ]] && printf '\033[?25l'
        PROMPT_US=$((PROMPT_US + $(ui_now_us) - asked_us))
        ((rc == 0)) || {
            ui_warn "sudo was not granted."
            return 1
        }
    fi
    (
        while kill -0 "$$" 2>/dev/null && sudo -n -v 2>/dev/null; do
            sleep 45
        done
    ) </dev/null >/dev/null 2>&1 &
    SUDO_KEEPALIVE_PID=$!
    return 0
}

normalize_url() {
    local raw="$1"
    raw="${raw%.git}"
    raw="${raw%/}"
    if [[ "$raw" == git@github.com:* ]]; then
        raw="https://github.com/${raw#git@github.com:}"
    elif [[ "$raw" == ssh://git@github.com/* ]]; then
        raw="https://github.com/${raw#ssh://git@github.com/}"
    elif [[ "$raw" == http://github.com/* ]]; then
        raw="https://${raw#http://}"
    fi
    printf '%s' "$raw"
}

fork_id_from_url() {
    local url
    url="$(normalize_url "$1")"
    if [[ -n "${PRESET_CANONICAL[$url]:-}" ]]; then
        printf '%s' "${PRESET_CANONICAL[$url]}"
        return 0
    fi
    printf 'custom'
}

# resolve_fork <preset|url> -- prints "url|branch"
resolve_fork() {
    local arg="$1" key
    key="$(printf '%s' "$arg" | tr '[:upper:]' '[:lower:]')"
    if [[ -n "${PRESET_URLS[$key]:-}" ]]; then
        printf '%s|%s' "${PRESET_URLS[$key]}" "${PRESET_BRANCHES[$key]}"
        return 0
    fi
    local norm
    norm="$(normalize_url "$arg")"
    if [[ "$norm" == https://github.com/*/* ]]; then
        printf '%s|default' "$norm"
        return 0
    fi
    ui_fail "Unknown fork" "$arg is neither a preset nor a GitHub URL"
    return 1
}

# resolve_local <path> -- prints "abspath|kind", kind being repo or ii.
# A fork checkout and the ii config dir inside one are both valid sources; the
# difference is only whether detect_ii_subdir still has work to do.
resolve_local() {
    local raw="${1/#\~/$HOME}" abs
    abs="$(cd -P -- "$raw" 2>/dev/null && pwd)" || {
        ui_fail "No such directory" "$raw"
        return 1
    }
    if [[ "$abs" == "$TARGET_DIR" ]]; then
        ui_fail "Source is the target" "$(tilde "$abs") is what gets replaced"
        return 1
    fi
    if [[ -d "$abs/dots/.config/quickshell" ]]; then
        printf '%s|repo' "$abs"
        return 0
    fi
    if [[ -f "$abs/shell.qml" ]]; then
        printf '%s|ii' "$abs"
        return 0
    fi
    ui_fail "Not a source tree" "$(tilde "$abs")"
    # 2, not 1: this is the one failure worth explaining, and the explanation
    # has to come from the caller — ui_note writes to stdout, which the command
    # substitution around this function would swallow.
    return 2
}

# Sets LOCAL_SRC and LOCAL_KIND from OPT_LOCAL, or leaves both empty.
load_local_src() {
    [[ -n "$OPT_LOCAL" ]] || return 0
    local pair rc=0
    pair="$(resolve_local "$OPT_LOCAL")" || rc=$?
    if ((rc != 0)); then
        ((rc == 2)) && ui_note "Expected dots/.config/quickshell/ii* or a shell.qml at the top."
        exit 1
    fi
    LOCAL_SRC="${pair%|*}"
    LOCAL_KIND="${pair#*|}"
}

read_state() {
    local remote="" branch="" fork=""
    [[ -f "$TARGET_DIR/.active-remote" ]] && remote="$(<"$TARGET_DIR/.active-remote")"
    [[ -f "$TARGET_DIR/.active-branch" ]] && branch="$(<"$TARGET_DIR/.active-branch")"
    [[ -f "$TARGET_DIR/.active-fork" ]] && fork="$(<"$TARGET_DIR/.active-fork")"
    remote="${remote//[$'\r\n']/}"
    branch="${branch//[$'\r\n']/}"
    fork="${fork//[$'\r\n']/}"
    [[ -z "$fork" && -n "$remote" ]] && fork="$(fork_id_from_url "$remote")"
    [[ -z "$branch" ]] && branch="$FALLBACK_BRANCH"
    printf '%s|%s|%s' "$remote" "$branch" "$fork"
}

# read_state_file <remote|branch|fork|commit|local> — one .active-* file, or empty
read_state_file() {
    local v=""
    [[ -f "$TARGET_DIR/.active-$1" ]] && v="$(<"$TARGET_DIR/.active-$1")"
    printf '%s' "${v//[$'\r\n']/}"
}

# What is deployed right now, as "branch · 21d72917", or empty when unknown.
deployed_label() {
    local branch commit local_src
    local_src="$(read_state_file local)"
    branch="$(read_state_file branch)"
    commit="$(read_state_file commit)"
    if [[ -n "$local_src" ]]; then
        printf 'local %s' "$(tilde "$local_src")"
        return 0
    fi
    [[ -n "$branch$commit" ]] || return 0
    printf '%s%s' "${branch:-?}" "${commit:+ $G_SEP ${commit:0:8}}"
}

# The local path the active config was deployed from, or empty.
read_local_state() {
    local p=""
    [[ -f "$TARGET_DIR/.active-local" ]] && p="$(<"$TARGET_DIR/.active-local")"
    printf '%s' "${p//[$'\r\n']/}"
}

require_base() {
    [[ "$OPT_SKIP_BASE_CHECK" == true ]] && return 0
    [[ -d "$BASE_DIR" ]] && return 0
    ui_fail "Base dotfiles missing" "$(tilde "$BASE_DIR") does not exist"
    ui_note "illogical-impulse is not installed. Install it explicitly:"
    ui_note "    $SCRIPT_SELF install"
    ui_note "Or skip this check with --skip-base-check if you know better."
    exit 1
}

migrate_legacy() {
    local moved=false
    mkdir -p "$SETUP_STATE_DIR"
    if [[ -d "$LEGACY_MIRROR_DIR" && ! -e "$MIRROR_DIR" ]]; then
        mv "$LEGACY_MIRROR_DIR" "$MIRROR_DIR" && moved=true
        ui_verbose "Migrated $(tilde "$LEGACY_MIRROR_DIR") to $(tilde "$MIRROR_DIR")"
    fi
    if [[ -d "$LEGACY_BACKUP_DIR" && ! -e "$BACKUP_BASE_DIR" ]]; then
        mkdir -p "$(dirname "$BACKUP_BASE_DIR")"
        mv "$LEGACY_BACKUP_DIR" "$BACKUP_BASE_DIR" && moved=true
        ui_verbose "Migrated $(tilde "$LEGACY_BACKUP_DIR") to $(tilde "$BACKUP_BASE_DIR")"
    fi
    if [[ -f "$LEGACY_LOG_FILE" && -O "$LEGACY_LOG_FILE" ]]; then
        rm -f "$LEGACY_LOG_FILE"
    fi
    # A stale symlink still pointing into the old mirror.
    if [[ -L "$BIN_DIR/$CLI_NAME" ]]; then
        local dest
        dest="$(readlink "$BIN_DIR/$CLI_NAME")"
        [[ "$dest" == "$LEGACY_MIRROR_DIR"/* ]] && install_cli
    fi
    # The CLI used to be called vynx. Retire that name, but only when it is ours
    # to retire and only once the new name is actually in place — a symlink
    # pointing anywhere else belongs to something the user installed themselves.
    if [[ -L "$BIN_DIR/$LEGACY_CLI_NAME" ]]; then
        local old
        old="$(readlink "$BIN_DIR/$LEGACY_CLI_NAME")"
        if [[ "$old" == "$MIRROR_DIR"/* || "$old" == "$LEGACY_MIRROR_DIR"/* ]]; then
            install_cli
            if [[ -L "$BIN_DIR/$CLI_NAME" ]]; then
                rm -f "$BIN_DIR/$LEGACY_CLI_NAME"
                ui_note "The CLI is now called $CLI_NAME; removed the old $LEGACY_CLI_NAME link."
            fi
        fi
    fi
    [[ "$moved" == true ]] && ui_note "Migrated legacy ii-vynx paths to ii-p3drovfx."
    return 0
}

open_log() {
    [[ "$OPT_LOG" == true ]] || return 0
    mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || return 0
    touch "$LOG_FILE" 2>/dev/null || return 0
    LOG_READY=true
    # Keep the log from growing without bound across many runs.
    if [[ -f "$LOG_FILE" ]]; then
        local lines
        lines="$(wc -l <"$LOG_FILE" 2>/dev/null || echo 0)"
        if ((lines > 5000)); then
            tail -n 2000 "$LOG_FILE" >"$LOG_FILE.trim" 2>/dev/null &&
                mv "$LOG_FILE.trim" "$LOG_FILE"
        fi
    fi
    ui_logline "--- $SCRIPT_SELF | deployed: $(deployed_label) | ${COMMAND:-apply} | args: ${ORIGINAL_ARGS[*]:-} ---"
}

#══════════════════════════════════════════════════════════════════════════════
# Clone / copy with progress
#══════════════════════════════════════════════════════════════════════════════

# tree_stats <dir> — "1284 files ⋅ 4.2M", the tail of a Cloned/Sourced row
tree_stats() {
    local count size
    count="$({ find "$1" -type f -not -path '*/.git/*' 2>/dev/null || true; } | wc -l)"
    size="$(du -sh --exclude=.git "$1" 2>/dev/null | cut -f1)"
    printf '%s files%s' "$count" "${size:+ $G_SEP $size}"
}

# clone_repo <url> <branch> <dest> — <branch> may be "default"
clone_repo() {
    local url="$1" branch="$2" dest="$3"
    local args=(clone --depth=1 --recurse-submodules --progress)
    [[ "$branch" != "default" ]] && args+=(--branch "$branch")
    args+=("$url" "$dest")

    ui_step "Cloning"
    local rc=0
    set +o pipefail
    git "${args[@]}" 2>&1 | tr '\r' '\n' | while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        printf '%s\n' "$line" >>"$LOG_FILE" 2>/dev/null || true
        # "Receiving objects:  63% (812/1284), 4.20 MiB | 2.00 MiB/s"
        case "$line" in
            Receiving* | Resolving* | Updating*)
                local frag="${line#*\(}"
                frag="${frag%%\)*}"
                if [[ "$frag" == */* && "$frag" != *[!0-9/]* ]]; then
                    ui_progress "${frag%%/*}" "${frag##*/}" "${line%%:*}"
                fi
                ;;
        esac
    done
    rc=${PIPESTATUS[0]}
    set -o pipefail

    if ((rc != 0)); then
        ui_fail "Clone failed" "branch '$branch' on $url"
        ui_note "List what exists with: $SCRIPT_SELF list-branches"
        return 1
    fi

    # --depth=1 can silently skip a submodule pinned to an unreachable SHA.
    git -C "$dest" submodule update --init --recursive --depth=1 >>"$LOG_FILE" 2>&1 || true

    ui_ok "Cloned" "$(tree_stats "$dest")"
    return 0
}

# copy_tree <src>/ <dst>/
#
# No progress bar: a local copy of the whole config takes a fraction of a
# second, and parsing rsync's per-file progress used to cost nine of them.
copy_tree() {
    local src="$1" dst="$2" rc=0
    ui_step "Copying"
    mkdir -p "$dst"
    if have rsync; then
        rsync -a --exclude='.git' --exclude='.gitmodules' "$src/" "$dst/" >>"$LOG_FILE" 2>&1 || rc=$?
    else
        cp -a "$src/." "$dst/" >>"$LOG_FILE" 2>&1 || rc=$?
        find "$dst" -maxdepth 3 \( -name '.git' -o -name '.gitmodules' \) -exec rm -rf {} + 2>/dev/null || true
    fi
    if ((rc != 0)); then
        ui_fail "Copy failed" "exited $rc (see $(tilde "$LOG_FILE"))"
        return 1
    fi
    ui_ok "Copied" "$(tree_stats "$dst")"
    return 0
}

#══════════════════════════════════════════════════════════════════════════════
# Source cache
#══════════════════════════════════════════════════════════════════════════════
#
# One shallow bare repo per remote. Only a single ref is kept (refs/ii/target),
# so whatever an older deployment fetched becomes unreachable and gc can drop
# it; the reflog is off for the same reason. There is no working tree: the
# commit is exported with `git archive`, which reads and checks every blob it
# writes, so a damaged cache fails the export instead of deploying garbage.
#
# Everything in here can be rebuilt from the remote, so the answer to any
# inconsistency is to delete the repo and fetch it again, once. A second
# failure is a real problem (network, disk, remote) and is reported as one.

TARGET_BRANCH=""
FETCHED_SHA=""
FETCH_DETAIL=""

# cache_repo_for <url> — the cache path for one remote
cache_repo_for() {
    local url
    url="$(normalize_url "$1")"
    printf '%s/%s.git' "$CACHE_DIR" "$(path_slug "${url#https://}")"
}

# Serialises the cache between concurrent runs (a terminal and the Settings
# button). Released as soon as the export is done: every process started after
# that — the Welcome poll, Quickshell itself — would inherit the descriptor and
# hold the lock for as long as it lives.
cache_lock() {
    [[ -n "$CACHE_LOCK_FD" ]] && return 0
    have flock || return 0
    mkdir -p "$CACHE_DIR"
    exec {CACHE_LOCK_FD}>"$CACHE_DIR/.lock"
    flock -n "$CACHE_LOCK_FD" && return 0
    ui_info "Another run is using the source cache — waiting for it."
    flock -w 300 "$CACHE_LOCK_FD" && return 0
    ui_fail "Cache busy" "another run held it for 5 minutes"
    return 1
}

cache_unlock() {
    [[ -n "$CACHE_LOCK_FD" ]] || return 0
    exec {CACHE_LOCK_FD}>&-
    CACHE_LOCK_FD=""
}

cache_git() {
    # No auto-gc mid-fetch (it is done explicitly), never a credential prompt,
    # and give up on a transfer that stalls instead of hanging the terminal.
    GIT_TERMINAL_PROMPT=0 git -C "$1" -c gc.auto=0 -c core.logAllRefUpdates=false \
        -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=30 "${@:2}"
}

# cache_valid <repo> <url> — a bare repo git can read, belonging to this remote
cache_valid() {
    local repo="$1" url="$2" got
    [[ -d "$repo" && -f "$repo/HEAD" ]] || return 1
    [[ "$(git -C "$repo" rev-parse --is-bare-repository 2>/dev/null)" == true ]] || return 1
    got="$(git -C "$repo" config --get remote.origin.url 2>/dev/null)" || return 1
    [[ "$(normalize_url "$got")" == "$(normalize_url "$url")" ]]
}

cache_init() {
    local repo="$1" url="$2"
    rm -rf "$repo"
    mkdir -p "$(dirname "$repo")"
    git init -q --bare "$repo" >>"$LOG_FILE" 2>&1 &&
        git -C "$repo" config remote.origin.url "$url" &&
        git -C "$repo" config core.logAllRefUpdates false &&
        git -C "$repo" config gc.auto 0
}

# Lock files are only ever left behind by a git that was killed, and the cache
# lock guarantees no other git is inside this repo right now.
cache_clear_locks() {
    find "$1" -name '*.lock' -type f -delete 2>/dev/null || true
}

# remote_head <url> <branch> — prints the commit a branch points at. "default"
# asks for the remote's HEAD and prints "sha branch" instead.
# Returns 1 when the remote is unreachable and 2 when the branch is missing.
remote_head() {
    local url="$1" branch="$2" out rc=0
    if [[ "$branch" == "default" ]]; then
        out="$(GIT_TERMINAL_PROMPT=0 timeout 30 git ls-remote --symref "$url" HEAD 2>>"$LOG_FILE")" || rc=$?
        ((rc == 0)) || return 1
        local sym sha
        sym="$(sed -n 's@^ref: refs/heads/\(.*\)[[:space:]]HEAD$@\1@p' <<<"$out")"
        sha="$(awk '$2 == "HEAD" && $1 !~ /^ref:/ {print $1; exit}' <<<"$out")"
        [[ -n "$sha" ]] || return 2
        printf '%s %s' "$sha" "${sym:-main}"
        return 0
    fi
    out="$(GIT_TERMINAL_PROMPT=0 timeout 30 git ls-remote "$url" "refs/heads/$branch" 2>>"$LOG_FILE")" || rc=$?
    ((rc == 0)) || return 1
    out="${out%%[[:space:]]*}"
    [[ -n "$out" ]] || return 2
    printf '%s' "$out"
}

# resolve_target <url> <branch> — sets TARGET_SHA, and TARGET_BRANCH to the
# real name when <branch> was "default". Failing here is failing early: the
# fetch would fail the same way, only after the banner promised a commit.
resolve_target() {
    local url="$1" branch="$2" out rc=0
    TARGET_SHA="" TARGET_BRANCH="$branch"
    out="$(remote_head "$url" "$branch")" || rc=$?
    case "$rc" in
        0) ;;
        2)
            ui_fail "No such branch" "'$branch' on ${url#https://}"
            ui_note "List what exists with: $SCRIPT_SELF list-branches"
            return 1
            ;;
        *)
            ui_fail "Remote unreachable" "${url#https://}"
            ui_note "Check the URL and the network; git's message is in $(tilde "$LOG_FILE")."
            return 1
            ;;
    esac
    TARGET_SHA="${out%% *}"
    [[ "$branch" == "default" ]] && TARGET_BRANCH="${out#* }"
    return 0
}

# cache_fetch_once <repo> <branch> — fetch the branch into refs/ii/target
cache_fetch_once() {
    local repo="$1" branch="$2" out rc
    # git's own status travels as the last line, since PIPESTATUS does not
    # survive the command substitution. Progress goes to stderr, which is the
    # terminal, because stdout is captured here.
    out="$({
        s=0
        cache_git "$repo" fetch --depth=1 --no-tags --progress origin \
            "+refs/heads/$branch:refs/ii/target" 2>&1 || s=$?
        printf '\nrc=%s\n' "$s"
    } | tr '\r' '\n' | {
        received="" status=1
        while IFS= read -r line; do
            [[ -z "$line" ]] && continue
            case "$line" in
                rc=*)
                    status="${line#rc=}"
                    continue
                    ;;
                Receiving*) received="$line" ;;
            esac
            printf '%s\n' "$line" >>"$LOG_FILE" 2>/dev/null || true
            case "$line" in
                # "Receiving objects:  63% (812/1284), 4.20 MiB | 2.00 MiB/s"
                Receiving* | Resolving*)
                    frag="${line#*\(}"
                    frag="${frag%%\)*}"
                    if [[ "$frag" == */* && "$frag" != *[!0-9/]* ]]; then
                        ui_progress "${frag%%/*}" "${frag##*/}" "${line%%:*}" >&2
                    fi
                    ;;
            esac
        done
        printf '%s\n%s' "$status" "$received"
    })"
    rc="${out%%$'\n'*}"
    [[ "$rc" == 0 ]] || return 1
    out="${out#*$'\n'}"
    # "Receiving objects: 100% (12/12), 3.40 KiB | ..." -> "12 objects, 3.40 KiB"
    if [[ "$out" =~ \(([0-9]+)/[0-9]+\)(,\ ([0-9.]+\ [KMG]i?B))? ]]; then
        FETCH_DETAIL="${BASH_REMATCH[1]} objects${BASH_REMATCH[3]:+, ${BASH_REMATCH[3]}}"
    else
        FETCH_DETAIL="nothing new"
    fi
    return 0
}

# cache_export_once <repo> <sha> <dest> — the commit's tree, submodules included
cache_export_once() {
    local repo="$1" sha="$2" dest="$3" st
    git -C "$repo" cat-file -e "$sha^{commit}" 2>/dev/null || return 1
    mkdir -p "$dest" || return 1
    # Both ends are checked: a corrupt object fails git archive, a full disk tar.
    git -C "$repo" archive --format=tar "$sha" 2>>"$LOG_FILE" | tar -x -C "$dest" 2>>"$LOG_FILE"
    st="${PIPESTATUS[*]}"
    [[ "$st" == "0 0" ]] || return 1
    export_submodules "$repo" "$sha" "$dest"
}

# git archive leaves submodules out. Each one is fetched into a cache repo of
# its own at the commit the superproject pins and exported in place. GitHub
# serves any reachable commit by id, so no branch is involved.
export_submodules() {
    local repo="$1" sha="$2" dest="$3"
    [[ -f "$dest/.gitmodules" ]] || return 0
    local key path url pin sub
    while read -r key path; do
        key="${key%.path}"
        url="$(git config -f "$dest/.gitmodules" --get "$key.url" 2>/dev/null)" || continue
        url="$(normalize_url "$url")"
        pin="$(git -C "$repo" ls-tree "$sha" -- "$path" 2>/dev/null | awk '$2 == "commit" {print $3}')"
        [[ -n "$pin" ]] || continue
        sub="$(cache_repo_for "$url")"
        cache_valid "$sub" "$url" || cache_init "$sub" "$url" || return 1
        if ! git -C "$sub" cat-file -e "$pin^{commit}" 2>/dev/null; then
            cache_clear_locks "$sub"
            cache_git "$sub" fetch -q --depth=1 --no-tags origin "+$pin:refs/ii/target" \
                >>"$LOG_FILE" 2>&1 || return 1
        fi
        cache_git "$sub" update-ref refs/ii/target "$pin" >>"$LOG_FILE" 2>&1 || return 1
        cache_export_once "$sub" "$pin" "$dest/$path" || return 1
    done < <(git config -f "$dest/.gitmodules" --get-regexp '^submodule\..*\.path$' 2>/dev/null)
    return 0
}

# Fetches leave superseded packs behind. Collect them once they add up rather
# than on every run: a gc is seconds, counting packs is milliseconds.
cache_maintain() {
    local repo="$1" packs
    packs="$(find "$repo/objects/pack" -name '*.pack' 2>/dev/null | wc -l)"
    ((packs > 8)) || return 0
    cache_git "$repo" gc --prune=now --quiet >>"$LOG_FILE" 2>&1 ||
        ui_verbose "cache gc failed; a later check rebuilds the cache if it matters"
}

# fetch_source <url> <branch> <sha> <dest> — sets FETCHED_SHA
#
# Brings the branch into the cache and exports it to <dest>. <sha> is what
# resolve_target saw; a branch that moved in between is deployed as it is now.
fetch_source() {
    local url="$1" branch="$2" want="$3" dest="$4" repo
    repo="$(cache_repo_for "$url")"
    cache_lock || return 1

    ui_step "Fetching"
    local rc=0
    fetch_source_locked "$url" "$branch" "$want" "$dest" "$repo" || rc=$?
    cache_unlock
    return "$rc"
}

fetch_source_locked() {
    local url="$1" branch="$2" want="$3" dest="$4" repo="$5" attempt
    for attempt in 1 2; do
        if ((attempt == 2)); then
            ui_warn "Source cache failed a check — rebuilding it."
            rm -rf "$dest"
            cache_init "$repo" "$url" || break
            ui_step "Fetching"
        elif ! cache_valid "$repo" "$url"; then
            cache_init "$repo" "$url" || break
        fi
        cache_clear_locks "$repo"

        FETCHED_SHA=""
        if [[ -n "$want" ]] && git -C "$repo" cat-file -e "$want^{commit}" 2>/dev/null; then
            # Already holds the exact commit: nothing to download.
            FETCH_DETAIL="from cache"
            cache_git "$repo" update-ref refs/ii/target "$want" >>"$LOG_FILE" 2>&1 || continue
        elif ! cache_fetch_once "$repo" "$branch"; then
            # A failed fetch into a sound repo is the network or the remote,
            # not the cache: say so instead of throwing a good cache away.
            if cache_valid "$repo" "$url" &&
                git -C "$repo" fsck --connectivity-only --no-dangling >>"$LOG_FILE" 2>&1; then
                ui_fail "Fetch failed" "branch '$branch' on ${url#https://}"
                ui_note "See $(tilde "$LOG_FILE") for git's own message."
                return 1
            fi
            continue
        fi

        FETCHED_SHA="$(git -C "$repo" rev-parse --verify -q 'refs/ii/target^{commit}' 2>/dev/null)" || continue
        cache_export_once "$repo" "$FETCHED_SHA" "$dest" || continue

        [[ -n "$want" && "$FETCHED_SHA" != "$want" ]] &&
            ui_note "$branch moved while fetching; deploying ${FETCHED_SHA:0:8}."
        cache_maintain "$repo"
        ui_ok "Fetched" "$FETCH_DETAIL $G_SEP $(tree_stats "$dest")"
        return 0
    done

    ui_fail "Fetch failed" "the source cache could not be rebuilt"
    ui_note "Delete $(tilde "$CACHE_DIR") and retry; details in $(tilde "$LOG_FILE")."
    return 1
}

#══════════════════════════════════════════════════════════════════════════════
# Rust helpers
#══════════════════════════════════════════════════════════════════════════════
# Nine of the shell's helpers ship as Rust source. The CI publishes a build of
# every one per source hash, so the updater downloads them; compiling here is the
# fallback, or the user's choice. Their binaries are carried across a replace,
# which is what keeps a working shell working — and is also the one way a helper
# can quietly fall behind: the sources are replaced, the binary is not, and
# nothing on screen says the gesture daemon is running code from three updates ago.
#
# scripts/rust-helpers.sh stamps every binary it installs with a hash of the
# sources it came from, so the staged tree can be asked which ones no longer
# match. Asked before the shell goes down, refreshed after it comes back: nobody
# should be watching a dead panel while cargo runs.

HELPERS_TO_BUILD=()
# Downloaded (rust-helpers.sh fetch): every helper not built here, built only when
# the download fails and cargo is here. One that was built here
# (rust-helpers.sh built-here) is rebuilt here like the rest instead: compiling
# what could be downloaded was a choice, and an update must not undo it.
HELPERS_TO_FETCH=()
# Installed, but their feature is off in config.json (feature_off).
HELPERS_TO_REMOVE=()
# What run_helper_rebuild did, for callers that report it.
HELPERS_BUILT=0
HELPERS_FETCHED=0
HELPERS_FAILED=0

# The exception to the `missing` rule below. The others belong to features to opt
# into, and their own pages download them when the feature is turned on; these two
# are on for everyone. The tray watcher is a fix that does nothing at all until it
# exists, and a shell without it loses its tray icons on every restart. System
# Health is on by default and shows only its setup page until its helper exists.
# So an update downloads them like any helper it refreshes.
HELPERS_OFFERED_WHEN_MISSING=("sni_watcher" "health_watch")

# Installed by a privileged installer (INSTALLERS in rust-helpers.sh), so even its
# download asks for a password, and is asked about first.
HELPERS_NEEDING_ROOT=("app_stats_net")

offered_when_missing() {
    local name
    for name in "${HELPERS_OFFERED_WHEN_MISSING[@]}"; do
        [[ "$name" == "$1" ]] && return 0
    done
    return 1
}

needs_root() {
    local name
    for name in "${HELPERS_NEEDING_ROOT[@]}"; do
        [[ "$name" == "$1" ]] && return 0
    done
    return 1
}

# name|jq filter over config.json, true while the feature that runs the helper is
# on. A key the file lacks reads as the shell's own default (Config.qml). A helper
# whose feature is off is removed by an update rather than refreshed, and never
# fetched back; the feature's page downloads it again when it is turned on.
# Helpers not listed run whatever the config says (keybinds, the tray fix) and
# are always kept.
HELPER_FEATURE_GATES=(
    'osk_autoshow|.osk.autoShow.enable != false or .tablet.pen.enable == true'
    'touch_gestures|.interactions.touchGestures.enable != false'
    'app_stats|.appStats.enable == true'
    'app_stats_net|.appStats.enable == true'
    'health_watch|.health.enable != false'
    'ii_link|.iiTools.enable != false and .policies.phone != 0'
)

# feature_off <name> — config.json turns off what the helper is for. Without jq or
# a readable config nothing is known, so nothing is off.
feature_off() {
    local entry
    for entry in "${HELPER_FEATURE_GATES[@]}"; do
        [[ "${entry%%|*}" == "$1" ]] || continue
        have jq && [[ -r "$BASE_CONFIG_FILE" ]] || return 1
        [[ "$(jq -r "${entry#*|}" "$BASE_CONFIG_FILE" 2>/dev/null)" == false ]]
        return
    done
    return 1
}

# plan_helper_rebuild <stage_dir> — fills HELPERS_TO_FETCH, and HELPERS_TO_BUILD
# after asking.
plan_helper_rebuild() {
    local stage="$1" script="$1/scripts/rust-helpers.sh"
    HELPERS_TO_BUILD=()
    HELPERS_TO_FETCH=()
    HELPERS_TO_REMOVE=()
    # A fork without the script, or an older one. Nothing to say about it.
    [[ -f "$script" ]] || return 0

    local -a names=() reasons=() prebuilt=() built_here=() fetch_reasons=() root_fetch=()
    local name state
    mapfile -t prebuilt < <(bash "$script" prebuilt 2>>"$LOG_FILE")
    # A script from before built-here prints its usage and fails: no names, so
    # everything published is downloaded, as it was then.
    mapfile -t built_here < <(bash "$script" built-here 2>>"$LOG_FILE" || true)
    local reason built present=0 kept=0
    while read -r name state; do
        # Off in config.json: removed if it is there, never fetched if it is not.
        if feature_off "$name"; then
            [[ "$state" == missing ]] || HELPERS_TO_REMOVE+=("$name")
            continue
        fi
        built=false
        printf '%s\n' "${built_here[@]}" | grep -qx "$name" && built=true
        case "$state" in
        ok)
            present=$((present + 1))
            # --build-helpers builds here what was downloaded, --prebuilt-helpers
            # downloads what was built here; otherwise current is current.
            if [[ "$OPT_NATIVE" == source && "$built" == false ]] ||
                [[ "$OPT_NATIVE" == prebuilt && "$built" == true ]]; then
                reason="--$([[ "$OPT_NATIVE" == source ]] && printf 'build' || printf 'prebuilt')-helpers"
            else
                kept=$((kept + 1))
                continue
            fi
            ;;
        stale)
            reason="behind its sources"
            present=$((present + 1))
            ;;
        unknown)
            reason="build not recorded"
            present=$((present + 1))
            ;;
        # `missing` is left alone on purpose: a helper nobody ever installed is
        # one nobody asked for, and installing it here would be a surprise. The
        # list above is what that rule does not apply to.
        missing)
            offered_when_missing "$name" || continue
            reason="not installed yet"
            ;;
        *) continue ;;
        esac
        # Either flag is also the answer to the question below.
        case "$OPT_NATIVE" in
        source) built=true ;;
        prebuilt) built=false ;;
        esac
        # A download, not a compile: nothing to ask, unless it takes a password.
        if [[ "$built" == false ]] && printf '%s\n' "${prebuilt[@]}" | grep -qx "$name"; then
            if needs_root "$name"; then
                root_fetch+=("$name")
                names+=("$name")
                reasons+=("$reason, needs your password")
                continue
            fi
            HELPERS_TO_FETCH+=("$name")
            fetch_reasons+=("$reason")
            continue
        fi
        names+=("$name")
        reasons+=("$reason")
    done < <(bash "$script" status 2>>"$LOG_FILE")
    local pending=$((${#names[@]} + ${#HELPERS_TO_FETCH[@]}))
    # Like the C++ helpers: nobody who never installed one hears a word.
    ((present + pending + ${#HELPERS_TO_REMOVE[@]} > 0)) || return 0

    ui_frame_open "Rust helpers"
    ui_kv "installed" "$present ($kept kept, $pending to update)"
    local i
    for i in "${!HELPERS_TO_REMOVE[@]}"; do
        ui_kv "${HELPERS_TO_REMOVE[$i]}" "off in config.json, removed after the swap"
    done
    for i in "${!names[@]}"; do ui_kv "${names[$i]}" "${reasons[$i]}"; done
    for i in "${!HELPERS_TO_FETCH[@]}"; do
        ui_kv "${HELPERS_TO_FETCH[$i]}" "${fetch_reasons[$i]}, downloaded after the swap"
    done
    ui_frame_close
    ((${#names[@]} > 0)) || return 0
    local count=${#names[@]} builds=$((${#names[@]} - ${#root_fetch[@]}))
    ((builds > 0)) && ui_note "Compiled here: an update replaces their sources, not the binary."

    if ((builds > 0)) && ! have cargo; then
        ui_warn "Rust is not installed, so they cannot be rebuilt here"
        ui_note "Install rust, then run:"
        ui_note "$(tilde "$TARGET_DIR")/scripts/rust-helpers.sh install-outdated"
        # What is left needs no cargo: the password-only downloads.
        names=("${root_fetch[@]}")
        count=${#names[@]}
        ((count > 0)) || return 0
    fi
    # Default yes: the reason they are listed is that they are behind, and the
    # cost of saying yes is a minute of cargo (or a password) against a helper
    # that stays wrong. The flags are an answer already.
    if [[ "$OPT_NATIVE" == source ]] ||
        ui_confirm "Update $count helper$((($count == 1)) || printf 's')?" yes; then
        for name in "${names[@]}"; do
            if printf '%s\n' "${root_fetch[@]}" | grep -qx "$name"; then
                HELPERS_TO_FETCH+=("$name")
            else
                HELPERS_TO_BUILD+=("$name")
            fi
        done
    else
        ui_note "Left as they are. Settings can update them later."
    fi
    return 0
}

# offer_qt_hook <target_dir> — offer the pacman hook that says, during the update
# itself, when a Qt update leaves Quickshell needing a rebuild: the running shell
# keeps working until it restarts, so that is the moment to rebuild (the shell
# offers it). Default yes (it only reads and warns), asked once: a "no" is remembered, and Settings can
# install it later. An installed hook from an older ii is updated after asking.
offer_qt_hook() {
    local script="$1/scripts/quickshell-guard/install-hook.sh" status
    local declined="$SETUP_STATE_DIR/qt-hook-declined"
    [[ -f "$script" ]] || return 0
    status="$(bash "$script" status 2>/dev/null)"
    case "$status" in
    installed | unsupported | "") return 0 ;;
    missing) [[ -f "$declined" ]] && return 0 ;;
    esac
    [[ "$OPT_ASSUME_YES" == true || ! -t 0 ]] && {
        ui_note "Recommended: Settings > System Health can install a pacman hook that warns when Quickshell needs a rebuild for a new Qt."
        return 0
    }
    if [[ "$status" == outdated ]]; then
        ui_confirm "Update the pacman hook that checks Quickshell after Qt updates?" yes || return 0
    else
        ui_note "After a Qt update, Quickshell needs a rebuild or the shell may not start."
        ui_note "A pacman hook can say so during the update, and the running shell then offers the rebuild."
        if ! ui_confirm "Install it? Recommended (Settings can remove it)" yes; then
            mkdir -p "$SETUP_STATE_DIR" && : >"$declined"
            return 0
        fi
    fi
    if sudo_prime && sudo bash "$script" install >>"$LOG_FILE" 2>&1; then
        ui_ok "pacman hook" "checks Quickshell after Qt updates"
    else
        ui_warn "Not installed — see $(tilde "$LOG_FILE")"
    fi
    return 0
}

# offer_crash_access <health_dir> — once System Health's helper is built, offer
# the one privileged extra it has: read access for this account to the crash
# dumps of system programs (root-owned files in /var/lib/systemd/coredump).
# A dump is a copy of a program's memory and can hold passwords or keys, so it is
# asked in words, defaults to no, and is never assumed by --yes. Settings can
# grant or revoke it later; crash-access.sh does the work either way.
offer_crash_access() {
    local dir="$1" script="$1/crash-access.sh" user
    user="$(id -un)"
    [[ -f "$script" ]] || return 0
    have setfacl || return 0
    [[ "$(bash "$script" status "$user" 2>/dev/null)" == "granted" ]] && return 0
    [[ "$OPT_ASSUME_YES" == true || ! -t 0 ]] && {
        ui_note "System Health: crash dumps of system programs stay root-only. Settings can allow them."
        return 0
    }
    ui_note "System Health can let your account read crash dumps of system programs."
    ui_note "A dump is a copy of a program's memory and can contain passwords or keys."
    ui_note "They never leave this computer, and the assistant never sees them."
    if ui_confirm "Allow it? (Settings can revoke it any time)" no; then
        if sudo_prime && sudo bash "$script" grant "$user" >>"$LOG_FILE" 2>&1; then
            ui_ok "crash dumps" "readable by $user"
        else
            ui_warn "Not granted — see $(tilde "$LOG_FILE")"
        fi
    else
        ui_note "Left root-only. The journal's stack traces still show on the Crashes page."
    fi
    return 0
}

# cargo_progress — "<units compiled> <units in the lockfile>" for the build that
# run_helper_rebuild watches. Cargo prints one "Compiling <crate>" per unit and
# writes the lockfile before the first, so the bar has a real denominator. A warm
# cache compiles fewer and finishes short of the end, which is honest: it skipped
# the work.
CARGO_OUT=""
CARGO_LOCK=""
cargo_progress() {
    printf '%s %s\n' "$(grep -c '^[[:space:]]*Compiling ' "$CARGO_OUT" 2>/dev/null || true)" \
        "$(grep -c '^\[\[package\]\]' "$CARGO_LOCK" 2>/dev/null || true)"
}

# run_helper_rebuild <target_dir> — builds what plan_helper_rebuild collected.
run_helper_rebuild() {
    local target="$1" script="$1/scripts/rust-helpers.sh"
    HELPERS_BUILT=0
    HELPERS_FETCHED=0
    HELPERS_FAILED=0
    [[ -f "$script" ]] || return 0
    ((${#HELPERS_TO_FETCH[@]} + ${#HELPERS_TO_BUILD[@]} + ${#HELPERS_TO_REMOVE[@]} > 0)) || return 0
    ui_section "Rebuild"
    local removed
    for removed in "${HELPERS_TO_REMOVE[@]}"; do
        # app_stats_net's root-owned copy goes through its installer, with sudo.
        needs_root "$removed" && sudo_prime
        if bash "$script" remove "$removed" >>"$LOG_FILE" 2>&1; then
            ui_ok "$removed" "removed (off in config.json)"
        else
            ui_warn "$removed not removed — see $(tilde "$LOG_FILE")"
        fi
    done
    # Prebuilt first: a download of the CI's build of these exact sources. One that
    # cannot be had (offline, a fork, no release yet) is built here when cargo can.
    local fetched
    for fetched in "${HELPERS_TO_FETCH[@]}"; do
        # Its installer runs sudo, which cannot ask from behind the spinner.
        needs_root "$fetched" && sudo_prime
        ui_step "Downloading $fetched"
        bash "$script" fetch "$fetched" >>"$LOG_FILE" 2>&1 &
        if ui_wait $!; then
            ui_ok "$fetched" "updated (prebuilt)"
            HELPERS_FETCHED=$((HELPERS_FETCHED + 1))
            [[ "$fetched" == "health_watch" ]] && offer_crash_access "$(bash "$script" dir "$fetched" 2>>"$LOG_FILE")"
        elif have cargo; then
            ui_info "$fetched" "no prebuilt for these sources, building it here"
            HELPERS_TO_BUILD+=("$fetched")
        else
            ui_fail "$fetched" "download failed — $CLI_NAME helpers install $fetched retries"
            HELPERS_FAILED=$((HELPERS_FAILED + 1))
        fi
    done
    ((${#HELPERS_TO_BUILD[@]} > 0)) || return 0

    local name dir rc
    for name in "${HELPERS_TO_BUILD[@]}"; do
        dir="$(bash "$script" dir "$name" 2>>"$LOG_FILE")" || continue
        CARGO_LOCK="$dir/${name}_src/Cargo.lock"
        CARGO_OUT="$(mktemp "${TMPDIR:-/tmp}/ii-cargo-XXXXXX")"
        ui_step "Building $name"
        # In the background, so the step line keeps moving while cargo is quiet.
        # Inside an `if`, because a helper that fails to compile is a line in the
        # log, not a reason to abort an update that has already landed.
        bash "$script" build "$name" >"$CARGO_OUT" 2>&1 &
        rc=0
        ui_wait $! cargo_progress || rc=1
        cat "$CARGO_OUT" >>"$LOG_FILE"
        rm -f "$CARGO_OUT"
        if ((rc == 0)); then
            ui_ok "$name" "rebuilt"
            HELPERS_BUILT=$((HELPERS_BUILT + 1))
            [[ "$name" == "health_watch" ]] && offer_crash_access "$dir"
        else
            ui_fail "$name" "build failed — see $(tilde "$LOG_FILE")"
            HELPERS_FAILED=$((HELPERS_FAILED + 1))
        fi
    done
    ((HELPERS_FAILED > 0)) && ui_note "The old binary is still in place, so nothing stopped working."
    ui_logline "helpers: $HELPERS_BUILT rebuilt, $HELPERS_FAILED failed"
    return 0
}

#══════════════════════════════════════════════════════════════════════════════
# C++ helpers
#══════════════════════════════════════════════════════════════════════════════
# Eleven helpers ship as C++ source. The CI publishes a build of each per source
# hash (x86_64), and scripts/cpp-helpers.sh downloads or builds them, leaving a
# stamp beside the binary that says which. Nine are defaults, installed by every
# deployment; fs_helper and gallery_helper belong to their apps, which download
# them when wanted, so an update only refreshes them once they exist. Decided per
# helper before the swap, so the shell restarts onto binaries that match its QML:
#
#   - a current binary, built here or downloaded, is carried across;
#   - a local build of older sources is rebuilt here, in the staged tree;
#   - everything else is downloaded: a download behind its sources, one that no
#     longer loads (fetched again: the CI's weekly rebuild may have fixed it), a
#     missing default, and the unstamped binary the repository used to ship;
#   - a download that cannot be had (offline, a fork, no release yet, not x86_64,
#     one that does not load here) is built here when it can be, and a local
#     build that fails is downloaded instead;
#   - when neither works the live binary is carried across as it is. Without one
#     native_or_python.sh would quietly run the Python twin from then on.
#   - --build-helpers builds every installed helper here; --prebuilt-helpers
#     downloads every one, dropping the local builds.
#
# Nobody whose helpers are all current hears a word from any of this.

# cpp_carry <live> <stage> <rel> <stamp> — the live binary, and its stamp when it
# has one, copied beside their targets and renamed: a copy that fails partway (a
# full disk) must not leave a truncated binary the shell would then run.
cpp_carry() {
    local live="$1" stage="$2" rel="$3" stamp="$4"
    [[ -x "$live/$rel" ]] || return 1
    cp -a "$live/$rel" "$stage/$rel.carry.$$" || {
        rm -f "$stage/$rel.carry.$$"
        return 1
    }
    if [[ -f "$live/$stamp" ]]; then
        if ! cp -a "$live/$stamp" "$stage/$stamp.carry.$$" ||
            ! mv -f "$stage/$stamp.carry.$$" "$stage/$stamp"; then
            rm -f "$stage/$rel.carry.$$" "$stage/$stamp.carry.$$"
            return 1
        fi
    fi
    mv -f "$stage/$rel.carry.$$" "$stage/$rel" || {
        rm -f "$stage/$rel.carry.$$" "$stage/$stamp"
        return 1
    }
}

# native_helpers_step <live_dir> <stage_dir> — after carry_protected, before the swap.
native_helpers_step() {
    local live="$1" stage="$2" script="$2/scripts/cpp-helpers.sh"
    [[ -f "$script" ]] || return 0
    # Every call names its output root: an exported CPP_HELPERS_OUT_DIR must not
    # send the stage's binaries anywhere else.
    local -a in_stage=(bash "$script" --out-dir "$stage")
    # An unwritable --log-file would turn every redirect below into a failed
    # command, and a build that never ran into "compile failed".
    local log="$LOG_FILE"
    { : >>"$log"; } 2>/dev/null || log=/dev/null

    # Asked of the staged script with the live tree as its output root: live
    # binaries and stamps, measured against the sources about to be deployed.
    # No live tree (a first install): nothing is there yet.
    local -a names=() states=() defaults=() built_here=()
    local name state
    while read -r name state; do
        [[ -n "$name" ]] || continue
        names+=("$name")
        states+=("$state")
    done < <(if [[ -d "$live" ]]; then
        bash "$script" --out-dir "$live" status 2>>"$log" || true
    else
        "${in_stage[@]}" list 2>>"$log" | sed 's/$/ missing/' || true
    fi)
    ((${#names[@]} > 0)) || return 0
    mapfile -t defaults < <("${in_stage[@]}" defaults 2>>"$log" || true)
    [[ -d "$live" ]] && mapfile -t built_here < <(bash "$script" --out-dir "$live" built-here 2>>"$log" || true)

    local i rel stamp here want
    local -a todo=() order=() was_here=() rows=()
    local -A rel_of=() stamp_of=()
    local kept=0 dropped=0
    for i in "${!names[@]}"; do
        name="${names[$i]}"
        state="${states[$i]}"
        rel="$("${in_stage[@]}" path "$name" 2>>"$log")" || continue
        stamp="$(dirname "$rel")/.$name.stamp"
        rel_of[$name]="$rel"
        stamp_of[$name]="$stamp"
        # Whatever carry_protected brought over is decided here instead.
        rm -f "$stage/$stamp"
        # A missing opt-in helper is its app's to install.
        [[ "$state" == missing ]] && ! printf '%s\n' "${defaults[@]}" | grep -qx "$name" && continue
        here=false
        printf '%s\n' "${built_here[@]}" | grep -qx "$name" && here=true
        # The flags pick the kind of binary; without one, the stamp does.
        case "$OPT_NATIVE" in
        source) want=build ;;
        prebuilt) want=fetch ;;
        *) want="$([[ "$here" == true ]] && printf build || printf fetch)" ;;
        esac
        if [[ "$state" == ok && "$here" == "$([[ "$want" == build ]] && printf true || printf false)" ]] &&
            cpp_carry "$live" "$stage" "$rel" "$stamp" 2>>"$log"; then
            ui_verbose "carried $rel"
            kept=$((kept + 1))
            continue
        fi
        todo+=("$name")
        order+=("$want")
        was_here+=("$here")
    done

    local built=0 fetched=0 carried=0 lost=0 line why
    if ((${#todo[@]} > 0)); then
        ui_section "C++ helpers"
        # What stands between this machine and a build, said by name.
        local -A missing_of=()
        while IFS= read -r line; do
            [[ "$line" == *" missing: "* ]] && missing_of[${line%% *}]="${line#* missing: }"
        # `check` exits 1 when anything is missing, which is the point of asking;
        # inside a process substitution that still fires the ERR trap.
        done < <("${in_stage[@]}" check "${todo[@]}" 2>>"$log" || true)
        local how done_how
        for i in "${!todo[@]}"; do
            name="${todo[$i]}"
            done_how="" why=""
            for how in "${order[$i]}" "$([[ "${order[$i]}" == build ]] && printf fetch || printf build)"; do
                if [[ "$how" == build ]]; then
                    if [[ -n "${missing_of[$name]:-}" ]]; then
                        why="${why:+$why; }cannot build: no ${missing_of[$name]}"
                        continue
                    fi
                    ui_step "Building $name"
                    "${in_stage[@]}" build "$name" >>"$log" 2>&1 &
                    if ui_wait $!; then
                        done_how="built here"
                        break
                    fi
                    why="${why:+$why; }compile failed"
                    ui_warn "$name: compile failed, see $(tilde "$LOG_FILE")"
                else
                    ui_step "Downloading $name"
                    "${in_stage[@]}" fetch "$name" >>"$log" 2>&1 &
                    if ui_wait $!; then
                        done_how="downloaded"
                        break
                    fi
                    why="${why:+$why; }no download"
                fi
            done
            if [[ -n "$done_how" ]]; then
                ui_ok "$name" "$done_how"
                if [[ "$done_how" == downloaded ]]; then
                    fetched=$((fetched + 1))
                    [[ "${was_here[$i]}" == true ]] && dropped=$((dropped + 1))
                else
                    built=$((built + 1))
                fi
            elif cpp_carry "$live" "$stage" "${rel_of[$name]}" "${stamp_of[$name]}" 2>>"$log"; then
                rows+=("$name"$'\t'"old binary kept ($why)")
                carried=$((carried + 1))
            else
                if [[ "$name" == sysmon ]]; then
                    rows+=("$name"$'\t'"unavailable, open System Monitor to download or compile ($why)")
                else
                    rows+=("$name"$'\t'"none, its Python twin runs ($why)")
                fi
                lost=$((lost + 1))
            fi
        done
    fi

    ((dropped > 0)) && rows+=("local builds"$'\t'"$dropped replaced by downloads")
    ui_logline "cpp helpers: $kept kept, $built built, $fetched downloaded, $carried old kept, $lost without a binary"
    ((${#rows[@]} > 0)) || return 0
    ui_frame_open "C++ helpers"
    local r
    for r in "${rows[@]}"; do ui_kv "${r%%$'\t'*}" "${r#*$'\t'}"; done
    ui_frame_close
    if ((carried + lost > 0)); then
        ui_note "Retried on every update. Now: $CLI_NAME helpers install"
    fi
    return 0
}

#══════════════════════════════════════════════════════════════════════════════
# Dependencies
#══════════════════════════════════════════════════════════════════════════════
# The base installer brings everything illogical-impulse itself needs. What this
# fork uses on top of that is listed in defaults/dependencies.json, and
# scripts/deps/deps.py is the one place that reads it: the setup script asks it
# what to install, Settings asks it what to show.
#
# Required packages are small, packaged everywhere, and each one silently breaks
# a handful of features when it is missing, so install and update offer them.
# Optional ones belong to a single feature each and are only ever installed on
# request, through `deps` or its button in Settings. Whatever this script
# installs is recorded, so `deps --remove` takes back only what it put there.

# deps_run <root> <args...> — deps.py against the manifest under <root>
deps_run() {
    local root="$1"
    shift
    python3 "$root/scripts/deps/deps.py" --manifest "$root/defaults/dependencies.json" "$@"
}

# deps_available <root> — the tree ships a manifest this script can read
deps_available() {
    [[ -f "$1/scripts/deps/deps.py" && -f "$1/defaults/dependencies.json" ]] && have python3
}

# deps_pm_has <distro> <package>
deps_pm_has() {
    case "$1" in
        arch) pacman -Qq "$2" >/dev/null 2>&1 ;;
        fedora) rpm -q --quiet "$2" >/dev/null 2>&1 ;;
        *) return 1 ;;
    esac
}

# deps_install <root> <title> <plan args...> — install what `deps.py plan` lists.
#
# Stays quiet when nothing is missing. Returns 1 only when the package manager
# ran and failed; a skipped or declined install is not a failure of the run.
deps_install() {
    local root="$1" title="$2"
    shift 2

    local env distro helper
    env="$(deps_run "$root" env 2>>"$LOG_FILE")" || return 0
    distro="${env%%$'\t'*}"
    helper="${env#*$'\t'}"

    local kind feature pkg known
    local -a repo_pkgs=() aur=() unpackaged=() fresh=() order=()
    local -A pkgs_of=() feature_of=()
    while IFS=$'\t' read -r kind feature pkg known; do
        [[ -n "$pkg" ]] || continue
        [[ -n "${pkgs_of[$feature]+x}" ]] || order+=("$feature")
        pkgs_of[$feature]+="${pkgs_of[$feature]:+ }$pkg"
        feature_of[$pkg]="$feature"
        case "$kind" in
            repo) repo_pkgs+=("$pkg") ;;
            aur)
                if [[ -n "$helper" ]]; then
                    aur+=("$pkg")
                else
                    unpackaged+=("$pkg")
                fi
                ;;
            *) unpackaged+=("$pkg") ;;
        esac
        [[ "$known" == "0" ]] && fresh+=("$pkg")
    done < <(deps_run "$root" plan "$@" 2>>"$LOG_FILE" || true)
    ((${#order[@]} > 0)) || return 0

    ui_frame_open "$title"
    for feature in "${order[@]}"; do ui_kv "$feature" "${pkgs_of[$feature]}"; done
    ui_frame_close

    if ((${#unpackaged[@]} > 0)); then
        if [[ "$distro" == "other" ]]; then
            ui_warn "Unknown distro — install these yourself:"
        elif [[ "$distro" == "arch" && -z "$helper" ]]; then
            ui_warn "AUR packages, and no yay or paru found:"
        else
            ui_warn "Not packaged for $distro — install yourself:"
        fi
        ui_note "${unpackaged[*]}"
    fi

    local -a install=("${repo_pkgs[@]}" "${aur[@]}")
    ((${#install[@]} > 0)) || return 0

    local -a elevate=(sudo)
    ((EUID == 0)) && elevate=()
    # sudo needs somewhere to ask for the password. The Settings buttons all run
    # this in a terminal, so the only caller without one is a script.
    if [[ ! -t 0 && ${#elevate[@]} -gt 0 ]]; then
        ui_warn "Installing packages needs a terminal for sudo."
        ui_note "In a terminal: $CLI_NAME deps add ${order[*]}"
        return 0
    fi
    local count=${#install[@]}
    if [[ "$DEPS_PRECONFIRMED" != true ]]; then
        ui_confirm "Install $count package$( ((count == 1)) || printf 's')?" yes || {
            ui_note "Skipped — $CLI_NAME deps installs them later."
            return 0
        }
    fi

    ((${#elevate[@]} == 0)) || sudo_prime || {
        ui_note "Skipped — $CLI_NAME deps installs them later."
        return 0
    }
    ui_info "Installing ${install[*]} — the package manager's own output follows."
    printf '\n'
    local rc=0
    case "$distro" in
        arch)
            # Asked once above; pacman asking again adds nothing. AUR builds keep
            # their own prompts unless -y, since those are where a PKGBUILD is read.
            if ((${#repo_pkgs[@]} > 0)); then
                "${elevate[@]}" pacman -S --needed --noconfirm "${repo_pkgs[@]}" || rc=$?
            fi
            if ((rc == 0 && ${#aur[@]} > 0)); then
                local -a flags=(-S --needed)
                [[ "$OPT_ASSUME_YES" == true ]] && flags+=(--noconfirm)
                "$helper" "${flags[@]}" "${aur[@]}" || rc=$?
            fi
            ;;
        fedora)
            "${elevate[@]}" dnf install -y "${repo_pkgs[@]}" || rc=$?
            ;;
    esac
    printf '\n'

    # Only what was not there before and is there now is ours to take back later.
    local -A record=()
    for pkg in "${fresh[@]}"; do
        deps_pm_has "$distro" "$pkg" || continue
        record[${feature_of[$pkg]}]+="${record[${feature_of[$pkg]}]:+ }$pkg"
    done
    for feature in "${!record[@]}"; do
        # shellcheck disable=SC2086 # a space-separated package list, split on purpose
        deps_run "$root" record "$feature" ${record[$feature]} 2>>"$LOG_FILE" ||
            ui_verbose "could not record $feature"
    done

    if ((rc != 0)); then
        ui_warn "Package install failed (exit $rc) — see the output above."
        return 1
    fi
    ui_ok "Installed" "$count package$( ((count == 1)) || printf 's')"
    return 0
}

# deps_hint <root> — one line pointing at optional features, never a question
deps_hint() {
    local root="$1" summary optional
    summary="$(deps_run "$root" summary 2>>"$LOG_FILE")" || return 0
    optional="${summary#*$'\t'}"
    [[ "$optional" =~ ^[0-9]+$ ]] && ((optional > 0)) || return 0
    ui_info "Deps" "$optional optional feature$( ((optional == 1)) || printf 's') available $G_SEP $CLI_NAME deps"
}

# deps_required_step <root> — what install and update run before the shell restarts
deps_required_step() {
    local root="$1"
    deps_available "$root" || return 0
    deps_install "$root" "Core dependencies" --tier required || true
    deps_hint "$root"
}

#══════════════════════════════════════════════════════════════════════════════
# Protected files, backups, atomic swap
#══════════════════════════════════════════════════════════════════════════════

# carry_protected <live_dir> <stage_dir> — prints the number of files carried
carry_protected() {
    local live="$1" stage="$2" n=0
    local -a roots=()
    if [[ -f "$live/.ii-local-qml" ]]; then
        [[ -d "$live/.ii-source" ]] && roots+=("$live/.ii-source")
        roots+=("$live")
    elif [[ -d "$live" ]]; then
        roots+=("$live")
    fi
    ((${#roots[@]} > 0)) || {
        printf '0'
        return 0
    }
    # One walk per root for every pattern, not one per pattern.
    # For local-qml deploys, also check the runtime root so regular files added
    # directly under ~/.config/quickshell/ii (such as a new .env) are carried.
    local root pattern f rel
    local -A seen=()
    for root in "${roots[@]}"; do
        local -a expr=()
        for pattern in "${PROTECTED_PATTERNS[@]}"; do
            ((${#expr[@]} > 0)) && expr+=(-o)
            expr+=(-path "$root/$pattern")
        done
        while IFS= read -r -d '' f; do
            rel="${f#"$root"/}"
            mkdir -p "$stage/$(dirname "$rel")"
            cp -a "$f" "$stage/$rel"
            ui_verbose "carried $rel"
            if [[ -z "${seen[$rel]+x}" ]]; then
                seen[$rel]=1
                n=$((n + 1))
            fi
        done < <(find "$root" \( -path "$root/.ii-source" -o -path "$root/.ii-qml" \) -prune -o -type f \( "${expr[@]}" \) -print0 2>/dev/null)
    done
    printf '%s' "$n"
}

local_qml_enabled() {
    [[ "$OPT_LOCAL_QML" == true || ( -z "$OPT_LOCAL_QML" && -f "$TARGET_DIR/.ii-local-qml" ) ]]
}

stage_local_qml() {
    local builder="$STAGE_DIR/scripts/startup/build-local-qml.py"
    if [[ ! -f "$builder" ]]; then
        if [[ "$OPT_LOCAL_QML" == true ]]; then
            ui_fail "Local QML unavailable" "the staged config does not ship a module profile builder"
            return 1
        fi
        ui_warn "The staged config does not support local QML. Using its classic layout."
        return 0
    fi
    local packed="$STAGE_DIR-local-qml"
    if ! run_logged python3 "$builder" --source "$STAGE_DIR" --output "$packed" --install-root "$TARGET_DIR"; then
        ui_fail "Local QML staging failed" "see the setup log for module generation errors"
        return 1
    fi
    rm -rf "$STAGE_DIR"
    STAGE_DIR="$packed"
    ui_ok "Local QML" "module profile generated"
}

# prune_backups [prefix] — keeps the newest BACKUPS_TO_KEEP of one family.
# The families are pruned independently: a run of config replaces must not age
# out the hypr backup that the same run just took.
prune_backups() {
    [[ -d "$BACKUP_BASE_DIR" ]] || return 0
    local prefix="${1:-ii_}" old
    while IFS= read -r old; do
        [[ -n "$old" ]] || continue
        rm -rf "$old"
        ui_verbose "pruned backup $(basename "$old")"
    done < <(find "$BACKUP_BASE_DIR" -maxdepth 1 -type d -name "$prefix*" -printf '%T@ %p\n' 2>/dev/null |
        sort -rn | tail -n "+$((BACKUPS_TO_KEEP + 1))" | cut -d' ' -f2-)
}

# next_backup_dir <prefix> — a free, timestamped path under BACKUP_BASE_DIR.
# Second resolution is not enough for two runs in the same second.
next_backup_dir() {
    local base dir n=2
    base="$BACKUP_BASE_DIR/$1$(date +%Y%m%d-%H%M%S)"
    dir="$base"
    while [[ -e "$dir" ]]; do
        dir="$base-$n"
        n=$((n + 1))
    done
    printf '%s' "$dir"
}

# swap_in <stage> <fork_id> <branch> — atomically replaces TARGET_DIR
swap_in() {
    local stage="$1" fork="$2" branch="$3"
    ui_step "Swapping"

    local label=""
    if [[ -d "$TARGET_DIR" ]]; then
        if [[ "$OPT_BACKUP" == true ]]; then
            mkdir -p "$BACKUP_BASE_DIR"
            # A unique name matters more here than elsewhere: mv onto an
            # existing directory nests the config inside it rather than
            # replacing it, and the run after that fails outright.
            DISPLACED_DIR="$(next_backup_dir "ii_$(path_slug "$fork")_$(path_slug "$branch")_")"
            label="backup $G_ARROW $(basename "$DISPLACED_DIR")"
        else
            DISPLACED_DIR="$QS_DIR/.ii-discard-$$"
            label="previous config discarded"
        fi
        if ! mv "$TARGET_DIR" "$DISPLACED_DIR"; then
            DISPLACED_DIR=""
            ui_fail "Swap failed" "could not move the current config aside"
            return 1
        fi
        SWAP_STATE="moved-away"
    fi

    if ! mv "$stage" "$TARGET_DIR"; then
        ui_fail "Swap failed" "could not move the staged config into place"
        return 1
    fi
    STAGE_DIR=""
    SWAP_STATE="done"

    if [[ "$OPT_BACKUP" == false && -n "$DISPLACED_DIR" ]]; then
        rm -rf "$DISPLACED_DIR"
        DISPLACED_DIR=""
    else
        prune_backups
    fi

    ui_ok "Swapped" "${label:-fresh install}"
    return 0
}

#══════════════════════════════════════════════════════════════════════════════
# Repo introspection
#══════════════════════════════════════════════════════════════════════════════

detect_ii_subdir() {
    local repo="$1"
    local base="$repo/dots/.config/quickshell"
    if [[ -n "$OPT_II_SUBDIR" ]]; then
        if [[ -d "$base/$OPT_II_SUBDIR" ]]; then
            printf '%s' "$base/$OPT_II_SUBDIR"
            return 0
        fi
        ui_fail "Missing subdir" "--ii-subdir '$OPT_II_SUBDIR' not found under dots/.config/quickshell"
        return 1
    fi
    [[ -d "$base" ]] || {
        ui_fail "Not a Quickshell rice" "no dots/.config/quickshell in the repository"
        return 1
    }
    local -a found=()
    while IFS= read -r d; do found+=("$d"); done < <(
        find "$base" -mindepth 1 -maxdepth 1 -type d -name 'ii*' ! -name '*.bak*' ! -name '*.tmp*' ! -name '*backup*' 2>/dev/null | sort
    )
    if ((${#found[@]} == 0)); then
        ui_fail "Not a Quickshell rice" "no ii* directory under dots/.config/quickshell"
        return 1
    fi
    if ((${#found[@]} > 1)); then
        ui_warn "${#found[@]} ii* dirs found; using $(basename "${found[0]}")"
    fi
    printf '%s' "${found[0]}"
}

# Where a bare run should pull from: this checkout's origin and current branch.
local_origin() {
    local remote="" branch=""
    if git -C "$SCRIPT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        remote="$(git -C "$SCRIPT_DIR" remote get-url origin 2>/dev/null || true)"
        [[ -n "$remote" ]] && remote="$(normalize_url "$remote")"
        branch="$(git -C "$SCRIPT_DIR" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
        [[ "$branch" == "HEAD" ]] && branch=""
    fi
    [[ -z "$remote" ]] && {
        remote="$FALLBACK_URL"
        branch="$FALLBACK_BRANCH"
    }
    [[ -z "$branch" ]] && branch="$FALLBACK_BRANCH"
    printf '%s|%s|%s' "$remote" "$branch" "$(fork_id_from_url "$remote")"
}

#══════════════════════════════════════════════════════════════════════════════
# Quickshell
#══════════════════════════════════════════════════════════════════════════════

# ensure_quickshell_git — put the AUR quickshell-git back after a base install.
#
# The base installer builds its own illogical-impulse-quickshell-git from a
# commit pinned months ago and drops quickshell-git on the way. This fork is
# written against Quickshell master, so the pinned build is normally older
# than the QML expects and the shell fails to start. Undo that before any
# config lands, which is why install is the only command that calls this.
#
# Arch only: every other distro packages Quickshell its own way, and the
# pinned PKGBUILD is an Arch-specific problem.
ensure_quickshell_git() {
    have pacman || return 0
    if pacman -Qq quickshell-git >/dev/null 2>&1; then
        ui_verbose "quickshell-git already installed"
        return 0
    fi

    local current
    current="$(pacman -Qqo /usr/bin/quickshell 2>/dev/null || true)"

    ui_frame_open "Quickshell package"
    ui_kv "installed" "${current:-none}"
    ui_kv "wanted" "quickshell-git"
    ui_frame_close
    ui_note "This fork follows Quickshell master. The pinned build the base"
    ui_note "installer ships is older, and the shell will not start on it."

    # yay first because that is what the base installer bootstraps, but paru
    # takes the same flags and plenty of people have only that one.
    local helper="" h
    for h in yay paru; do
        have "$h" && {
            helper="$h"
            break
        }
    done
    [[ -n "$helper" ]] || {
        ui_warn "No AUR helper found — install quickshell-git with yay or paru yourself."
        return 0
    }

    if [[ "$OPT_ASSUME_YES" != true ]]; then
        local q="Install quickshell-git?"
        [[ -n "$current" ]] && q="Replace $current with quickshell-git?"
        ui_confirm "$q" || {
            ui_note "Left as is. The shell may not start."
            return 0
        }
    fi

    # Swapping the packages orphans every Qt module the meta-package pulled in
    # as a dependency, and a later `yay -Yc` would then sweep away half of what
    # the shell needs at runtime. Diff the orphan list around the swap so the
    # ones it strands can be marked wanted, without having to guess the list.
    local before after
    before="$(pacman -Qdtq 2>/dev/null | sort || true)"

    sudo_prime || true
    ui_info "Running $helper -S aur/quickshell-git — its own output follows."
    printf '\n'
    local -a flags=(-S --needed)
    [[ "$OPT_ASSUME_YES" == true ]] && flags+=(--noconfirm)
    local rc=0
    # aur/: a repository package may provide quickshell-git (CachyOS's
    # noctalia-qs), and --noconfirm would take it over the AUR's.
    "$helper" "${flags[@]}" aur/quickshell-git || rc=$?
    printf '\n'
    if ((rc != 0)); then
        ui_warn "quickshell-git install failed (exit $rc) — fix it before starting the shell."
        return 0
    fi

    after="$(pacman -Qdtq 2>/dev/null | sort || true)"
    local -a stranded=()
    mapfile -t stranded < <(comm -13 <(printf '%s\n' "$before") <(printf '%s\n' "$after") | grep -v '^$' || true)
    if ((${#stranded[@]} > 0)); then
        run_logged sudo pacman -D -q --asexplicit "${stranded[@]}" ||
            ui_warn "Could not mark ${#stranded[@]} stranded deps explicit."
        ui_verbose "kept: ${stranded[*]}"
        ui_ok "Kept" "${#stranded[@]} Qt deps marked explicit"
    fi

    ui_ok "Quickshell" "$(pacman -Qq quickshell-git 2>/dev/null || printf 'quickshell-git')"
}

# ── Patched Quickshell (quickshell-ii-git) ───────────────────────────────────
#
# The stock Quickshell spends ~5-7 s scanning this config before any QML runs
# and recompiles every QML file on every start. The config ships patches
# and a builder (scripts/quickshell-build/qs-build.sh) that turn upstream
# Quickshell at a pinned commit into a native package, quickshell-ii-git, which
# replaces quickshell / quickshell-git on Arch (and derivatives) and Fedora.

# The builder from the checkout this script runs from, else from the deployed
# config (the CLI link runs the mirrored copy of this script, without dots/).
qs_builder() {
    local c
    for c in "$SCRIPT_DIR"/dots/.config/quickshell/ii*/scripts/quickshell-build/qs-build.sh \
        "${LOCAL_SRC:-/nonexistent}"/scripts/quickshell-build/qs-build.sh \
        "${LOCAL_SRC:-/nonexistent}"/dots/.config/quickshell/ii*/scripts/quickshell-build/qs-build.sh \
        "$TARGET_DIR/scripts/quickshell-build/qs-build.sh"; do
        [[ -f "$c" ]] && {
            printf '%s' "$c"
            return 0
        }
    done
    return 1
}

# run_qs_builder <install|rebuild|restore|status> [builder] — 0 done, 1 failed or
# declined, 3 distribution not supported (or no builder in this version). The
# builder defaults to the deployed config's; the update passes the staged one's.
run_qs_builder() {
    local builder="${2:-}" action="$1"
    [[ -n "$builder" ]] || builder="$(qs_builder)" || {
        ui_warn "This version of the config ships no Quickshell builder."
        return 3
    }
    local -a args=("$action")
    [[ "$OPT_ASSUME_YES" == true ]] && args+=(--yes)
    [[ "$OPT_FORCE" == true && "$action" == install ]] && args+=(--force)
    # -v: the builder's own terminal output, as it prints it.
    if [[ "$OPT_VERBOSE" == true ]]; then
        ui_info "Running $(tilde "$builder") ${args[*]} — its own output follows."
        local rc=0
        bash "$builder" "${args[@]}" || rc=$?
        printf '\n'
        return "$rc"
    fi
    qs_builder_records "$builder" "${args[@]}"
}

# qs_builder_records <builder> <args...> — runs the builder with
# QS_BUILD_RECORDS=1: its steps, boxes and warnings drawn here, everything its
# tools print sent to the log, and the compile's own [n/total] as the bar.
qs_builder_records() {
    local line kind rest open="" title="" rc=1 asked_us=0 warned=""
    local -a tail=()
    while IFS= read -r line; do
        # The first line after a question means it was answered.
        if ((asked_us > 0)); then
            [[ "$UI_TTY" == true ]] && printf '\033[?25l'
            PROMPT_US=$((PROMPT_US + $(ui_now_us) - asked_us))
            asked_us=0
        fi
        kind=""
        [[ "$line" == *$'\t'* ]] && kind="${line%%$'\t'*}"
        rest="${line#*$'\t'}"
        case "$kind" in
        step)
            qs_records_close
            open="$rest"
            ui_step "$open"
            ;;
        title)
            qs_records_close
            title="$rest"
            ui_frame_open "$title"
            ;;
        kv) ui_kv "${rest%%$'\t'*}" "${rest#*$'\t'}" ;;
        note) if [[ -n "$title" ]]; then ui_frame_row "$rest"; else ui_note "$rest"; fi ;;
        warn)
            ui_warn "$rest"
            warned=1
            ;;
        ask)
            # Drawn here, answered to the builder: it reads the terminal itself.
            ui_clear_line
            printf '  %s%-*s%s %s %s(Y/n)%s ' "$C_WARN" "$G_W" "$G_WARN" "$C_RST" "$rest" "$C_SUB" "$C_RST"
            [[ "$UI_TTY" == true ]] && printf '\033[?25h'
            asked_us="$(ui_now_us)"
            UI_GAP=false
            ;;
        exit) rc="$rest" ;;
        *)
            ui_logline "qs-build: $line"
            tail+=("$line")
            ((${#tail[@]} > 8)) && tail=("${tail[@]:1}")
            if [[ -n "$open" && "$line" =~ ^\[([0-9]+)/([0-9]+)\] ]]; then
                ui_progress "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "compiled"
            fi
            ;;
        esac
    done < <(QS_BUILD_RECORDS=1 bash "$@" 2>&1 </dev/null; printf 'exit\t%s\n' "$?")

    if ((rc == 0)); then
        qs_records_close
        return 0
    fi
    [[ -n "$title" ]] && ui_frame_close
    ui_clear_line
    # 3 is an unsupported distribution, which the callers word themselves; a
    # decline exits 1 too, but only a failure says why first (its die is a warn).
    ((rc == 3)) && return 3
    [[ -n "$warned" ]] || return "$rc"
    ui_fail "${open:-Quickshell builder}" "failed — see $(tilde "$LOG_FILE")"
    local l
    for l in "${tail[@]}"; do
        printf '    %s%s%s\n' "$C_DIM" "$(ui_trunc "$l" $((UI_WIDTH - 4)))" "$C_RST"
    done
    UI_GAP=false
    return "$rc"
}

# qs_records_close — ends what qs_builder_records has open, the box it is
# filling or the step it is on. Uses that function's locals (bash scoping).
qs_records_close() {
    if [[ -n "$title" ]]; then
        ui_frame_close
        title=""
    fi
    if [[ -n "$open" ]]; then
        ui_ok "$open"
        open=""
    fi
}

# ensure_quickshell — after a base install, put the patched Quickshell in place
# of whatever the base installer left. Where it cannot be built (an unsupported
# distribution, a failed build, or declined), Arch falls back to the AUR's
# quickshell-git as before; other distributions keep what the base installed.
ensure_quickshell() {
    local rc=0
    run_qs_builder install || rc=$?
    case "$rc" in
        0)
            ui_ok "Quickshell" "quickshell-ii-git (patched for a fast start)"
            return 0
            ;;
        3) ui_note "No patched Quickshell for this distribution; using the packaged one." ;;
        *) ui_warn "The patched Quickshell was not installed; falling back to the packaged one." ;;
    esac
    ensure_quickshell_git
}

# patched_quickshell_step <config_dir> — during a deployment, on the staged
# tree: rebuild quickshell-ii-git when that config builds it differently (other
# patches, CMake options or packaging) from the installed package. The builder
# compares a build stamp the package records, so no version bump is needed for
# this to happen. Only where the patched package is installed: someone who
# declined it or put the distribution's back is never asked here. Never with
# --yes: agreeing to an update or a branch switch is not agreeing to replace a
# system package, so the builder always asks (and declines without a terminal).
# A "no" is written where the start guard looks, so the restart that follows
# does not ask again; the guard offers it again after a week.
patched_quickshell_step() {
    local builder="$1/scripts/quickshell-build/qs-build.sh" state
    [[ -f "$builder" ]] || return 0
    state="$(bash "$builder" check 2>>"$LOG_FILE")" || return 0
    [[ "$state" == outdated ]] || return 0
    ui_note "This version builds Quickshell from other patches or build options than"
    ui_note "the installed quickshell-ii-git, which is rebuilt to match (a few minutes)."
    local rc=0
    run_qs_builder install "$builder" || rc=$?
    if ((rc == 0)); then
        ui_ok "Quickshell" "quickshell-ii-git rebuilt; it runs from the restart below"
        return 0
    fi
    ui_warn "quickshell-ii-git was not rebuilt; the shell keeps the installed build."
    ui_note "Later: $CLI_NAME quickshell install"
    local key offer="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/qs-build-offered"
    key="$(bash "$builder" stamp 2>>"$LOG_FILE")" || key=""
    if [[ -n "$key" ]]; then
        mkdir -p "$(dirname "$offer")" && printf '%s %s\n' "$key" "$(date +%s)" >"$offer"
    fi
    return 0
}

# The `quickshell` command: install only the patched Quickshell (or put the
# distribution's back), without touching the config.
cmd_quickshell() {
    local action="${QS_ACTION:-install}"
    ui_banner "ii-p3drovfx" "quickshell" "$action"
    case "$action" in
        install | rebuild)
            ui_note "Builds Quickshell with this fork's startup patches as the native"
            ui_note "package quickshell-ii-git, replacing quickshell / quickshell-git."
            ui_note "Takes a few minutes. '$CLI_NAME quickshell restore' undoes it."
            printf '\n'
            ;;
    esac
    local rc=0
    run_qs_builder "$action" || rc=$?
    if ((rc == 3)); then
        ui_fail "Unsupported" "patched Quickshell packages are built for Arch and Fedora"
        exit 1
    fi
    ((rc == 0)) || exit 1
    case "$action" in
        install | rebuild | restore)
            if [[ -n "$(quickshell_pids)" ]]; then
                if ui_confirm "Restart Quickshell now so it runs the new build?" yes; then
                    restart_quickshell
                else
                    ui_note "It runs on the next restart or login."
                fi
            fi
            ;;
    esac
}

# cmd_helpers — `helpers <install|download|build> [name...]`, Rust and C++ alike,
# in the deployed config, every helper when none is named. install is what the
# updater does: the CI's download, a build here when there is none for these
# sources (or it fails, or does not load), and a rebuild for a helper built here.
# download never builds; build never downloads. Built here, a helper stays built
# here across updates (see the two helper sections above).
cmd_helpers() {
    ui_banner "ii-p3drovfx" "helpers" "$HELPERS_VERB"
    local rust="$TARGET_DIR/scripts/rust-helpers.sh" cpp="$TARGET_DIR/scripts/cpp-helpers.sh"
    [[ -f "$rust" && -f "$cpp" ]] ||
        ui_die "No helpers" "$(tilde "$TARGET_DIR") has no rust-helpers.sh and cpp-helpers.sh — deploy first"

    local -a rust_all=() cpp_all=() rust_names=() cpp_names=()
    mapfile -t rust_all < <(bash "$rust" list)
    mapfile -t cpp_all < <(bash "$cpp" list)
    local name
    if ((${#HELPERS_NAMES[@]} == 0)); then
        rust_names=("${rust_all[@]}")
        cpp_names=("${cpp_all[@]}")
    fi
    for name in "${HELPERS_NAMES[@]}"; do
        if printf '%s\n' "${rust_all[@]}" | grep -qx "$name"; then
            rust_names+=("$name")
        elif printf '%s\n' "${cpp_all[@]}" | grep -qx "$name"; then
            cpp_names+=("$name")
        else
            arg_error "Unknown helper \"$name\". Rust: ${rust_all[*]}. C++: ${cpp_all[*]}"
        fi
    done

    local done_count=0 failed=0
    HELPERS_TO_BUILD=()
    HELPERS_TO_FETCH=()
    if [[ "$HELPERS_VERB" == download ]]; then
        # Not through run_helper_rebuild, which builds a download that fails.
        ((${#rust_names[@]} > 0)) && ui_section "Rust helpers"
        for name in "${rust_names[@]}"; do
            needs_root "$name" && sudo_prime
            ui_step "Downloading $name"
            bash "$rust" fetch "$name" >>"$LOG_FILE" 2>&1 &
            if ui_wait $!; then
                ui_ok "$name" "downloaded"
                done_count=$((done_count + 1))
            else
                ui_fail "$name" "download failed — see $(tilde "$LOG_FILE")"
                failed=$((failed + 1))
            fi
        done
    elif ((${#rust_names[@]} > 0)); then
        if [[ "$HELPERS_VERB" == build ]]; then
            HELPERS_TO_BUILD=("${rust_names[@]}")
        else
            local -a here=()
            mapfile -t here < <(bash "$rust" built-here "${rust_names[@]}" 2>>"$LOG_FILE" || true)
            for name in "${rust_names[@]}"; do
                if printf '%s\n' "${here[@]}" | grep -qx "$name"; then
                    HELPERS_TO_BUILD+=("$name")
                else
                    HELPERS_TO_FETCH+=("$name")
                fi
            done
        fi
        if ((${#HELPERS_TO_BUILD[@]} > 0)) && ! have cargo; then
            ui_fail "Rust helpers" "cargo not found — install rust to build ${HELPERS_TO_BUILD[*]}"
            failed=${#HELPERS_TO_BUILD[@]}
            HELPERS_TO_BUILD=()
        fi
        run_helper_rebuild "$TARGET_DIR"
        done_count=$((HELPERS_BUILT + HELPERS_FETCHED))
        failed=$((failed + HELPERS_FAILED))
    fi

    if ((${#cpp_names[@]} > 0)); then
        ui_section "C++ helpers"
        # What a machine lacks for a build (a compiler, a library) is said by name
        # rather than left for the log.
        local line why verb step result failure
        local -A missing_of=()
        if [[ "$HELPERS_VERB" == build ]]; then
            while IFS= read -r line; do
                [[ "$line" == *" missing: "* ]] && missing_of[${line%% *}]="${line#* missing: }"
            done < <(bash "$cpp" check "${cpp_names[@]}" 2>>"$LOG_FILE" || true)
        fi
        case "$HELPERS_VERB" in
        build) verb=build step="Building" result="built here" failure="build failed" ;;
        download) verb=fetch step="Downloading" result="downloaded" failure="download failed" ;;
        *) verb=install step="Installing" result="installed" failure="no download, and no build" ;;
        esac
        for name in "${cpp_names[@]}"; do
            why="${missing_of[$name]:-}"
            if [[ -n "$why" ]]; then
                ui_fail "$name" "cannot build here: no $why"
                failed=$((failed + 1))
                continue
            fi
            ui_step "$step $name"
            bash "$cpp" "$verb" "$name" >>"$LOG_FILE" 2>&1 &
            if ui_wait $!; then
                ui_ok "$name" "$result"
                done_count=$((done_count + 1))
            else
                ui_fail "$name" "$failure — see $(tilde "$LOG_FILE")"
                failed=$((failed + 1))
            fi
        done
    fi
    ui_logline "helpers $HELPERS_VERB: $done_count done, $failed failed"

    # Running helpers keep the binary they started from until the shell restarts them.
    if ((done_count > 0)) && [[ "$OPT_RESTART" == true && -n "$(quickshell_pids)" ]]; then
        if ui_confirm "Restart Quickshell now so the helpers run the new binaries?" yes; then
            restart_quickshell
        else
            ui_note "They run on the next restart or login."
        fi
    fi
    ((failed == 0)) || exit 1
}

qt_mismatch() {
    have quickshell || return 1
    local msg
    msg="$(quickshell --version 2>&1 | grep -iE 'warning|mismatch|abi|symbol' || true)"
    [[ -n "$msg" ]] || return 1
    ui_warn "Quickshell reports a Qt ABI/symbol mismatch:"
    ui_note "$msg"
    return 0
}

# rebuild_quickshell — the patched package where it can be built, else the
# generic cmake build into ~/.local below.
rebuild_quickshell() {
    local rc=0
    run_qs_builder rebuild || rc=$?
    ((rc == 3)) || return "$rc"
    build_quickshell
}

build_quickshell() {
    sudo_prime || true
    ui_step "Deps"
    if [[ -f /etc/arch-release ]]; then
        run_logged sudo pacman -Sy --needed --noconfirm cmake extra-cmake-modules \
            qt6-base qt6-declarative qt6-wayland wayland libxkbcommon gcc git ||
            ui_warn "Dependency install reported errors; continuing."
        ui_ok "Deps" "arch"
    elif [[ -f /etc/fedora-release ]]; then
        run_logged sudo dnf install -y cmake extra-cmake-modules qt6-qtbase-devel \
            qt6-qtdeclarative-devel qt6-qtwayland-devel wayland-devel \
            libxkbcommon-devel gcc-c++ git ||
            ui_warn "Dependency install reported errors; continuing."
        ui_ok "Deps" "fedora"
    elif [[ -f /etc/debian_version ]]; then
        run_logged sudo apt-get update || true
        run_logged sudo apt-get install -y cmake extra-cmake-modules qt6-base-dev \
            qt6-declarative-dev qt6-wayland-dev libwayland-dev libxkbcommon-dev g++ git ||
            ui_warn "Dependency install reported errors; continuing."
        ui_ok "Deps" "debian"
    else
        ui_warn "Unknown distribution — install cmake, Qt6 dev packages and a C++ compiler yourself."
    fi

    local build_dir
    build_dir="$(mktemp -d "${TMPDIR:-/tmp}/quickshell-build-XXXXXX")"

    ui_step "Fetching"
    if ! run_logged git clone --depth=1 --recursive \
        https://github.com/outfoxxed/quickshell.git "$build_dir"; then
        rm -rf "$build_dir"
        ui_fail "Quickshell source" "clone failed"
        return 1
    fi
    ui_ok "Fetched" "outfoxxed/quickshell"

    ui_step "Configuring"
    if ! run_logged cmake -B "$build_dir/build" -S "$build_dir" \
        -DCMAKE_INSTALL_PREFIX="$HOME/.local" -DCRASH_HANDLER=OFF; then
        rm -rf "$build_dir"
        ui_fail "Quickshell build" "cmake configure failed"
        return 1
    fi
    ui_ok "Configured" "prefix ~/.local"

    ui_step "Compiling"
    run_logged cmake --build "$build_dir/build" -t quickshell-dbus -j"$(nproc)" || true
    local rc=0
    set +o pipefail
    cmake --build "$build_dir/build" -j"$(nproc)" 2>&1 | while IFS= read -r line; do
        printf '%s\n' "$line" >>"$LOG_FILE" 2>/dev/null || true
        [[ "$line" =~ ^\[[[:space:]]*([0-9]+)%\] ]] && ui_progress "${BASH_REMATCH[1]}" 100 ""
    done
    rc=${PIPESTATUS[0]}
    set -o pipefail
    if ((rc != 0)); then
        rm -rf "$build_dir"
        ui_fail "Quickshell build" "compilation failed (see $(tilde "$LOG_FILE"))"
        return 1
    fi
    ui_ok "Compiled" "quickshell"

    ui_step "Installing"
    if ! run_logged cmake --install "$build_dir/build"; then
        rm -rf "$build_dir"
        ui_fail "Quickshell install" "cmake --install failed"
        return 1
    fi
    rm -rf "$build_dir"
    ui_ok "Installed" "$(tilde "$HOME/.local/bin/quickshell")"
    return 0
}

# Quickshell watches its config tree and hot-reloads the moment anything in it
# changes. Swapping the tree out from under a live instance therefore makes it
# reload onto half the new config with the old process' state still loaded —
# which is how config.json ends up rewritten with defaults. Every path that
# touches the tree stops the shell first and starts it again afterwards.
# Only this config's instances are touched. Other shells run under the same
# qs/quickshell process name (an OSD, a second rice), so matching on the name
# alone takes them down too. `qs list` knows which config each instance runs;
# a build too old for it falls back to reading the launch command lines.
quickshell_pids() {
    local bin="" out
    have qs && bin="qs"
    [[ -n "$bin" ]] || { have quickshell && bin="quickshell"; }

    if [[ -n "$bin" ]] &&
        out="$("$bin" list --path "$TARGET_DIR" --any-display -j 2>/dev/null)"; then
        grep -oE '"pid": *[0-9]+' <<<"$out" | grep -oE '[0-9]+$' || true
        return 0
    fi

    local name=""
    [[ "$TARGET_DIR" == "$QS_DIR/ii" ]] && name="ii"
    ps -eo pid=,comm=,args= 2>/dev/null | awk -v dir="${TARGET_DIR%/}" -v name="$name" '
        $2 != "qs" && $2 != "quickshell" { next }
        {
            hit = 0
            for (i = 4; i <= NF; i++) {
                if ($i == "ipc" || $i == "kill" || $i == "list" || $i == "log") { hit = 0; break }
                if (($i == "-c" || $i == "--config") && name != "" && $(i + 1) == name) hit = 1
                if (($i == "-p" || $i == "--path") && ($(i + 1) == dir || $(i + 1) == dir "/" ||
                    $(i + 1) == dir "/shell.qml")) hit = 1
            }
            if (hit) print $1
        }'
    return 0
}

pids_alive() {
    local pid
    for pid in "$@"; do
        kill -0 "$pid" 2>/dev/null && return 0
    done
    return 1
}

stop_quickshell() {
    [[ "$OPT_RESTART" == true ]] || return 0
    local -a pids
    mapfile -t pids < <(quickshell_pids)
    ((${#pids[@]})) || return 0

    # A signalled Quickshell exits without reaping the processes it spawned, so
    # each restart leaves its long-lived children — the nmcli monitor above all —
    # running and reparented to init, one more every time. Asking it to quit over
    # its own IPC socket is the only shutdown that cleans up after itself, and it
    # gives Component.onDestruction, which blocks the final config.json write,
    # a proper chance to run.
    local bin=""
    have qs && bin="qs"
    [[ -n "$bin" ]] || { have quickshell && bin="quickshell"; }

    local stopped=false
    if [[ -n "$bin" ]]; then
        if [[ "$TARGET_DIR" == "$QS_DIR/ii" ]]; then
            "$bin" kill -c ii >>"$LOG_FILE" 2>&1 && stopped=true
        else
            "$bin" kill --path "$TARGET_DIR" >>"$LOG_FILE" 2>&1 && stopped=true
        fi
    fi

    # `kill` returns once the request is sent, not once the shell is gone.
    local waited=0
    while [[ "$stopped" == true ]] && (( waited < 30 )) && pids_alive "${pids[@]}"; do
        sleep 0.1
        waited=$((waited + 1))
    done

    # Wedged, or too old to answer over IPC: the blunt path, which is the one
    # that strands children, so it is only taken when it has to be. It signals
    # the PIDs found above, never every process called qs.
    local killed=false
    if pids_alive "${pids[@]}"; then
        kill "${pids[@]}" 2>/dev/null && killed=true
        [[ "$killed" == true ]] && sleep 0.5
    fi

    local what="Quickshell instance"
    ((${#pids[@]} > 1)) && what="${#pids[@]} Quickshell instances"
    [[ "$stopped" == true || "$killed" == true ]] && ui_ok "Stopped" "$what ($(tilde "$TARGET_DIR"))"
    return 0
}

start_quickshell() {
    [[ "$OPT_RESTART" == true ]] || {
        ui_info "Restart" "skipped (--no-restart)"
        return 0
    }
    # Run from another desktop (Plasma, GNOME, a TTY), the shell would draw its
    # bar and panels over that session. Hyprland's exec-once starts it at the
    # next Hyprland login instead.
    if [[ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
        ui_info "Start" "skipped (not a Hyprland session) — starts at your next Hyprland login"
        return 0
    fi
    local bin=""
    if have qs; then
        bin="qs"
    elif have quickshell; then
        bin="quickshell"
    else
        ui_warn "Neither qs nor quickshell on PATH — start Quickshell yourself."
        return 0
    fi

    ui_step "Starting"
    # One reload, and only when something needs it: the overlay changed files
    # Hyprland does not watch, or `restart` asked for a clean slate. Each reload
    # fans out into several configreloaded events the new shell reacts to.
    if [[ "$HYPR_CHANGED" == true || "$COMMAND" == restart || "$COMMAND" == run ]] &&
        [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && have hyprctl; then
        if ! hyprctl reload >>"$LOG_FILE" 2>&1; then
            ui_warn "hyprctl reload failed — relog to apply the Hyprland files."
        fi
        sleep 0.5
    fi
    # Something that does not restart has to hold the tray's bus name, or every
    # app with a tray icon loses it here: the protocol cannot tell a client that
    # its watcher changed, so some apps never come back and some tear their icon
    # down for good. Started before the shell, which then hosts against it
    # instead of registering a watcher of its own. See scripts/tray/README.md.
    local watcher="$TARGET_DIR/scripts/tray/sni_watcher"
    if [[ -x "$watcher" ]] && ! { have pgrep && pgrep -x sni_watcher >/dev/null 2>&1; }; then
        nohup "$watcher" >/dev/null 2>&1 &
        disown 2>/dev/null || true
        ui_ok "Started" "tray watcher"
    fi

    # A Quickshell built for another Qt may not start at all; said here, where the
    # user is reading, as well as by the guard below once it fails.
    local guard="$TARGET_DIR/scripts/quickshell-guard/qs-guard.sh"
    if ! "$bin" --private-check-compat >/dev/null 2>&1; then
        ui_warn "Quickshell was built for another Qt and may not start. Rebuild it: $(tilde "$TARGET_DIR")/scripts/quickshell-guard/qs-rebuild.sh"
    fi

    # MALLOC_CONF: the allocator setting the session start uses (hyprland/execs.lua);
    # without it a shell restarted from here runs ~100 MB heavier until the next login.
    # Through the guard when there is one, as at login: it says so when the shell
    # cannot start, since the shell is the notification daemon.
    local args=(-c ii)
    [[ "$TARGET_DIR" == "$QS_DIR/ii" ]] || args=(--path "$TARGET_DIR")
    if [[ -x "$guard" ]]; then
        MALLOC_CONF=narenas:1 nohup setsid -f "$guard" "${args[@]}" >/dev/null 2>&1
    else
        MALLOC_CONF=narenas:1 nohup "$bin" "${args[@]}" >/dev/null 2>&1 &
    fi
    if [[ "${args[0]}" == -c ]]; then
        ui_ok "Started" "$bin -c ii"
    else
        ui_ok "Started" "$bin --path $(tilde "$TARGET_DIR")"
    fi
    return 0
}

open_welcome_after_start() {
    local attempt
    local ipc_bin=""

    # Outside Hyprland no shell is started, so nothing would answer IPC. The
    # shell opens a request left on disk at its next start (shell.qml).
    if [[ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
        local flag="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/user/welcome_pending"
        mkdir -p "${flag%/*}" && touch "$flag"
        ui_info "Welcome" "opens at your next Hyprland login"
        return 0
    fi

    if have qs; then
        ipc_bin="qs"
    elif have quickshell; then
        ipc_bin="quickshell"
    else
        ui_warn "Welcome couldn't be opened because neither qs nor quickshell is on PATH."
        return 0
    fi

    # A cold shell takes seconds to answer IPC, and nothing after this needs
    # it, so poll in the background instead of holding the summary back.
    (
        for attempt in {1..75}; do
            "$ipc_bin" -c ii ipc call welcome open >/dev/null 2>&1 && exit 0
            sleep 0.2
        done
        ui_logline "warn: Welcome did not answer over IPC within 15 s"
    ) </dev/null >/dev/null 2>&1 &
    disown 2>/dev/null || true
    ui_info "Welcome" "opens once the shell is up"
    return 0
}

restart_quickshell() {
    [[ "$OPT_RESTART" == true ]] || {
        ui_info "Restart" "skipped (--no-restart)"
        return 0
    }
    if ! have qs && ! have quickshell; then
        ui_warn "Neither qs nor quickshell on PATH — start Quickshell yourself."
        return 0
    fi

    stop_quickshell
    start_quickshell
    return 0
}

#══════════════════════════════════════════════════════════════════════════════
# CLI install / removal
#══════════════════════════════════════════════════════════════════════════════

install_cli() {
    mkdir -p "$BIN_DIR"
    local script="$MIRROR_DIR/$SCRIPT_SELF"
    [[ -f "$script" ]] || script="$SCRIPT_DIR/$SCRIPT_SELF"
    [[ -f "$script" ]] || return 0
    chmod +x "$script" 2>/dev/null || true
    ln -sfn "$script" "$BIN_DIR/$CLI_NAME"
    ln -sfn "$script" "$BIN_DIR/$CLI_ALIAS"
    if [[ ":$PATH:" != *":$BIN_DIR:"* ]]; then
        ui_warn "$(tilde "$BIN_DIR") is not on PATH."
        ui_note "Add to your shell rc:  set -gx PATH \$HOME/.local/bin \$PATH"
    fi
    return 0
}

mirror_scripts() {
    local from="$1"
    ui_step "Mirroring"
    mkdir -p "$MIRROR_DIR"
    local copied=0 f
    for f in "$SCRIPT_SELF" setup update-fork.sh; do
        if [[ -e "$from/$f" ]]; then
            cp -a "$from/$f" "$MIRROR_DIR/$f"
            chmod +x "$MIRROR_DIR/$f" 2>/dev/null || true
            copied=$((copied + 1))
        fi
    done
    # A fork whose remote has not picked up the rename yet still gets a working
    # mirror: fall back to the copy that is running right now.
    if [[ ! -f "$MIRROR_DIR/$SCRIPT_SELF" && -f "$SCRIPT_DIR/$SCRIPT_SELF" ]]; then
        cp -a "$SCRIPT_DIR/$SCRIPT_SELF" "$MIRROR_DIR/$SCRIPT_SELF"
        chmod +x "$MIRROR_DIR/$SCRIPT_SELF"
        copied=$((copied + 1))
    fi
    if [[ -d "$from/sdata" ]]; then
        rm -rf "$MIRROR_DIR/sdata"
        cp -a "$from/sdata" "$MIRROR_DIR/sdata"
        find "$MIRROR_DIR/sdata" -name '*.sh' -exec chmod +x {} + 2>/dev/null || true
        copied=$((copied + 1))
    fi
    # Scripts that used to live here and no longer ship.
    local obsolete
    for obsolete in setup-ii-vynx.sh update-with-customs.sh; do
        rm -f "${MIRROR_DIR:?}/$obsolete"
    done
    install_cli
    ui_ok "Mirrored" "$copied items $G_ARROW $(tilde "$MIRROR_DIR")"
}

# self_update <repo_root> — finish an update on the updater it just fetched
#
# An update runs the installed copy of this script, which replaces itself only
# at the end, so a fix to the updater used to land one update late. Nothing has
# been changed yet when this runs, so the fetched copy is installed and the run
# starts over on it with the same arguments. Once only: the new copy never hands
# over again, even if the branch moved while it fetched.
self_update() {
    local fresh="$1/$SCRIPT_SELF"
    [[ -z "$HANDED_OVER" && -f "$fresh" ]] || return 0
    cmp -s "$fresh" "$SCRIPT_DIR/$SCRIPT_SELF" && return 0
    mirror_scripts "$1"
    # exec skips the EXIT trap, which would have removed it.
    rm -rf "$CLONE_DIR"
    ui_info "Updater" "changed upstream — continuing on the new one"
    II_SETUP_HANDOFF="$((START_US + PROMPT_US))" exec bash "$MIRROR_DIR/$SCRIPT_SELF" "${ORIGINAL_ARGS[@]}"
}

remove_cli() {
    local target="$BIN_DIR/$CLI_NAME"
    if [[ -L "$target" ]]; then
        ui_confirm "Remove the $CLI_NAME CLI from $(tilde "$target")?" || {
            ui_info "Cancelled"
            return 0
        }
        rm -f "$target"
        [[ -L "$BIN_DIR/$CLI_ALIAS" ]] && rm -f "$BIN_DIR/$CLI_ALIAS"
        ui_ok "Removed" "$(tilde "$target")"
        ui_note "$(tilde "$MIRROR_DIR") is left intact."
    else
        ui_warn "No $CLI_NAME symlink at $(tilde "$target")."
        local alt
        alt="$(command -v "$CLI_NAME" 2>/dev/null || true)"
        [[ -n "$alt" ]] && ui_note "Found $CLI_NAME at $alt — remove that one by hand."
    fi
    return 0
}

#══════════════════════════════════════════════════════════════════════════════
# The pipeline
#══════════════════════════════════════════════════════════════════════════════

# backup_hyprland_config — snapshots ~/.config/hypr and prints the snapshot's
# name, or nothing when backups are off. Messages go to stderr: stdout is the
# caller's return value.
backup_hyprland_config() {
    local dest="$XDG_CONFIG_HOME/hypr"
    [[ -d "$dest" ]] || return 0
    [[ "$OPT_BACKUP" == true ]] || return 0

    local backup_dir entry
    # Its own family under the shared backup dir, next to the ii ones, so the
    # snapshots are pruned like every other family instead of piling up inside
    # ~/.config/hypr forever. The prefix must not be matched by the "hypr_"
    # glob, or pruning replaced files would age these out too.
    backup_dir="$(next_backup_dir "hyprland_")"
    mkdir -p "$backup_dir" || {
        ui_warn "Could not create Hyprland backup directory: $(tilde "$backup_dir")" >&2
        return 1
    }

    # Snapshots older versions of this script left in place are skipped: they
    # are backups themselves, and copying them would nest one inside the next.
    while IFS= read -r -d '' entry; do
        cp -a "$entry" "$backup_dir/" || {
            ui_warn "Could not back up Hyprland config entry: $(basename "$entry")" >&2
            return 1
        }
    done < <(find "$dest" -mindepth 1 -maxdepth 1 -print0 2>/dev/null | while IFS= read -r -d '' entry; do
        [[ "$(basename "$entry")" == hyprland_backup_* ]] || printf '%s\0' "$entry"
    done)

    prune_backups "hyprland_" >&2
    basename "$backup_dir"
}

# install_hypr_config <repo_root>
#
# Overlays the fork's dots/.config/hypr onto ~/.config/hypr. An overlay and not
# a replace: files the repo does not ship — monitors.conf, your own scripts —
# stay exactly where they are. Anything overwritten is copied to the backup dir
# first unless --no-backup, and identical files are left alone so a re-run
# neither writes nor backs anything up.
install_hypr_config() {
    local repo_root="${1:-}"
    local dest="$XDG_CONFIG_HOME/hypr"

    [[ "$OPT_HYPR" == false ]] && return 0

    local src="$repo_root/dots/.config/hypr"
    if [[ -z "$repo_root" || ! -d "$src" ]]; then
        # Worth a word only when it was actually asked for. Otherwise the
        # source simply has no hypr dots to offer — an ii config dir passed to
        # --local never does — and silence is the right answer.
        [[ "$OPT_HYPR" == true ]] &&
            ui_warn "No dots/.config/hypr in the source — nothing to install."
        return 0
    fi

    if [[ -z "$OPT_HYPR" ]]; then
        # -y accepts this like every other question. The Settings update button
        # always passes --hypr or --no-hypr from its toggle, so it never lands here.
        ui_confirm "Also install this fork's Hyprland config into $(tilde "$dest")? (recommended)" yes || {
            ui_note "Left $(tilde "$dest") alone. Features that rely on its binds and rules will not work until it is installed (--hypr)."
            return 0
        }
    fi
    ui_step "Hyprland"
    # Plan first, write second: the snapshot is only worth taking, and the
    # compositor only worth reloading, when at least one file differs.
    local added=0 replaced=0 seeded=0 kept=0 same=0
    local f rel excluded seed d
    local -a writes=()

    while IFS= read -r -d '' f; do
        rel="${f#"$src"/}"

        excluded=false
        for d in "${HYPR_EXCLUDE_DIRS[@]}"; do
            [[ "$rel" == "$d/"* ]] && {
                excluded=true
                break
            }
        done
        [[ "$excluded" == true ]] && continue

        seed=false
        for d in "${HYPR_SEED_ONLY[@]}"; do
            [[ "$rel" == "$d" ]] && {
                seed=true
                break
            }
        done

        if [[ -e "$dest/$rel" ]]; then
            if [[ "$seed" == true ]]; then
                kept=$((kept + 1))
                ui_verbose "kept generated $rel"
                continue
            fi
            if cmp -s "$f" "$dest/$rel"; then
                same=$((same + 1))
                continue
            fi
            replaced=$((replaced + 1))
        elif [[ "$seed" == true ]]; then
            seeded=$((seeded + 1))
        else
            added=$((added + 1))
        fi
        writes+=("$rel")
    done < <(find "$src" -mindepth 1 -type f -print0 2>/dev/null | sort -z)

    if ((${#writes[@]} == 0)); then
        ui_ok "Hyprland" "already current $G_SEP $((same + kept)) files unchanged"
        return 0
    fi

    # The snapshot holds every file about to be replaced, so it is the only
    # backup taken. A failed snapshot stops here, before anything is written.
    local snapshot=""
    if ((replaced > 0)); then
        snapshot="$(backup_hyprland_config)" || return 1
    fi

    for rel in "${writes[@]}"; do
        mkdir -p "$dest/$(dirname "$rel")"
        cp -a "$src/$rel" "$dest/$rel"
        [[ "$rel" == *.sh ]] && chmod +x "$dest/$rel" 2>/dev/null
        ui_verbose "wrote $rel"
    done
    HYPR_CHANGED=true

    local detail="$replaced replaced, $added new"
    ((seeded > 0)) && detail="$detail, $seeded seeded"
    ((kept > 0)) && detail="$detail, $kept generated kept"
    ui_ok "Hyprland" "$detail"
    [[ -n "$snapshot" ]] && ui_note "backup $G_ARROW $snapshot"

    # Sub-files of the config are not watched, so nothing would pick these up
    # until the next relog. start_quickshell reloads once when it runs; without
    # a restart it never does, so reload here instead. No-op when Hyprland is
    # not the session, which is exactly the case mid-install on a bare machine.
    if [[ "$OPT_RESTART" != true && -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && have hyprctl; then
        hyprctl reload >/dev/null 2>&1 || ui_warn "hyprctl reload failed — relog to apply."
    fi
    return 0
}

# apply_config <url> <branch> <fork_id> <verb>
#
# Prints the banner itself unless the caller already did (install does, before
# the base installer runs), because the banner names the commit this run is
# about to land and that is only known once the remote has been asked.
BANNER_SHOWN=false
apply_config() {
    local url="$1" branch="$2" fork="$3" verb="$4"
    local head="" source_dir="" dirty="" label=""

    if [[ -n "$LOCAL_SRC" ]]; then
        # A local deploy has no remote to speak of, so everything the state
        # files normally carry comes off the checkout instead. .active-local
        # marks the result, which is what makes `update` refuse later rather
        # than silently redeploy a path it only guessed at.
        fork="local"
        url="$LOCAL_SRC"
        branch="$(git -C "$LOCAL_SRC" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
        [[ -z "$branch" || "$branch" == "HEAD" ]] && branch="nobranch"
        head="$(git -C "$LOCAL_SRC" rev-parse HEAD 2>/dev/null || true)"
        git -C "$LOCAL_SRC" diff --quiet HEAD 2>/dev/null || dirty="uncommitted changes"
        label="$branch${head:+ $G_SEP ${head:0:8}}${dirty:+*}"
    else
        url="$(normalize_url "$url")"
        [[ -z "$fork" ]] && fork="$(fork_id_from_url "$url")"
        [[ -z "$branch" ]] && branch="$FALLBACK_BRANCH"
        resolve_target "$url" "$branch" || return 1
        branch="$TARGET_BRANCH"
        head="$TARGET_SHA"
        label="$branch${head:+ $G_SEP ${head:0:8}}"
    fi

    [[ "$BANNER_SHOWN" == true ]] || ui_banner "ii-p3drovfx" "$verb" "$label"

    # Read before the swap replaces the files it comes from.
    local current prev_fork
    current="$(deployed_label)"
    prev_fork="$(read_state_file fork)"
    ui_frame_open "Resolve"
    if [[ -n "$LOCAL_SRC" ]]; then
        ui_kv "source" "local $LOCAL_KIND"
        ui_kv "path" "$(tilde "$LOCAL_SRC")"
        ui_kv "branch" "$branch"
        [[ -n "$dirty" ]] && ui_kv "state" "$dirty"
    else
        ui_kv "fork" "$fork"
        ui_kv "remote" "${url#https://}"
        ui_kv "branch" "$branch"
    fi
    ui_kv "deployed" "${current:-nothing}"
    ui_kv "target" "$(tilde "$TARGET_DIR")"
    ui_kv "backup" "$([[ "$OPT_BACKUP" == true ]] && printf '%s' "$(tilde "$BACKUP_BASE_DIR")" || printf 'disabled')"
    ui_frame_close

    # Nothing new upstream. The terminal is still the place to redeploy from
    # (a damaged tree, a reset config), so ask, but default to leaving it be.
    if [[ "$verb" == update && -z "$LOCAL_SRC" && -n "$head" && "$head" == "$(read_state_file commit)" &&
        "$(normalize_url "$(read_state_file remote)")" == "$url" ]]; then
        ui_ok "Current" "already on $branch @ ${head:0:8}"
        # No redeploy still gets the core dependencies: a manifest that gained
        # a package since the last update is exactly the case this is for.
        if [[ "$OPT_FORCE" == true ]]; then
            ui_info "Redeploy" "--force"
        elif [[ ( "$OPT_LOCAL_QML" == true && ! -f "$TARGET_DIR/.ii-local-qml" ) ||
                ( "$OPT_LOCAL_QML" == false && -f "$TARGET_DIR/.ii-local-qml" ) ]]; then
            ui_info "Redeploy" "QML layout change"
        elif [[ -n "$OPT_NATIVE" ]]; then
            # The flag is about this tree's binaries, and only a deployment acts on it.
            ui_info "Redeploy" "--$([[ "$OPT_NATIVE" == source ]] && printf 'build' || printf 'prebuilt')-helpers"
            CONFIRMED=true
        elif [[ "$OPT_ASSUME_YES" == true ]]; then
            deps_required_step "$TARGET_DIR"
            ui_result ok "already up to date $G_SEP $(ui_elapsed)" "Pass --force to redeploy."
            return 0
        elif ui_confirm "Redeploy anyway?"; then
            CONFIRMED=true
        else
            deps_required_step "$TARGET_DIR"
            ui_result ok "already up to date $G_SEP $(ui_elapsed)" "$(tilde "$TARGET_DIR") left as it was."
            return 0
        fi
    fi

    if [[ "$OPT_ASSUME_YES" != true && "$CONFIRMED" != true ]]; then
        local with="$fork/$branch"
        [[ -n "$LOCAL_SRC" ]] && with="$(tilde "$LOCAL_SRC")"
        ui_confirm "Replace $(tilde "$TARGET_DIR") with $with?" yes || {
            ui_info "Cancelled"
            return 0
        }
    fi

    mkdir -p "$QS_DIR"
    # Not created yet: the source tree is renamed onto this path when it can be.
    STAGE_DIR="$QS_DIR/.ii-stage-$$-$RANDOM"

    ui_section "Fetch"
    local repo_root=""
    if [[ -n "$LOCAL_SRC" ]]; then
        if [[ "$LOCAL_KIND" == "repo" ]]; then
            source_dir="$(detect_ii_subdir "$LOCAL_SRC")" || return 1
            repo_root="$LOCAL_SRC"
        else
            source_dir="$LOCAL_SRC"
        fi
        [[ -f "$source_dir/.ii-local-qml" ]] && source_dir="$source_dir/.ii-source"
        ui_verbose "source: $source_dir"
        copy_tree "$source_dir" "$STAGE_DIR" || return 1
    else
        # Exported next to the target, on the same filesystem, so the config
        # dir moves into the stage with a rename instead of a copy.
        CLONE_DIR="$(mktemp -d "$QS_DIR/.ii-source-XXXXXX")"
        fetch_source "$url" "$branch" "$head" "$CLONE_DIR" || return 1
        head="$FETCHED_SHA"
        repo_root="$CLONE_DIR"
        source_dir="$(detect_ii_subdir "$CLONE_DIR")" || return 1
        [[ "$verb" == update ]] && self_update "$CLONE_DIR"
        ui_verbose "source: ${source_dir#"$CLONE_DIR"/}"
        mv "$source_dir" "$STAGE_DIR" || {
            ui_fail "Staging failed" "could not move the export into place"
            return 1
        }
    fi

    ui_step "Staging"
    local carried
    carried="$(carry_protected "$TARGET_DIR" "$STAGE_DIR")"
    printf '%s\n' "$url" >"$STAGE_DIR/.active-remote"
    printf '%s\n' "$branch" >"$STAGE_DIR/.active-branch"
    printf '%s\n' "$fork" >"$STAGE_DIR/.active-fork"
    if [[ -n "$LOCAL_SRC" ]]; then
        printf '%s\n' "$LOCAL_SRC" >"$STAGE_DIR/.active-local"
    else
        # Copied from a source tree that may itself have been deployed locally.
        rm -f "$STAGE_DIR/.active-local"
    fi
    rm -f "$STAGE_DIR/.active-commit"
    [[ -n "$head" ]] && printf '%s\n' "$head" >"$STAGE_DIR/.active-commit"
    if [[ -d "$STAGE_DIR/scripts" ]]; then
        find "$STAGE_DIR/scripts" -type f \
            \( -name '*.sh' -o -name '*.py' -o -name '*.js' \) \
            -exec chmod +x {} + 2>/dev/null || true
    fi
    chmod 0755 "$STAGE_DIR"
    ui_ok "Staged" "$carried protected file$([[ "$carried" == "1" ]] || printf 's') carried"

    # Built here, before the swap: a few seconds each, and the shell then starts
    # on C++ helpers that match the QML it runs.
    native_helpers_step "$TARGET_DIR" "$STAGE_DIR"

    # Asked here, while the shell is still up and the user is still reading, and
    # acted on after it comes back. The staged tree is the right thing to ask:
    # new sources, and the binaries that were just carried onto them.
    plan_helper_rebuild "$STAGE_DIR"

    ui_section "Deploy"

    # Installed now rather than after the restart: the shell probes for most of
    # these once, when it starts, and would come up thinking they are missing.
    deps_required_step "$STAGE_DIR"

    # Before the restart below, so the shell comes back on the new build and its
    # start guard finds nothing to offer. The old shell keeps running meanwhile:
    # pacman/dnf replace the binary under it.
    if local_qml_enabled; then
        stage_local_qml || return 1
    else
        patched_quickshell_step "$STAGE_DIR"
    fi

    # Mirror before the swap, never after. The settings panel runs the mirrored
    # copy, so a fault in swap_in used to be self-perpetuating: the swap failed,
    # the mirror was never refreshed, and the panel kept running the same broken
    # script with no way to heal itself. A source that reached this point is
    # sound, so its manager is always safe to install.
    # The hypr dots sit beside the ii config dir rather than inside it, so the
    # source tree has to survive until they have been read out of it.
    # An ii dir passed to --local ships no scripts; mirror_scripts then keeps
    # the running copy. Never the running copy's own directory as the source:
    # that is the mirror itself when launched from Settings.
    mirror_scripts "${repo_root:-$LOCAL_SRC}"

    # Stop before the swap, not after. swap_in moves the live tree aside and
    # deletes it, and a running Quickshell reacts to that by hot-reloading onto
    # whatever is at the path by then. Its config singleton reloads mid-swap and
    # can persist QML defaults over the user's config.json — the reset people
    # end up fixing by deleting the file. Nothing touches the tree until the
    # shell is down.
    stop_quickshell

    swap_in "$STAGE_DIR" "$fork" "$branch" || return 1

    # After the swap: a swap that failed leaves ~/.config/hypr untouched too,
    # so a half-applied pair of configs is not a state you can end up in.
    install_hypr_config "$repo_root"

    if [[ -n "$CLONE_DIR" ]]; then
        rm -rf "$CLONE_DIR"
        CLONE_DIR=""
    fi

    handle_base_config "$verb" "$prev_fork" "$fork"

    start_quickshell

    # After the restart on purpose. A helper build takes about a minute, and the
    # shell spends none of it down: the running helpers keep going on their old
    # binaries, and each rebuild installs through a rename that the shell notices.
    run_helper_rebuild "$TARGET_DIR"
    video_plugin_step "$TARGET_DIR"
    offer_qt_hook "$TARGET_DIR"

    # Applying again is still an installation experience, and switching a fork
    # introduces a potentially different shell. Only an in-place update should
    # preserve the current session without reopening onboarding. `fork` and
    # `branch` are normalized to `switch` before reaching this function.
    if [[ "$verb" != "update" ]]; then
        open_welcome_after_start
    fi

    local summary="$fork/$branch${head:+ @ ${head:0:8}}"
    [[ -n "$LOCAL_SRC" ]] && summary="local $G_ARROW $(tilde "$LOCAL_SRC")"
    ui_result ok "$verb complete $G_SEP $(ui_elapsed)" \
        "$summary" \
        "$(tilde "$TARGET_DIR")"
    return 0
}

# video_plugin_step <target_dir> — best-effort prebuilt MpvPlayer QML plugin.
video_plugin_step() {
    local target="$1" script="$1/scripts/video/player-plugin.sh"
    [[ -f "$script" ]] || return 0
    [[ "$OPT_NATIVE" == source ]] && return 0
    local log="$LOG_FILE" out err
    { : >>"$log"; } 2>/dev/null || log=/dev/null
    out="$(bash "$script" ensure 2>>"$log" || true)"
    [[ -n "$out" ]] || return 0
    if grep -q '"ok":true' <<<"$out"; then
        ui_ok "MpvPlayer" "downloaded"
    else
        err="$(sed -n 's/.*"error":"\([^"]*\)".*/\1/p' <<<"$out")"
        ui_warn "MpvPlayer: prebuilt unavailable (${err:-failed})"
    fi
    return 0
}

# The real user config lives outside the Quickshell dir, so replacing ii never
# touches it. Reset it only when the schema is likely to have changed.
handle_base_config() {
    local verb="$1" prev_fork="${2:-}" fork="${3:-}"
    [[ -f "$BASE_CONFIG_FILE" ]] || return 0

    local keep="$OPT_KEEP_CONFIG"
    if [[ -z "$keep" ]]; then
        # Fork switches change the option schema; updates and branch hops do
        # not. `branch` reaches here as a switch too, so compare the forks.
        keep=true
        [[ "$verb" == "switch" && "$prev_fork" != "$fork" ]] && keep=false
    fi
    if [[ "$keep" == true ]]; then
        ui_ok "Config" "kept $(tilde "$BASE_CONFIG_FILE")"
        return 0
    fi

    if [[ "$OPT_ASSUME_YES" != true ]]; then
        ui_confirm "Reset $(tilde "$BASE_CONFIG_FILE")? A backup is kept." || {
            ui_ok "Config" "kept the existing one"
            return 0
        }
    fi
    local dest
    dest="${BASE_CONFIG_FILE}.bak-$(date +%Y%m%d-%H%M%S)"
    mv "$BASE_CONFIG_FILE" "$dest"
    ui_ok "Reset" "config.json $G_ARROW $(basename "$dest")"
    return 0
}

#══════════════════════════════════════════════════════════════════════════════
# Commands
#══════════════════════════════════════════════════════════════════════════════

cmd_apply() {
    require_base
    load_local_src
    local origin url branch fork
    origin="$(local_origin)"
    url="${origin%%|*}"
    local rest="${origin#*|}"
    branch="${rest%%|*}"
    fork="${rest##*|}"
    [[ -n "$OPT_FORK" ]] && {
        local pair
        pair="$(resolve_fork "$OPT_FORK")" || exit 1
        url="${pair%|*}"
        branch="${pair#*|}"
        fork="$(fork_id_from_url "$url")"
    }
    [[ -n "$OPT_BRANCH" ]] && branch="$OPT_BRANCH"

    apply_config "$url" "$branch" "$fork" "apply"
}

cmd_install() {
    load_local_src

    local origin url branch fork
    origin="$(local_origin)"
    url="${origin%%|*}"
    local rest="${origin#*|}"
    branch="${rest%%|*}"
    fork="${rest##*|}"
    if [[ -n "$OPT_FORK" ]]; then
        local pair
        pair="$(resolve_fork "$OPT_FORK")" || exit 1
        url="${pair%|*}"
        branch="${pair#*|}"
        fork="$(fork_id_from_url "$url")"
    fi
    [[ -n "$OPT_BRANCH" ]] && branch="$OPT_BRANCH"

    local label="local"
    if [[ -z "$LOCAL_SRC" ]]; then
        resolve_target "$url" "$branch" || return 1
        branch="$TARGET_BRANCH"
        label="$branch $G_SEP ${TARGET_SHA:0:8}"
    fi
    ui_banner "ii-p3drovfx" "install" "$label"
    BANNER_SHOWN=true
    ui_note "Installs illogical-impulse first, then this fork's Quickshell config."
    printf '\n'

    ui_frame_open "Base install"
    ui_kv "source" "${BASE_INSTALLER_URL#https://}"
    ui_kv "branch" "$BASE_INSTALLER_BRANCH"
    ui_kv "runs" "./setup install"
    ui_frame_close

    if [[ "$OPT_ASSUME_YES" != true ]]; then
        ui_confirm "Install the base dotfiles now? This installs system packages." || {
            ui_info "Cancelled"
            return 0
        }
    fi

    # The base always comes from end-4's own installer, whichever fork or local
    # checkout the config is deployed from afterwards. A copy of it kept in this
    # repository would have to follow every upstream change to stay correct;
    # running the original never falls behind. Fetched fresh each time, since a
    # base install is rare and a stale installer is worse than a slow one.
    # Once, up front: the base installer, the Quickshell swap and the core
    # dependencies all need it, and would otherwise each ask on their own.
    sudo_prime || true
    CLONE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ii-base-XXXXXX")"
    clone_repo "$BASE_INSTALLER_URL" "$BASE_INSTALLER_BRANCH" "$CLONE_DIR" || return 1
    if [[ ! -f "$CLONE_DIR/setup" ]]; then
        ui_fail "No base installer" "${BASE_INSTALLER_URL#https://} has no ./setup"
        return 1
    fi
    chmod +x "$CLONE_DIR/setup"

    ui_info "Handing over to ./setup install — its own output follows."
    printf '\n'
    local rc=0
    (cd "$CLONE_DIR" && ./setup install) || rc=$?
    printf '\n'
    if ((rc != 0)); then
        ui_fail "Base install failed" "./setup install exited $rc"
        return 1
    fi
    ui_ok "Base ready" "illogical-impulse installed"

    # Its job is done. apply_config fetches the fork into a CLONE_DIR of its own
    # and would otherwise leave this one behind in /tmp.
    rm -rf "$CLONE_DIR"
    CLONE_DIR=""

    # Before any config files land, so the shell the user ends up looking at
    # is running the Quickshell this fork was written against.
    if local_qml_enabled; then
        if ! (have pacman && pacman -Qq quickshell-ii-git >/dev/null 2>&1); then
            ensure_quickshell_git
        fi
    else
        ensure_quickshell
    fi

    OPT_SKIP_BASE_CHECK=true
    apply_config "$url" "$branch" "$fork" "install"
}

cmd_update() {
    require_base
    load_local_src

    # The active config came off somebody's working tree. Re-cloning the fork it
    # happens to sit in would quietly undo their changes, and there is no honest
    # way to tell whether the path is still the one they meant, so say so.
    local prev
    prev="$(read_local_state)"
    if [[ -n "$prev" && -z "$LOCAL_SRC" ]]; then
        ui_fail "Deployed from a local path" "$(tilde "$prev")"
        ui_note "Re-run with the path:  $SCRIPT_SELF update --local $(tilde "$prev")"
        ui_note "Or go back to a remote: $SCRIPT_SELF fork p3drovfx"
        exit 1
    fi

    local state url branch fork
    state="$(read_state)"
    url="${state%%|*}"
    local rest="${state#*|}"
    branch="${rest%%|*}"
    fork="${rest##*|}"

    if [[ -z "$url" && -z "$LOCAL_SRC" ]]; then
        ui_fail "Nothing to update" "no .active-remote in $(tilde "$TARGET_DIR")"
        ui_note "Pick a fork explicitly:  $SCRIPT_SELF fork p3drovfx"
        exit 1
    fi
    [[ -n "$OPT_BRANCH" ]] && branch="$OPT_BRANCH"

    apply_config "$url" "$branch" "$fork" "update"
}

cmd_switch() {
    require_base
    load_local_src
    if [[ -z "$OPT_FORK" && -z "$OPT_BRANCH" && -z "$LOCAL_SRC" ]]; then
        ui_fail "Nothing to switch" "pass --fork <preset|url>, --branch <name> or --local <path>"
        exit 1
    fi

    local url="" branch="" fork=""
    if [[ -n "$LOCAL_SRC" ]]; then
        : # apply_config reads the checkout itself
    elif [[ -n "$OPT_FORK" ]]; then
        local pair
        pair="$(resolve_fork "$OPT_FORK")" || exit 1
        url="${pair%|*}"
        branch="${pair#*|}"
        fork="$(fork_id_from_url "$url")"
    else
        local state rest
        state="$(read_state)"
        url="${state%%|*}"
        rest="${state#*|}"
        branch="${rest%%|*}"
        fork="${rest##*|}"
        if [[ -z "$url" ]] || [[ -n "$(read_local_state)" ]]; then
            ui_fail "No active fork" "no remote recorded in $(tilde "$TARGET_DIR")"
            ui_note "Pass --fork as well, or run:  $SCRIPT_SELF fork p3drovfx"
            exit 1
        fi
    fi
    [[ -n "$OPT_BRANCH" ]] && branch="$OPT_BRANCH"

    apply_config "$url" "$branch" "$fork" "switch"
}

cmd_list_forks() {
    ui_banner "ii-p3drovfx" "forks"
    ui_frame_open "Presets"
    local url id aliases
    for url in "${!PRESET_CANONICAL[@]}"; do
        id="${PRESET_CANONICAL[$url]}"
        aliases=""
        local k
        for k in "${!PRESET_URLS[@]}"; do
            [[ "${PRESET_URLS[$k]}" == "$url" && "$k" != "$id" ]] && aliases+="${aliases:+, }$k"
        done
        ui_kv "$id" "${url#https://}${aliases:+  ($aliases)}"
    done
    ui_frame_close
    ui_note "Any https://github.com/USER/REPO also works as a --fork value."
}

cmd_list_branches() {
    local url
    if [[ -n "$OPT_FORK" ]]; then
        local pair
        pair="$(resolve_fork "$OPT_FORK")" || exit 1
        url="${pair%|*}"
    else
        url="$(read_state)"
        url="${url%%|*}"
        [[ -z "$url" ]] && url="$(local_origin)" && url="${url%%|*}"
    fi

    ui_banner "ii-p3drovfx" "branches"
    ui_step "Querying"
    local -a branches=()
    local line
    while IFS= read -r line; do branches+=("$line"); done < <(
        git ls-remote --heads "$url" 2>>"$LOG_FILE" | sed 's@^.*refs/heads/@@' | sort
    )
    if ((${#branches[@]} == 0)); then
        ui_fail "No branches" "could not reach $url"
        exit 1
    fi
    ui_ok "Queried" "${#branches[@]} branches"
    printf '\n'

    local state active=""
    state="$(read_state)"
    if [[ "$(normalize_url "${state%%|*}")" == "$(normalize_url "$url")" ]]; then
        local rest="${state#*|}"
        active="${rest%%|*}"
    fi

    ui_frame_open "${url#https://}"
    for line in "${branches[@]}"; do
        if [[ "$line" == "$active" ]]; then
            ui_frame_row "$G_OK $line"
        else
            ui_frame_row "  $line"
        fi
    done
    ui_frame_close
}

cmd_doctor() {
    ui_banner "ii-p3drovfx" "doctor"
    local state url branch fork
    state="$(read_state)"
    url="${state%%|*}"
    local rest="${state#*|}"
    branch="${rest%%|*}"
    fork="${rest##*|}"

    local active_local
    active_local="$(read_local_state)"

    ui_frame_open "Active config"
    ui_kv "fork" "${fork:-unknown}"
    ui_kv "branch" "${branch:-unknown}"
    ui_kv "commit" "$(read_state_file commit | cut -c1-8)"
    if [[ -n "$active_local" ]]; then
        ui_kv "local" "$(tilde "$active_local")"
    else
        ui_kv "remote" "${url#https://}"
    fi
    ui_kv "target" "$([[ -d "$TARGET_DIR" ]] && tilde "$TARGET_DIR" || printf 'missing')"
    ui_frame_close

    ui_frame_open "Paths"
    ui_kv "base" "$([[ -d "$BASE_DIR" ]] && tilde "$BASE_DIR" || printf 'missing')"
    ui_kv "mirror" "$([[ -d "$MIRROR_DIR" ]] && tilde "$MIRROR_DIR" || printf 'missing')"
    ui_kv "cache" "$([[ -d "$CACHE_DIR" ]] && printf '%s %s %s' "$(tilde "$CACHE_DIR")" "$G_SEP" \
        "$(du -sh "$CACHE_DIR" 2>/dev/null | cut -f1)" || printf 'empty')"
    ui_kv "backups" "$({ find "$BACKUP_BASE_DIR" -maxdepth 1 -type d -name 'ii_*' 2>/dev/null || true; } | wc -l) kept"
    ui_kv "log" "$(tilde "$LOG_FILE")"
    ui_frame_close

    ui_frame_open "Tooling"
    local t
    for t in git rsync qs quickshell hyprctl fc-list; do
        ui_kv "$t" "$(command -v "$t" 2>/dev/null || printf 'not found')"
    done
    ui_kv "cli" "$([[ -L "$BIN_DIR/$CLI_NAME" ]] && readlink "$BIN_DIR/$CLI_NAME" || printf 'not linked')"
    ui_frame_close

    if deps_available "$TARGET_DIR"; then
        local core optional
        core="$(deps_run "$TARGET_DIR" status 2>>"$LOG_FILE" |
            awk -F'\t' '$1 == "required" && $3 != "installed" { printf "%s%s", sep, $6; sep = " " }')"
        optional="$(deps_run "$TARGET_DIR" summary 2>>"$LOG_FILE" | cut -f2)"
        ui_frame_open "Dependencies"
        ui_kv "core" "${core:+missing: }${core:-all installed}"
        ui_kv "optional" "${optional:-0} installable feature$([[ "$optional" == 1 ]] || printf 's') not installed"
        ui_kv "manage" "$CLI_NAME deps"
        ui_frame_close
    fi

    local name hstate here
    if [[ -f "$TARGET_DIR/scripts/cpp-helpers.sh" ]]; then
        ui_frame_open "C++ helpers"
        here="$(bash "$TARGET_DIR/scripts/cpp-helpers.sh" --out-dir "$TARGET_DIR" built-here 2>>"$LOG_FILE" || true)"
        while read -r name hstate; do
            [[ -n "$name" ]] || continue
            [[ "$hstate" == missing || "$hstate" == unknown ]] || hstate+="$(grep -qx "$name" <<<"$here" && printf ', built here' || printf ', downloaded')"
            ui_kv "$name" "$hstate"
        done < <(bash "$TARGET_DIR/scripts/cpp-helpers.sh" --out-dir "$TARGET_DIR" status 2>>"$LOG_FILE" || true)
        ui_kv "manage" "$(tilde "$TARGET_DIR")/scripts/cpp-helpers.sh"
        ui_frame_close
    fi

    if [[ -f "$TARGET_DIR/scripts/rust-helpers.sh" ]]; then
        ui_frame_open "Rust helpers"
        here="$(bash "$TARGET_DIR/scripts/rust-helpers.sh" built-here 2>>"$LOG_FILE" || true)"
        while read -r name hstate; do
            [[ -n "$name" ]] || continue
            [[ "$hstate" == missing || "$hstate" == unknown ]] || hstate+="$(grep -qx "$name" <<<"$here" && printf ', built here' || printf ', downloaded')"
            ui_kv "$name" "$hstate"
        done < <(bash "$TARGET_DIR/scripts/rust-helpers.sh" status 2>>"$LOG_FILE" || true)
        ui_kv "manage" "$(tilde "$TARGET_DIR")/scripts/rust-helpers.sh"
        ui_frame_close
    fi

    ui_frame_open "Renderer"
    ui_kv "glyphs" "$UI_GLYPHS"
    ui_kv "colour" "$UI_COLOR"
    ui_kv "tty" "$UI_TTY"
    ui_kv "width" "$UI_WIDTH"
    ui_frame_close
}

# deps_table <root> — every feature with its state, all numbered in one run.
# Fills DEPS_ROWS with the id behind each number, DEPS_STATE with each id's
# state (installed, partial, missing, blocked, unpackaged), and DEPS_PICK with
# the optional ones "all" installs.
DEPS_ROWS=()
DEPS_PICK=()
declare -A DEPS_STATE=()
deps_table() {
    local root="$1" env distro
    env="$(deps_run "$root" env 2>>"$LOG_FILE")" || return 1
    distro="${env%%$'\t'*}"
    DEPS_ROWS=() DEPS_PICK=() DEPS_STATE=()

    local tier id status installable label missing last_tier="" col glyph word detail state
    local opt_total=0 opt_have=0
    # The id is what `deps add` takes, so it is the column; the label explains it.
    # The state is spelled out: a glyph alone doesn't survive every font or a paste.
    local -a lines=()
    mapfile -t lines < <(deps_run "$root" status 2>>"$LOG_FILE")
    # As wide as the longest id, so a long one cannot push its row out of line.
    local idw=0 ww=9 room line
    for line in "${lines[@]}"; do
        IFS=$'\t' read -r tier id _ <<<"$line"
        ((${#id} > idw)) && idw=${#id}
    done
    for line in "${lines[@]}"; do
        IFS=$'\t' read -r tier id status installable label missing <<<"$line"
        if [[ "$tier" != "$last_tier" ]]; then
            ui_section "$([[ "$tier" == required ]] && printf 'Core' || printf 'Optional')"
            last_tier="$tier"
        fi
        detail="$missing"
        case "$status" in
            installed)
                state=installed col="$C_OK" glyph="$G_OK" word="installed" detail=""
                ;;
            partial | missing)
                state="$status" word="$status"
                col="$C_WARN" glyph="$G_ERR"
                [[ "$status" == partial ]] && glyph="$G_PART"
                if [[ "$installable" != 1 ]]; then
                    state=blocked col="$C_SUB" word="blocked"
                    if [[ "$distro" == arch ]]; then
                        detail="needs yay or paru${missing:+ $G_SEP $missing}"
                    else
                        detail="the rest isn't packaged for $distro"
                    fi
                elif [[ "$tier" == optional ]]; then
                    DEPS_PICK+=("$id")
                fi
                ;;
            *)
                state=unpackaged col="$C_SUB" glyph="-" word="n/a" detail="not packaged for $distro"
                ;;
        esac
        if [[ "$tier" == optional ]]; then
            opt_total=$((opt_total + 1))
            [[ "$state" == installed ]] && opt_have=$((opt_have + 1))
        fi
        DEPS_ROWS+=("$id")
        DEPS_STATE[$id]="$state"
        room=$((UI_WIDTH - 12 - G_W - idw - ww))
        detail="$(ui_trunc "$label${detail:+ $G_SEP $detail}" "$room")"
        # Split back apart so only the label is in the foreground colour.
        printf '  %s%-*s%s %3s  %-*s %s%-*s%s %s%s%s%s\n' \
            "$col" "$G_W" "$glyph" "$C_RST" "${#DEPS_ROWS[@]}" "$idw" "$id" \
            "$col" "$ww" "$word" "$C_RST" \
            "${detail:0:${#label}}" "$C_SUB" "${detail:${#label}}" "$C_RST"
    done
    printf '\n'
    ui_note "$opt_have of $opt_total optional features installed."
}

# deps_ids_valid <root> <ids> — every id is in the manifest, or explain and fail
deps_ids_valid() {
    local root="$1" ids="$2" known id
    known=" $(deps_run "$root" status 2>>"$LOG_FILE" | cut -f2 | tr '\n' ' ') "
    for id in ${ids//,/ }; do
        [[ "$id" == core ]] && continue
        [[ "$known" == *" $id "* ]] && continue
        ui_fail "Unknown feature" "$id"
        ui_note "The list: $CLI_NAME deps --list"
        return 1
    done
}

# deps_add <root> <ids> — "core" in the list stands for every required package
deps_add() {
    local root="$1" ids="$2" id rc=0
    local -a features=()
    for id in ${ids//,/ }; do
        if [[ "$id" == core ]]; then
            deps_install "$root" "Core dependencies" --tier required || rc=1
        else
            features+=("$id")
        fi
    done
    if ((${#features[@]} > 0)); then
        deps_install "$root" "Features" --features "$(
            IFS=,
            printf '%s' "${features[*]}"
        )" || rc=1
    fi
    return "$rc"
}

# deps_remove <root> <ids> — uninstall what this script installed for them
deps_remove() {
    local root="$1" ids="$2" id tier env distro
    env="$(deps_run "$root" env 2>>"$LOG_FILE")" || return 1
    distro="${env%%$'\t'*}"
    local -a pkgs=() owned=()
    local -A from=()
    for id in ${ids//,/ }; do
        tier="$(deps_run "$root" status 2>>"$LOG_FILE" | awk -F'\t' -v id="$id" '$2 == id { print $1 }')"
        if [[ "$tier" == required || "$id" == core ]]; then
            ui_warn "$id is core: the shell needs it, so it stays."
            continue
        fi
        mapfile -t owned < <(deps_run "$root" owned "$id" 2>>"$LOG_FILE")
        if ((${#owned[@]} == 0)); then
            ui_note "$id: nothing deps installed to remove."
            continue
        fi
        pkgs+=("${owned[@]}")
        from[$id]="${owned[*]}"
    done
    ((${#pkgs[@]} > 0)) || return 0

    ui_frame_open "Remove"
    for id in "${!from[@]}"; do ui_kv "$id" "${from[$id]}"; done
    ui_frame_close
    ui_note "Only what deps installed, and no other feature uses."

    local -a elevate=(sudo)
    ((EUID == 0)) && elevate=()
    if [[ ! -t 0 && ${#elevate[@]} -gt 0 ]]; then
        ui_warn "Removing packages needs a terminal for sudo."
        return 0
    fi
    ui_confirm "Remove ${#pkgs[@]} package$( ((${#pkgs[@]} == 1)) || printf 's')?" || {
        ui_note "Kept."
        return 0
    }
    ((${#elevate[@]} == 0)) || sudo_prime || return 0
    printf '\n'
    local rc=0
    case "$distro" in
        arch) "${elevate[@]}" pacman -Rs --noconfirm "${pkgs[@]}" || rc=$? ;;
        fedora) "${elevate[@]}" dnf remove -y "${pkgs[@]}" || rc=$? ;;
        *) rc=1 ;;
    esac
    printf '\n'

    # Forget exactly what is gone, whatever the exit status said.
    local -a gone=()
    local p
    for id in "${!from[@]}"; do
        gone=()
        for p in ${from[$id]}; do
            deps_pm_has "$distro" "$p" || gone+=("$p")
        done
        ((${#gone[@]} > 0)) && deps_run "$root" forget "$id" "${gone[@]}" 2>>"$LOG_FILE"
    done
    if ((rc != 0)); then
        ui_warn "Package removal failed (exit $rc) — see the output above."
        return 1
    fi
    ui_ok "Removed" "${#pkgs[@]} package$( ((${#pkgs[@]} == 1)) || printf 's')"
}

cmd_deps() {
    ui_banner "ii-p3drovfx" "deps"
    local root="$TARGET_DIR"
    if ! deps_available "$root"; then
        have python3 || ui_die "python3 not found" "deps.py needs the system python3"
        ui_fail "No dependency list" "$(tilde "$root") ships no defaults/dependencies.json"
        ui_note "Update to a version of the fork that has one:  $CLI_NAME update"
        exit 1
    fi

    case "$DEPS_ACTION" in
        add)
            deps_ids_valid "$root" "$DEPS_IDS" || exit 1
            deps_add "$root" "$DEPS_IDS" || exit 1
            return 0
            ;;
        remove)
            deps_ids_valid "$root" "$DEPS_IDS" || exit 1
            deps_remove "$root" "$DEPS_IDS" || exit 1
            return 0
            ;;
    esac

    deps_table "$root" || ui_die "deps.py failed" "see $(tilde "$LOG_FILE")"
    [[ "$DEPS_ACTION" == list ]] && return 0

    local summary required
    summary="$(deps_run "$root" summary 2>>"$LOG_FILE")" || summary=$'0\t0'
    required="${summary%%$'\t'*}"

    # A picker needs someone to answer it; -y and a pipe just get the table.
    if [[ "$OPT_ASSUME_YES" == true || ! -t 0 ]]; then
        ((required > 0)) && ui_note "Core packages: $CLI_NAME deps add core"
        ((${#DEPS_PICK[@]} > 0)) && ui_note "A feature:     $CLI_NAME deps add <id>..."
        return 0
    fi
    if ((required == 0 && ${#DEPS_PICK[@]} == 0)); then
        ui_ok "Current" "everything this system can install is installed"
        return 0
    fi

    local hint="numbers or ids"
    ((${#DEPS_PICK[@]} > 1)) && hint+=", all"
    ((required > 0)) && hint+=", core"
    printf '  %s%-*s%s %s %s(%s; Enter to skip)%s ' \
        "$C_STEP" "$G_W" "$G_STEP" "$C_RST" "Install which?" "$C_SUB" "$hint" "$C_RST"
    local reply asked_us
    asked_us="$(ui_now_us)"
    [[ "$UI_TTY" == true ]] && printf '\033[?25h'
    read -r reply || reply=""
    [[ "$UI_TTY" == true ]] && printf '\033[?25l'
    PROMPT_US=$((PROMPT_US + $(ui_now_us) - asked_us))
    printf '\n'
    UI_GAP=false

    local -a chosen=()
    local tok id
    for tok in ${reply//,/ }; do
        if [[ "$tok" == all ]]; then
            chosen+=("${DEPS_PICK[@]}")
            continue
        fi
        id="$tok"
        if [[ "$tok" =~ ^[0-9]+$ ]]; then
            if ((tok < 1 || tok > ${#DEPS_ROWS[@]})); then
                ui_warn "No row $tok in the list."
                continue
            fi
            id="${DEPS_ROWS[tok - 1]}"
        fi
        # Unknown ids fall through to deps_ids_valid, which names them.
        case "${DEPS_STATE[$id]:-}" in
            installed) ui_note "$id is already installed." ;;
            blocked) ui_note "$id can't be installed from here (see its row)." ;;
            unpackaged) ui_note "$id isn't packaged for this system." ;;
            *) chosen+=("$id") ;;
        esac
    done
    if ((${#chosen[@]} == 0)); then
        ui_note "Nothing installed."
        return 0
    fi
    local ids
    ids="$(
        IFS=,
        printf '%s' "${chosen[*]}"
    )"
    deps_ids_valid "$root" "$ids" || exit 1
    # Picking them was the confirmation; asking again right after is noise.
    DEPS_PRECONFIRMED=true
    deps_add "$root" "$ids" || exit 1
}

cmd_hypr() {
    local lib="$1"
    shift
    local path=""
    local d
    for d in "$SCRIPT_DIR" "$MIRROR_DIR"; do
        [[ -f "$d/sdata/cli/lib/$lib.sh" ]] && {
            path="$d/sdata/cli/lib/$lib.sh"
            break
        }
    done
    [[ -n "$path" ]] || ui_die "Missing helper" "sdata/cli/lib/$lib.sh not found"
    exec bash "$path" "$@"
}

#══════════════════════════════════════════════════════════════════════════════
# Help
#══════════════════════════════════════════════════════════════════════════════

show_help() {
    local me="$SCRIPT_SELF"
    invoked_as_cli && me="$INVOKED_AS"

    ui_banner "ii-p3drovfx" "help"

    ui_rule "Usage"
    printf '  %s [command] [options]\n\n' "$me"

    ui_rule "Commands"
    printf '  %s%-16s%s %s\n' "$C_OK" "apply" "$C_RST" "Apply the Quickshell config (default)"
    printf '  %s%-16s%s %s\n' "$C_OK" "install" "$C_RST" "Install base illogical-impulse, then apply"
    printf '  %s%-16s%s %s\n' "$C_OK" "update" "$C_RST" "Refresh the active fork+branch from GitHub"
    printf '  %s%-16s%s %s\n' "$C_OK" "switch" "$C_RST" "Switch fork and/or branch"
    printf '  %s%-16s%s %s\n' "$C_OK" "fork <x> [br]" "$C_RST" "Shorthand for switch --fork <x> [--branch br]"
    printf '  %s%-16s%s %s\n' "$C_OK" "branch <name>" "$C_RST" "Shorthand for switch --branch <name>"
    printf '  %s%-16s%s %s\n' "$C_OK" "list-forks" "$C_RST" "Show the fork presets"
    printf '  %s%-16s%s %s\n' "$C_OK" "list-branches" "$C_RST" "Show remote branches of a fork"
    printf '  %s%-16s%s %s\n' "$C_OK" "restart" "$C_RST" "Restart Quickshell (alias: run)"
    printf '  %s%-16s%s %s\n' "$C_OK" "doctor" "$C_RST" "Report resolved paths, state and tooling"
    printf '  %s%-16s%s %s\n' "$C_OK" "deps" "$C_RST" "Show and install optional feature packages"
    printf '  %s%-16s%s %s\n' "$C_OK" "quickshell [x]" "$C_RST" "Install only the fast patched Quickshell (install|rebuild|restore|status)"
    printf '  %s%-16s%s %s\n' "$C_OK" "helpers <verb>" "$C_RST" "Rust and C++ helpers (all, or the ones named): install|download|build"
    printf '  %s%-16s%s %s\n' "$C_OK" "hyprset" "$C_RST" "Write a Hyprland key/animation"
    printf '  %s%-16s%s %s\n' "$C_OK" "hyprmerge" "$C_RST" "Merge a Hyprland config into the local one"
    printf '  %s%-16s%s Remove the %s symlink\n' "$C_OK" "remove-cli" "$C_RST" "$CLI_NAME"
    printf '  %s%-16s%s %s\n' "$C_OK" "help, version" "$C_RST" "This message / what is deployed"
    printf '  %s%-16s%s %s\n' "$C_OK" "demo" "$C_RST" "Render every UI primitive and exit"
    printf '\n'

    ui_rule "Options"
    printf '  %s%-24s%s %s\n' "$C_STEP" "-f, --fork <preset|url>" "$C_RST" "Target fork"
    printf '  %s%-24s%s %s\n' "$C_STEP" "-b, --branch <name>" "$C_RST" "Target branch"
    printf '  %s%-24s%s %s\n' "$C_STEP" "-l, --local <path>" "$C_RST" "Deploy from a local checkout, not GitHub"
    printf '  %s%-24s%s %s\n' "$C_STEP" "-y, --yes" "$C_RST" "Skip every confirmation"
    printf '  %s%-24s%s %s\n' "$C_STEP" "-v, --verbose" "$C_RST" "Echo command output as it runs"
    printf '  %s%-24s%s %s\n' "$C_STEP" "-q, --quiet" "$C_RST" "Only errors on stdout"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --backup" "$C_RST" "Keep the replaced config (default)"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --no-backup" "$C_RST" "Discard the previous config instead of keeping it"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --keep-config" "$C_RST" "Never reset ~/.config/illogical-impulse/config.json"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --reset-config" "$C_RST" "Always reset it (a backup is kept)"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --force" "$C_RST" "Redeploy even when already up to date"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --no-restart" "$C_RST" "Leave Quickshell alone when finished"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --hypr" "$C_RST" "Install the fork's ~/.config/hypr files (recommended)"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --no-hypr" "$C_RST" "Never install them, never ask"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --rebuild-quickshell" "$C_RST" "Rebuild the patched Quickshell first"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --local-qml" "$C_RST" "Deploy file-based QML modules without replacing Quickshell"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --no-local-qml" "$C_RST" "Return to the classic QML layout"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --build-helpers" "$C_RST" "Build the installed helpers here and keep those builds"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --prebuilt-helpers" "$C_RST" "Download every installed helper, dropping local builds"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --skip-base-check" "$C_RST" "Do not require illogical-impulse to be present"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --ii-subdir <name>" "$C_RST" "Override ii* auto-detection in the clone"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --log-file <path>" "$C_RST" "Write the run log elsewhere"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --no-log" "$C_RST" "Do not write a run log"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --add <ids>" "$C_RST" "deps: install these features (core: required)"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --remove <ids>" "$C_RST" "deps: uninstall what deps installed for them"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --list" "$C_RST" "deps: print the table and exit"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --ascii" "$C_RST" "ASCII glyphs only"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --no-color" "$C_RST" "Strip ANSI colour"
    printf '  %s%-24s%s %s\n' "$C_STEP" "    --demo" "$C_RST" "Render every UI primitive and exit"
    printf '\n'

    ui_rule "Notes"
    printf '  %s--local takes a fork checkout or an ii config dir; either way nothing%s\n' "$C_SUB" "$C_RST"
    printf '  %sis cloned. update will not guess the path back: it refuses and prints%s\n' "$C_SUB" "$C_RST"
    printf '  %sthe --local line to re-run.%s\n' "$C_SUB" "$C_RST"
    printf '  %sinstall always runs end-4'"'"'s own ./setup for the base, then deploys the%s\n' "$C_SUB" "$C_RST"
    printf '  %sfork (or --local) config on top.%s\n' "$C_SUB" "$C_RST"
    printf '  %sinstall and update offer the fork'"'"'s core packages; optional ones are%s\n' "$C_SUB" "$C_RST"
    printf '  %sonly installed through deps. deps --remove takes back only what it added.%s\n' "$C_SUB" "$C_RST"
    printf '  %sOn Arch, install swaps the base installer'"'"'s pinned quickshell for the%s\n' "$C_SUB" "$C_RST"
    printf '  %sAUR quickshell-git this fork targets, before any config lands.%s\n' "$C_SUB" "$C_RST"
    printf '  %sGiven neither --keep-config nor --reset-config, config.json is kept on%s\n' "$C_SUB" "$C_RST"
    printf '  %supdates and branch hops and reset on fork switches, where the schema%s\n' "$C_SUB" "$C_RST"
    printf '  %schanges.%s\n' "$C_SUB" "$C_RST"
    printf '  %sapply, install, update and switch offer to overlay the fork'"'"'s Hyprland%s\n' "$C_SUB" "$C_RST"
    printf '  %sconfig on ~/.config/hypr, leaving custom/ and anything the repo does%s\n' "$C_SUB" "$C_RST"
    printf '  %snot ship alone. -y answers that question yes; --no-hypr is the%s\n' "$C_SUB" "$C_RST"
    printf '  %spermanent no. Installing it is recommended: the shell is written%s\n' "$C_SUB" "$C_RST"
    printf '  %sagainst its binds and rules.%s\n' "$C_SUB" "$C_RST"
    printf '  %sEvery successful apply, install or switch opens Welcome through the shell;%s\n' "$C_SUB" "$C_RST"
    printf '  %supdate is the only deployment that keeps it closed, with or without the%s\n' "$C_SUB" "$C_RST"
    printf '  %sfork'"'"'s Hyprland files.%s\n' "$C_SUB" "$C_RST"
    printf '  %sHelpers are downloaded prebuilt for their sources; one built here is%s\n' "$C_SUB" "$C_RST"
    printf '  %skept across updates and rebuilt when its sources change.%s\n' "$C_SUB" "$C_RST"
    printf '  %s--prebuilt-helpers drops the local builds, --build-helpers makes them.%s\n' "$C_SUB" "$C_RST"
    printf '  %sOptions take --flag=value as well as --flag value, and everything after%s\n' "$C_SUB" "$C_RST"
    printf '  %sa bare -- is passed through to hyprset/hyprmerge.%s\n' "$C_SUB" "$C_RST"
    printf '  %sAliases: --no-confirm/--noconfirm (-y), --preserve-config (--keep-config),%s\n' "$C_SUB" "$C_RST"
    printf '  %s--force-install (--skip-base-check), --no-colour (--no-color),%s\n' "$C_SUB" "$C_RST"
    printf '  %s--hypr-config (--hypr), --no-hypr-config (--no-hypr).%s\n' "$C_SUB" "$C_RST"
    printf '\n'

    ui_rule "Examples"
    printf '  %s%s install%s                  %sfirst-time setup on a bare machine%s\n' "$C_ACC" "$me" "$C_RST" "$C_SUB" "$C_RST"
    printf '  %s%s update%s                   %spull the latest of what you run now%s\n' "$C_ACC" "$me" "$C_RST" "$C_SUB" "$C_RST"
    printf '  %s%s fork end4%s                %sswitch to end-4/dots-hyprland%s\n' "$C_ACC" "$me" "$C_RST" "$C_SUB" "$C_RST"
    printf '  %s%s branch dev%s               %shop branches on the active fork%s\n' "$C_ACC" "$me" "$C_RST" "$C_SUB" "$C_RST"
    printf '  %s%s switch -f mine -b main%s   %sboth at once%s\n' "$C_ACC" "$me" "$C_RST" "$C_SUB" "$C_RST"
    printf '  %s%s apply --local .%s          %sdeploy the checkout you stand in%s\n' "$C_ACC" "$me" "$C_RST" "$C_SUB" "$C_RST"
    printf '  %s%s deps add calendar%s        %sinstall one optional feature%s\n' "$C_ACC" "$me" "$C_RST" "$C_SUB" "$C_RST"
    printf '  %s%s helpers install%s          %sdownload (or build) every helper%s\n' "$C_ACC" "$me" "$C_RST" "$C_SUB" "$C_RST"
    printf '  %s%s helpers build ii_link%s    %scompile one helper here%s\n' "$C_ACC" "$me" "$C_RST" "$C_SUB" "$C_RST"
    printf '\n'
    printf '%sLog: %s%s\n' "$C_SUB" "$(tilde "$DEFAULT_LOG_FILE")" "$C_RST"
    printf '%sDocs: %shttps://ii.clsty.link%s\n\n' "$C_SUB" "$C_UL" "$C_RST"
}

#══════════════════════════════════════════════════════════════════════════════
# Argument parsing
#══════════════════════════════════════════════════════════════════════════════

ORIGINAL_ARGS=("$@")

arg_error() {
    ERR_REPORTED=true
    printf '%s%s %s%s\n' "$C_ERR" "$G_ERR" "$1" "$C_RST" >&2
    printf '%s  Run "%s help" for usage.%s\n' "$C_SUB" "$SCRIPT_SELF" "$C_RST" >&2
    exit 2
}

need_value() {
    [[ -n "${2:-}" ]] || arg_error "$1 requires a value"
}

parse_args() {
    local -a positional=()
    while (($# > 0)); do
        local arg="$1" val=""
        # --opt=value
        if [[ "$arg" == --*=* ]]; then
            val="${arg#*=}"
            arg="${arg%%=*}"
            set -- "$arg" "$val" "${@:2}"
        fi
        case "$1" in
            -f | --fork)
                need_value "$1" "${2:-}"
                OPT_FORK="$2"
                shift 2
                ;;
            -b | --branch)
                need_value "$1" "${2:-}"
                OPT_BRANCH="$2"
                shift 2
                ;;
            -l | --local)
                need_value "$1" "${2:-}"
                OPT_LOCAL="$2"
                shift 2
                ;;
            --ii-subdir)
                need_value "$1" "${2:-}"
                OPT_II_SUBDIR="$2"
                shift 2
                ;;
            --log-file)
                need_value "$1" "${2:-}"
                LOG_FILE="$2"
                shift 2
                ;;
            --add | --remove)
                need_value "$1" "${2:-}"
                DEPS_ACTION="${1#--}"
                DEPS_IDS="$2"
                shift 2
                ;;
            --list)
                DEPS_ACTION="list"
                shift
                ;;
            -v | --verbose)
                OPT_VERBOSE=true
                shift
                ;;
            -q | --quiet)
                OPT_QUIET=true
                shift
                ;;
            -y | --yes | --no-confirm | --noconfirm)
                OPT_ASSUME_YES=true
                shift
                ;;
            --no-backup)
                OPT_BACKUP=false
                shift
                ;;
            --backup)
                OPT_BACKUP=true
                shift
                ;;
            --keep-config | --preserve-config)
                OPT_KEEP_CONFIG=true
                shift
                ;;
            --reset-config)
                OPT_KEEP_CONFIG=false
                shift
                ;;
            --local-qml)
                OPT_LOCAL_QML=true
                shift
                ;;
            --no-local-qml)
                OPT_LOCAL_QML=false
                shift
                ;;
            --rebuild-quickshell)
                OPT_REBUILD_QS=true
                shift
                ;;
            --no-restart)
                OPT_RESTART=false
                shift
                ;;
            --force)
                OPT_FORCE=true
                shift
                ;;
            --hypr | --hypr-config)
                OPT_HYPR=true
                shift
                ;;
            --no-hypr | --no-hypr-config)
                OPT_HYPR=false
                shift
                ;;
            --skip-base-check | --force-install)
                OPT_SKIP_BASE_CHECK=true
                shift
                ;;
            --build-helpers)
                OPT_NATIVE=source
                shift
                ;;
            --prebuilt-helpers)
                OPT_NATIVE=prebuilt
                shift
                ;;
            --no-log)
                OPT_LOG=false
                shift
                ;;
            --ascii)
                OPT_ASCII=true
                shift
                ;;
            --no-color | --no-colour)
                OPT_NO_COLOR=true
                shift
                ;;
            --demo)
                COMMAND="demo"
                shift
                ;;
            -h | --help)
                COMMAND="help"
                shift
                ;;
            -V | --version)
                COMMAND="version"
                shift
                ;;
            # Legacy flag spellings, kept so old callers and muscle memory still work.
            --update)
                COMMAND="${COMMAND:-update}"
                shift
                ;;
            --switch)
                COMMAND="${COMMAND:-switch}"
                shift
                ;;
            --install)
                COMMAND="${COMMAND:-install}"
                shift
                ;;
            --apply)
                COMMAND="${COMMAND:-apply}"
                shift
                ;;
            --list-forks)
                COMMAND="list-forks"
                shift
                ;;
            --list-branches)
                COMMAND="list-branches"
                shift
                ;;
            --helpers)
                COMMAND="helpers"
                shift
                ;;
            --)
                shift
                PASSTHRU_ARGS+=("$@")
                break
                ;;
            -*)
                arg_error "Unknown option \"$1\""
                ;;
            *)
                positional+=("$1")
                shift
                ;;
        esac
    done

    [[ -n "$OPT_LOCAL" && -n "$OPT_FORK" ]] &&
        arg_error "--local and --fork name two different sources; pick one"

    # First positional is the command unless a legacy flag already chose one.
    if ((${#positional[@]} > 0)); then
        local first="${positional[0]}"
        case "$first" in
            apply | install | update | switch | fork | branch | list-forks | list-branches | \
                restart | run | doctor | deps | quickshell | helpers | remove-cli | hyprset | hyprmerge | help | version | demo)
                COMMAND="$first"
                positional=("${positional[@]:1}")
                ;;
        esac
    fi

    # Command-specific positionals.
    case "$COMMAND" in
        fork)
            [[ -n "${positional[0]:-}" ]] && OPT_FORK="${positional[0]}"
            [[ -n "${positional[1]:-}" ]] && OPT_BRANCH="${positional[1]}"
            [[ -n "$OPT_FORK" ]] || arg_error "fork requires <preset|url>"
            COMMAND="switch"
            ;;
        branch)
            [[ -n "${positional[0]:-}" ]] && OPT_BRANCH="${positional[0]}"
            [[ -n "$OPT_BRANCH" ]] || arg_error "branch requires <name>"
            COMMAND="switch"
            ;;
        list-branches)
            [[ -n "${positional[0]:-}" && -z "$OPT_FORK" ]] && OPT_FORK="${positional[0]}"
            ;;
        hyprset | hyprmerge)
            PASSTHRU_ARGS=("${positional[@]}" "${PASSTHRU_ARGS[@]+"${PASSTHRU_ARGS[@]}"}")
            ;;
        quickshell)
            if ((${#positional[@]} > 0)); then
                case "${positional[0]}" in
                    install | rebuild | restore | status) QS_ACTION="${positional[0]}" ;;
                    *) arg_error "quickshell takes install, rebuild, restore or status, not \"${positional[0]}\"" ;;
                esac
                ((${#positional[@]} == 1)) || arg_error "Unexpected argument \"${positional[1]}\""
            fi
            ;;
        helpers)
            case "${positional[0]:-}" in
                install | download | build) HELPERS_VERB="${positional[0]}" ;;
                *) arg_error "helpers takes install, download or build [name...]" ;;
            esac
            HELPERS_NAMES=("${positional[@]:1}")
            ;;
        deps)
            # `deps add phone calendar` reads as well as `deps --add phone,calendar`.
            if ((${#positional[@]} > 0)); then
                case "${positional[0]}" in
                    add | remove | list) DEPS_ACTION="${positional[0]}" ;;
                    *) arg_error "deps takes add, remove or list, not \"${positional[0]}\"" ;;
                esac
                local extra
                for extra in "${positional[@]:1}"; do DEPS_IDS+="${DEPS_IDS:+,}$extra"; done
            fi
            if [[ "$DEPS_ACTION" == add || "$DEPS_ACTION" == remove ]] && [[ -z "$DEPS_IDS" ]]; then
                arg_error "deps $DEPS_ACTION requires feature ids (see deps --list)"
            fi
            ;;
        *)
            if ((${#positional[@]} > 0)); then
                arg_error "Unexpected argument \"${positional[0]}\""
            fi
            ;;
    esac

    if [[ -n "$DEPS_ACTION" && "$COMMAND" != deps ]]; then
        arg_error "--add, --remove and --list belong to the deps command"
    fi
    return 0
}

#══════════════════════════════════════════════════════════════════════════════
# Main
#══════════════════════════════════════════════════════════════════════════════

main() {
    START_US="${HANDED_OVER:-$(ui_now_us)}"
    parse_args "$@"

    # Bare `ii-p3drovfx` is a CLI, not an installer: show the surface instead of acting.
    if [[ -z "$COMMAND" ]] && invoked_as_cli; then
        COMMAND="help"
    fi
    [[ -z "$COMMAND" ]] && COMMAND="apply"

    if [[ -n "$OPT_LOCAL" ]]; then
        case "$COMMAND" in
            apply | install | update | switch) ;;
            *) arg_error "--local applies to apply, install, update and switch" ;;
        esac
    fi

    ui_init
    [[ "$UI_TTY" == true && "$COMMAND" != "help" ]] && printf '\033[?25l'

    case "$COMMAND" in
        help)
            show_help
            exit 0
            ;;
        version)
            # There are no releases; what is deployed is the only version.
            local deployed_fork deployed_commit
            deployed_fork="$(read_state_file fork)"
            deployed_commit="$(read_state_file commit)"
            if [[ -n "$(read_state_file local)" ]]; then
                printf '%s %s\n' "$CLI_NAME" "$(deployed_label)"
            elif [[ -n "$deployed_commit" ]]; then
                printf '%s %s/%s @ %s\n' "$CLI_NAME" "${deployed_fork:-unknown}" \
                    "$(read_state_file branch)" "${deployed_commit:0:8}"
            else
                printf '%s (nothing deployed)\n' "$CLI_NAME"
            fi
            exit 0
            ;;
        demo)
            ui_demo
            exit 0
            ;;
        hyprset) cmd_hypr hyprset "${PASSTHRU_ARGS[@]+"${PASSTHRU_ARGS[@]}"}" ;;
        hyprmerge) cmd_hypr hyprmerge "${PASSTHRU_ARGS[@]+"${PASSTHRU_ARGS[@]}"}" ;;
    esac

    open_log

    # Only the mutating commands migrate legacy paths; listing and doctor must
    # never move anything just because you asked them a question.
    case "$COMMAND" in
        apply | install | update | switch | restart | run | remove-cli) migrate_legacy ;;
    esac

    case "$COMMAND" in
        restart | run)
            ui_banner "ii-p3drovfx" "restart"
            OPT_RESTART=true
            restart_quickshell
            ui_finish
            ;;
        remove-cli)
            ui_banner "ii-p3drovfx" "remove-cli"
            remove_cli
            ui_finish
            ;;
        doctor) cmd_doctor && ui_finish ;;
        deps) cmd_deps && ui_finish ;;
        quickshell) cmd_quickshell && ui_finish ;;
        helpers) cmd_helpers && ui_finish ;;
        list-forks) cmd_list_forks && ui_finish ;;
        list-branches) cmd_list_branches && ui_finish ;;
        apply | install | update | switch)
            if [[ "$OPT_REBUILD_QS" == true ]]; then
                rebuild_quickshell || exit 1
            elif [[ "$COMMAND" != "install" ]] && qt_mismatch; then
                if ui_confirm "Rebuild Quickshell from source to match your Qt?"; then
                    rebuild_quickshell || exit 1
                else
                    ui_note "Skipped. Crashes may persist until the ABI matches."
                fi
            fi
            case "$COMMAND" in
                apply) cmd_apply ;;
                install) cmd_install ;;
                update) cmd_update ;;
                switch) cmd_switch ;;
            esac
            ;;
        *)
            arg_error "Unknown command \"$COMMAND\""
            ;;
    esac
}

# Same line on purpose: an update rewrites this file while it runs, and bash
# would otherwise read the next command from the new file at the old offset.
main "$@"; exit
