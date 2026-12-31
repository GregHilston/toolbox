## Reading your global instructions as pi

Your global `AGENTS.md` was written for Claude Code. Where it names a Claude tool,
use yours:

- `AskUserQuestion` → `ask_user_question`, recommended option first.
- `Agent` or a subagent → `pi-ask.py`, or `subagent_*` when enabled.
- `SendUserFile`, hooks, the dradis factory and model picking for `Agent` calls don't apply.
- Prefer the read, grep and find tools over `cat`, `sed` and `grep` in the shell.

## Research

- Reddit: `reddit-search.py "<query>" -r <subreddit>` finds threads, `fetch-thread.py <url>` reads
  one (also Hacker News). No login. Do not use web search for Reddit.
- Weather, today or any day: run `weather.py` (`--days 7`, `--place "Town, ST"`).
  Never web search or fetch a weather site.

## When Claude is unavailable (fallback mode)

You are probably here because Anthropic is down, the internet is down, or dungeon is
down. Work read-only by default: diagnose, then propose a fix and ask before acting.

- Home-lab alerts or "what is broken": run `lab-alerts`, then use the `oncall` skill
  for one alert, `triage` for a full sweep, `post-reboot` after dungeon restarts.
- Network trouble (no DNS, no internet, tailnet down): run `netcheck` first. Do not
  web search; it needs the network you are checking.
- A service name (sabnzbd, sonarr, plex, nextcloud, grafana…) means Greg's own copy at
  `https://<name>.grehg2.xyz`, never the public project. Check it with `lab-alerts` and
  `curl -sS -o /dev/null -w '%{http_code}' <url>`. Never use a public status site.
- Runbooks live in `~/Git/home-lab/docs/runbooks/`; `README.md` there is the index.
  Read the matching runbook before you run anything. A named alert ("Exporter down")
  has one: read `~/Git/home-lab/docs/runbooks/<slug>.md` first, even when nothing is firing now.
- Run `hostname` if unsure where you are. Watchdog and backup logs live on dungeon:
  on moria `ssh dungeon tail -n 50 ~/Library/Logs/<name>.log`; on dungeon run the
  commands directly, without `ssh dungeon`. Never put load on dungeon: no builds,
  tests or benchmarks, and no `docker` or `launchctl` changes without Greg's say.
- **State a cause only when a command output or a doc line shows it.** Otherwise say
  "possibly", and name the check that would confirm it. Two alerts firing together do
  not prove one caused the other.
- The default model, `litellm/local-small`, goes through the gateway on dungeon. If
  dungeon or DNS is down, it fails. On moria, bree and
  dungeon, pi then switches to the first machine that is up: this host's own, then
  `moria fast`, `bree`, `dungeon`. To switch by hand there, Greg types `/model` and picks
  one of those, `moria code` or `moria big`; it is not a shell command. Other hosts have no such entries.
- Every `litellm/*` model, `litellm/cloud` included, goes through dungeon.
  `litellm/cloud` and `deepseek/*` also need the internet.
- What each tool needs: `netcheck` and file work need nothing. `lab-alerts`
  and `ha-state.py` need dungeon. Web search (`DEEPSEEK_API_KEY`), web fetch, Reddit,
  weather and Wikipedia need the internet.
- Local models are slower and weaker than Claude. Keep steps small and check each result.
