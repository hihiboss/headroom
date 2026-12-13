#!/bin/bash
# Run explicitly on a release Mac. Local builds never contact Apple's notary service.
set -euo pipefail
: "${DEVELOPER_ID:?Set DEVELOPER_ID to the Developer ID Application certificate name}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to the notarytool Keychain profile name}"
if [[ "$DEVELOPER_ID" != "Developer ID Application: "* ]] ||
    ! security find-identity -v -p codesigning | grep -Fq "\"$DEVELOPER_ID\""; then
    printf '%s\n' 'Developer ID Application identity not found in the Keychain.' >&2
    exit 1
fi
xcrun --find notarytool >/dev/null
xcrun --find stapler >/dev/null
mkdir -p ".build" "dist"
stage="$(mktemp -d ".build/notary.XXXXXX")"
app="$stage/Headroom.app"
make test
make app APP="$app"
framework="$app/Contents/Frameworks/Sparkle.framework"
sparkle="$framework/Versions/B"
sign=(codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID")
"${sign[@]}" "$sparkle/XPCServices/Installer.xpc"
"${sign[@]}" --preserve-metadata=entitlements "$sparkle/XPCServices/Downloader.xpc"
"${sign[@]}" "$sparkle/Autoupdate"
"${sign[@]}" "$sparkle/Updater.app"
"${sign[@]}" "$framework"
"${sign[@]}" "$app/Contents/Helpers/Capture"
"${sign[@]}" "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$stage/submission.zip"
xcrun notarytool submit "$stage/submission.zip" --keychain-profile "$NOTARY_PROFILE" \
    --wait --output-format plist > "$stage/result.plist"
if [[ "$(plutil -extract status raw -o - "$stage/result.plist")" != Accepted ]]; then
    printf 'Notarization failed. See %s/result.plist\n' "$stage" >&2
    exit 1
fi
xcrun stapler staple "$app"
xcrun stapler validate "$app"
codesign --verify --deep --strict "$app"
spctl --assess --type execute --verbose "$app"
version="$(plutil -extract CFBundleShortVersionString raw -o - "$app/Contents/Info.plist")"
archive="dist/Headroom-$version-$(uname -m)-notarized.zip"
ditto -c -k --keepParent "$app" "$stage/final.zip"
mv "$stage/final.zip" "$archive"
shasum -a 256 "$archive"
if [[ -n "${HEADROOM_FEED_URL:-}" ]]; then
    make appcast APP="$app"
fi
