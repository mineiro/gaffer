#!/usr/bin/env bash
# Run the release metadata checks offline, including the standalone publisher's
# refusal paths. Never run a tag, signing or publication command in this checkout.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{scripts,.github,data,packages/core,bin}
cp scripts/{release-version,publish}.sh "$work/scripts/"
cp .github/release-notes.sh "$work/.github/"
cp data/Info.plist.in "$work/data/"
cd "$work"

for bad in '' v1.0.0 1.0 01.0.0 1.00.0 1.0.01 1.0.0+build 1.0.0-rc \
    1.0.0-alpha.0 1.0.0-beta.01 1.0.0-rc.256 1.0.0-preview.1 1.0.0-rc.1.extra; do
    if scripts/release-version.sh channel "$bad" 2>/dev/null; then
        echo "accepted invalid version: $bad" >&2
        exit 1
    fi
done

# Stop before any git access. Simulate an older Latest release for the
# stable case; a prerelease must stop before even looking up Latest.
export PATH="$work/bin:$PATH"
printf '#!/bin/sh\ntouch git-called\nexit 1\n' > bin/git
printf '#!/bin/sh\ntouch gh-called\necho v0.3.0\n' > bin/gh
chmod +x bin/git bin/gh

check() {
    local version=$1 channel=$2 build=$3
    [[ $(scripts/release-version.sh channel "$version") == "$channel" ]]
    scripts/release-version.sh plist "$version" > Info.plist
    if [[ $(uname) == Darwin ]]; then plutil -lint Info.plist; fi
    for key in CFBundleShortVersionString CFBundleVersion GafferVersion; do
        awk -v k="$key" '$1 == "<key>" k "</key>" { getline; print $1 }' Info.plist
    done > versions
    printf '<string>%s</string>\n' 0.4.0 "$build" "$version" | diff -u - versions

    echo "    version: \"$version\"" > packages/core/package.blood
    echo "pub const VERSION: str = \"$version\"" > packages/core/lib.blood
    echo "VERSION     ?= $version" > Makefile
    scripts/release-version.sh check-tag "v$version"
    if scripts/release-version.sh check-tag v0.4.1 2>/dev/null; then exit 1; fi
    printf '## [%s] — Name\n\n[Demo](assets/demo.png)\n\n## [0.3.0]\nOld\n' "$version" > CHANGELOG.md
    [[ $(.github/release-notes.sh "$version") == "[Demo](https://github.com/mineiro/gaffer/blob/v$version/assets/demo.png)" ]]

    if scripts/publish.sh 2>error; then exit 1; fi
    [[ ! -e git-called && ! -e nix ]]
    if [[ $channel == stable ]]; then
        [[ -e gh-called ]]
        grep -qF 'latest stable GitHub release' error
    else
        [[ ! -e gh-called ]]
        grep -qF "refusing v$version" error
    fi
}
check 0.4.0-alpha.1 alpha 0.4.0a1
check 0.4.0-beta.12 beta 0.4.0b12
check 0.4.0-rc.255 rc 0.4.0fc255
check 0.4.0 stable 0.4.0
