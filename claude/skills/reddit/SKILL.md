---
name: reddit
description: Search Reddit and read threads with their comments, no login needed. Use for anything about what people on Reddit say, recommend or report.
license: MIT
---

# Reddit

Two commands, already on `PATH`. Run them in your shell (the `terminal` tool in
Hermes, Bash in Claude Code, `bash` in pi) exactly as shown: no `python3` in
front and no directory. They are not tools themselves.

```bash
reddit-search.py "<query>" -r <subreddit>    # threads: title, votes, comments, link (repeat -r for more)
reddit-search.py "<query>" -r <subreddit> -s top -t year   # sort: relevance|hot|top|new|comments
fetch-thread.py "<thread url>"               # the post and its top 25 comments
fetch-thread.py "<thread url>" -n 50         # more comments; long output may be cut
# fetch-thread.py also reads Hacker News thread URLs; add --format json for JSON
```

Search first, then read the two or three threads whose titles actually fit.

**Never fetch reddit.com yourself**, from this machine or over ssh from another: not its
pages, `.json`, RSS or old.reddit.com, and not with `curl`, a browser or `read-page.py`.
Reddit blocks every host we own. Both commands read the
[Arctic Shift](https://arctic-shift.photon-reddit.com) archive instead.

- The archive lags Reddit, so a thread from the last day or so may be missing or thin.
- Scores freeze when a post is archived: judge a thread by its comment count.
- Calls are spaced 6 seconds apart across the whole host, so a batch is slow. Let it run.
- Queries go to a third party: search nothing private.

## When it fails

- **The archive errors** ("Technical difficulties", a 500, a timeout): it is down. Say so,
  stop, and try again later. There is no second route.
- **You don't know the subreddit**: the archive can't search all of Reddit. Use DeepSeek Search:
  `POST https://api.deepseek.com/v1/tools/search` with `{"query": "site:reddit.com <game> <topic>", "count": 8}`
  and `Authorization: Bearer $DEEPSEEK_API_KEY`. Drop the `?solution=…` tail from each
  result's URL, then read it with `fetch-thread.py`. Name the game or subreddit in the
  query. It costs $0.75 per 1,000 searches, and the query leaves for DeepSeek.
- `REDDIT_LIVE=1 python3 -m unittest test_fetch_reddit_live` in `toolbox/tests/` says
  whether the archive is down or has changed.
