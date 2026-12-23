# Running builders and reviewers in parallel

Read this before handing a multi-ticket plan to subagents while Greg is away.

## The loop

1. One ticket per workstream, with the plan section pasted in, so a builder needs no chat.
2. One builder per ticket, run in parallel where files don't overlap. Models follow the
   global `CLAUDE.md`; on 2026-12-10 Greg asked for Sonnet builders and Opus reviewers.
   Stack a PR on an unmerged base only when it saves real time: after the base
   squash-merges, the builder runs `gh pr edit --base main` and
   `git rebase --onto origin/main $(git merge-base HEAD origin/<old-base>)`.
3. Every PR gets a review agent before merge. The lead decides which findings to act on and
   sends them back to the same builder with `SendMessage`, so its context stays warm.
   Re-check a security-sensitive rework once more.
4. Before each merge, rebase the branch on `origin/main` and run the gate on that result:
   two PRs green alone broke auto-factory's 900-line cap together, twice on 2026-12-11.
5. The lead merges and deploys, then checks the live result (a dry run, a real request),
   not only the tests.

## Builder brief

Keep it in a file every builder reads. A Claude subagent already inherits the global
`CLAUDE.md`; a pi builder needs those rules spelled out too. Beyond them:

- Fresh worktree off the requested base, else the repo's default branch, never the main
  checkout; absolute paths. Inside T3 the worktree comes from T3 (`delegate_task` with
  isolation "worktree"), never a hand-run `git worktree add`:
  `hooks/no-hand-made-worktrees.py` blocks it, and T3 cleans up only its own.
- Never deploy, delete, or stop/start shared services; read-only `ssh` to dungeon is fine.
- PR body: `Closes #n`, an ordered **Deploy** section and a **Test** section for Greg.
- If the spec is wrong, pick the simplest sound option and say so.
- Report in under 300 words: PR URL, tests, deploy steps, Greg's hands, doubts.

## Reviewer brief

- Read-only. Read the PR, its ticket and the repo's `CLAUDE.md`; run the tests if cheap.
- Rank: correctness with a concrete failure scenario, deploy hazards on dungeon, security
  (secrets, scraped text reaching tools that edit state, auth on new endpoints), repo rules,
  needless complexity, missing tests.
- Name the exact things to check for this PR in its prompt: a generic review finds less.
- Report a verdict and ranked findings, each with file:line and a fix.
- Never `gh pr checkout` or switch a checkout's branch. Inside T3 a reviewer reads the PR
  with `gh pr diff` or `git show`, or runs in a T3 worktree (`delegate_task`, isolation
  "worktree"); elsewhere `git worktree add --detach`. A reviewer switched toolbox's main
  checkout on 2026-12-12.

## Lessons

- Give builders the audit's file:line findings, not just the goal.
- A builder still running background probes sends stale "not merged" notices after merge;
  ignore them.
- Keep briefs in the repo; scratch stays in `/tmp/agent/<task>/`.
- Builders test a host script with stubs called by full path, never the built script: on
  2026-12-11 a `writeShellApplication` test put its own `systemctl` first and restarted the
  real llama-cpp.
- An Opus security review of every sandbox or credential PR found real escapes each time
  (2026-12-12: `.pth` hardlinks into `~/.cache`, Claude Edit ignoring `denyWrite`, a shared
  ssh mux socket). Name the threat model in the prompt.
- A T3 Code builder that ends its turn on a background command never wakes. Tell it not to in
  the brief; a thread showing `completed` with no report has stalled (2026-12-21).
- One long T3 builder thread fails with "Prompt is too long". Send the next ticket with
  `freshContext: true`: on 2026-12-21 one lane's 457 turns re-read 256M cached tokens.
- T3 can't make worktrees from a bare repo: point the project at an ordinary clone.
- A helper in another repo is a new thread: `t3_thread_launch` with that `projectId` and
  workspaceStrategy `worktree`. `baseRef` is the branch the work builds on: `origin/<branch>`
  with `startFromOrigin` true, or a local-only branch with false; the default is the repo's
  default branch. Greg OK'd this without asking (2026-12-22). `delegate_task` can't: T3
  rejects another local project. A repo that isn't a T3 project yet needs `t3_project_create`.
  `delegate_task` isolation starts from this thread's current commit.
- Ask Codex for a code review in plain words. "Attack" or "forge" trips its safety filter.
- After a second failed review of one design, ask for a simpler rule, not more patches: a
  landing check took about six rounds until it became "land only the approved commit".
