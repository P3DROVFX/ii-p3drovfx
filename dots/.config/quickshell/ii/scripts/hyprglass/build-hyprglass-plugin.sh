#!/usr/bin/env bash
# Builds, installs, and safely manages the ii-patched Hyprglass plugin
# (Figma-calibrated Liquid Glass for Hyprland layer surfaces and app windows).
#
#   build-hyprglass-plugin.sh                       build and install to ~/.local/share/ii/hyprglass
#   build-hyprglass-plugin.sh --build-and-activate  build, install, safely unload old copy, load & reload
#   build-hyprglass-plugin.sh --load                enable & safely hot-load the built plugin
#   build-hyprglass-plugin.sh --unload              disable & unload ii's plugin (restores native blur)
#   build-hyprglass-plugin.sh --autoload            safe startup loader (no-op if disabled/loaded/ABI mismatch)
#   build-hyprglass-plugin.sh --disable-hyprpm      disable upstream hyprpm hyprglass to prevent dual-load
#   build-hyprglass-plugin.sh --status              JSON status for Settings UI
#   build-hyprglass-plugin.sh --install-deps        install missing build dependencies (sudo / hyprpm)
set -euo pipefail
unset LD_LIBRARY_PATH LD_PRELOAD

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd -P)"
II_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PATCH_DIR="$II_ROOT/integrations/hyprglass/patches"
PATCH_FILE="$PATCH_DIR/0001-smooth-contour-lens.patch"
PANELS_LUA="$II_ROOT/integrations/hyprglass/panels.lua"

UPSTREAM_REPO="https://github.com/hyprnux/hyprglass.git"
UPSTREAM_COMMIT="7fc328064c63d9fbaaac8d8204eadf85dcdeae19"
II_VERSION="0.11.0-ii.15"
BUILD_COMPATIBILITY_ERROR=""

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/quickshell-ii/hyprglass-build"
SRC_DIR="$CACHE_DIR/src"
INSTALL_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/ii/hyprglass"
META_FILE="$INSTALL_DIR/meta.json"
ENABLED_MARKER="$INSTALL_DIR/enabled"

# Ensure hyprctl talks to the active Hyprland instance even from detached scripts.
resolve_hyprland_env() {
    if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && hyprctl version -j >/dev/null 2>&1; then
        return 0
    fi
    if command -v hyprctl >/dev/null 2>&1; then
        local sig
        sig="$(hyprctl instances -j 2>/dev/null | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin)
    print(d[0]["instance"] if d else "")
except Exception:
    pass' 2>/dev/null || true)"
        if [[ -n "$sig" ]]; then
            export HYPRLAND_INSTANCE_SIGNATURE="$sig"
        fi
    fi
}

# Discover Hyprland pkg-config files, prioritizing headers whose version matches
# the currently running Hyprland instance over stale hyprpm/system caches.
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

select_build_profile() {
    local version
    version="$(running_hyprland_version)"
    if [[ -z "$version" ]] && command -v pkg-config >/dev/null 2>&1; then
        version="$(pkg-config --modversion hyprland 2>/dev/null || true)"
        version="${version#v}"
    fi
    case "$version" in
        ""|0.56|0.56.*) ;;
        0.57.[012]|0.57.[012]-*)
            UPSTREAM_COMMIT="56714382e7ee6a46826bc8586f6d68b662c60c8a"
            PATCH_FILE="$PATCH_DIR/0001-smooth-contour-lens-hyprland-0.57.patch"
            II_VERSION="1.2.0-ii.15"
            ;;
        *) BUILD_COMPATIBILITY_ERROR="Hyprland $version is unsupported by ii Hyprglass. Supported releases: 0.56.x and 0.57.0–0.57.2." ;;
    esac
}

