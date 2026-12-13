"""Verify the update policy without reading signing keys or contacting a server."""

import base64
import os
import plistlib
import subprocess
import tempfile
from pathlib import Path

with Path("Info.plist").open("rb") as file:
    info = plistlib.load(file)

if not (info.get("SURequireSignedFeed") is True
        and info.get("SUVerifyUpdateBeforeExtraction") is True
        and info.get("SUSignedFeedFailureExpirationInterval") == 0):
    raise SystemExit("Update signatures must be mandatory, including before extraction.")

# Reassess GHSA-rw5q-p75w-q253 if the app adopts the sandboxed installer.
if info.get("SUEnableInstallerLauncherService"):
    raise SystemExit("Review the Sparkle installer configuration before enabling it.")

with tempfile.TemporaryDirectory() as folder:
    plist = Path(folder) / "Contents" / "Info.plist"
    plist.parent.mkdir()
    key = base64.b64encode(os.urandom(32)).decode()
    for url, allowed in [
        ("http://updates.example.org/appcast.xml", False),
        ("https://updates.example.org/appcast.xml?token=test", False),
        ("https://updates.example.org/appcast.xml", True),
    ]:
        plist.write_bytes(plistlib.dumps(info))
        result = subprocess.run(
            ["bash", "Scripts/ConfigureUpdates.sh", folder],
            env={**os.environ, "HEADROOM_FEED_URL": url, "HEADROOM_PUBLIC_KEY": key},
            capture_output=True,
        )
        if (result.returncode == 0) != allowed:
            raise SystemExit(f"Unexpected update policy for {url}")
        if allowed and plistlib.loads(plist.read_bytes()).get("SUFeedURL") != url:
            raise SystemExit("Update feed missing from the built app.")
