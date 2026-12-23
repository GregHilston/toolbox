#!/usr/bin/env python3
"""Search Reddit and read threads through the Arctic Shift archive.

Never contacts reddit.com: it blocks every host we own, and retrying from home
only gets the IP flagged longer. The archive (arctic-shift.photon-reddit.com)
lags Reddit and its scores can be stale; "top" is sorted client-side. When it
is down there is no second route, so callers stop and try later.

A module, imported by fetch-thread.py, reddit-search.py and notes-triage-fetch.py.
"""

from __future__ import annotations

import fcntl
import http.client
import json
import re
import time
import urllib.request
from dataclasses import asdict, dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import TextIO
from urllib.error import HTTPError
from urllib.parse import urlencode

BASE = "https://www.reddit.com"
ARCTIC = "https://arctic-shift.photon-reddit.com/api"
USER_AGENT = "toolbox-fetch-reddit"
PERIOD_SECONDS = {"hour": 3600, "day": 86400, "week": 7 * 86400, "month": 30 * 86400, "year": 365 * 86400}
# Closer calls time out.
GAP_SECONDS = 6
LOCK = Path.home() / ".cache/arctic-shift.lock"


class RedditError(RuntimeError):
    """The archive failed or refused a request; the message says how."""


@dataclass
class Post:
    id: str
    subreddit: str
    title: str
    url: str
    author: str = ""
    created: str = ""
    score: int | None = None
    comments: int | None = None
    body: str = ""


@dataclass
class Comment:
    id: str
    parent_id: str
    author: str
    score: int | None
    depth: int
    created: str
    body: str


# ============================================================================
# Arctic Shift
# ============================================================================


def _stamp(lock: TextIO) -> None:
    lock.truncate(0)
    lock.write(str(time.time()))
    lock.flush()


def _get(url: str) -> dict:
    """One request, GAP_SECONDS after the last by any process on this host."""
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    LOCK.parent.mkdir(parents=True, exist_ok=True)
    with LOCK.open("a+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        lock.seek(0)
        wait = float(lock.read() or 0) + GAP_SECONDS - time.time()
        if wait > 0:
            time.sleep(wait)
        # First too: a killed request counts.
        _stamp(lock)
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                raw = resp.read()
        except HTTPError as e:
            raw = e.read()
        finally:
            _stamp(lock)
    return json.loads(raw)


def _arctic(path: str, **params: object) -> list:
    url = f"{ARCTIC}{path}?{urlencode(params)}"
    try:
        body = _get(url)
        if "Timeout" in str(body.get("error")):
            body = _get(url)
    except (OSError, http.client.HTTPException, ValueError) as e:
        body = {"error": repr(e)}
    if body.get("data") is None:
        raise RedditError(
            f"Arctic Shift {path}: {body.get('error')}. "
            "It is the only route to Reddit: try again later, and do not fetch reddit.com."
        )
    return body["data"]


def _iso(utc: float) -> str:
    return datetime.fromtimestamp(utc, timezone.utc).isoformat()


def _arctic_post(p: dict) -> Post:
    return Post(
        id=p["id"],
        subreddit=p.get("subreddit", ""),
        title=p.get("title", ""),
        url=BASE + p.get("permalink", ""),
        author=p.get("author", ""),
        created=_iso(p["created_utc"]) if p.get("created_utc") else "",
        score=p.get("score"),
        comments=p.get("num_comments"),
        body=p.get("selftext", ""),
    )


def _arctic_comments(nodes: list, depth: int = 0) -> list[Comment]:
    out: list[Comment] = []
    for node in sorted((n for n in nodes if n.get("kind") == "t1"), key=lambda n: -(n["data"].get("score") or 0)):
        c = node["data"]
        out.append(
            Comment(
                id=c["id"],
                parent_id=(c.get("parent_id") or "").removeprefix("t1_").removeprefix("t3_"),
                author=c.get("author") or "[deleted]",
                score=c.get("score"),
                depth=depth,
                created=_iso(c["created_utc"]) if c.get("created_utc") else "",
                body=c.get("body", ""),
            )
        )
        replies = c.get("replies")
        if isinstance(replies, dict):
            out += _arctic_comments(replies["data"]["children"], depth + 1)
    return out


# ============================================================================
# High level
# ============================================================================


def search(query: str, subreddit: str, sort: str = "relevance", period: str = "all", limit: int = 25) -> list[Post]:
    """Up to `limit` of the newest 100 posts matching `query` in one subreddit."""
    params: dict = {"query": query, "subreddit": subreddit, "limit": 100, "sort": "desc"}
    if period in PERIOD_SECONDS:
        params["after"] = _iso(time.time() - PERIOD_SECONDS[period])[:19]
    posts = [_arctic_post(p) for p in _arctic("/posts/search", **params)]
    if sort in ("top", "comments"):
        posts.sort(key=lambda p: p.comments or 0, reverse=True)
    return posts[:limit]


def fetch_thread(post_id: str, subreddit: str, limit: int | None = 25) -> tuple[Post, list[Comment]]:
    """The post and up to `limit` comments, top-voted first; None for all loaded."""
    found = _arctic("/posts/ids", ids=post_id)
    post = (
        _arctic_post(found[0])
        if found
        else Post(post_id, subreddit, "", f"{BASE}/r/{subreddit}/comments/{post_id}/", body="(post text unavailable: not in Arctic Shift)")
    )
    return post, _arctic_comments(_arctic("/comments/tree", link_id=post_id, limit=500))[:limit]


def extract_reddit_info(source: str) -> tuple[str, str]:
    """(post_id, subreddit) from a thread URL, 'r/sub/comments/id', or 'id sub'."""
    parts = source.split()
    if len(parts) == 2:
        return parts[0], parts[1]
    match = re.search(r"r/(\w+)/comments/(\w+)", source)
    if match:
        return match.group(2), match.group(1)
    raise ValueError(
        "Could not parse Reddit source. Expected:\n"
        "  - URL: https://reddit.com/r/python/comments/abc123/title\n"
        "  - Shorthand: r/python/comments/abc123\n"
        "  - Post ID + sub: abc123 python"
    )


def format_thread(post: Post, comments: list[Comment], mark: str = "") -> str:
    """Markdown, replies indented under their parents; `mark` flags one comment id."""
    byline = " | ".join(x for x in (f"**r/{post.subreddit}**", post.author and f"u/{post.author}", post.created[:10]) if x)
    lines = [f"# {post.title or post.url}", byline, ""]
    if post.body:
        lines += [post.body, ""]
    for c in comments:
        indent = "  " * c.depth
        score = c.score if c.score is not None else "?"
        flag = "  <-- SAVED COMMENT" if c.id == mark else ""
        lines.append(f"{indent}**u/{c.author}** ({score} points){flag}:")
        lines += [f"{indent}> {ln}" for ln in c.body.splitlines()]
        lines.append("")
    return "\n".join(lines)


def convert_reddit(source: str, output_format: str = "markdown", limit: int = 25) -> str:
    """fetch-thread.py's entry point."""
    post_id, subreddit = extract_reddit_info(source)
    post, comments = fetch_thread(post_id, subreddit, limit)
    if output_format == "json":
        return json.dumps({"post": asdict(post), "comments": [asdict(c) for c in comments]}, indent=2)
    return format_thread(post, comments)
