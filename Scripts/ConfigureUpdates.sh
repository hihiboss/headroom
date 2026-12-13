#!/bin/bash
# Configure only the copy inside the app. Never put a signing secret in Info.plist.
set -euo pipefail
plist="$1/Contents/Info.plist"
if [[ -z "${HEADROOM_FEED_URL:-}" ]]; then
    exit 0
fi

public="${HEADROOM_PUBLIC_KEY:-}"
if [[ -z "$public" ]]; then
    public="$(.build/artifacts/sparkle/Sparkle/bin/generate_keys --account local.headroom.menubar -p)"
fi
python3 - "$plist" "$HEADROOM_FEED_URL" "$public" <<'PY'
import base64, plistlib, sys
from pathlib import Path
from urllib.parse import urlsplit

target, feed, public = sys.argv[1:]
url = urlsplit(feed)
if (not url.hostname or url.username is not None or url.password is not None or url.query or url.fragment
        or not url.path.endswith("/appcast.xml") or any(c.isspace() for c in feed) or url.port == 0):
    sys.exit("Use a feed URL ending in /appcast.xml without credentials or query parameters.")
if len(base64.b64decode(public, validate=True)) != 32:
    sys.exit("Invalid Ed25519 public key.")
plist = plistlib.loads(Path(target).read_bytes())
if url.scheme != "https":
    # Only the specified MagicDNS host can use a signed feed inside the encrypted tailnet.
    if not (url.scheme == "http" and url.hostname.endswith(".ts.net") and
            plist.get("SURequireSignedFeed") and plist.get("SUVerifyUpdateBeforeExtraction")):
        sys.exit("HTTPS is required for the update feed.")
    plist["NSAppTransportSecurity"] = {"NSExceptionDomains": {
        url.hostname: {"NSExceptionAllowsInsecureHTTPLoads": True}
    }}
plist.update(SUFeedURL=feed, SUPublicEDKey=public)
Path(target).write_bytes(plistlib.dumps(plist))
PY
