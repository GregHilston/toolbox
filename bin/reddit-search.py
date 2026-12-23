#!/usr/bin/env -S uv run
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Search subreddits for threads, without a login. Read one with fetch-thread.py.

Goes through fetch_reddit.py, which explains why it asks an archive. The archive
cannot search all of Reddit, so name at least one subreddit.

Usage:
    reddit-search.py "plotter mini 5" -r PlotterNotebook
    reddit-search.py "pocket notebook" -r EDC -r fountainpens
    reddit-search.py "dot grid" -r notebooks -s top -t year -n 50
    reddit-search.py "tomoe river" -r fountainpens --format json | jq .
"""

from __future__ import annotations

import argparse
import json
import sys
from dataclasses import asdict

from fetch_reddit import Post, RedditError, search


def format_markdown(posts: list[Post], query: str, subreddits: list[str], sort: str, period: str) -> str:
    scope = ", ".join(f"r/{s}" for s in subreddits)
    lines = [f'# Reddit search: "{query}"', "", f"scope: {scope} | sort: {sort} | time: {period}", ""]
    if not posts:
        return "\n".join(lines + ["_No results._"])
    for i, p in enumerate(posts, 1):
        lines.append(f"{i}. **{p.title}**")
        votes, comments = (x if x is not None else "?" for x in (p.score, p.comments))
        lines.append(f"   r/{p.subreddit} · {votes} votes · {comments} comments · {p.created[:10]} · u/{p.author}")
        lines.append(f"   {p.url}")
        lines.append("")
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Search Reddit without a login. Read a thread with: fetch-thread.py <url>",
    )
    parser.add_argument("query", help="search query")
    parser.add_argument(
        "-r", "--subreddit", action="append", required=True, metavar="NAME", help="subreddit to search (repeatable)"
    )
    parser.add_argument(
        "-s", "--sort", default="relevance", choices=["relevance", "hot", "top", "new", "comments"]
    )
    parser.add_argument(
        "-t", "--time", dest="period", default="all", choices=["hour", "day", "week", "month", "year", "all"]
    )
    parser.add_argument("-n", "--limit", type=int, default=25, help="max results per subreddit (default: 25)")
    parser.add_argument("--format", default="markdown", choices=["markdown", "json"])
    args = parser.parse_args()

    subreddits = [s.removeprefix("r/").strip("/") for s in args.subreddit]
    try:
        posts = [p for sub in subreddits for p in search(args.query, sub, args.sort, args.period, args.limit)]
    except RedditError as e:
        sys.exit(f"reddit-search: {e}")

    if args.format == "json":
        print(json.dumps([asdict(p) for p in posts], indent=2))
    else:
        print(format_markdown(posts, args.query, subreddits, args.sort, args.period))


if __name__ == "__main__":
    main()
