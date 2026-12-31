#!/usr/bin/env bash
# Publish the current release to the tap and flake. Safe to rerun after a
# partial publication. A prerelease may only write the preview packages.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "$1" >&2; exit 1; }

repo=mineiro/gaffer
tap=mineiro/homebrew-tap
team=Q6KH6YC652
version=$(sed -n 's/^ *version: "\(.*\)"$/\1/p' packages/core/package.blood)
tag="v$version"
channel=$(scripts/release-version.sh channel "$version")
scripts/release-version.sh check-tag "$tag"

# Only publish the newest public release; replaying an old stable tag after
# a new preview would roll back the preview channel. Check GitHub's flags too.
latest=$(gh release list -R "$repo" --exclude-drafts --limit 1 \
    --json tagName,isPrerelease,isLatest --jq '.[0] | [.tagName,.isPrerelease,.isLatest] | @tsv')
if [[ $channel == stable ]]; then
    [[ $latest == "$tag"$'\tfalse\ttrue' ]] || fail "expected $tag to be the newest release and marked Latest."
    targets=(preview release)
else
    [[ $latest == "$tag"$'\ttrue\tfalse' ]] || fail "expected $tag to be the newest release and marked prerelease."
    targets=(preview)
fi

[[ -z $(git status --porcelain) ]] || fail "commit or stash your changes first."
[[ $(git branch --show-current) == main ]] || fail "publish from main."
git fetch --quiet origin main "refs/tags/$tag:refs/tags/$tag"
[[ $(git rev-parse HEAD) == "$(git rev-parse origin/main)" ]] || fail "main and origin/main differ. push or pull first."
commit=$(git rev-parse "$tag^{commit}")
git merge-base --is-ancestor "$commit" HEAD || fail "$tag isn't on main."

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
zip="Gaffer-$version.zip"
gh release download "$tag" -R "$repo" -D "$dir" -p 'gaffer-*.tar.gz' -p 'gaffer-*.tar.gz.sha256' -p "$zip" -p "$zip.sha256"
for archive in gaffer-{macos,linux}-{arm64,x86_64}.tar.gz "$zip"; do
    (cd "$dir" && shasum -a 256 "$archive" | cmp - "$archive.sha256") || fail "$archive doesn't match its checksum."
    gh attestation verify "$dir/$archive" -R "$repo" --signer-workflow "$repo/.github/workflows/release.yml" \
        --source-ref "refs/tags/$tag" --source-digest "$commit" >/dev/null || fail "$archive has no valid attestation for $tag."
done
ditto -x -k "$dir/$zip" "$dir/app"
app="$dir/app/Gaffer.app"
codesign --verify --deep --strict -R="anchor apple generic and certificate leaf[subject.OU] = \"$team\"" "$app"
spctl --assess --type execute "$app"
[[ $(plutil -extract GafferVersion raw "$app/Contents/Info.plist") == "$version" ]] || fail "wrong app version in $zip."

git clone -q "https://github.com/$tap.git" "$dir/tap"
scripts/package-metadata.sh "$version" "$dir"
pins=()
builds=(.#gaffer-preview .#gaffer-app-preview)
if [[ $channel == stable ]]; then builds+=(.#gaffer .#gaffer-app); fi
for target in "${targets[@]}"; do
    pins+=("nix/$target.json")
    cp "$dir/nix/$target.json" "nix/$target.json"
done
git add -- "${pins[@]}"
if command -v nix >/dev/null; then
    nix build --no-link --print-out-paths "${builds[@]}"
fi
if ! git diff --cached --quiet -- "${pins[@]}"; then
    git commit -q -m "Publish $version to Nix" -- "${pins[@]}"
    git push --no-verify origin main
fi

# The tap only takes signed commits, so sign them as this repo does.
signing=(-c commit.gpgSign=true)
for key in gpg.format user.signingkey gpg.ssh.allowedSignersFile; do
    value=$(git config --get "$key" || true)
    if [[ -n $value ]]; then signing+=(-c "$key=$value"); fi
done
files=(Formula/gaffer-preview.rb Casks/gaffer-app@preview.rb Aliases/gaffer@preview)
if [[ $channel == stable ]]; then files+=(Formula/gaffer.rb Casks/gaffer-app.rb); fi
git -C "$dir/tap" add -- "${files[@]}"
if ! git -C "$dir/tap" diff --cached --quiet; then
    git -C "$dir/tap" "${signing[@]}" commit -q -m "gaffer $version"
    git -C "$dir/tap" push -q origin HEAD
fi
echo "Published Gaffer $version to Homebrew and Nix (${targets[*]})."
