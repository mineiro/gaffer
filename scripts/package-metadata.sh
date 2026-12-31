#!/usr/bin/env bash
# Render both package managers' pins from the same verified downloads.
# Only writes into the staging directory provided by scripts/publish.sh.
set -euo pipefail
version=${1:?usage: package-metadata.sh VERSION STAGING_DIR}
channel=$("$(dirname "$0")/release-version.sh" channel "$version")
cd "${2:?missing staging directory}"
repo=mineiro/gaffer
url="https://github.com/$repo/releases/download/v$version"
hash_of() { shasum -a 256 "$1" | cut -d ' ' -f 1; }
macos_arm64=$(hash_of gaffer-macos-arm64.tar.gz)
macos_x86_64=$(hash_of gaffer-macos-x86_64.tar.gz)
linux_x86_64=$(hash_of gaffer-linux-x86_64.tar.gz)
linux_arm64=$(hash_of gaffer-linux-arm64.tar.gz)
app_sum=$(hash_of "Gaffer-$version.zip")

mkdir -p nix tap/{Aliases,Formula,Casks}
cat > nix/preview.json <<EOF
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

brew_packages() {
    local formula=$1 class=$2 cask=$3 other_formula=$4 other_cask=$5
    # Homebrew detects X.Y.Z from the URL, but can drop a prerelease suffix.
    local explicit_version=""
    if [[ $channel != stable ]]; then explicit_version="  version \"$version\""$'\n'; fi
    cat > "tap/Formula/$formula.rb" <<EOF
class $class < Formula
  desc "Studio lighting daemon, CLI, TUI, and MCP server for Elgato lights"
  homepage "https://github.com/$repo"
${explicit_version}  license "GPL-3.0-or-later"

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

  conflicts_with "$other_formula", because: "both install the same commands and manage the same lighting daemon"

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

    cat > "tap/Casks/$cask.rb" <<EOF
cask "$cask" do
  version "$version"
  sha256 "$app_sum"

  url "https://github.com/$repo/releases/download/v#{version}/Gaffer-#{version}.zip"
  name "Gaffer"
  desc "Native desktop studio lighting desk for Elgato lights"
  homepage "https://github.com/$repo"

  conflicts_with cask: "$other_cask"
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
}

# The formula loader converts @ to AT only before digits. Resolve the public
# spelling through a tap alias before Homebrew derives the Ruby class name.
brew_packages gaffer-preview GafferPreview gaffer-app@preview gaffer gaffer-app
ln -sfn ../Formula/gaffer-preview.rb tap/Aliases/gaffer@preview
if [[ $channel == stable ]]; then
    cp nix/preview.json nix/release.json
    brew_packages gaffer Gaffer gaffer-app gaffer-preview gaffer-app@preview
fi
