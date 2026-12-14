#!/usr/bin/env python3
"""Writes build/appcast.xml, the Sparkle feed attached to each GitHub release.

Usage: scripts/make-appcast.py   (after scripts/notarize.sh: needs build/Bar27.app and build/Bar27-<version>.zip)

The feed has a single item, the current version: the app reads it from
releases/latest/download/appcast.xml (SUFeedURL), so it always points at the newest release.
The zip is signed with the EdDSA key whose public half is SUPublicEDKey in project.yml. The private
key is read from the file named by BAR27_SPARKLE_KEY (default: ~/.config/bar27/sparkle_ed25519.key,
exported once with `generate_keys --account bar27 -x <file>`), so the script never waits on a
keychain prompt; without that file it falls back to the keychain account "bar27".
The release notes are the changelog section.
"""
import datetime
import email.utils
import html
import os
import pathlib
import plistlib
import re
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parent.parent
info = plistlib.loads((root / "build/Bar27.app/Contents/Info.plist").read_bytes())
version, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
minimum = info["LSMinimumSystemVersion"]
archive = root / f"build/Bar27-{version}.zip"
if not archive.exists():
    sys.exit(f"ERROR: {archive} is missing, run scripts/notarize.sh")


def changelog_section(version):
    text = (root / "CHANGELOG.md").read_text()
    match = re.search(rf"^## \[{re.escape(version)}\][^\n]*\n(.*?)(?=^## \[|\Z)", text, re.M | re.S)
    if not match:
        sys.exit(f"ERROR: CHANGELOG.md has no section for {version}")
    return match.group(1).strip()


def inline(text):
    text = html.escape(text, quote=False)
    text = re.sub(r"`([^`]+)`", r"<code>\1</code>", text)
    text = re.sub(r"\*\*([^*]+)\*\*", r"<b>\1</b>", text)
    return re.sub(r"\[([^\]]+)\]\(([^)]+)\)", lambda m: '<a href="%s">%s</a>' % (m.group(2).replace('"', "&quot;"), m.group(1)), text)


def to_html(markdown):
    """The subset the changelog uses: `### Heading`, `- item`, plain paragraphs."""
    out, in_list = [], False
    for line in markdown.splitlines():
        item = line.startswith("- ")
        if in_list and not item:
            out.append("</ul>")
            in_list = False
        if item:
            if not in_list:
                out.append("<ul>")
                in_list = True
            out.append(f"<li>{inline(line[2:])}</li>")
        elif line.startswith("### "):
            out.append(f"<h3>{inline(line[4:])}</h3>")
        elif line.strip():
            out.append(f"<p>{inline(line)}</p>")
    if in_list:
        out.append("</ul>")
    return "\n".join(out)


def sign(path):
    tools = sorted(root.glob("build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update"))
    if not tools:
        sys.exit("ERROR: sign_update not found, run scripts/build.sh first")
    key = pathlib.Path(os.environ.get("BAR27_SPARKLE_KEY", "~/.config/bar27/sparkle_ed25519.key")).expanduser()
    source = ["--ed-key-file", str(key)] if key.exists() else ["--account", "bar27"]
    result = subprocess.run([str(tools[0]), *source, str(path)], capture_output=True, text=True)
    if result.returncode != 0:
        sys.exit(f"ERROR: sign_update failed: {result.stderr.strip()}")
    return result.stdout.strip()  # sparkle:edSignature="…" length="…"


notes = to_html(changelog_section(version))
if "]]>" in notes:
    sys.exit("ERROR: the release notes contain ']]>'")
url = f"https://github.com/ATTILA-KRB/bar27/releases/download/v{version}/{archive.name}"
date = email.utils.format_datetime(datetime.datetime.now(datetime.timezone.utc))
feed = f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Bar27</title>
    <link>https://github.com/ATTILA-KRB/bar27</link>
    <item>
      <title>Bar27 {version}</title>
      <pubDate>{date}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{minimum}</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/ATTILA-KRB/bar27/releases</sparkle:fullReleaseNotesLink>
      <description><![CDATA[
{notes}
]]></description>
      <enclosure url="{url}" type="application/octet-stream" {sign(archive)} />
    </item>
  </channel>
</rss>
"""
(root / "build/appcast.xml").write_text(feed)
print(f"Appcast: build/appcast.xml ({version}, build {build})")
