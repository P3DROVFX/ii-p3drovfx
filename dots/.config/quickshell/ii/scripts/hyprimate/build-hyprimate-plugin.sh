#!/usr/bin/env bash
# Builds, installs, and safely manages the Hyprimate Hyprland physics & workspace plugin.
#
# Usage:
#   build-hyprimate-plugin.sh                       build and install to ~/.local
#   build-hyprimate-plugin.sh --build-and-activate  build, install, safely unload old copy, load & reload
#   build-hyprimate-plugin.sh --rebuild             alias for --build-and-activate
#   build-hyprimate-plugin.sh --update              sync to pinned upstream commit, rebuild & reload
#   build-hyprimate-plugin.sh --load                enable & load the built plugin (disables built-in wobble)
#   build-hyprimate-plugin.sh --unload              disable & unload Hyprimate (restores native animations)
#   build-hyprimate-plugin.sh --autoload            safe startup loader (no-op unless enabled & ABI matches)
#   build-hyprimate-plugin.sh --install-deps        install missing build dependencies
#   build-hyprimate-plugin.sh --sync-lua            atomically write config.lua from stdin
#   build-hyprimate-plugin.sh --write-meta          record current Hyprland ABI metadata
#   build-hyprimate-plugin.sh --disable-hyprpm      disable hyprpm's hyprimate copy to prevent dual-load
#   build-hyprimate-plugin.sh --status              human-readable status
#   build-hyprimate-plugin.sh --status-json         JSON status for Quickshell Settings UI
set -euo pipefail
unset LD_LIBRARY_PATH LD_PRELOAD

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd -P)"
II_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PATCH_DIR="$II_ROOT/integrations/hyprimate/patches"
UPSTREAM_REPO="https://github.com/JustinBacher/hyprimate.git"
UPSTREAM_REV="6830311243bb9f50ae8bd23c26694ca61424845a"

DEFAULT_CACHE_SRC="${XDG_CACHE_HOME:-$HOME/.cache}/quickshell-ii/hyprimate-build/src"
if [[ -n "${HYPRIMATE_SRC_DIR:-}" ]]; then
    SRC_DIR="$HYPRIMATE_SRC_DIR"
elif [[ -d "$HOME/.local/src/hyprimate/.git" ]]; then
    SRC_DIR="$HOME/.local/src/hyprimate"
else
    SRC_DIR="$DEFAULT_CACHE_SRC"
fi
BUILD_DIR="$SRC_DIR/build"

INSTALL_PREFIX="$HOME/.local"
DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/hyprimate"
II_STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/ii/hyprimate"
SO_PATH="$INSTALL_PREFIX/lib/hyprimate.so"
META_FILE="$II_STATE_DIR/meta.json"
LEGACY_META_FILE="$DATA_DIR/meta.json"
ENABLED_MARKER="$II_STATE_DIR/enabled"
LUA_CONFIG_FILE="$DATA_DIR/config.lua"
BUILD_COMPATIBILITY_ERROR=""

resolve_hyprland_env() {
    if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && hyprctl version -j >/dev/null 2>&1; then
        return 0
    fi
    if command -v hyprctl >/dev/null 2>&1; then
        local sig
        sig="$(hyprctl instances -j 2>/dev/null | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
    print(data[0]["instance"] if data else "")
except Exception:
    pass
' 2>/dev/null || true)"
        if [[ -n "$sig" ]]; then
            export HYPRLAND_INSTANCE_SIGNATURE="$sig"
        fi
    fi
}

running_hyprland_version() {
    command -v hyprctl >/dev/null 2>&1 || return 0
    hyprctl version -j 2>/dev/null | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
    v = (d.get("version") or d.get("tag") or "").strip()
    print(v.lstrip("v"))
except Exception:
    pass
' 2>/dev/null || true
}

check_hyprland_compatibility() {
    local version
    version="$(running_hyprland_version)"
    if [[ -z "$version" ]] && command -v pkg-config >/dev/null 2>&1; then
        version="$(pkg-config --modversion hyprland 2>/dev/null || true)"
        version="${version#v}"
    fi
    [[ -n "$version" ]] || return 0
    BUILD_COMPATIBILITY_ERROR="$(python3 - "$version" <<'PY'
import re, sys
v = sys.argv[1]
nums = [int(x) for x in re.findall(r"\d+", v)]
if len(nums) >= 2 and (nums[0], nums[1]) < (0, 57):
    print(f"Hyprland {v} is unsupported by Hyprimate. Minimum required version: 0.57.0.")
PY
)"
}

