#!/usr/bin/env -S uv run
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Print the tarball URL of the newest nixos-unstable release at least N days old.

A fresh nixpkgs push gets days to be noticed before the weekly lock takes it.
The URL carries rev and lastModified: a bare release URL locks as 1980.
Prints nothing when the lock is already at or past that release.
Usage: delayed-rev.py [--days 3] [--lock flake.lock]
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.error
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
    """`.../nixos/unstable/nixos-27.05pre123.abc/x` -> `nixos/unstable/nixos-27.05pre`."""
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


def pick(entries: list[tuple[str, datetime]], cutoff: datetime, prefix: str) -> tuple[str, datetime]:
    old = [e for e in entries if e[1] <= cutoff]
    if not old:
        sys.exit(f"no release under {prefix} is older than {cutoff:%Y-%m-%dT%H:%M:%SZ}")
    return max(old, key=lambda e: e[1])


def locked(lock_json: str) -> tuple[datetime, str | None]:
    nodes = json.loads(lock_json)["nodes"]
    node = nodes[nodes["root"]["inputs"]["nixpkgs"]]["locked"]
    return datetime.fromtimestamp(node["lastModified"], timezone.utc), node.get("rev")


def release_url(key: str, rev: str, commit_time: datetime) -> str:
    return f"{RELEASES}{key}/nixexprs.tar.zst?rev={rev}&lastModified={int(commit_time.timestamp())}"


def get(url: str, method: str = "GET", headers: dict[str, str] | None = None):
    req = urllib.request.Request(url, method=method, headers=headers or {})
    for attempt in range(3):
        try:
            return urllib.request.urlopen(req, timeout=30)
        except urllib.error.URLError as e:
            transient = not isinstance(e, urllib.error.HTTPError) or e.code >= 500
            if not transient or attempt == 2:
                raise
            time.sleep(2)


def release_rev(key: str) -> str:
    return get(f"{RELEASES}{key}/git-revision").read().decode().strip()


def commit_time(rev: str) -> datetime:
    headers = {"Authorization": f"Bearer {t}"} if (t := os.environ.get("GH_TOKEN")) else {}
    with get(f"https://api.github.com/repos/NixOS/nixpkgs/commits/{rev}", headers=headers) as resp:
        return parse_date(json.load(resp)["commit"]["committer"]["date"])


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
    ap.add_argument("--lock", default="flake.lock")
    args = ap.parse_args()
    cutoff = datetime.now(timezone.utc) - timedelta(days=args.days)
    prefix = release_prefix(get(CHANNEL, "HEAD").geturl())
    key, date = pick(list_all(prefix), cutoff, prefix)
    print(f"{key} modified {date:%Y-%m-%dT%H:%M:%SZ} (cutoff {cutoff:%Y-%m-%dT%H:%M:%SZ})", file=sys.stderr)
    rev = release_rev(key)
    when = commit_time(rev)
    with open(args.lock) as f:
        lock_time, lock_rev = locked(f.read())
    if lock_rev == rev or lock_time >= when:
        print(f"lock ({lock_time:%Y-%m-%dT%H:%M:%SZ}) is at or past that release ({when:%Y-%m-%dT%H:%M:%SZ}): no pin", file=sys.stderr)
        return
    print(release_url(key, rev, when))


if __name__ == "__main__":
    main()
