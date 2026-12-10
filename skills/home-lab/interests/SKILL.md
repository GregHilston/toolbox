---
name: interests
description: List, add or remove what Greg's Hermes bots watch for him, which are Craigslist search terms near Sheldon, VT, web searches (for example a used car or a topic) and event preferences. They feed the market bot's hourly Telegram alerts and the morning digest. Use when Greg asks what is being watched, or to watch or stop watching for something.
license: MIT
---

# Interests

One command, already on `PATH`. Run it in your shell (the `terminal` tool in
Hermes, Bash in Claude Code, `bash` in pi) exactly as shown: no `bash` in
front and no directory.

```bash
interests.sh list                      # every interest: id, kind, summary
interests.sh list --kind search        # one kind
interests.sh add delta pro             # a Craigslist term (the default kind)
interests.sh add --kind search --title "Used Tacoma" --query "Toyota Tacoma for sale Vermont" --sites ebay.com,cars.com
interests.sh add --kind event-pref --towns Sheldon,St.Albans --radius-min 30 --days fri,sat,sun --like kids,farm
interests.sh remove delta pro          # a term, or an id from list
```

Kinds: `craigslist` (a term), `search` (`--title`, `--query`, `--sources`
such as `web,hn,reddit`, `--sites`, `--subreddits`, `--cadence daily|weekly`)
and `event-pref` (`--towns`, `--radius-min`, `--days`, `--like`, `--avoid`).
Set `INTERESTS_BY` to say who made a change (default `cli`).

Craigslist terms match listing titles. Case, spacing, hyphens and a plural do
not matter ("ecoflow" finds Eco flow, Eco-Flow and EcoFlows), but a different
name or a typo does, so add each name a product goes by. Terms under two
letters are refused.

What counts as a deal (price, distance, condition) is judged by a model
afterwards, not by the term. Do not edit the store's file by hand or through
home-lab's config: this command is the way in. `market-watch.sh` is the old
name for the same command.