# Prioritize pkg-config paths matching the running Hyprland version (including hyprpm headers).
setup_pkg_config_path() {
    local run_ver resolved
    run_ver="$(running_hyprland_version)"
    resolved="$(python3 - "$run_ver" "${PKG_CONFIG_PATH:-}" "${XDG_CACHE_HOME:-$HOME/.cache}" <<'PY'
import glob, os, re, sys

run_ver, env_path, xdg_cache = sys.argv[1:4]
candidates = []

def add(p):
    if p and os.path.isdir(p) and p not in candidates:
        candidates.append(p)

for p in env_path.split(":"):
    add(p)

for p in (
    "/usr/share/pkgconfig",
    "/usr/lib64/pkgconfig",
    "/usr/lib/pkgconfig",
    "/usr/local/share/pkgconfig",
    "/usr/local/lib64/pkgconfig",
    "/usr/local/lib/pkgconfig",
):
    add(p)

for pattern in (
    os.path.join(xdg_cache, "hyprpm", "*", "headersRoot", "share", "pkgconfig"),
    os.path.join(xdg_cache, "hyprpm", "*", "headersRoot", "lib64", "pkgconfig"),
    os.path.join(xdg_cache, "hyprpm", "*", "headersRoot", "lib", "pkgconfig"),
    "/var/cache/hyprpm/*/headersRoot/share/pkgconfig",
    "/var/cache/hyprpm/*/headersRoot/lib64/pkgconfig",
    "/var/cache/hyprpm/*/headersRoot/lib/pkgconfig",
):
    for p in sorted(glob.glob(pattern)):
        add(p)

def pc_version(d):
    pc = os.path.join(d, "hyprland.pc")
    if not os.path.isfile(pc):
        return None
    try:
        with open(pc) as f:
            for line in f:
                if line.startswith("Version:"):
                    return line.split(":", 1)[1].strip().lstrip("v")
    except Exception:
        return ""
    return ""

def ver_key(v):
    nums = [int(x) for x in re.findall(r"\d+", v or "")]
    return tuple(nums) if nums else (0,)

exact, other_hl, non_hl = [], [], []
for d in candidates:
    v = pc_version(d)
    if v is None:
        non_hl.append(d)
    elif run_ver and (v == run_ver or v.startswith(run_ver + "-") or run_ver.startswith(v + "-")):
        exact.append(d)
    else:
        other_hl.append((ver_key(v), d))

other_hl.sort(key=lambda item: item[0], reverse=True)
print(":".join(exact + non_hl + [d for _, d in other_hl]))
PY
)"
    if [[ -n "$resolved" ]]; then
        export PKG_CONFIG_PATH="$resolved"
    fi
}

distro_family() {
    local id="" like=""
    if [[ -r /etc/os-release ]]; then
        id="$(. /etc/os-release; echo "${ID:-}")"
        like="$(. /etc/os-release; echo "${ID_LIKE:-}")"
    fi
    local ids=" ${id,,} ${like,,} "
    if [[ -e /run/ostree-booted ]]; then echo fedora-atomic
    elif [[ "$ids" == *" arch "* || -e /etc/arch-release ]]; then echo arch
    elif [[ "$ids" == *" fedora "* ]]; then echo fedora
    elif [[ "$ids" == *" debian "* || "$ids" == *" ubuntu "* ]]; then echo debian
    elif [[ "$ids" == *opensuse* || "$ids" == *" suse "* ]]; then echo opensuse
    elif [[ "$ids" == *" gentoo "* ]]; then echo gentoo
    else echo other
    fi
}

resolve_hyprland_env
setup_pkg_config_path
check_hyprland_compatibility
DISTRO="$(distro_family)"

