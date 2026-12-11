# Running builders and reviewers in parallel

Read this before handing a multi-ticket plan to subagents while Greg is away. The global
`CLAUDE.md` points here. It is how the 2026-12-10 "Hermes round two" run shipped about 30
PRs in one evening.

## The loop

1. One ticket per workstream, with the plan section pasted in, so a builder needs no chat.
2. One builder per ticket (Sonnet, Haiku for small well-specified ones), run in parallel
   where files don't overlap. Stack a PR on an unmerged base only when it saves real time:
   after the base squash-merges, the builder runs `gh pr edit --base main` and
   `git rebase --onto origin/main $(git merge-base HEAD origin/<old-base>)`.
3. Every PR gets a review agent before merge (Opus when Greg asks for it). The lead decides
   which findings to act on and sends them back to the same builder with `SendMessage`, so
   its context stays warm.
4. The lead merges and deploys, then checks the live result (a dry run, a real request),
   not only the tests.

## Builder brief (pass as a file, point every builder at it)

- Fresh worktree off `origin/main`; absolute paths; read the repo's `CLAUDE.md` first.
- Never deploy, delete, or stop/start shared services; read-only `ssh` to dungeon is fine.
- No AI attribution; never write a secret to a file; comments carry why, 7 words or fewer.
- Tests for new logic; run the repo's checks; commit only your own paths.
- PR body: `Closes #n`, an ordered **Deploy** section (each step names what comes first),
  a **Test** section for Greg. Wait for CI; don't merge.
- If the spec is wrong, pick the simplest sound option and say so.
- Report in under 300 words: PR URL, tests, deploy steps, Greg's hands, doubts.

## Reviewer brief

- Read-only. Read the PR, its ticket and the repo's `CLAUDE.md`; run the tests if cheap.
- Rank: correctness with a concrete failure scenario, deploy hazards on dungeon, security
  (secrets, scraped text reaching tools that edit state, auth on new endpoints), repo rules,
  needless complexity, missing tests.
- Name the exact things to check for this PR in its prompt: a generic review finds less.
- Report a verdict and ranked findings, each with file:line and a fix.

## What the 2026-12-10 run taught

- Reviews earned their cost: they caught a secret-leak race, a stage that pushed unrelated
  vault files, a lock that didn't cross OrbStack's file share, and a deploy step that
  would have left a site down. Re-check a security-sensitive rework once more.
- Give builders the audit's file:line findings, not just the goal.
- A builder still running background probes sends stale "not merged" notices after merge;
  ignore them.
- Keep briefs in the repo (this file), not `/tmp`: cleanup removes `/tmp`.
