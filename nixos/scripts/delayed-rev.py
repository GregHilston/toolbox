#!/usr/bin/env -S uv run
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Print the tarball URL of the newest nixos-unstable release at least N days old.

update-flake-lock takes the channel head, so a freshly poisoned nixpkgs lands in
the weekly PR within hours. CI passes this URL to `nix flake lock
--override-input`, which leaves a lock entry that still tracks the channel URL.
A channel release, unlike a bare branch commit, has full binary-cache coverage.
The S3 listing is used because each release has a marker object with a date.

Usage: delayed-rev.py [--days 3]
Prints the URL on stdout and the release and its date on stderr.
"""
from __future__ import annotations

import argparse
import sys
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta, timezone

CHANNEL = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst"
BUCKET = "https://nix-releases.s3.amazonaws.com/"
RELEASES = "https://releases.nixos.org/"
S3 = "{http://s3.amazonaws.com/doc/2006-03-01/}"


def parse_date(text: str) -> datetime:
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def release_prefix(channel_url: str) -> str:
    """`.../nixos/unstable/nixos-27.05pre123.abc/nixexprs.tar.zst` -> `nixos/unstable/nixos-27.05pre`."""
    key = urllib.parse.urlparse(channel_url).path.lstrip("/").rsplit("/", 1)[0]
    return key.split("pre")[0] + "pre"


def parse_listing(xml: str) -> tuple[list[tuple[str, datetime]], str | None]:
    root = ET.fromstring(xml)
    entries = [
        (c.findtext(f"{S3}Key"), parse_date(c.findtext(f"{S3}LastModified")))
        for c in root.iter(f"{S3}Contents")
    ]
    more = root.findtext(f"{S3}IsTruncated") == "true"
    return entries, root.findtext(f"{S3}NextMarker") if more else None


def pick(entries: list[tuple[str, datetime]], cutoff: datetime) -> tuple[str, datetime]:
    old = [e for e in entries if e[1] <= cutoff]
    if not old:
        sys.exit("no release old enough")
    return max(old, key=lambda e: e[1])


def get(url: str, method: str = "GET"):
    return urllib.request.urlopen(urllib.request.Request(url, method=method), timeout=30)


def list_all(prefix: str) -> list[tuple[str, datetime]]:
    entries, marker = [], ""
    while marker is not None:
        query = urllib.parse.urlencode({"prefix": prefix, "delimiter": "/", "marker": marker})
        page, marker = parse_listing(get(f"{BUCKET}?{query}").read().decode())
        entries += page
    return entries


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--days", type=int, default=3)
    args = ap.parse_args()
    cutoff = datetime.now(timezone.utc) - timedelta(days=args.days)
    prefix = release_prefix(get(CHANNEL, "HEAD").geturl())
    key, date = pick(list_all(prefix), cutoff)
    print(f"{key} modified {date:%Y-%m-%dT%H:%M:%SZ} (cutoff {cutoff:%Y-%m-%dT%H:%M:%SZ})", file=sys.stderr)
    print(f"{RELEASES}{key}/nixexprs.tar.zst")


if __name__ == "__main__":
    main()
