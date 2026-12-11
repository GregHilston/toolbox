# bin/

Standalone utility scripts. All scripts are on `$PATH`: `.zshenv` adds `$TOOLBOX_HOME/bin`
for every zsh, and Claude Code's Bash tool, whose snapshot resets `PATH`, gets it from the
`SessionStart` hook `claude/hooks/session-env.sh`.

## Conventions

### Bash strict mode

All bash scripts must use the [unofficial bash strict mode](http://redsymbol.net/articles/unofficial-bash-strict-mode/):

```bash
#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'
```

This causes scripts to fail fast on errors (`set -e`), undefined variables (`set -u`), and pipe failures (`set -o pipefail`). The `IFS` change makes word splitting behave sanely with filenames containing spaces.

### Script structure

- Kebab-case filenames for executables (`.sh`/`.py`); use snake_case only for
  Python modules that other scripts `import` (hyphens aren't importable) — e.g.
  `fetch_hn.py` / `_thread_converters.py`, imported by `fetch-thread.py`
- A header block comment: one line saying what the script does, then a
  short paragraph for the non-obvious parts (why this approach, what breaks it).
  Keep it to a few lines; `-h` carries the full usage.
- Bash for simple or terminal-heavy scripts; Python once there is real logic
- Bash scripts: strict mode header (see above)
- Python scripts: shebang + [PEP 723](https://peps.python.org/pep-0723/) inline metadata:

```python
#!/usr/bin/env -S uv run
# /// script
# requires-python = ">=3.11"
# dependencies = ["requests"]
# ///
```

The shebang lets you run `script.py` directly instead of `uv run script.py`.
Without it, the shell interprets the Python code as shell commands.

### Secrets

Secrets from 1Password are auto-loaded into every shell session via `.zshrc`
(sourced from `nixos/secrets/.env`). Scripts can read them with `os.environ.get()`
or `$VAR` — no manual sourcing needed. Claude Code's Bash tool gets only
`LITELLM_API_KEY`, `DEEPSEEK_API_KEY` and `OPENCODE_API_KEY`, from `session-env.sh`: everything it starts,
including workers that read untrusted pages, inherits them.

If a secret is missing, the user needs to run `just secrets` in `nixos/` and open
a new terminal.

### Adding a new script

1. Create the script in this directory (or a subdirectory for grouped tools)
2. Make it executable (`chmod +x`)
3. Optionally add a convenience alias in `dot/zsh/.zshrc`

### Hermes can run these

Scripts here are the tools dungeon's Hermes runs, so write generic agent tools here
rather than in `home-lab/hermes/scripts/`. A tool only the lab uses goes in
`home-lab/bin/`, which is on `PATH` and mounted the same way. A bot uses one only if a skill it has been
granted names it: `claude/skills/README.md` → Who gets which skill.

A new script needs a `docker restart hermes` on dungeon. It mounts `bin/` at
`/toolbox/bin`, and Hermes resets the tool `PATH` to `/usr/local/bin:/usr/bin:/bin`,
so `home-lab/hermes/cont-init/04-toolbox-path` links every top-level executable
here and in `home-lab/bin/` into `/usr/local/bin` on each start. Scripts in subdirectories are not linked.

For an agent tool, prefer the standard library (a PEP 723 dependency makes `uv`
download it inside dungeon's container), print plain text, and make each error
say what broke.

### Tests

Tests for these scripts live in `tests/` **at the repo root**, not here — the
recursive `$PATH` glob in `.zshenv` would otherwise put a test directory on
`$PATH`. Run them with `just test` (which also runs the pi extension suite), or
`cd tests && python3 -m unittest discover`.

They are stdlib `unittest`, no dependencies. Because executables here are
kebab-case and so are not importable by name, `tests/_loader.py` imports them by
path; use it rather than renaming a script or adding a wrapper module.

Two things there are worth copying if you write a script with moving parts:

- `tests/fake_pi.py` is a stand-in for `pi --mode rpc` that misbehaves on
  request — no acknowledgement, no settle, floods stderr, stops reading stdin.
  `pi-rpc.py` selects it with `PI_RPC_BIN`. Every serious defect review found in
  that script was in thread/subprocess/socket interaction, invisible to unit
  tests of its pure functions and trivially reachable this way. The lifecycle
  tests spawn processes and bind sockets, so the suite takes about a minute.
- `tests/fixtures/real-pi-session.jsonl` is a captured real pi run, replayed
  through the narrator. The hand-written fixtures elsewhere are self-consistent
  and would all be wrong together if pi's schema moved; this one is the check
  that notices.

## Subdirectories

Subdirectories group related scripts and are added to `$PATH` automatically via the recursive glob in `.zshenv` — no manual PATH update needed when adding a new subdirectory. Explore `bin/` to see what's available.

## Thread fetchers

`reddit-search.py "<query>"` finds threads; `fetch-thread.py <url>` prints a Reddit or
Hacker News thread as markdown (`--format json` for JSON); `-h` has the full reference.
The `reddit` skill is the agent-facing entry.

- **Reddit needs no login.** Both go through `fetch_reddit.py`, which reads Reddit's
  `/svc/shreddit/` HTML partials; its docstring says why.
- A thread's post text comes from RSS, which is tightly rate-limited, so a busy run can
  return comments with the post text missing, and says so.
- `tests/test_fetch_reddit_live.py` (opt-in, `REDDIT_LIVE=1`) is the check that Reddit
  changed something.
- `reddit-cookie-sync.sh` now serves only pi's `reddit_*` tools.

## Diff viewers

`dhtml`, `dhtmls`, `dhtmlside` (diff2html), `difit` (PR-like UI) and `gpr` (the current
branch as a PR diff) are Mac-only; flags are in the root `README.md`. Our `difit.sh`
defaults a missing target to `.` (all uncommitted changes), where upstream would show the
last commit.

## GitHub API

A script that reads many issues, PRs or timelines pages through GraphQL and checks the
shared quota first; never loop a REST call per issue. Why, and a GraphQL paging trap:
`docs/github-api.md`.

## Host build check

`host-build-check.sh [PR]` builds a PR's head on bree (over `ssh bree` elsewhere; `nixos-rebuild build`,
no sudo) and posts the result as the `build/bree` commit status. The hook
`no-merge-unbuilt-bree.py` blocks `gh pr merge` on a PR that touches what bree's build reads (`BREE_READS` in the hook) until its head SHA has a successful one. Run it on bree, moria or a Mac, never dungeon.
