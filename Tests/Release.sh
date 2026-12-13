#!/bin/bash
# Exercise two consecutive releases using a disposable key, without touching GitHub or Keychain.
set -euo pipefail
mkdir -p ".build"
stage="$(mktemp -d ".build/test-release.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Headroom.app"
export UNIVERSAL=1
export HEADROOM_KEY_FILE="$stage/key"
unset HEADROOM_PREVIOUS_FEED
public="$(swift -e '
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
try key.rawRepresentation.base64EncodedData().write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print(key.publicKey.rawRepresentation.base64EncodedString())
' "$HEADROOM_KEY_FILE")"
export HEADROOM_PUBLIC_KEY="$public"
export HEADROOM_FEED_URL="https://github.com/example/headroom/releases/latest/download/appcast.xml"
export HEADROOM_RELEASE_TAG="v1.5.0"
export HEADROOM_DOWNLOAD_URL="https://github.com/example/headroom/releases/download/$HEADROOM_RELEASE_TAG/"
make app APP="$app"
bash "Scripts/Appcast.sh" "$app" "$stage/first"

export HEADROOM_PREVIOUS_FEED="$stage/first/appcast.xml"
export HEADROOM_RELEASE_TAG="v1.5.1"
export HEADROOM_DOWNLOAD_URL="https://github.com/example/headroom/releases/download/$HEADROOM_RELEASE_TAG/"
plist="$app/Contents/Info.plist"
first="$(plutil -extract CFBundleVersion raw -o - "$plist")"
cp "Info.plist" "$plist"
bash "Scripts/ConfigureUpdates.sh" "$app"
test "$(plutil -extract CFBundleVersion raw -o - "$plist")" -eq "$((first + 1))"
test "$(plutil -extract CFBundleShortVersionString raw -o - "$plist")" = "1.5.1"
test "$(plutil -extract SUFeedURL raw -o - "$plist")" = "$HEADROOM_FEED_URL"
codesign --force --sign - "$app"
bash "Scripts/Appcast.sh" "$app" "$stage/second"

# Modify the actual enclosure, which is inside the signed part of the XML.
python3 - "$HEADROOM_PREVIOUS_FEED" <<'PY'
import sys
from pathlib import Path

feed = Path(sys.argv[1])
data = feed.read_bytes()
if b"/download/v1.5.0/" not in data:
    sys.exit("Missing versioned ZIP URL")
feed.write_bytes(data.replace(b"/download/v1.5.0/", b"/download/v0.0.1/"))
PY
if bash "Scripts/Appcast.sh" "$app" "$stage/tampered" > "$stage/rejection.log" 2>&1; then
    printf '%s\n' 'A modified previous feed was accepted.' >&2
    exit 1
fi
grep -q 'failed to pass signing verification' "$stage/rejection.log"
printf '%s\n' 'Two signed universal releases passed. Modified feed rejected.'
