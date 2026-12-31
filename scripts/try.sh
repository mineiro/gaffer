#!/usr/bin/env bash
# Tries a release of Gaffer.app as someone new to it would, on a Mac with none of our tools:
# try.sh DIR VERSION, with the disk image and the zip in DIR.
set -euo pipefail
dir=$(cd "${1:?usage: try.sh DIR VERSION}" && pwd)
version=${2:?usage: try.sh DIR VERSION}
cd "$dir"
for f in "Gaffer-$version.dmg" "Gaffer-$version.zip"; do shasum -a 256 -c "$f.sha256"; done

work=$(mktemp -d)
trap 'hdiutil detach -quiet "$work/disk" || true; rm -rf "$work"' EXIT
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$work/disk" "Gaffer-$version.dmg"
[ "$(readlink "$work/disk/Applications")" = /Applications ]
ditto -x -k "Gaffer-$version.zip" "$work/zip"

for app in "$work/disk/Gaffer.app" "$work/zip/Gaffer.app"; do
    codesign --verify --deep --strict "$app"
    # As if a browser had just downloaded it.
    spctl --assess --type execute --verbose "$app"
    xcrun stapler validate -q "$app"
    [ "$(/usr/libexec/PlistBuddy -c 'Print GafferVersion' "$app/Contents/Info.plist")" = "$version" ]
    [ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")" = "${version%%-*}" ]
    grep -qF "Gaffer $version<br>" "$app/Contents/Resources/Credits.html"
    gui_said=$("$app/Contents/MacOS/gaffer-gui" --version)
    [ "$gui_said" = "gaffer-gui $version" ] || { echo "gaffer-gui says '$gui_said'" >&2; exit 1; }
    daemon_said=$("$app/Contents/MacOS/gafferd" --version)
    case "$daemon_said" in
        "gafferd $version"|"gafferd $version ("*")") ;;
        *) echo "gafferd says '$daemon_said'" >&2; exit 1 ;;
    esac
    [ -f "$app/Contents/Resources/Gaffer.icns" ] || { echo "Gaffer.icns is missing" >&2; exit 1; }
    [ -f "$app/Contents/Resources/Credits.html" ] || { echo "Credits.html is missing" >&2; exit 1; }
    [ -f "$app/Contents/Resources/Licenses/Gaffer.txt" ] || { echo "Gaffer.txt license is missing" >&2; exit 1; }
    [ -f "$app/Contents/Resources/Licenses/Blood.txt" ] || { echo "Blood.txt license is missing" >&2; exit 1; }
done
echo "ok: Gaffer $version runs on macOS $(sw_vers -productVersion), $(uname -m)"
