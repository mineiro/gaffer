#!/usr/bin/env bash
# Run the release metadata checks offline, including the standalone publisher's
# refusal paths. Never run a tag, signing or publication command in this checkout.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{scripts,.github,data,packages/core,bin}
cp scripts/{release-version,publish,package-metadata}.sh "$work/scripts/"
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

# Only the matching, public release with the right flags can reach Git.
# Even in the positive case, stop before any network access or writes.
export PATH="$work/bin:$PATH"
printf '#!/bin/sh\ntouch git-called\necho dirty\n' > bin/git
cat > bin/gh <<'SH'
#!/bin/sh
case "$*" in
    "release list "*"--exclude-drafts --limit 1 "*) echo "$RELEASE" ;;
    *) exit 1 ;;
esac
SH
chmod +x bin/git bin/gh

mkdir -p stage/nix stage/tap/{Formula,Casks}
for f in gaffer-{macos,linux}-{arm64,x86_64}.tar.gz; do echo "$f" > "stage/$f"; done
defaults=(nix/release.json tap/Formula/gaffer.rb tap/Casks/gaffer-app.rb)
for f in "${defaults[@]}"; do echo stable > "stage/$f"; done

check() {
    local version=$1 channel=$2 build=$3 valid invalid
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

    valid=$'true\tfalse'
    invalid=$'false\ttrue'
    if [[ $channel == stable ]]; then
        valid=$'false\ttrue'
        invalid=$'true\tfalse'
    fi
    for row in "v0.3.0"$'\t'"$valid" "v$version"$'\t'"$invalid" "v$version"$'\ttrue\ttrue'; do
        if RELEASE="$row" scripts/publish.sh 2>error; then exit 1; fi
        grep -qF "expected v$version" error
        [[ ! -e git-called ]]
    done
    if RELEASE="v$version"$'\t'"$valid" scripts/publish.sh 2>error; then exit 1; fi
    [[ -e git-called && ! -e nix ]]
    rm git-called

    echo "$version" > "stage/Gaffer-$version.zip"
    scripts/package-metadata.sh "$version" stage
    grep -qF "\"version\": \"$version\"" stage/nix/preview.json
    grep -qF "version \"$version\"" stage/tap/Casks/gaffer-app@preview.rb
    grep -qF "releases/download/v$version/" stage/tap/Formula/gaffer-preview.rb
    grep -qF 'conflicts_with "gaffer"' stage/tap/Formula/gaffer-preview.rb
    grep -qF 'conflicts_with cask: "gaffer-app"' stage/tap/Casks/gaffer-app@preview.rb
    [[ $(readlink stage/tap/Aliases/gaffer@preview) == ../Formula/gaffer-preview.rb ]]
    grep -qF 'class GafferPreview < Formula' stage/tap/Aliases/gaffer@preview
    if [[ $channel == stable ]]; then
        cmp stage/nix/{preview,release}.json
        grep -qF 'conflicts_with "gaffer-preview"' stage/tap/Formula/gaffer.rb
        grep -qF 'conflicts_with cask: "gaffer-app@preview"' stage/tap/Casks/gaffer-app.rb
        grep -qF "releases/download/v$version/" stage/tap/Formula/gaffer.rb
        grep -qF "version \"$version\"" stage/tap/Casks/gaffer-app.rb
    else
        grep -qF "version \"$version\"" stage/tap/Formula/gaffer-preview.rb
        for f in "${defaults[@]}"; do [[ $(<"stage/$f") == stable ]]; done
    fi
}
check 0.4.0-alpha.1 alpha 0.4.0a1
check 0.4.0-beta.12 beta 0.4.0b12
check 0.4.0-rc.255 rc 0.4.0fc255
check 0.4.0 stable 0.4.0
