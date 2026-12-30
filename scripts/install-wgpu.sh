#!/usr/bin/env bash
# Installs wgpu-native, which gaffer-gui draws with on Linux, into DIR: its headers and only
# its static library, so gaffer-gui links it in and needs no copy on the target system.
# The download must match a hash below, so a replaced release is refused. To change version,
# update these hashes from wgpu-native's release page and the notices in licenses/wgpu-native.
set -euo pipefail
dir=${1:?usage: install-wgpu.sh DIR}

version=v29.0.1.1
case "$(uname -sm)" in
    "Linux x86_64")
        host=linux-x86_64
        hash=95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a ;;
    "Linux aarch64")
        host=linux-aarch64
        hash=015fcdf1dbae82e614a783cc38017e5399ae0927a889fe9b69c9b664bc61b47a ;;
    *)
        echo "no wgpu-native for $(uname -sm)" >&2
        exit 1 ;;
esac

archive=$(mktemp)
unpacked=$(mktemp -d)
trap 'rm -rf "$archive" "$unpacked"' EXIT
curl --proto '=https' --tlsv1.2 -fsSL --retry 3 -o "$archive" \
    "https://github.com/gfx-rs/wgpu-native/releases/download/$version/wgpu-$host-release.zip"
echo "$hash  $archive" | sha256sum -c - >/dev/null
unzip -q "$archive" 'include/*' 'lib/libwgpu_native.a' -d "$unpacked"
mkdir -p "$dir/lib"
cp -R "$unpacked/include" "$dir/"
cp "$unpacked/lib/libwgpu_native.a" "$dir/lib/"
echo "wgpu-native $version in $dir"