dep_package() {
    local key="$1" family="$2"
    case "$family" in
        fedora|fedora-atomic)
            case "$key" in
                git) echo git ;; cmake) echo cmake ;; ninja) echo ninja-build ;;
                cxx) echo gcc-c++ ;; pkgconfig) echo pkgconf-pkg-config ;;
                lua55) echo lua-devel ;; egl) echo libglvnd-devel ;;
                glesv2) echo libglvnd-devel ;; hyprland) echo hyprland-devel ;;
            esac ;;
        arch)
            case "$key" in
                git) echo git ;; cmake) echo cmake ;; ninja) echo ninja ;;
                cxx) echo gcc ;; pkgconfig) echo pkgconf ;;
                lua55) echo lua ;; egl) echo libglvnd ;;
                glesv2) echo libglvnd ;; hyprland) echo hyprland ;;
            esac ;;
        debian)
            case "$key" in
                git) echo git ;; cmake) echo cmake ;; ninja) echo ninja-build ;;
                cxx) echo g++ ;; pkgconfig) echo pkg-config ;;
                lua55) echo liblua5.5-dev ;; egl) echo libegl-dev ;;
                glesv2) echo libgles-dev ;; hyprland) echo hyprland-dev ;;
            esac ;;
        opensuse)
            case "$key" in
                git) echo git ;; cmake) echo cmake ;; ninja) echo ninja ;;
                cxx) echo gcc-c++ ;; pkgconfig) echo pkg-config ;;
                lua55) echo lua55-devel ;; egl) echo Mesa-libEGL-devel ;;
                glesv2) echo Mesa-libGLESv3-devel ;; hyprland) echo hyprland-devel ;;
            esac ;;
        gentoo)
            case "$key" in
                git) echo dev-vcs/git ;; cmake) echo dev-build/cmake ;; ninja) echo dev-build/ninja ;;
                cxx) echo sys-devel/gcc ;; pkgconfig) echo virtual/pkgconfig ;;
                lua55) echo dev-lang/lua ;; egl) echo media-libs/libglvnd ;;
                glesv2) echo media-libs/libglvnd ;; hyprland) echo gui-wm/hyprland ;;
            esac ;;
    esac
}

dep_label() {
    case "$1" in
        git) echo "Git" ;;
        cmake) echo "CMake (>= 3.25)" ;;
        ninja) echo "Ninja" ;;
        cxx) echo "C++26 compiler (GCC 16+ or Clang 19+)" ;;
        pkgconfig) echo "pkg-config" ;;
        lua55) echo "Lua $HOST_LUA development headers" ;;
        egl) echo "EGL development headers" ;;
        glesv2) echo "OpenGL ES 3.0 development headers (glesv2)" ;;
        hyprland) echo "Hyprland plugin headers (>= 0.57, hyprpm update or hyprland-devel)" ;;
    esac
}

# Lua series (e.g. 5.4) the installed Hyprland links; the plugin shares its lua_State,
# so it must be built against the same one. Falls back to upstream's 5.5.
host_lua_series() {
    local bin series=""
    bin="$(command -v Hyprland 2>/dev/null || true)"
    if [[ -n "$bin" ]]; then
        series="$(ldd "$bin" 2>/dev/null | sed -nE 's/^[[:space:]]*liblua[^ ]*(5\.[0-9]+).*/\1/p' | head -n1 || true)"
    fi
    echo "${series:-5.5}"
}
HOST_LUA="$(host_lua_series)"

lua55_present() {
    command -v pkg-config >/dev/null 2>&1 || return 1
    local name ver
    for name in lua55 lua5.5 lua-55 lua-5.5 lua; do
        if pkg-config --exists "$name" 2>/dev/null; then
            ver="$(pkg-config --modversion "$name" 2>/dev/null || true)"
            # CMake takes the first of these names that exists, so only that one counts.
            [[ "$ver" == "$HOST_LUA" || "$ver" == "$HOST_LUA".* ]]
            return
        fi
    done
    return 1
}

dep_present() {
    case "$1" in
        git) command -v git >/dev/null 2>&1 ;;
        cmake) command -v cmake >/dev/null 2>&1 ;;
        ninja) command -v ninja >/dev/null 2>&1 ;;
        cxx) command -v g++ >/dev/null 2>&1 || command -v c++ >/dev/null 2>&1 ;;
        pkgconfig) command -v pkg-config >/dev/null 2>&1 ;;
        lua55) lua55_present ;;
        egl) command -v pkg-config >/dev/null 2>&1 && pkg-config --exists egl 2>/dev/null ;;
        glesv2) command -v pkg-config >/dev/null 2>&1 && pkg-config --exists glesv2 2>/dev/null ;;
        hyprland)
            command -v pkg-config >/dev/null 2>&1 && pkg-config --exists hyprland 2>/dev/null || return 1
            local run_ver pc_ver
            run_ver="$(running_hyprland_version)"
            pc_ver="$(pkg-config --modversion hyprland 2>/dev/null | sed 's/^v//')"
            if [[ -n "$run_ver" && -n "$pc_ver" ]]; then
                [[ "$pc_ver" == "$run_ver" || "$pc_ver" == "$run_ver"-* || "$run_ver" == "$pc_ver"-* ]] || return 1
            fi
            ;;
    esac
}

