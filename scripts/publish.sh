#!/usr/bin/env bash
# Points the Nix flake, the Homebrew formula and the Homebrew cask at the release of the version
# in packages/core/package.blood. scripts/release.sh runs it; run it again if it stopped halfway.
# The archives must match their checksums and attestations first, and the app must be signed by us.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "$1" >&2; exit 1; }

repo=mineiro/gaffer
tap=mineiro/homebrew-tap
team=Q6KH6YC652
version=$(sed -n 's/^ *version: "\(.*\)"$/\1/p' packages/core/package.blood)
tag="v$version"
channel=$(scripts/release-version.sh channel "$version")
[[ $channel == stable ]] || fail "Homebrew and Nix only accept stable releases; refusing $tag."
latest=$(gh release view -R "$repo" --json tagName,isDraft,isPrerelease \
    --jq 'select(.isDraft == false and .isPrerelease == false) | .tagName')
[[ $latest == "$tag" ]] || fail "$tag must be the latest stable GitHub release before publishing."
[ -z "$(git status --porcelain)" ] || fail "commit or stash your changes first."
[ "$(git branch --show-current)" = main ] || fail "publish from main."
git fetch --quiet origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "main and origin/main differ. push or pull first."

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
zip="Gaffer-$version.zip"
gh release download "$tag" -R "$repo" -D "$dir" -p 'gaffer-*.tar.gz' -p 'gaffer-*.tar.gz.sha256' -p "$zip" -p "$zip.sha256" ||
    fail "$tag isn't published yet. follow it with: gh run watch"

hash_of() {
    local archive="gaffer-$1.tar.gz"
    (cd "$dir" && shasum -a 256 -c "$archive.sha256" >/dev/null) || fail "$archive doesn't match its checksum."
    gh attestation verify "$dir/$archive" -R "$repo" --signer-workflow "$repo/.github/workflows/release.yml" >/dev/null || fail "$archive has no valid attestation."
    cut -d ' ' -f 1 "$dir/$archive.sha256"
}
macos_arm64=$(hash_of macos-arm64)
macos_x86_64=$(hash_of macos-x86_64)
linux_x86_64=$(hash_of linux-x86_64)
linux_arm64=$(hash_of linux-arm64)
(cd "$dir" && shasum -a 256 -c "$zip.sha256" >/dev/null) || fail "$zip doesn't match its checksum."
gh attestation verify "$dir/$zip" -R "$repo" --signer-workflow "$repo/.github/workflows/release.yml" >/dev/null || fail "$zip has no valid attestation."
ditto -x -k "$dir/$zip" "$dir/app"
codesign --verify --deep --strict -R="anchor apple generic and certificate leaf[subject.OU] = \"$team\"" "$dir/app/Gaffer.app" || fail "$zip isn't signed by us."
spctl --assess --type execute "$dir/app/Gaffer.app" || fail "macOS would refuse $zip."
app_sum=$(cut -d ' ' -f 1 "$dir/$zip.sha256")

mkdir -p nix
cat > nix/release.json <<EOF
{
  "version": "$version",
  "sha256": {
    "macos-arm64": "$macos_arm64",
    "macos-x86_64": "$macos_x86_64",
    "linux-x86_64": "$linux_x86_64",
    "linux-arm64": "$linux_arm64"
  },
  "app": "$app_sum"
}
EOF
if [ -n "$(git status --porcelain nix/release.json)" ]; then
    # Nix only sees files git knows about.
    git add nix/release.json
    if command -v nix >/dev/null; then
        nix build --no-link --print-out-paths .#gaffer .#gaffer-app
    fi
    git commit -q -m "Publish $version to Nix" nix/release.json
    git push --no-verify origin main
fi

url="https://github.com/$repo/releases/download/$tag"
cat > "$dir/gaffer.rb" <<EOF
class Gaffer < Formula
  desc "Studio lighting daemon, CLI, TUI, and MCP server for Elgato lights"
  homepage "https://github.com/$repo"
  license "GPL-3.0-or-later"

  on_macos do
    depends_on macos: :sequoia

    on_arm do
      url "$url/gaffer-macos-arm64.tar.gz"
      sha256 "$macos_arm64"
    end
    on_intel do
      url "$url/gaffer-macos-x86_64.tar.gz"
      sha256 "$macos_x86_64"
    end
  end

  on_linux do
    on_arm do
      url "$url/gaffer-linux-arm64.tar.gz"
      sha256 "$linux_arm64"
    end
    on_intel do
      url "$url/gaffer-linux-x86_64.tar.gz"
      sha256 "$linux_x86_64"
    end
  end

  def install
    bin.install "bin/gafferd", "bin/gaffer", "bin/gaffer-tui", "bin/gaffer-mcp", "bin/gaffer-sim"
    prefix.install "COPYING", "licenses"
  end

  service do
    run [opt_bin/"gafferd"]
    keep_alive true
    log_path var/"log/gafferd.log"
    error_log_path var/"log/gafferd.log"
  end

  test do
    assert_equal "gaffer #{version}", shell_output("#{bin}/gaffer --version").strip
    assert_match "gafferd #{version}", shell_output("#{bin}/gafferd --version").strip
  end
end
EOF

# The tap only takes signed commits, so this signs them as this repo does.
signing=(-c commit.gpgSign=true)
for key in gpg.format user.signingkey gpg.ssh.allowedSignersFile; do
    value=$(git config --get "$key" || true)
    if [ -n "$value" ]; then signing+=(-c "$key=$value"); fi
done

cat > "$dir/gaffer-app.rb" <<EOF
cask "gaffer-app" do
  version "$version"
  sha256 "$app_sum"

  url "https://github.com/$repo/releases/download/v#{version}/Gaffer-#{version}.zip"
  name "Gaffer"
  desc "Native desktop studio lighting desk for Elgato lights"
  homepage "https://github.com/$repo"

  depends_on macos: :sequoia

  app "Gaffer.app"

  uninstall quit: "io.mineiro.gaffer"

  zap trash: [
    "~/Library/Application Support/gaffer",
    "~/Library/Logs/gaffer",
    "~/Library/Saved Application State/io.mineiro.gaffer.savedState",
  ]
end
EOF

git clone -q "https://github.com/$tap.git" "$dir/tap"
mkdir -p "$dir/tap/Formula" "$dir/tap/Casks"
cp "$dir/gaffer.rb" "$dir/tap/Formula/gaffer.rb"
cp "$dir/gaffer-app.rb" "$dir/tap/Casks/gaffer-app.rb"
if [ -z "$(git -C "$dir/tap" status --porcelain)" ]; then
    echo "the formula and the cask are already at $version."
else
    git -C "$dir/tap" add Formula/gaffer.rb Casks/gaffer-app.rb
    git -C "$dir/tap" "${signing[@]}" commit -q -m "gaffer $version"
    git -C "$dir/tap" push -q origin HEAD
fi
echo "Gaffer $version is on GitHub, Homebrew and Nix."