setup_pkg_config_path() {
    local run_ver
    run_ver="$(running_hyprland_version)"
    local resolved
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
ordered = exact + non_hl + [d for _, d in other_hl]
print(":".join(ordered))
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
select_build_profile
DISTRO="$(distro_family)"

dep_package() {
    local key="$1" family="$2"
    case "$family" in
        fedora|fedora-atomic)
            case "$key" in
                git) echo git ;; make) echo make ;; cxx) echo gcc-c++ ;;
                pkgconfig) echo pkgconf-pkg-config ;; wayland) echo wayland-devel ;;
                pixman) echo pixman-devel ;; drm) echo libdrm-devel ;;
                hyprland) echo hyprland-devel ;;
            esac ;;
        arch)
            case "$key" in
                git) echo git ;; make) echo make ;; cxx) echo gcc ;;
                pkgconfig) echo pkgconf ;; wayland) echo wayland ;;
                pixman) echo pixman ;; drm) echo libdrm ;;
                hyprland) echo hyprland ;;
            esac ;;
        debian)
            case "$key" in
                git) echo git ;; make) echo make ;; cxx) echo g++ ;;
                pkgconfig) echo pkg-config ;; wayland) echo libwayland-dev ;;
                pixman) echo libpixman-1-dev ;; drm) echo libdrm-dev ;;
                hyprland) echo hyprland-dev ;;
            esac ;;
        opensuse)
            case "$key" in
                git) echo git ;; make) echo make ;; cxx) echo gcc-c++ ;;
                pkgconfig) echo pkg-config ;; wayland) echo wayland-devel ;;
                pixman) echo pixman-devel ;; drm) echo libdrm-devel ;;
                hyprland) echo hyprland-devel ;;
            esac ;;
        gentoo)
            case "$key" in
                git) echo dev-vcs/git ;; make) echo sys-devel/make ;; cxx) echo sys-devel/gcc ;;
                pkgconfig) echo virtual/pkgconfig ;; wayland) echo dev-libs/wayland ;;
                pixman) echo x11-libs/pixman ;; drm) echo x11-libs/libdrm ;;
                hyprland) echo gui-wm/hyprland ;;
            esac ;;
    esac
}

dep_label() {
    case "$1" in
        git) echo "Git" ;;
        make) echo "GNU Make" ;;
        cxx) echo "C++23 compiler (g++)" ;;
        pkgconfig) echo "pkg-config" ;;
        wayland) echo "wayland-scanner & wayland-server headers" ;;
        pixman) echo "pixman-1 development headers" ;;
        drm) echo "libdrm development headers" ;;
        hyprland) echo "Hyprland plugin headers (hyprpm update or hyprland-devel)" ;;
    esac
}

dep_present() {
    case "$1" in
        git) command -v git >/dev/null ;;
        make) command -v make >/dev/null ;;
        cxx) command -v g++ >/dev/null || command -v c++ >/dev/null ;;
        pkgconfig) command -v pkg-config >/dev/null ;;
        wayland) command -v wayland-scanner >/dev/null && pkg-config --exists wayland-server 2>/dev/null ;;
        pixman) pkg-config --exists pixman-1 2>/dev/null ;;
        drm) pkg-config --exists libdrm 2>/dev/null ;;
        hyprland)
            pkg-config --exists hyprland 2>/dev/null || return 1
            local run_ver pc_ver
            run_ver="$(running_hyprland_version)"
            pc_ver="$(pkg-config --modversion hyprland 2>/dev/null | sed 's/^v//')"
            if [[ -n "$run_ver" && -n "$pc_ver" ]]; then
                [[ "$pc_ver" == "$run_ver" || "$pc_ver" == "$run_ver"-* || "$run_ver" == "$pc_ver"-* ]] || return 1
            fi
            ;;
    esac
}

DEP_KEYS=(git make cxx pkgconfig wayland pixman drm hyprland)
missing_keys() {
    local key
    for key in "${DEP_KEYS[@]}"; do
        dep_present "$key" || echo "$key"
    done
}