DEP_KEYS=(git cmake ninja cxx pkgconfig lua55 egl glesv2 hyprland)
missing_keys() {
    local key
    for key in "${DEP_KEYS[@]}"; do
        dep_present "$key" || echo "$key"
    done
}

install_command() {
    local packages=() seen="" need_hyprpm=0 key pkg
    for key in "$@"; do
        if [[ "$key" == "hyprland" ]] && command -v hyprpm >/dev/null 2>&1; then
            need_hyprpm=1
            continue
        fi
        pkg="$(dep_package "$key" "$DISTRO")"
        if [[ -n "$pkg" && " $seen " != *" $pkg "* ]]; then
            packages+=("$pkg")
            seen="$seen $pkg"
        fi
    done
    local cmds=()
    if (( ${#packages[@]} )); then
        case "$DISTRO" in
            arch) cmds+=("sudo pacman -S --needed ${packages[*]}") ;;
            fedora) cmds+=("sudo dnf install -y ${packages[*]}") ;;
            fedora-atomic) cmds+=("rpm-ostree install ${packages[*]}") ;;
            debian) cmds+=("sudo apt install -y ${packages[*]}") ;;
            opensuse) cmds+=("sudo zypper install -y ${packages[*]}") ;;
            gentoo) cmds+=("sudo emerge --ask --noreplace ${packages[*]}") ;;
        esac
    fi
    if (( need_hyprpm )); then
        cmds+=("hyprpm update")
    fi
    local IFS=" && "
    echo "${cmds[*]:-}"
}

hyprland_version_field() {
    local field="$1"
    command -v hyprctl >/dev/null 2>&1 || return 0
    hyprctl version -j 2>/dev/null | python3 -c '
import json, sys
field = sys.argv[1]
try:
    print((json.load(sys.stdin).get(field) or "").strip())
except Exception:
    pass
' "$field" 2>/dev/null || true
}

active_meta_file() {
    if [[ -f "$META_FILE" ]]; then
        echo "$META_FILE"
    elif [[ -f "$LEGACY_META_FILE" ]]; then
        echo "$LEGACY_META_FILE"
    else
        echo "$META_FILE"
    fi
}

meta_field() {
    local field="$1" mf
    mf="$(active_meta_file)"
    [[ -f "$mf" ]] || return 0
    python3 -c '
import json, sys
path, field = sys.argv[1:3]
try:
    with open(path) as f:
        print((json.load(f).get(field) or "").strip())
except Exception:
    pass
' "$mf" "$field" 2>/dev/null || true
}

write_meta() {
    local hl_ver hl_abi
    hl_ver="$(hyprland_version_field version)"
    hl_abi="$(hyprland_version_field abiHash)"
    mkdir -p "$II_STATE_DIR"
    python3 - "$META_FILE" "$hl_ver" "$hl_abi" "$SO_PATH" <<'PY'
import json, sys, time
meta_file, hl_ver, hl_abi, so_path = sys.argv[1:5]
with open(meta_file, "w") as f:
    json.dump({
        "hyprlandVersion": hl_ver,
        "hyprlandAbi": hl_abi,
        "soPath": so_path,
        "builtAt": int(time.time()),
    }, f, indent=2)
    f.write("\n")
PY
}

notify_user() {
    local msg="$1"
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -u normal -a "Hyprimate" "Hyprimate" "$msg" >/dev/null 2>&1 || true
    elif command -v hyprctl >/dev/null 2>&1; then
        hyprctl notify 2 8000 "rgb(ffaa33)" "[hyprimate] $msg" >/dev/null 2>&1 || true
    fi
}

