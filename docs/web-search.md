# Web search

Decision record, 2026-12. Agents search the web through DeepSeek Search; the
self-hosted SearXNG that did it before is gone.

## Why SearXNG went

- Its upstream engines CAPTCHA or rate-limit our home IP. By 2026-10-18 only Bing
  and Yahoo still answered, and scraping Google from the house seemed to trip bot
  checks across the home network.
- Keeping it alive meant chasing engine churn forever.
- A bake-off on 2026-10-18 scored SearXNG 72% and DeepSeek 63%. SearXNG has
  degraded since, and the CAPTCHAs settled it, so we did not rerun it.

## DeepSeek Search

[Docs](https://api-docs.deepseek.com/guides/search). `POST /v1/tools/search` on the
key we already hold (`DEEPSEEK_API_KEY`) returns raw results: title, URL, snippet,
summary, a 0-3 `rerank_score`, a date and optional page text. A query is 1-128
characters, `count` 1-50. Operators such as `site:` work.

It costs $0.75 per 1,000 successful calls; empty results and failures are free. Our
volume is pennies a month. The same API has `/v1/tools/fetch`, which we do not use:
it 404s on Reddit and escapes its Markdown heavily, where `web_fetch` is free and
works.

The spend cap is the prepaid balance. The account has no auto-reload, so a runaway
loop stops when the money runs out. Check the balance with `deepseek-preflight.py`.

DeepSeek's API trains on inputs by default (`~/Git/notes/llm/builder-subscriptions.md`). That is
acceptable for public queries only, which is what the next section enforces.

## Privacy rule

**An agent with private data in context gets no web search.** Private data means
mail, calendar, todos and notes. Scripts fetch that data, not agents.

A query can only leak what the agent has seen, so the guard is which tools each
agent profile receives, set in config rather than in a prompt. A fetched page can
carry prompt injection that asks the agent to put private text into a query; an
agent with no private context has nothing to leak.

## Each tool's own path

| Tool | Path | What we maintain |
|---|---|---|
| Claude Code | built-in `WebSearch` / `WebFetch` | nothing |
| pi | `dot/pi/.pi/agent/extensions/web-search.ts`, tool `web_search` | the URL and body in that file |
| citadel | Claude Code's built-in `WebSearch` only; pi uses Otari's search; no DeepSeek key | nothing |
| Hermes | the community `deepseek-search-fetch` plugin, on research profiles only | its pinned version |

There is no shared script and no counter file.

## Quirks

- Search appends a `#<n>` chunk marker to some URLs, even after a real anchor
  (`…/whatsnew/3.14.html#4`). `web_search` strips a trailing `#<digits>`.
- It ranks Chinese mirrors high (`docs.python.org/zh-cn/…`) for English queries.
  The API takes a `localization` field that may fix this; untested.

## Cleaning up a host

Home-manager removes neither of these, so run them once per host after deploying:

```bash
uv tool uninstall searxngr
rm -rf ~/.config/searxngr   # stale stow links
```
