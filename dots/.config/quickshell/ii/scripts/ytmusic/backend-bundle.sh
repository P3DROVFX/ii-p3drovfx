#!/usr/bin/env bash
# backend-bundle.sh — the player's backend, compiled by the CI: downloading it, and building it.
#
# A bundle is the Kotlin backend with the few parts of a Java runtime it uses, so nobody needs
# Java, Gradle or a compiler to listen to music. The CI (.github/workflows/music-backend.yml)
# builds one per architecture and source hash with this script, and publishes it as a GitHub
# pre-release: tag music-backend-<first 16 hex of the hash>, assets
# ii-music-backend-<arch>.tar.gz and SHA256SUMS. The hash is of the sources beside this script,
# so a download is always the build of exactly these; other sources find no release, and
# `music` compiles them when there is a JDK. II_HELPERS_REPO overrides the repository.
#
# Bundles live outside the config (~/.local/share/ii-music/backend/<hash>), so an update of the
# shell that does not touch the backend downloads nothing.
#
# Usage: backend-bundle.sh <command>
#   hash          hash of the current sources and recipe
#   tag           release tag of the current sources
#   dir           where the bundle of the current sources goes
#   ready         succeeds when that bundle is installed
#   fetch         download, verify and install it. One JSON event per line on stdout
#   build <out>   compile and pack this machine's architecture into <out>. Needs a JDK 21 or
#                 newer with jlink in JAVA_HOME
set -euo pipefail
base=$(cd "$(dirname "$0")" && pwd -P)
project="$base/kotlin"
repo="${II_HELPERS_REPO:-P3DROVFX/ii-p3drovfx}"
store="${XDG_DATA_HOME:-$HOME/.local/share}/ii-music/backend"
# Part of the hash: a change here is a new release.
recipe=1
modules=java.base,java.instrument,java.logging,java.management,java.net.http,jdk.unsupported

src_hash() {
    local list
    list=$(cd "$project" && find src/main build.gradle.kts settings.gradle.kts gradle.properties \
        gradle/wrapper/gradle-wrapper.properties -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum)
    printf '%s %s\n%s\n' "$recipe" "$modules" "$list" | sha256sum | cut -d' ' -f1
}
arch() {
    case $(uname -m) in
    x86_64 | amd64) echo x86_64 ;;
    aarch64 | arm64) echo aarch64 ;;
    *) return 1 ;;
    esac
}
say() { printf '{"event":"backendSetup","state":"%s"%s}\n' "$1" "${2:+,$2}"; }
fail() { say failed "\"reason\":\"$1\""; exit 1; }

ready() { [[ -x "$store/$1/bin/java" && -f "$store/$1/app/ii-music.jar" ]]; }

fetch() {
    local id=$1 machine url total size percent shown=-1 want have code pid old
    machine=$(arch) || fail unsupported
    command -v curl >/dev/null || fail unsupported
    mkdir -p "$store"
    # Two launches at once: the second finds the bundle of the first.
    exec 8>"$store/.lock"
    flock 8
    ready "$id" && return
    url="https://github.com/$repo/releases/download/music-backend-$id"
    tmp=$(mktemp -d "$store/.new.XXXXXX")
    trap '[[ -z ${pid:-} ]] || kill "$pid" 2>/dev/null || true; rm -rf "$tmp"' EXIT
    trap 'exit 143' TERM INT HUP
    say downloading '"percent":0'
    code=0
    curl -fsSL --proto '=https' --retry 2 --connect-timeout 10 --max-time 30 -o "$tmp/SHA256SUMS" "$url/SHA256SUMS" || code=$?
    # 22: the server answered, and there is no such release.
    ((code != 22)) || fail no_release
    ((code == 0)) || fail offline
    total=$(curl -fsSLI --proto '=https' --connect-timeout 10 --max-time 30 "$url/ii-music-backend-$machine.tar.gz" |
        tr -d '\r' | awk 'tolower($1) == "content-length:" { n = $2 } END { print n + 0 }') || total=0
    curl -fsSL --proto '=https' --retry 3 --connect-timeout 10 --speed-limit 1000 --speed-time 40 \
        -o "$tmp/bundle.tar.gz" "$url/ii-music-backend-$machine.tar.gz" 8>&- &
    pid=$!
    while kill -0 "$pid" 2>/dev/null; do
        size=$(stat -c %s "$tmp/bundle.tar.gz" 2>/dev/null || echo 0)
        percent=$((total > 0 ? size * 100 / total : 0))
        if ((percent != shown)); then
            shown=$percent
            say downloading "\"percent\":$percent"
        fi
        sleep 0.3
    done
    wait "$pid" || { pid=; fail offline; }
    pid=
    want=$(awk -v f="ii-music-backend-$machine.tar.gz" '$2 == f || $2 == "*" f { print $1 }' "$tmp/SHA256SUMS")
    have=$(sha256sum "$tmp/bundle.tar.gz" | cut -d' ' -f1)
    [[ -n $want && $want == "$have" ]] || fail corrupted
    mkdir "$tmp/tree"
    tar -xzf "$tmp/bundle.tar.gz" -C "$tmp/tree" --no-same-owner || fail corrupted
    "$tmp/tree/bin/java" -version >/dev/null 2>&1 || fail unsupported
    rm -rf "${store:?}/$id"
    mv "$tmp/tree" "$store/$id"
    # Older ones. Whoever still runs from one keeps what it has open.
    for old in "$store"/*/; do
        old=${old%/}
        [[ ${old##*/} == "$id" || ! ${old##*/} =~ ^[0-9a-f]{16}$ ]] || rm -rf "$old"
    done
    say ready
}

build() {
    local out machine stage
    mkdir -p "$1"
    out=$(cd "$1" && pwd)
    machine=$(arch)
    : "${JAVA_HOME:?Set JAVA_HOME to a JDK 21 or newer}"
    (cd "$project" && ./gradlew --no-daemon test installDist)
    stage=$(mktemp -d)
    "$JAVA_HOME/bin/jlink" --add-modules "$modules" --strip-debug --no-header-files --no-man-pages \
        --compress zip-6 --output "$stage/tree"
    mkdir "$stage/tree/app"
    cp "$project"/build/install/ii-music/lib/*.jar "$stage/tree/app/"
    cp "$base/../../../../../../LICENSE" "$stage/tree/app/LICENSE" 2>/dev/null || true
    tar -C "$stage/tree" --owner=0 --group=0 -czf "$out/ii-music-backend-$machine.tar.gz" .
    rm -rf "$stage"
    echo "$out/ii-music-backend-$machine.tar.gz"
}

id() { local h; h=$(src_hash); echo "${h:0:16}"; }
case ${1:-} in
hash) src_hash ;;
tag) echo "music-backend-$(id)" ;;
dir) echo "$store/$(id)" ;;
ready) ready "$(id)" ;;
fetch) fetch "$(id)" ;;
build) build "${2:?output folder}" ;;
*)
    awk '/^# Usage:/{u=1} u&&/^#/{sub(/^# ?/, ""); print; next} u{exit}' "${BASH_SOURCE[0]}"
    exit 2
    ;;
esac
