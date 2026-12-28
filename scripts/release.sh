#!/usr/bin/env bash
# Releases a version everywhere: release.sh 0.1.3 ["Release Name"]. Checks everything here first,
# then pushes the tag that makes GitHub build, sign and publish it, waits, and points Homebrew
# and Nix at it.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "$1" >&2; exit 1; }

repo=mineiro/gaffer
(( $# == 1 || $# == 2 )) || fail 'usage: release.sh VERSION [NAME]'
version=$1
tag="v$version"
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "$version isn't a version like 0.1.0."
title=$tag
if (( $# == 2 )); then
    [[ $2 =~ [^[:space:]] && ! $2 =~ [[:cntrl:]] ]] || fail "give the release a nonempty, single-line name."
    title="$tag — $2"
fi
[ -z "$(git status --porcelain)" ] || fail "commit or stash your changes first."
[ "$(git branch --show-current)" = main ] || fail "releases are made from main."
git fetch --quiet --tags origin main
[ -z "$(git rev-list HEAD..origin/main)" ] || fail "origin/main has commits you don't. pull first."
! git rev-parse --quiet --verify "refs/tags/$tag" >/dev/null || fail "$tag exists already."
.github/release-notes.sh "$version" >/dev/null || fail "add a ## [$version] section to CHANGELOG.md first."

# All workspace packages, core VERSION, and Makefile share one version.
for pkg in packages/*/package.blood; do
    sed -i '' "s/^    version: \".*\"$/    version: \"$version\"/" "$pkg"
done
sed -i '' "s/^pub const VERSION: str = \".*\"$/pub const VERSION: str = \"$version\"/" packages/core/lib.blood
sed -i '' "s/^VERSION     ?= .*$/VERSION     ?= $version/" Makefile

scripts/check
scripts/audit.sh
scripts/package.sh macos-arm64
scripts/package.sh macos-x86_64
scripts/app.sh --universal
[ "$(build/Gaffer.app/Contents/MacOS/gaffer-gui --version)" = "gaffer-gui $version" ] || fail "Gaffer.app doesn't say it is $version."

if [ -n "$(git status --porcelain)" ]; then
    git commit -q -m "Release $version" packages/*/package.blood packages/core/lib.blood Makefile
fi
git tag -a "$tag" -m "$title"
# The checks just ran on this commit.
git push --no-verify --atomic origin main "$tag"

echo "pushed $tag. GitHub builds it now, and Apple checks the app, which takes a few minutes."
run=
for _ in {1..30}; do
    run=$(gh run list -R "$repo" --workflow release.yml --branch "$tag" --limit 1 --json databaseId --jq '.[0].databaseId // empty')
    [ -z "$run" ] || break
    sleep 2
done
[ -n "$run" ] || fail "GitHub didn't start. look there, and run scripts/publish.sh once it is done."
gh run watch "$run" -R "$repo" --exit-status --compact || fail "it failed. see: gh run view $run --log-failed"
scripts/publish.sh