install_command() {
    local packages=() need_hyprpm=0 key pkg
    for key in "$@"; do
        if [[ "$key" == "hyprland" ]] && command -v hyprpm >/dev/null 2>&1; then
            need_hyprpm=1
            continue
        fi
        pkg="$(dep_package "$key" "$DISTRO")"
        [[ -n "$pkg" ]] && packages+=("$pkg")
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

current_hyprland_info() {
    python3 - <<'PY'
import json, subprocess, sys
out = {"version": "", "abi": "", "commit": ""}
try:
    raw = subprocess.check_output(["hyprctl", "version", "-j"], text=True, stderr=subprocess.DEVNULL)
    data = json.loads(raw)
    out["version"] = data.get("version") or data.get("tag") or ""
    out["commit"] = data.get("commit") or ""
    out["abi"] = data.get("abiHash") or data.get("abi_hash") or ""
except Exception:
    pass
if not out["abi"]:
    try:
        txt = subprocess.check_output(["hyprctl", "version"], text=True, stderr=subprocess.DEVNULL)
        for line in txt.splitlines():
            if line.startswith("Version ABI string:"):
                out["abi"] = line.split(":", 1)[1].strip()
            elif line.startswith("Hyprland ") and not out["version"]:
                out["version"] = line.split()[1]
    except Exception:
        pass
print(json.dumps(out))
PY
}

# Finds the exact filesystem path of any currently-loaded hyprglass .so in Hyprland.
find_loaded_hyprglass_paths() {
    python3 - <<'PY'
import glob, os, subprocess
pids = set()
try:
    out = subprocess.check_output(["hyprctl", "instances", "-j"], text=True, stderr=subprocess.DEVNULL)
    import json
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
                if "hyprglass" in base and ".so" in base and "item-helper" not in base:
                    clean = path.replace(" (deleted)", "")
                    if clean not in seen:
                        seen.append(clean)
    except Exception:
        pass
for p in seen:
    print(p)
PY
}

# Every Hyprglass copy Hyprland lists, as JSON [{version, paused}]. A copy that refuses to
# run (duplicate, other Hyprland version) stays listed, with "Paused (...)" as description.
hyprglass_copies() {
    python3 - <<'PY'
import json, subprocess
copies = []
try:
    text = subprocess.check_output(["hyprctl", "plugin", "list"], text=True, stderr=subprocess.DEVNULL)
    current = None
    for line in text.splitlines():
        if line.startswith("Plugin "):
            current = {"version": "", "paused": ""} if "hyprglass" in line.lower() else None
            if current is not None:
                copies.append(current)
        elif current is not None and "Version:" in line:
            current["version"] = line.split("Version:", 1)[1].strip()
        elif current is not None and "Description:" in line:
            description = line.split("Description:", 1)[1].strip()
            if description.startswith("Paused"):
                current["paused"] = description
except Exception:
    pass
print(json.dumps(copies))
PY
}

# Loads the ii copy and checks that it really runs: `hyprctl plugin load` exits 0 even
# when Hyprland refuses the file, and a duplicate loads but pauses itself.
load_ii_copy() {
    local so_path="$1" attempt output state other
    for attempt in 1 2; do
        output="$(hyprctl plugin load "$so_path" 2>&1 || true)"
        sleep 0.25
        state="$(hyprglass_copies | python3 -c '
import json, sys
copies = json.load(sys.stdin)
paused = [c["paused"] for c in copies if c["paused"]]
if paused:
    print(paused[-1])
elif any("-ii." in c["version"] for c in copies):
    print("running")
')"
        [[ "$state" == "running" ]] && return 0
        if [[ -z "$state" ]]; then
            echo "Hyprland did not load the plugin: ${output//$'\n'/ }" >&2
            return 1
        fi
        hyprctl plugin unload "$so_path" >/dev/null 2>&1 || true
        # The other copy was loaded through a path /proc/<pid>/maps cannot show (a symlink);
        # the pause message carries the exact path Hyprland knows it by.
        other="${state#*already loaded from }"
        if (( attempt == 1 )) && [[ "$other" != "$state" ]]; then
            echo "Unloading existing Hyprglass: $other"
            hyprctl plugin unload "$other" >/dev/null 2>&1 || true
            sleep 0.15
            continue
        fi
        echo "Hyprland loaded the plugin but it is not running. $state" >&2
        return 1
    done
}

detect_hyprpm_conflict() {
    command -v hyprpm >/dev/null 2>&1 || return 1
    hyprpm list 2>/dev/null | python3 -c '
import sys
txt = sys.stdin.read()
in_hg = False
for line in txt.splitlines():
    low = line.lower()
    if "hyprglass" in low:
        in_hg = True
    elif "repository " in low and "hyprglass" not in low:
        in_hg = False
    if in_hg and "enabled:" in low and "true" in low:
        sys.exit(0)
sys.exit(1)
'
}

emit_status_json() {
    local labels_json="[]" inst_cmd=""
    if [[ -n "$BUILD_COMPATIBILITY_ERROR" ]]; then
        # Settings uses missing to disable Build. No dependency install can fix an API mismatch.
        labels_json="$(python3 -c 'import json, sys; print(json.dumps(sys.argv[1:]))' "$BUILD_COMPATIBILITY_ERROR")"
    else
        mapfile -t missing < <(missing_keys)
        if (( ${#missing[@]} )); then
            inst_cmd="$(install_command "${missing[@]}")"
            labels_json="$(python3 - "${missing[@]}" <<'PY'
import json, sys
labels = {
    "git": "Git",
    "make": "GNU Make",
    "cxx": "C++23 compiler (g++)",
    "pkgconfig": "pkg-config",
    "wayland": "wayland-scanner & wayland-server headers",
    "pixman": "pixman-1 development headers",
    "drm": "libdrm development headers",
    "hyprland": "Hyprland plugin headers (hyprpm update or hyprland-devel)",
}
print(json.dumps([labels.get(k, k) for k in sys.argv[1:]]))
PY
)"
        fi
    fi
    local hl_info
    hl_info="$(current_hyprland_info)"
    local hyprpm_conflict="false"
    detect_hyprpm_conflict && hyprpm_conflict="true"
    local loaded_paths
    loaded_paths="$(find_loaded_hyprglass_paths)"
    local copies
    copies="$(hyprglass_copies)"

    python3 - "$DISTRO" "$labels_json" "$inst_cmd" "$hl_info" "$META_FILE" "$ENABLED_MARKER" "$II_VERSION" "$hyprpm_conflict" "$loaded_paths" "$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")" "$copies" "${XDG_CONFIG_HOME:-$HOME/.config}/hypr" <<'PY'
import glob, json, os, re, subprocess, sys

distro, labels_json, inst_cmd, hl_info_raw, meta_file, enabled_marker, target_ver, hyprpm_conflict, loaded_paths_raw, build_script, copies_raw, hypr_dir = sys.argv[1:13]
hl_info = json.loads(hl_info_raw)
missing = json.loads(labels_json)

meta = {}
if os.path.isfile(meta_file):
    try:
        meta = json.loads(open(meta_file).read())
    except Exception:
        meta = {}

built_path = meta.get("soPath", "")
built = bool(built_path and os.path.isfile(built_path))
built_version = meta.get("version", "") if built else ""
built_abi = meta.get("hyprlandAbi", "") if built else ""
cur_abi = hl_info.get("abi", "")
abi_match = bool(built and cur_abi and built_abi == cur_abi)

# Only a copy that runs counts as loaded: a paused one draws nothing.
copies = json.loads(copies_raw)
running = [c for c in copies if not c["paused"]]
paused = [c["paused"] for c in copies if c["paused"]]
loaded = bool(running)
loaded_version = running[-1]["version"] if running else ""

def lua_ok(expression):
    try:
        out = subprocess.run(["hyprctl", "eval", "assert(" + expression + ")"], text=True, capture_output=True, timeout=5).stdout
        return out.strip() == "ok"
    except Exception:
        return False

# Whether a Hyprland config file loads panels.lua, ignoring commented-out lines.
def hook_installed():
    files = [os.path.join(hypr_dir, "hyprland.lua"), os.path.join(hypr_dir, "hyprland", "general.lua")]
    for path in files + glob.glob(os.path.join(hypr_dir, "custom", "*.lua")):
        try:
            with open(path) as f:
                code = [line.split("--", 1)[0] for line in f]
        except Exception:
            continue
        if any("hyprglass/panels.lua" in line for line in code) and any("dofile" in line for line in code):
            return True
    return False

hg_status = {}
if loaded:
    try:
        raw = subprocess.check_output(["hyprctl", "-j", "hyprglass", "status"], text=True, stderr=subprocess.DEVNULL)
        hg_status = json.loads(raw)
    except Exception:
        hg_status = {}

layers = (hg_status.get("features") or {}).get("layers") or {}
loaded_is_ii = bool(loaded and "-ii." in loaded_version)
loaded_is_upstream = bool(loaded and not loaded_is_ii)
loaded_paths = [p for p in loaded_paths_raw.splitlines() if p.strip()]

print(json.dumps({
    "distro": distro,
    "missing": missing,
    "installCommand": inst_cmd,
    "targetVersion": target_ver,
    "hyprlandVersion": hl_info.get("version", ""),
    "hyprlandAbi": cur_abi,
    "built": built,
    "builtVersion": built_version,
    "builtPath": built_path,
    "abiMatch": abi_match,
    "needsRebuild": bool(built and (not abi_match or built_version != target_ver)),
    "enabled": os.path.isfile(enabled_marker),
    "loaded": loaded,
    "loadedVersion": loaded_version,
    "loadedIsIi": loaded_is_ii,
    "loadedIsUpstream": loaded_is_upstream,
    "loadedPaths": loaded_paths,
    "hyprpmConflict": hyprpm_conflict == "true",
    "active": bool(hg_status.get("active", False)),
    "pausedReason": paused[-1] if paused else "",
    "layersActive": bool(layers.get("active", False)),
    "layersReason": layers.get("reason") or "",
    "adapterLoaded": loaded and lua_ok("ii_set_liquid_glass_enabled"),
    "canCommit": loaded and lua_ok("hl.plugin.hyprglass.ii_commit"),
    "hookInstalled": hook_installed(),
    "shadersReady": hg_status.get("shaders") == "ready",
    "buildScript": build_script,
}))
PY
}

unload_any_loaded_hyprglass() {
    local path
    while IFS= read -r path; do
        [[ -n "$path" ]] || continue
        echo "Unloading existing Hyprglass: $path"
        hyprctl plugin unload "$path" >/dev/null 2>&1 || true
    done < <(find_loaded_hyprglass_paths)
}

cleanup_stale_binaries() {
    local keep_path="$1"
    local loaded_set
    loaded_set="$(find_loaded_hyprglass_paths || true)"
    local f
    for f in "$INSTALL_DIR"/hyprglass-*.so; do
        [[ -e "$f" ]] || continue
        [[ "$f" == "$keep_path" ]] && continue
        if grep -Fqx "$f" <<<"$loaded_set"; then
            continue
        fi
        rm -f "$f"
    done
}

do_build() {
    mapfile -t missing < <(missing_keys)
    if (( ${#missing[@]} )); then
        echo "Missing build dependencies:" >&2
        for k in "${missing[@]}"; do echo "  - $(dep_label "$k")" >&2; done
        local cmd
        cmd="$(install_command "${missing[@]}")"
        [[ -n "$cmd" ]] && echo "Install with: $cmd" >&2
        return 1
    fi

    if [[ ! -f "$PATCH_FILE" ]]; then
        echo "Patch file not found: $PATCH_FILE" >&2
        return 1
    fi

    mkdir -p "$CACHE_DIR" "$INSTALL_DIR"

    echo "[1/6] Preparing Hyprglass source ($UPSTREAM_COMMIT)..."
    if [[ ! -d "$SRC_DIR/.git" ]]; then
        rm -rf "$SRC_DIR"
        git clone --filter=blob:none --no-checkout "$UPSTREAM_REPO" "$SRC_DIR"
    fi
    if ! git -C "$SRC_DIR" cat-file -e "${UPSTREAM_COMMIT}^{commit}" 2>/dev/null; then
        git -C "$SRC_DIR" fetch --depth=1 origin "$UPSTREAM_COMMIT" || git -C "$SRC_DIR" fetch origin
    fi

    echo "[2/6] Checking out clean base revision..."
    git -C "$SRC_DIR" reset --hard --quiet
    git -C "$SRC_DIR" clean -fdx --quiet
    git -C "$SRC_DIR" checkout --force --quiet "$UPSTREAM_COMMIT"

    echo "[3/6] Applying ii Figma Liquid Glass patch..."
    git -C "$SRC_DIR" apply "$PATCH_FILE"

    echo "[4/6] Compiling Hyprglass $II_VERSION (headers: $(pkg-config --modversion hyprland 2>/dev/null || echo unknown))..."
    local jobs
    jobs="$(nproc 2>/dev/null || echo 4)"
    make -C "$SRC_DIR" -j"$jobs" HYPRGLASS_VERSION="$II_VERSION"

    echo "[5/6] Installing versioned binary (safe against mapped .so)..."
    local hl_info hl_ver hl_abi abi_short stamp out_so
    hl_info="$(current_hyprland_info)"
    hl_ver="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1]).get("version",""))' "$hl_info")"
    hl_abi="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1]).get("abi",""))' "$hl_info")"
    abi_short="${hl_abi:0:12}"
    [[ -z "$abi_short" ]] && abi_short="local"
    stamp="$(date +%s)"
    out_so="$INSTALL_DIR/hyprglass-${II_VERSION}-${abi_short}-${stamp}.so"
    install -m 755 "$SRC_DIR/hyprglass.so" "$out_so"

    python3 - "$META_FILE" "$II_VERSION" "$hl_ver" "$hl_abi" "$out_so" <<'PY'
import json, sys, time
meta_file, ver, hl_ver, hl_abi, so_path = sys.argv[1:6]
with open(meta_file, "w") as f:
    json.dump({
        "version": ver,
        "hyprlandVersion": hl_ver,
        "hyprlandAbi": hl_abi,
        "soPath": so_path,
        "builtAt": int(time.time()),
    }, f, indent=2)
PY

    cleanup_stale_binaries "$out_so"
    echo "[6/6] Build complete: $out_so"
}

do_load() {
    if [[ ! -f "$META_FILE" ]]; then
        echo "Hyprglass ii build not found. Run build first." >&2
        return 1
    fi
    local so_path built_abi cur_abi
    so_path="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("soPath",""))' "$META_FILE")"
    built_abi="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("hyprlandAbi",""))' "$META_FILE")"
    cur_abi="$(current_hyprland_info | python3 -c 'import json,sys; print(json.load(sys.stdin).get("abi",""))')"

    if [[ -z "$so_path" || ! -f "$so_path" ]]; then
        echo "Installed binary missing: $so_path" >&2
        return 1
    fi
    if [[ -n "$cur_abi" && -n "$built_abi" && "$cur_abi" != "$built_abi" ]]; then
        echo "ABI mismatch (built for $built_abi, running $cur_abi). Rebuild required." >&2
        return 2
    fi

    # Unload ANY previous copy (upstream, hyprpm, or older ii build) BEFORE loading the new one.
    unload_any_loaded_hyprglass
    sleep 0.15
    load_ii_copy "$so_path"
    # Before the reload: general.lua loads the presets only when the marker exists.
    touch "$ENABLED_MARKER"
    hyprctl reload >/dev/null 2>&1 || true
    cleanup_stale_binaries "$so_path"
}

do_unload() {
    rm -f "$ENABLED_MARKER"
    local path
    while IFS= read -r path; do
        [[ -n "$path" ]] || continue
        if [[ "$path" == *"/ii/hyprglass/"* || "$path" == *"-ii."* ]]; then
            hyprctl plugin unload "$path" >/dev/null 2>&1 || true
        fi
    done < <(find_loaded_hyprglass_paths)
    hyprctl reload >/dev/null 2>&1 || true
}

do_autoload() {
    [[ -f "$ENABLED_MARKER" ]] || exit 0
    [[ -f "$META_FILE" ]] || exit 0

    # Never load a second copy if Hyprglass is already active (e.g. hyprpm or manual load).
    if hyprctl plugin list 2>/dev/null | grep -qi "hyprglass"; then
        exit 0
    fi

    local so_path built_abi cur_abi
    so_path="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("soPath",""))' "$META_FILE")"
    built_abi="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("hyprlandAbi",""))' "$META_FILE")"
    cur_abi="$(current_hyprland_info | python3 -c 'import json,sys; print(json.load(sys.stdin).get("abi",""))')"

    [[ -n "$so_path" && -f "$so_path" ]] || exit 0
    if [[ -n "$cur_abi" && -n "$built_abi" && "$cur_abi" != "$built_abi" ]]; then
        exit 0
    fi

    load_ii_copy "$so_path" >/dev/null 2>&1 || exit 0
    hyprctl reload >/dev/null 2>&1 || true
}

case "${1:-}" in
    ""|--build-and-activate|--install-deps)
        if [[ -n "$BUILD_COMPATIBILITY_ERROR" ]]; then
            printf '%s\n' "$BUILD_COMPATIBILITY_ERROR" >&2
            exit 2
        fi
        ;;
esac

case "${1:-}" in
    --status)
        emit_status_json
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
    --build-and-activate)
        do_build
        do_load
        ;;
    --load)
        do_load
        ;;
    --unload)
        do_unload
        ;;
    --autoload)
        do_autoload
        ;;
    --disable-hyprpm)
        if command -v hyprpm >/dev/null 2>&1; then
            hyprpm disable hyprglass || true
        fi
        ;;
    "")
        do_build
        ;;
    *)
        echo "Unknown option: $1" >&2
        exit 2
        ;;
esac