find_loaded_hyprimate_paths() {
    python3 - <<'PY'
import json, os, subprocess
pids = set()
try:
    out = subprocess.check_output(["hyprctl", "instances", "-j"], text=True, stderr=subprocess.DEVNULL)
    for inst in json.loads(out):
        if inst.get("pid"):
            pids.add(int(inst["pid"]))
except Exception:
    pass
if not pids:
    try:
        for p in subprocess.check_output(["pgrep", "-x", "Hyprland"], text=True).split():
            pids.add(int(p))
    except Exception:
        pass
seen = []
for pid in pids:
    maps = f"/proc/{pid}/maps"
    if not os.path.exists(maps):
        continue
    try:
        with open(maps) as f:
            for line in f:
                parts = line.strip().split(None, 5)
                if len(parts) < 6:
                    continue
                path = parts[5]
                base = os.path.basename(path)
                if base.startswith("hyprimate") and ".so" in base:
                    clean = path.replace(" (deleted)", "")
                    if clean not in seen:
                        seen.append(clean)
    except Exception:
        pass
for p in seen:
    print(p)
PY
}

unload_any_loaded_hyprimate() {
    local path
    while IFS= read -r path; do
        [[ -n "$path" ]] || continue
        echo "Unloading existing Hyprimate: $path"
        hyprctl plugin unload "$path" >/dev/null 2>&1 || true
    done < <(find_loaded_hyprimate_paths)
}

is_loaded() {
    hyprctl plugin list 2>/dev/null | grep -qiE 'Plugin hyprimate\b|hyprimate\.so'
}

check_abi() {
    local cur_abi built_abi
    cur_abi="$(hyprland_version_field abiHash)"
    built_abi="$(meta_field hyprlandAbi)"
    if [[ -n "$cur_abi" && -n "$built_abi" && "$cur_abi" != "$built_abi" ]]; then
        return 1
    fi
    return 0
}

detect_hyprpm_conflict() {
    command -v hyprpm >/dev/null 2>&1 || return 1
    hyprpm list 2>/dev/null | python3 -c '
import sys
txt = sys.stdin.read()
in_hm = False
for line in txt.splitlines():
    low = line.lower()
    if "hyprimate" in low:
        in_hm = True
    elif "repository " in low and "hyprimate" not in low:
        in_hm = False
    if in_hm and "enabled:" in low and "true" in low:
        sys.exit(0)
sys.exit(1)
'
}

acquire_lock() {
    command -v flock >/dev/null 2>&1 || return 0
    mkdir -p "$II_STATE_DIR"
    exec 9>"$II_STATE_DIR/.lock"
    flock -x 9
}

get_wobble_enabled() {
    hyprctl getoption decoration:wobble:enabled -j 2>/dev/null | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
    val = d.get("bool")
    if val is None:
        val = d.get("int")
    if val is not None:
        print("true" if bool(val) else "false")
except Exception:
    pass
' 2>/dev/null || true
}

set_wobble_enabled() {
    local enabled="$1"
    hyprctl eval "hl.config({ decoration = { wobble = { enabled = $enabled } } })" >/dev/null 2>&1 || true
}

apply_lua_config() {
    if [[ ! -f "$LUA_CONFIG_FILE" ]]; then
        # Nothing saved yet: both toggles are off, but the plugin's own default is on.
        hyprctl eval "hl.config({ plugin = { hyprimate = { window = { enabled = false }, workspace = { enabled = false } } } })" >/dev/null 2>&1 || true
        return 0
    fi
    local expr
    expr="$(python3 -c 'import json, sys; print(f"local ok, err = pcall(dofile, {json.dumps(sys.argv[1])}); if not ok then error(err) end")' "$LUA_CONFIG_FILE" 2>/dev/null || true)"
    if [[ -n "$expr" ]]; then
        hyprctl eval "$expr" >/dev/null 2>&1 || true
    fi
}

