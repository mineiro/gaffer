#!/usr/bin/env bash
# Signs build/Gaffer.app, has Apple check it, and packs it: a disk image for people, and a zip
# for Homebrew and Nix. Runs nothing from the app, since this has the keys.
#
# SIGN_ID is a Developer ID Application identity in the keychain. For Apple's check it needs
# either NOTARY_PROFILE, made by `xcrun notarytool store-credentials`, or NOTARY_KEY (a .p8
# file), NOTARY_KEY_ID and NOTARY_ISSUER. With SKIP_NOTARY=1 it only signs, to try things out.
set -euo pipefail
cd "$(dirname "$0")/.."

app=build/Gaffer.app
team=Q6KH6YC652
out=build/release
: "${SIGN_ID:?needs a Developer ID Application identity}"
version=$(/usr/libexec/PlistBuddy -c 'Print GafferVersion' "$app/Contents/Info.plist")
[[ $version == "$(sed -n 's/^ *version: "\(.*\)"$/\1/p' packages/gui/package.blood)" ]] ||
    { echo "app version does not match the GUI package" >&2; exit 1; }
rm -rf "$out"
mkdir -p "$out/disk"

if [ -n "${NOTARY_PROFILE:-}" ]; then notary=(--keychain-profile "$NOTARY_PROFILE")
elif [ "${SKIP_NOTARY:-}" != 1 ]; then notary=(--key "${NOTARY_KEY:?}" --key-id "${NOTARY_KEY_ID:?}" --issuer "${NOTARY_ISSUER:?}")
fi

# notarize FILE STAPLE_TO: waits for Apple, and attaches its answer so that it also opens offline.
notarize() {
    if [ "${SKIP_NOTARY:-}" = 1 ]; then return; fi
    local answer id status
    answer=$(xcrun notarytool submit "$1" "${notary[@]}" --wait --timeout 30m --output-format json) || true
    id=$(plutil -extract id raw -o - - <<< "$answer") || { echo "Apple didn't answer: $answer" >&2; exit 1; }
    status=$(plutil -extract status raw -o - - <<< "$answer" || true)
    if [ "$status" != Accepted ]; then
        echo "Apple said $status:" >&2
        xcrun notarytool log "$id" "${notary[@]}" >&2 || true
        exit 1
    fi
    xcrun stapler staple -q "$2"
}

# From the inside out: sign the bundled daemon first, then the app bundle itself.
for part in "$app/Contents/MacOS/gafferd" "$app"; do
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$part"
done
codesign --verify --deep --strict -R="anchor apple generic and certificate leaf[subject.OU] = \"$team\"" "$app"

ditto -c -k --keepParent "$app" "$out/check.zip"
notarize "$out/check.zip" "$app"
rm "$out/check.zip"
# Without the Mac's extra files, which other unzippers would leave in the app, breaking its signature.
ditto -c -k --norsrc --noextattr --keepParent "$app" "$out/Gaffer-$version.zip"

ditto "$app" "$out/disk/Gaffer.app"
ln -s /Applications "$out/disk/Applications"
hdiutil create -quiet -volname Gaffer -srcfolder "$out/disk" -fs HFS+ -format UDZO "$out/Gaffer-$version.dmg"
rm -rf "$out/disk"
codesign --timestamp --sign "$SIGN_ID" "$out/Gaffer-$version.dmg"
notarize "$out/Gaffer-$version.dmg" "$out/Gaffer-$version.dmg"

if [ "${SKIP_NOTARY:-}" != 1 ]; then
    spctl --assess --type execute "$app"
    spctl --assess --type open --context context:primary-signature "$out/Gaffer-$version.dmg"
fi
(cd "$out" && for f in Gaffer-*; do shasum -a 256 "$f" > "$f.sha256"; done)
echo "ok: $out"
