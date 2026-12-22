#!/usr/bin/env python3
"""Makes the install page, the itms-services manifest and version.json.

    make_site.py empty <site folder>                            the page before the first build
    make_site.py notes <notes.txt> <notes.md>                   git log subjects (standard input) -> text and release notes
    make_site.py build <site folder> <Tern.ipa> <info.json> <notes.txt>   needs VERSION and BUILD

Commit subjects are untrusted text. They are cleaned here and then escaped for each format.
"""
import base64
import datetime
import hashlib
import html
import json
import os
import pathlib
import plistlib
import re
import shutil
import sys
import unicodedata
import urllib.parse

PAGE_URL = "https://toastyy-1.github.io/ssh-app/"
REPOSITORY_URL = "https://github.com/toastyy-1/ssh-app"
MANIFEST_URL = PAGE_URL + "manifest.plist"
# The app has the same constant in App/Tern/Updates/UpdateChannel.swift.
INSTALL_URL = "itms-services://?action=download-manifest&url=" + urllib.parse.quote(MANIFEST_URL, safe="")

ROOT = pathlib.Path(__file__).resolve().parents[2]
MAXIMUM_NOTES = 20


def clean_line(text, limit=120):
    """One line without control, invisible or direction-changing characters."""
    kept = "".join(" " if c in "\t\r\n" else c for c in text
                   if c in "\t\r\n" or unicodedata.category(c) not in ("Cc", "Cf", "Cs", "Co", "Cn", "Zl", "Zp"))
    kept = " ".join(kept.split())
    return kept if len(kept) <= limit else kept[:limit - 1].rstrip() + "…"


def make_notes(log):
    lines = [line for line in (clean_line(line) for line in log.split("\n")) if line]
    more = len(lines) - MAXIMUM_NOTES
    return lines[:MAXIMUM_NOTES] + ([f"And {more} more changes"] if more > 0 else [])


def release_markdown(notes):
    """Four spaces make a code block, so names, links and pictures in a commit subject have no effect."""
    body = "\n".join(f"    {line}" for line in notes)
    return (f"Install: {PAGE_URL}\n\nChanges:\n\n{body}\n\n"
            "Check the origin of the file: `gh attestation verify Tern.ipa --repo toastyy-1/ssh-app`\n")


def csp_hash(text):
    return "'sha256-" + base64.b64encode(hashlib.sha256(text.encode()).digest()).decode() + "'"


def content_security_policy(page):
    """Nothing can load except the icon and the exact inline style and script of this page."""
    style = re.search(r"<style>(.*?)</style>", page, re.S).group(1)
    script = re.search(r"<script>(.*?)</script>", page, re.S).group(1)
    return (f"default-src 'none'; img-src 'self'; style-src {csp_hash(style)}; script-src {csp_hash(script)}; "
            "base-uri 'none'; form-action 'none'")


def render(template, state, values):
    """Keeps the parts between `<!-- if state -->` and `<!-- end -->` of this state, and fills in the escaped values.

    `NOTES` is a list; all other values are text.
    """
    page = re.sub(r"[ \t]*<!-- if ([\w-]+) -->\n(.*?)[ \t]*<!-- end -->\n",
                  lambda match: match[2] if match[1] == state else "", template, flags=re.S)
    values = {**values, "CSP": content_security_policy(page)}

    def fill(match):
        value = values[match[1]]
        if isinstance(value, list):
            return "\n".join(f"      <li>{html.escape(line)}</li>" for line in value)
        return html.escape(str(value))

    return re.sub(r"\{\{(\w+)\}\}", fill, page)


def manifest(build, bundle_id, version):
    # The .ipa is on GitHub Pages next to this file and not in the GitHub release: a release download is a redirect to
    # another host with an address that expires, and Pages gives a direct HTTPS address without a login. The build
    # number in the name prevents that a cached manifest and a newer file get mixed.
    assets = [
        {"kind": "software-package", "url": f"{PAGE_URL}Tern-{build}.ipa"},
        {"kind": "display-image", "url": f"{PAGE_URL}icon-57.png"},
        {"kind": "full-size-image", "url": f"{PAGE_URL}icon-512.png"},
    ]
    metadata = {"bundle-identifier": bundle_id, "bundle-version": version, "kind": "software", "title": "Tern"}
    return plistlib.dumps({"items": [{"assets": assets, "metadata": metadata}]})


def version_file(version, build, minimum_os, published, sha256, size, notes):
    return json.dumps({
        "version": version, "build": build, "minimumOS": minimum_os, "publishedAt": published,
        "sha256": sha256, "size": size, "notes": "\n".join(f"• {line}" for line in notes),
    }, ensure_ascii=False, indent=2) + "\n"


def deployment_target():
    project = (ROOT / "App/Tern.xcodeproj/project.pbxproj").read_text()
    return re.search(r"IPHONEOS_DEPLOYMENT_TARGET = ([\d.]+);", project).group(1)


def short_os(version):
    return re.sub(r"\.0$", "", version)


def make_page(folder, state, values):
    folder.mkdir(parents=True, exist_ok=True)
    template = (ROOT / "site/index.html").read_text()
    (folder / "index.html").write_text(render(template, state, {"REPOSITORY_URL": REPOSITORY_URL, **values}))
    shutil.copy(ROOT / "App/Tern/Assets.xcassets/AppIcon.appiconset/icon.png", folder / "icon.png")


def make_empty(folder):
    make_page(folder, "no-build",
              {"MINIMUM_OS": short_os(deployment_target()), "RELEASE_URL": f"{REPOSITORY_URL}/releases"})


def make_build(folder, ipa, info, notes, version, build, time):
    data = ipa.read_bytes()
    sha256 = hashlib.sha256(data).hexdigest()
    published = time.strftime("%Y-%m-%dT%H:%M:%SZ")
    make_page(folder, "build", {
        "VERSION": version, "BUILD": build, "INSTALL_URL": INSTALL_URL, "SHA256": sha256, "NOTES": notes,
        "PUBLISHED_AT": published, "DATE": f"{time.day} {time:%B %Y}", "SIZE": f"{len(data) / 1e6:.1f} MB",
        "MINIMUM_OS": short_os(info["minimumOS"]), "RELEASE_URL": f"{REPOSITORY_URL}/releases/tag/v{version}-{build}",
    })
    (folder / "manifest.plist").write_bytes(manifest(build, info["bundle_id"], version))
    (folder / "version.json").write_text(
        version_file(version, build, info["minimumOS"], published, sha256, len(data), notes))
    (folder / f"Tern-{build}.ipa").write_bytes(data)


def main():
    command, *arguments = sys.argv[1:] or [""]
    paths = [pathlib.Path(argument) for argument in arguments]
    if command == "empty":
        make_empty(paths[0])
    elif command == "notes":
        # `git log` output can contain bytes that are not UTF-8.
        notes = make_notes(sys.stdin.buffer.read().decode("utf-8", "replace")) or ["Small improvements"]
        paths[0].write_text("\n".join(notes) + "\n")
        paths[1].write_text(release_markdown(notes))
    elif command == "build":
        folder, ipa, info, notes = paths
        make_build(folder, ipa, json.loads(info.read_text()), notes.read_text().splitlines(),
                   os.environ["VERSION"], int(os.environ["BUILD"]), datetime.datetime.now(datetime.timezone.utc))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