cmd_load() {
    local mode="${1:-load}"
    resolve_hyprland_env
    command -v hyprctl >/dev/null 2>&1 || return 0

    if [[ "$mode" == "autoload" ]]; then
        [[ -f "$ENABLED_MARKER" ]] || return 0
    fi

    acquire_lock

    if is_loaded; then
        if [[ "$mode" != "autoload" ]]; then
            mkdir -p "$II_STATE_DIR"
            touch "$ENABLED_MARKER"
        fi
        return 0
    fi

    if [[ ! -f "$SO_PATH" ]]; then
        if [[ "$mode" == "autoload" ]]; then
            return 0
        fi
        echo "Installed plugin not found at $SO_PATH. Build it first." >&2
        return 1
    fi

    if ! check_abi; then
        local msg="Hyprland ABI changed; rebuild Hyprimate from Settings -> Windows -> Hyprimate Physics."
        notify_user "$msg"
        echo "$msg" >&2
        if [[ "$mode" == "autoload" ]]; then
            return 0
        fi
        return 2
    fi

    if [[ "$mode" != "autoload" ]]; then
        mkdir -p "$II_STATE_DIR"
        touch "$ENABLED_MARKER"
    fi

    # Hyprimate refuses to initialize if Hyprland's built-in wobble is enabled.
    # Remember the prior value so we can restore it if loading fails.
    local prev_wobble
    prev_wobble="$(get_wobble_enabled)"
    set_wobble_enabled false

    local load_rc=0
    if [[ "$mode" == "autoload" ]]; then
        hyprctl plugin load "$SO_PATH" >/dev/null 2>&1 || load_rc=$?
    else
        hyprctl plugin load "$SO_PATH" || load_rc=$?
    fi

    if (( load_rc != 0 )) || ! is_loaded; then
        if [[ "$prev_wobble" == "true" ]]; then
            set_wobble_enabled true
        fi
        if [[ "$mode" == "autoload" ]]; then
            return 0
        fi
        return "${load_rc:-1}"
    fi

    # Apply saved plugin settings directly instead of forcing a full `hyprctl reload`.
    apply_lua_config
}

cmd_unload() {
    resolve_hyprland_env
    acquire_lock
    local was_loaded=0
    if is_loaded; then
        was_loaded=1
    fi
    rm -f "$ENABLED_MARKER"
    unload_any_loaded_hyprimate
    if is_loaded; then
        hyprctl plugin unload "$SO_PATH" >/dev/null 2>&1 || true
    fi
    if (( was_loaded )) && command -v hyprctl >/dev/null 2>&1; then
        hyprctl reload >/dev/null 2>&1 || true
    fi
}

