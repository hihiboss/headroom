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

    def configure(url, allowed, **options):
        plist.write_bytes(plistlib.dumps(info))
        result = subprocess.run(
            ["bash", "Scripts/ConfigureUpdates.sh", folder],
            env={"PATH": os.environ["PATH"], "HEADROOM_FEED_URL": url,
                 "HEADROOM_PUBLIC_KEY": key, **options},
            capture_output=True,
        )
        if (result.returncode == 0) != allowed:
            raise SystemExit(f"Unexpected update policy for {url} {options}")
        return plistlib.loads(plist.read_bytes())

    for url, allowed in [
        ("http://updates.example.org/appcast.xml", False),
        ("https://updates.example.org/appcast.xml?token=test", False),
        ("https://updates.example.org/appcast.xml", True),
    ]:
        built = configure(url, allowed)
        if allowed and built.get("SUFeedURL") != url:
            raise SystemExit("Update feed missing from the built app.")

    previous = Path(folder) / "appcast.xml"
    previous.write_text("""<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
      <channel><item>
        <sparkle:version>42</sparkle:version>
        <sparkle:shortVersionString>1.9.9</sparkle:shortVersionString>
      </item></channel></rss>""")
    feed = "https://example.org/appcast.xml"
    configure("", False, HEADROOM_RELEASE_TAG="v1.5.0")
    for tag in ("1.10.0", "v1.10", "v1.10.0-beta.1", "v01.10.0", "v1.9.9", "v1.2.0"):
        configure(feed, False, HEADROOM_RELEASE_TAG=tag, HEADROOM_PREVIOUS_FEED=str(previous))
    built = configure(feed, True, HEADROOM_RELEASE_TAG="v1.10.0", HEADROOM_PREVIOUS_FEED=str(previous))
    if built["CFBundleShortVersionString"] != "1.10.0" or built["CFBundleVersion"] != "43":
        raise SystemExit("Tag or build number did not reach the application bundle.")
