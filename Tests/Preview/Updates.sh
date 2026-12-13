#!/bin/bash
# Sparkle reads Bundle.main. Give the preview its own signed bundle and preferences.
set -euo pipefail
stage="$(mktemp -d ".build/preview.XXXXXX")"
app="$stage/Preview.app"
plist="$app/Contents/Info.plist"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
ditto ".build/debug/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
cp ".build/preview" "$app/Contents/MacOS/Preview"
cp "Resources/"*.png ".build/HeadroomBadge.png" "$app/Contents/Resources/"
cp "Info.plist" "$plist"
plutil -replace CFBundleIdentifier -string "local.headroom.preview.$(uuidgen)" "$plist"
plutil -replace CFBundleExecutable -string Preview "$plist"
plutil -insert SUFeedURL -string "http://127.0.0.1:9/appcast.xml" "$plist"
public="$(swift -e 'import CryptoKit; print(Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString())')"
plutil -insert SUPublicEDKey -string "$public" "$plist"
codesign --force --sign - "$app"
CFFIXED_USER_HOME="$PWD/$stage" "$app/Contents/MacOS/Preview" --window-test