cmd_build() {
    local do_update="${1:-false}"
    resolve_hyprland_env

    mapfile -t missing < <(missing_keys)
    if (( ${#missing[@]} )); then
        echo "Missing build dependencies:" >&2
        for k in "${missing[@]}"; do echo "  - $(dep_label "$k")" >&2; done
        local cmd
        cmd="$(install_command "${missing[@]}")"
        [[ -n "$cmd" ]] && echo "Install with: $cmd" >&2
        return 1
    fi

    echo "[1/4] Preparing Hyprimate source (pinned: ${UPSTREAM_REV:0:12})..."
    if [[ ! -d "$SRC_DIR/.git" ]]; then
        mkdir -p "$SRC_DIR"
        git init "$SRC_DIR" >/dev/null
        git -C "$SRC_DIR" remote add origin "$UPSTREAM_REPO"
    else
        if git -C "$SRC_DIR" remote get-url origin >/dev/null 2>&1; then
            git -C "$SRC_DIR" remote set-url origin "$UPSTREAM_REPO"
        else
            git -C "$SRC_DIR" remote add origin "$UPSTREAM_REPO"
        fi
        # Keep cached build/ and downloaded SDKs intact while resetting tracked files for clean patching.
        git -C "$SRC_DIR" checkout -- .
    fi

    local current_rev
    current_rev="$(git -C "$SRC_DIR" rev-parse HEAD 2>/dev/null || true)"
    if [[ "$current_rev" != "$UPSTREAM_REV" || "$do_update" == "true" ]]; then
        git -C "$SRC_DIR" fetch --depth 1 origin "$UPSTREAM_REV"
        git -C "$SRC_DIR" checkout --detach FETCH_HEAD
    fi

    local actual_rev
    actual_rev="$(git -C "$SRC_DIR" rev-parse HEAD)"
    if [[ "$actual_rev" != "$UPSTREAM_REV" ]]; then
        echo "Upstream checkout mismatch: expected $UPSTREAM_REV, got $actual_rev" >&2
        return 1
    fi

    if [[ -d "$PATCH_DIR" ]]; then
        local patch
        for patch in "$PATCH_DIR"/*.patch; do
            [[ -f "$patch" ]] || continue
            echo "Applying patch: $(basename "$patch")"
            git -C "$SRC_DIR" apply "$patch"
        done
    fi

    echo "[2/4] Configuring Hyprimate with CMake (headers: $(pkg-config --modversion hyprland 2>/dev/null || echo unknown))..."
    cmake -S "$SRC_DIR" -B "$BUILD_DIR" -G Ninja \
        -DCMAKE_BUILD_TYPE=RelWithDebInfo \
        -DBUILD_TESTING=OFF \
        -DHYPRIMATE_COMPOSITORS=hyprland \
        -DCMAKE_INSTALL_PREFIX="$INSTALL_PREFIX" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_INSTALL_DATADIR="${XDG_DATA_HOME:-$HOME/.local/share}" \
        -DCMAKE_BUILD_RPATH="$INSTALL_PREFIX/lib/wasmtime"

    echo "[3/4] Compiling Hyprimate plugin & shader assets..."
    cmake --build "$BUILD_DIR" --target hyprimate

    echo "[4/4] Installing plugin binaries & assets to $INSTALL_PREFIX..."
    unload_any_loaded_hyprimate
    if is_loaded; then
        hyprctl plugin unload "$SO_PATH" >/dev/null 2>&1 || true
        sleep 0.15
    fi

    cmake --install "$BUILD_DIR"
    write_meta
    echo "Build complete: $SO_PATH"
}

cmd_sync_lua() {
    mkdir -p "$DATA_DIR"
    local tmp
    tmp="$(mktemp "$DATA_DIR/.config.lua.XXXXXX")"
    cat > "$tmp"
    mv "$tmp" "$LUA_CONFIG_FILE"
}

cmd_status() {
    resolve_hyprland_env
    local installed="no" loaded="no" enabled="no" abi_ok="unknown"
    [[ -f "$SO_PATH" ]] && installed="yes ($SO_PATH)"
    [[ -f "$ENABLED_MARKER" ]] && enabled="yes"
    if is_loaded; then
        loaded="yes"
    fi
    local cur_abi built_abi
    cur_abi="$(hyprland_version_field abiHash)"
    built_abi="$(meta_field hyprlandAbi)"
    if [[ -n "$cur_abi" && -n "$built_abi" ]]; then
        if [[ "$cur_abi" == "$built_abi" ]]; then
            abi_ok="match (${cur_abi:0:12})"
        else
            abi_ok="MISMATCH (built=${built_abi:0:12}, running=${cur_abi:0:12})"
        fi
    fi
    printf 'Installed : %s\n' "$installed"
    printf 'Enabled   : %s\n' "$enabled"
    printf 'Loaded    : %s\n' "$loaded"
    printf 'ABI       : %s\n' "$abi_ok"
    if [[ "$loaded" == "yes" ]]; then
        printf 'Window    : %s\n' "$(hyprctl getoption plugin:hyprimate:window:style 2>/dev/null | awk '/^str:/ {print $2}')"
        printf 'Workspace : %s (enabled=%s)\n' \
            "$(hyprctl getoption plugin:hyprimate:workspace:style 2>/dev/null | awk '/^str:/ {print $2}')" \
            "$(hyprctl getoption plugin:hyprimate:workspace:enabled 2>/dev/null | awk '/^(bool|int):/ {print $2}')"
    fi
}

cmd_status_json() {
    resolve_hyprland_env
    local labels_json="[]" inst_cmd=""
    if [[ -n "$BUILD_COMPATIBILITY_ERROR" ]]; then
        labels_json="$(python3 -c 'import json, sys; print(json.dumps(sys.argv[1:]))' "$BUILD_COMPATIBILITY_ERROR")"
    else
        mapfile -t missing < <(missing_keys)
        if (( ${#missing[@]} )); then
            inst_cmd="$(install_command "${missing[@]}")"
            labels_json="$(python3 - "${missing[@]}" <<'PY'
import json, sys
labels = {
    "git": "Git",
    "cmake": "CMake (>= 3.25)",
    "ninja": "Ninja",
    "cxx": "C++26 compiler (GCC 16+ or Clang 19+)",
    "pkgconfig": "pkg-config",
    "lua55": "Lua development headers matching Hyprland",
    "egl": "EGL development headers",
    "glesv2": "OpenGL ES 3.0 development headers (glesv2)",
    "hyprland": "Hyprland plugin headers (>= 0.57, hyprpm update or hyprland-devel)",
}
print(json.dumps([labels.get(k, k) for k in sys.argv[1:]]))
PY
)"
        fi
    fi

    local hyprpm_conflict="false"
    detect_hyprpm_conflict && hyprpm_conflict="true"
    local mf
    mf="$(active_meta_file)"

    python3 - "$DISTRO" "$labels_json" "$inst_cmd" "$BUILD_COMPATIBILITY_ERROR" "$SO_PATH" "$mf" "$ENABLED_MARKER" "$hyprpm_conflict" "$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")" <<'PY'
import json, os, subprocess, sys

distro, labels_json, inst_cmd, compat_err, so_path, meta_file, enabled_marker, hyprpm_conflict, script_path = sys.argv[1:10]
missing = json.loads(labels_json)

hl_ver = ""
cur_abi = ""
try:
    raw = subprocess.check_output(["hyprctl", "version", "-j"], text=True, stderr=subprocess.DEVNULL)
    info = json.loads(raw)
    hl_ver = (info.get("version") or info.get("tag") or "").lstrip("v").strip()
    cur_abi = (info.get("abiHash") or "").strip()
except Exception:
    pass

meta = {}
if os.path.isfile(meta_file):
    try:
        with open(meta_file) as f:
            meta = json.load(f)
    except Exception:
        meta = {}

built = os.path.isfile(so_path)
built_abi = (meta.get("hyprlandAbi") or "").strip() if built else ""
abi_match = bool(built and cur_abi and (not built_abi or built_abi == cur_abi))

loaded = False
loaded_version = ""
try:
    plist = subprocess.check_output(["hyprctl", "plugin", "list"], text=True, stderr=subprocess.DEVNULL)
    in_hp = False
    for line in plist.splitlines():
        if line.startswith("Plugin "):
            in_hp = ("hyprimate" in line.lower())
            if in_hp:
                loaded = True
        elif in_hp and "Version:" in line:
            loaded_version = line.split("Version:", 1)[1].strip()
except Exception:
    pass

def get_opt(name):
    try:
        out = subprocess.check_output(["hyprctl", "getoption", name], text=True, stderr=subprocess.DEVNULL)
        for line in out.splitlines():
            if line.startswith(("str:", "bool:", "int:", "float:")):
                return line.split(":", 1)[1].strip()
    except Exception:
        pass
    return ""

print(json.dumps({
    "distro": distro,
    "missing": missing,
    "installCommand": inst_cmd,
    "compatibilityError": compat_err,
    "hyprlandVersion": hl_ver,
    "hyprlandAbi": cur_abi,
    "built": built,
    "soPath": so_path,
    "abiMatch": abi_match,
    "needsRebuild": bool(built and cur_abi and built_abi and built_abi != cur_abi),
    "enabled": os.path.isfile(enabled_marker),
    "loaded": loaded,
    "loadedVersion": loaded_version,
    "hyprpmConflict": hyprpm_conflict == "true",
    "windowStyle": get_opt("plugin:hyprimate:window:style") if loaded else "",
    "workspaceStyle": get_opt("plugin:hyprimate:workspace:style") if loaded else "",
    "workspaceEnabled": get_opt("plugin:hyprimate:workspace:enabled") in ("true", "1") if loaded else False,
    "buildScript": script_path,
}))
PY
}

case "${1:-}" in
    ""|--build-and-activate|--rebuild|--update|--install-deps)
        if [[ -n "$BUILD_COMPATIBILITY_ERROR" ]]; then
            printf '%s\n' "$BUILD_COMPATIBILITY_ERROR" >&2
            exit 2
        fi
        ;;
esac

case "${1:-}" in
    "")
        cmd_build false
        ;;
    --autoload)
        cmd_load autoload
        ;;
    --load)
        cmd_load load
        ;;
    --unload)
        cmd_unload
        ;;
    --build-and-activate|--rebuild)
        cmd_build false
        cmd_load load
        ;;
    --update)
        cmd_build true
        cmd_load load
        ;;
    --install-deps)
        mapfile -t missing < <(missing_keys)
        if (( ! ${#missing[@]} )); then
            echo "All build dependencies are already installed."
            exit 0
        fi
        cmd="$(install_command "${missing[@]}")"
        if [[ -z "$cmd" ]]; then
            echo "Could not determine install command for distro '$DISTRO'. Missing: ${missing[*]}" >&2
            exit 1
        fi
        echo "Running: $cmd"
        eval "$cmd"
        ;;
    --write-meta)
        resolve_hyprland_env
        write_meta
        ;;
    --sync-lua)
        cmd_sync_lua
        ;;
    --disable-hyprpm)
        if command -v hyprpm >/dev/null 2>&1; then
            hyprpm disable hyprimate || true
        fi
        ;;
    --status-json)
        cmd_status_json
        ;;
    --status)
        cmd_status
        ;;
    *)
        echo "Unknown option: $1" >&2
        exit 2
        ;;
esac
