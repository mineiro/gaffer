#!/usr/bin/env bash
# Builds build/gaffer-TARGET.tar.gz and its SHA-256 checksum, then smoke-tests the binaries.
# Each target is built on its own platform, except macos-x86_64 which Apple silicon cross-builds.
set -euo pipefail
cd "$(dirname "$0")/.."

target=${1:?usage: package.sh macos-arm64|macos-x86_64|linux-arm64|linux-x86_64 [--litra-glow]}
run=()
cpu=native
is_linux=false
case "$target $(uname -sm)" in
    "macos-arm64 Darwin arm64")
        build=() ;;
    "macos-x86_64 Darwin arm64")
        build=(--target x86_64-apple-darwin)
        # Match the universal app's Intel slice, including the shared renderer.
        cpu=generic
        run=(arch -x86_64) ;;
    # Static musl + generic CPU so the Linux binaries run on every distribution.
    "linux-x86_64 Linux x86_64")
        build=(--target x86_64-unknown-linux-musl)
        cpu=generic
        is_linux=true ;;
    "linux-arm64 Linux aarch64")
        build=(--target aarch64-unknown-linux-musl)
        cpu=generic
        is_linux=true ;;
    *)
        echo "can't build $target on $(uname -sm)" >&2
        exit 1 ;;
esac

name=gaffer-$target
dir=build/pkg-$target
bins=(gafferd gaffer gaffer-tui gaffer-mcp gaffer-sim)
case "${2:-}" in
    --litra-glow)
        # Keep unsigned test kits separate from the release workflow's glob.
        name=litra-glow-$target
        dir=build/pkg-$name
        bins=(gafferd gaffer) ;;
    "") ;;
    *) echo "unknown package option: $2" >&2; exit 1 ;;
esac
version=$(sed -n 's/^ *version: "\(.*\)"$/\1/p' packages/core/package.blood)

rm -rf "$dir" "build/$name.tar.gz" "build/$name.tar.gz.sha256"
mkdir -p "$dir/bin"
if [ "$cpu" = generic ]; then export BLOOD_CPU=generic; fi

blood build --release ${build[@]+"${build[@]}"} gafferd.main    -o "$dir/bin/gafferd"
blood build --release ${build[@]+"${build[@]}"} gaffer.cli.main -o "$dir/bin/gaffer"
if [ "${2:-}" = --litra-glow ]; then
    cp docs/litra-glow.md "$dir/README.md"
else
    blood build --release ${build[@]+"${build[@]}"} gaffer.tui.main -o "$dir/bin/gaffer-tui"
    blood build --release ${build[@]+"${build[@]}"} gaffer.mcp.main -o "$dir/bin/gaffer-mcp"
    blood build --release ${build[@]+"${build[@]}"} gaffer.sim.main -o "$dir/bin/gaffer-sim"
fi

if [ ${#run[@]} -gt 0 ] && ! ${run[@]+"${run[@]}"} /usr/bin/true 2>/dev/null; then
    echo "note: can't run $target here, so binaries are not smoke-tested" >&2
else
    for bin in "${bins[@]}"; do
        said=$(${run[@]+"${run[@]}"} "$dir/bin/$bin" --version 2>&1)
        case "$bin:$said" in
            "$bin:$bin $version"|"gafferd:gafferd $version ("*")") ;;
            *)
                echo "$bin says '$said', expected '$bin $version'" >&2
                exit 1 ;;
        esac
    done
fi

cp COPYING "$dir/"
cp -R licenses "$dir/"
if $is_linux && [ "${2:-}" != --litra-glow ]; then
    mkdir -p "$dir/data"
    cp data/gaffer.service.in data/io.mineiro.gaffer.service.in data/io.mineiro.gaffer.desktop.in "$dir/data/"
    if [ -d assets/icon/linux ]; then
        mkdir -p "$dir/icons"
        cp assets/icon/linux/gaffer_*.png "$dir/icons/"
    fi
fi

if [ "$(uname -s)" = Darwin ]; then
    owner=(--uid 0 --gid 0)
else
    owner=(--owner 0 --group 0 --numeric-owner)
fi
COPYFILE_DISABLE=1 tar "${owner[@]}" -czf "build/$name.tar.gz" -C "$dir" .
(cd build && shasum -a 256 "$name.tar.gz" > "$name.tar.gz.sha256")
echo "ok: build/$name.tar.gz ($version)"
