#!/usr/bin/env bash
# Shared by the local release command, tag builds and macOS packaging.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "$1" >&2; exit 1; }
operation=${1:-}
version=${2:-}
if [[ $operation == check-tag ]]; then
    [[ $version == v* ]] || fail "expected a v-prefixed release tag"
    version=${version#v}
fi

# Canonical SemVer numbers. Apple's development build suffix has room
# for a stage and a build number from 1 through 255.
number='(0|[1-9][0-9]*)'
pattern="^$number\\.$number\\.$number(-(alpha|beta|rc)\\.([1-9][0-9]{0,2}))?$"
[[ $version =~ $pattern ]] || fail "expected X.Y.Z or X.Y.Z-{alpha,beta,rc}.N (N = 1–255)"
channel=${BASH_REMATCH[5]:-stable}
serial=${BASH_REMATCH[6]:-0}
(( serial <= 255 )) || fail "prerelease number must be 1–255"

case "$operation" in
    channel) echo "$channel" ;;
    check-tag)
        for pkg in packages/*/package.blood; do
            grep -qxF "    version: \"$version\"" "$pkg" || fail "version mismatch in $pkg"
        done
        grep -qxF "pub const VERSION: str = \"$version\"" packages/core/lib.blood || fail "core version mismatch"
        grep -qxF "VERSION     ?= $version" Makefile || fail "Makefile version mismatch"
        ;;
    plist)
        short=${version%%-*}
        case "$channel" in
            stable) build=$short ;;
            alpha)  build=${short}a$serial ;;
            beta)   build=${short}b$serial ;;
            rc)     build=${short}fc$serial ;;
        esac
        sed -e "s/@SHORT@/$short/g" -e "s/@BUILD@/$build/g" -e "s/@VERSION@/$version/g" data/Info.plist.in
        ;;
    *) fail "usage: $0 {channel|plist} VERSION or $0 check-tag TAG" ;;
esac
