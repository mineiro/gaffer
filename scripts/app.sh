#!/usr/bin/env bash
# Builds build/Gaffer.app with gaffer-gui, gafferd, icon, and license notices inside.
# With --universal, builds for both Apple silicon and Intel Macs.
# Signs ad hoc for this Mac; scripts/sign.sh signs a release with a Developer ID.
set -euo pipefail
cd "$(dirname "$0")/.."

targets=$(uname -m | sed 's/arm64/aarch64/')
[ "${1:-}" = --universal ] && targets="aarch64 x86_64"
version=$(sed -n 's/^ *version: "\(.*\)"$/\1/p' packages/gui/package.blood)
plist=$(scripts/release-version.sh plist "$version")

rm -rf build/app-gui-* build/app-daemon-*
mkdir -p build
build_slice() (
    local t=$1
    # The default Intel build loses illuminated fader dots under Rosetta.
    if [ "$t" = x86_64 ]; then export BLOOD_CPU=generic; fi
    blood build --release --target "$t-apple-darwin" gaffer.gui.main -o "build/app-gui-$t"
    blood build --release --target "$t-apple-darwin" gafferd.main    -o "build/app-daemon-$t"
)
for t in $targets; do build_slice "$t"; done

app=build/Gaffer.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Licenses"
lipo -create build/app-gui-*    -output "$app/Contents/MacOS/gaffer-gui"
lipo -create build/app-daemon-* -output "$app/Contents/MacOS/gafferd"

if otool -L "$app/Contents/MacOS/gaffer-gui" "$app/Contents/MacOS/gafferd" \
    | grep -E "^[[:space:]]" \
    | grep -vE "^[[:space:]]+(/usr/lib|/System)/"; then
    echo "the app still needs non-system libraries from this Mac" >&2
    exit 1
fi

if [ -f assets/icon/Gaffer.icns ]; then
    cp assets/icon/Gaffer.icns "$app/Contents/Resources/Gaffer.icns"
fi
cat > "$app/Contents/Resources/Credits.html" <<HTML
<div style="font: 11px -apple-system; text-align: center">
Gaffer $version<br>
Studio lights, on cue.<br><br>
<a href="https://github.com/mineiro/gaffer">github.com/mineiro/gaffer</a> &middot; <a href="https://mineiro.io/oficina/gaffer">mineiro.io/oficina/gaffer</a><br><br>
Written in <a href="https://github.com/anomalyco/blood">Blood</a>. Licences are in the app's Resources.
</div>
HTML
cp COPYING "$app/Contents/Resources/Licenses/Gaffer.txt"
cat licenses/blood/LICENSE licenses/blood/THIRD-PARTY-NOTICES.md licenses/blood/UNICODE-LICENSE.txt \
    > "$app/Contents/Resources/Licenses/Blood.txt"

printf '%s\n' "$plist" > "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"

# Inside out: auxiliary executable first, then the app bundle itself.
codesign --force --sign - "$app/Contents/MacOS/gafferd"
codesign --force --sign - "$app"
echo "built $app ($version)"
