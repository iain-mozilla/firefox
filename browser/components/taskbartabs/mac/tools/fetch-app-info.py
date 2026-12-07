# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at http://mozilla.org/MPL/2.0/.

# Fetches a web app's name, start URL and best icon.
#
# Usage: python3 -I fetch-app-info.py <url> <download-dir>
#
# Prints a JSON object with "name", "start_url" and "icon" (a file in
# <download-dir>, or null). Uses the page's web app manifest if it has one,
# else its apple-touch-icon and <title>.
import json
import re
import sys
import urllib.parse
import urllib.request
from html.parser import HTMLParser

USER_AGENT = "Mozilla/5.0 (Macintosh) PWA-prototype-installer"
# Formats that sips can read. SVG isn't one of them.
RASTER_TYPES = {"image/png", "image/jpeg", "image/webp", "image/gif"}


def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=15) as response:
        return response.geturl(), response.read(5 * 1024 * 1024)


class HeadParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.links = []
        self.title = ""
        self._in_title = False

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "link" and attrs.get("href"):
            self.links.append(attrs)
        elif tag == "title":
            self._in_title = True

    def handle_endtag(self, tag):
        if tag == "title":
            self._in_title = False

    def handle_data(self, data):
        if self._in_title:
            self.title += data


def largest_size(sizes):
    best = 0
    for size in (sizes or "").split():
        if size == "any":
            return 4096
        m = re.match(r"(\d+)x(\d+)", size)
        if m:
            best = max(best, min(int(m.group(1)), int(m.group(2))))
    return best


def pick_manifest_icon(icons, manifest_url):
    candidates = []
    for icon in icons or []:
        src = icon.get("src")
        if not src:
            continue
        kind = icon.get("type", "")
        if kind and kind not in RASTER_TYPES:
            continue
        if not kind and src.lower().split("?")[0].endswith(".svg"):
            continue
        purposes = (icon.get("purpose") or "any").split()
        # Prefer icons meant to be shown as they are over maskable ones.
        score = (1 if "any" in purposes else 0, largest_size(icon.get("sizes")))
        candidates.append((score, urllib.parse.urljoin(manifest_url, src)))
    return max(candidates)[1] if candidates else None


def main():
    url, download_dir = sys.argv[1], sys.argv[2]
    page_url, html = fetch(url)
    parser = HeadParser()
    parser.feed(html.decode("utf-8", errors="replace"))

    name = parser.title.strip() or urllib.parse.urlsplit(page_url).hostname
    start_url = url
    icon_url = None

    manifest_link = next(
        (l for l in parser.links if "manifest" in l.get("rel", "").lower().split()),
        None,
    )
    if manifest_link:
        manifest_url = urllib.parse.urljoin(page_url, manifest_link["href"])
        try:
            manifest_url, body = fetch(manifest_url)
            manifest = json.loads(body)
            name = manifest.get("name") or manifest.get("short_name") or name
            if manifest.get("start_url"):
                candidate = urllib.parse.urljoin(manifest_url, manifest["start_url"])
                # Firefox only accepts a start URL on the page's origin.
                if (
                    urllib.parse.urlsplit(candidate)[:2]
                    == urllib.parse.urlsplit(page_url)[:2]
                ):
                    start_url = candidate
            icon_url = pick_manifest_icon(manifest.get("icons"), manifest_url)
        except Exception as e:
            print(f"Couldn't read the manifest: {e}", file=sys.stderr)

    if not icon_url:
        touch = [
            l for l in parser.links if "apple-touch-icon" in l.get("rel", "").lower()
        ]
        if touch:
            best = max(touch, key=lambda l: largest_size(l.get("sizes")))
            icon_url = urllib.parse.urljoin(page_url, best["href"])

    icon_path = None
    if icon_url:
        try:
            _, data = fetch(icon_url)
            icon_path = f"{download_dir}/icon-download"
            with open(icon_path, "wb") as f:
                f.write(data)
        except Exception as e:
            print(f"Couldn't download the icon: {e}", file=sys.stderr)

    print(json.dumps({"name": name.strip(), "start_url": start_url, "icon": icon_path}))


try:
    main()
except OSError as e:
    sys.exit(f"Couldn't fetch {sys.argv[1]}: {getattr(e, 'reason', e)}")
