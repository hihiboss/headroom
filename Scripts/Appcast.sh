#!/bin/bash
# Stage an immutable ZIP before atomically switching the signed feed.
set -euo pipefail
app="${1:?Specify an already signed Headroom.app}"
tools=".build/artifacts/sparkle/Sparkle/bin"
plist="$app/Contents/Info.plist"
feed="$(plutil -extract SUFeedURL raw -o - "$plist")"
public="$(plutil -extract SUPublicEDKey raw -o - "$plist")"
version="$(plutil -extract CFBundleShortVersionString raw -o - "$plist")"
build="$(plutil -extract CFBundleVersion raw -o - "$plist")"
arch="$(uname -m)"
if [[ "${UNIVERSAL:-}" == 1 ]]; then
    for file in MacOS/Headroom Helpers/Capture Frameworks/Sparkle.framework/Sparkle; do
        xcrun lipo "$app/Contents/$file" -verify_arch arm64 x86_64
    done
    arch=universal
fi
archive="Headroom-$version-$build-$arch.zip"
dest="${2:-dist/updates}"
mkdir -p "$dest"
if [[ -e "$dest/$archive" ]]; then
    printf 'Already packaged %s. Increase the version and build number.\n' "$archive" >&2
    exit 1
fi

keys=(--account local.headroom.menubar)
if [[ -n "${HEADROOM_KEY_FILE:-}" ]]; then
    keys=(--ed-key-file "$HEADROOM_KEY_FILE")
fi
if [[ -n "${HEADROOM_PREVIOUS_FEED:-}" ]]; then
    # Refuse a key change that would strand existing installations.
    "$tools/sign_update" "${keys[@]}" --verify "$HEADROOM_PREVIOUS_FEED"
fi
prefix="${HEADROOM_DOWNLOAD_URL:-${feed%/*}/}"
python3 - "$feed" "$prefix" <<'PY'
from urllib.parse import urlsplit
import sys

feed, prefix = map(urlsplit, sys.argv[1:])
if (not prefix.hostname or prefix.username is not None or prefix.password is not None or prefix.port == 0
        or prefix.query or prefix.fragment or not sys.argv[2].endswith("/") or any(c.isspace() for c in sys.argv[2])):
    sys.exit("Use a download URL ending in / without credentials or query parameters.")
if prefix.scheme != "https" and not (feed.scheme == prefix.scheme == "http" and
        feed.hostname == prefix.hostname and prefix.hostname.endswith(".ts.net")):
    sys.exit("Use HTTPS or the same private Tailnet host as the feed.")
PY
codesign --verify --deep --strict "$app"
stage="$(mktemp -d ".build/appcast.XXXXXX")"
ditto -c -k --keepParent --norsrc "$app" "$stage/$archive"
"$tools/generate_appcast" "${keys[@]}" --maximum-deltas 0 --download-url-prefix "$prefix" "$stage"
"$tools/sign_update" "${keys[@]}" --verify "$stage/appcast.xml"
signature="$(python3 - "$stage/appcast.xml" "$prefix$archive" "$build" "$stage/$archive" "$version" <<'PY'
import os, sys, xml.etree.ElementTree as ET
xml, url, version, archive, short_version = sys.argv[1:]
item = ET.parse(xml).find("./channel/item")
enclosure = item.find("enclosure")
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
if (enclosure.get("url") != url or item.findtext(ns + "version") != version
        or item.findtext(ns + "shortVersionString", version) != short_version):
    sys.exit("Unexpected download URL or version.")
if int(enclosure.attrib["length"]) != os.path.getsize(archive):
    sys.exit("Incorrect archive size.")
print(enclosure.attrib[ns + "edSignature"])
PY
)"
"$tools/sign_update" "${keys[@]}" --verify "$stage/$archive" "$signature"
swift "Scripts/VerifyUpdate.swift" "$stage/$archive" "$signature" "$public"
mv "$stage/$archive" "$dest/$archive"
mv "$stage/appcast.xml" "$dest/appcast.xml"
shasum -a 256 "$dest/$archive"
