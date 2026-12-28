#!/usr/bin/env bash
# Builds build/gaffer-app-linux-ARCH.tar.gz on Linux for any CPU of its kind, with static
# wgpu-native from scripts/install-wgpu.sh in WGPU linked in, laid out to unpack cleanly
# into /usr/local or ~/.local. Needs Clang 19, Wayland/XCB/FreeType/HarfBuzz/Fontconfig/D-Bus
# -dev packages, and wgpu-native headers copied into /usr/local/include/webgpu.
set -euo pipefail
wgpu=${1:?usage: linux-app.sh WGPU_DIR}
cd "$(dirname "$0")/.."
[ "$(uname -s)" = Linux ] || { echo "build it on Linux" >&2; exit 1; }
wgpu=$(cd "$wgpu" && pwd)

if [ ! -f /usr/local/include/webgpu/wgpu.h ] && [ ! -f /usr/include/webgpu/wgpu.h ]; then
    echo "copy $wgpu/include/webgpu into /usr/local/include first" >&2
    exit 1
fi

cc=$(mktemp)
trap 'rm -f "$cc"' EXIT
clang=$(command -v clang-19 || command -v clang)
printf '#!/bin/sh\nexec %s -DUI_LINUX_HAS_WGPU=1 -L%s/lib "$@"\n' "$clang" "$wgpu" > "$cc"
chmod +x "$cc"

arch=$(uname -m | sed 's/aarch64/arm64/')
dir=build/gaffer-app-linux-$arch
rm -rf "$dir" "$dir.tar.gz"
mkdir -p "$dir/bin" "$dir/share/applications" "$dir/share/licenses/gaffer"

blood pkg fetch
BLOOD_CC=$cc BLOOD_CPU=generic blood build --release gaffer.gui.main -o "$dir/bin/gaffer-gui"

app=$dir/bin/gaffer-gui
said=$("$app" --version)
want=$(sed -n 's/^ *version: "\(.*\)"$/\1/p' packages/gui/package.blood)
[ "$said" = "gaffer-gui $want" ] || { echo "gaffer-gui says '$said', expected 'gaffer-gui $want'" >&2; exit 1; }
if grep -q wgpu <<< "$(ldd "$app")"; then
    echo "wgpu-native wasn't statically linked in" >&2
    exit 1
fi

sed 's|@BINDIR@/||g' data/io.mineiro.gaffer.desktop.in > "$dir/share/applications/io.mineiro.gaffer.desktop"
for sz in 16 32 64 128 256 512; do
    icon=assets/icon/linux/gaffer_${sz}.png
    [ -f "$icon" ] || continue
    mkdir -p "$dir/share/icons/hicolor/${sz}x${sz}/apps"
    cp "$icon" "$dir/share/icons/hicolor/${sz}x${sz}/apps/gaffer.png"
done

cp COPYING "$dir/share/licenses/gaffer/COPYING"
cat licenses/blood/LICENSE licenses/blood/THIRD-PARTY-NOTICES.md licenses/blood/UNICODE-LICENSE.txt \
    > "$dir/share/licenses/gaffer/Blood.txt"
cat licenses/wgpu-native/LICENSE.MIT licenses/wgpu-native/LICENSE.APACHE \
    > "$dir/share/licenses/gaffer/wgpu-native.txt"

tar --owner 0 --group 0 --numeric-owner -czf "$dir.tar.gz" -C "$dir" .
echo "built $dir.tar.gz ($want)"
