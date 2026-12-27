#!/usr/bin/env bash
# Installs the Blood version pinned in workspace.blood into DIR, for GitHub's runners.
# The download must match a hash below, so a replaced release is refused.
# To change version, update the pin, these hashes from Blood's release page, and the
# notices in licenses/blood.
set -euo pipefail
dir=${1:?usage: install-blood.sh DIR}

version=$(sed -n 's/^ *toolchain: "\(.*\)"$/\1/p' "$(dirname "$0")/../workspace.blood")
case "$version $(uname -sm)" in
    "0.0.25 Darwin arm64")
        host=macos-arm64
        hash=d480f13c805a11a829297fd5dcc9cb0cef71fbcbbacae87725dd3edaabdbe566 ;;
    "0.0.25 Linux x86_64")
        host=linux-x86_64
        hash=0c5e90877eda2a174500dbe02f37b35b0c5e771a7e60919b3eb42cb517fd7e84 ;;
    "0.0.25 Linux aarch64")
        host=linux-arm64
        hash=68a0dd09f4386ee8a39c4120857e015fc94afa1830ca98341bb7a0fb294b2249 ;;
    *)
        echo "no hash for Blood '$version' on $(uname -sm)" >&2
        exit 1 ;;
esac

mkdir -p "$dir"
archive=$(mktemp)
trap 'rm -f "$archive"' EXIT
curl --proto '=https' --tlsv1.2 -fsSL --retry 3 -o "$archive" \
    "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-$host.tar.gz"
echo "$hash  $archive" | shasum -a 256 -c - >/dev/null
tar -xzf "$archive" -C "$dir"
"$dir/blood" --version
