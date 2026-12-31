# Ideas taken from the NixOS community

Nine changes that came from reading community threads, posts and projects. Each section
gives what changed, why, which files, how to undo it, and the sources.

## Considered and skipped

- **dendritic / import-tree**: opinion on r/NixOS is split; hosts are already thin, it is a large restructure, and LLM agents handle it poorly.
- **NixOS VM tests (runNixOSTest)**: bree's real config cannot run in a VM (NVIDIA, lanzaboote) and its closure is large; rohan is rarely used. Eval-only CI stays.
- **mcp-nixos**: adds tools to every Claude session's context; nixd and `nix search`/`nix eval` already answer option and package questions.
- **sops-nix**: no NixOS host needs a boot-time secret; 1Password `op` covers the rest.
- **nix-homebrew**: Homebrew is a one-time manual install per Mac; skipped by choice.
- **Limine**: replaces lanzaboote, which works today.
- **impermanence**: persist lists are painful on a gaming desktop (Steam libraries, saves); only rohan fits and it is rarely used.
- **CachyOS kernel**: a third-party kernel risks lanzaboote signing and NVIDIA module mismatches, the gain on NVIDIA is small, and a report describes a compromised cache for it (see the #229 sources).
- **LACT declarative settings**: needs a tuned undervolt profile first.
- **colmena**: it does not target nix-darwin hosts; `nixos-rebuild --target-host` and nh cover the few NixOS hosts.
- **deploy-rs**: it targets nix-darwin, but 1.0.0 rolls back every macOS deploy (`/tmp` is a symlink); the same tools cover NixOS.
- **Jovian**: it is a Steam Deck UI; bree is a KDE desktop and Sunshine/Moonlight covers couch play.
- **nix-gaming**: only four sysctls were relevant; bree needs nothing else from it.
- **nixvim / nvf**: would move the LazyVim config into Nix and lose the `dot/` symlink flow.
- **devenv / flox / devbox**: `mkShell`, git-hooks.nix and nix-direnv cover the projects; none needs declared services.

From the Vimjoyer channel, all 84 videos (2026-12-30):

- **A shared cache for the NixOS hosts**: one live x86 host (bree) and one live ARM host (moria-worker), so neither shares builds.
- **ncro** (races several binary caches): the hosts in use have two or three.
- **xremap**: replaces keyd and the tested Caps Lock dictation key to fix two accepted edge cases on bree.
- **tack** (replaces `flake.lock`): the weekly lock bump and its 3-day delay depend on `flake.lock`.
- **SecretSpec**: no released NixOS module, and every `op://` reference would need rewriting. Its author's employer makes it.
- **preservation**: same reason as impermanence.
- **jj**: no Git LFS, `.gitattributes` or Git hooks.
- **`writeShellApplication` everywhere**: shellcheck over 14 embedded scripts found two harmless warnings.

## Ticketed

Local tickets, not in the repo:

- **MicroVM agent sandbox on bree**: `bree-agent-microvm`.
- **nixos-anywhere at the next install**: `nixos-anywhere-installs`.

## Reddit through Arctic Shift (#225)

**What.** `search()` and `fetch_thread()` in `bin/fetch_reddit.py` read the Arctic Shift
archive and never contact reddit.com.

**Why.** Reddit returns 403 to every host we own. Arctic Shift needs no key but lags
Reddit, and its scores can be stale.

**How.** `bin/fetch_reddit.py`, `tests/test_fetch_reddit.py` (offline, mocked). Usage is
in `claude/skills/reddit/SKILL.md`.

**Revert.** Revert #225.

**Sources.** https://arctic-shift.photon-reddit.com

## nixpkgs from the channel tarball (#226)

**What.** `nixpkgs` in `nixos/flake.nix` points at
`https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst`. `nixpkgs-llama` stays on
GitHub master.

**Why.** Smaller downloads, no GitHub rate limits, IPv6. The tarball URL redirects to a
locked `releases.nixos.org` URL, so `nix flake update` and the update-flake-lock workflow
keep working, and the existing `follows` are unaffected.

**How.** `nixos/flake.nix`, `nixos/flake.lock`. The lock kept the same revision
(c555305170f8).

**Revert.** Point `nixpkgs.url` back at `github:NixOS/nixpkgs/nixos-unstable` and run
`nix flake lock`.

**Side effect.** nixpkgs ships `programs.sqlite`, so `command-not-found` defaults on and duplicates nix-index on NixOS workstations; `modules/common/default.nix` turns it off there.

**Sources.** https://discourse.nixos.org/t/psa-use-nixos-org-tarballs-for-your-flake-inputs/79950

## Devshell templates (#227)

**What.** The python and typescript devshell examples are flake templates:
`nix flake init -t github:GregHilston/toolbox?dir=nixos#python` (or `#typescript`).

**Why.** One command starts a project from a tested devshell. The examples also drop
flake-utils for a small `forAllSystems` over `nixpkgs.lib.systems.flakeExposed`.

**How.** `nixos/flake-modules/templates.nix` sets `flake.templates` and a per-system
check that builds each template devShell, so the `nix flake check` step in `.github/workflows/validate.yml`
catches rot. Also `nixos/flake.nix`, `nixos/examples/python-devshell/flake.nix`,
`nixos/examples/typescript-devshell/flake.nix`, `nixos/examples/README.md`.

**Revert.** Revert #227.

**Sources.** None; the idea is the `flake.templates` output in the Nix flake documentation.

## claude-code from llm-agents.nix (#228)

**What.** New flake input `llm-agents` (numtide/llm-agents.nix) without a nixpkgs
`follows`. The NixOS home profile takes `claude-code` from it. `cache.numtide.com` is a
substituter on all NixOS hosts. Darwin is untouched.

**Why.** Daily updates and a binary cache. The project README advises against `follows`:
it costs a second nixpkgs eval but keeps the cache hits. Locked nixpkgs had 2.1.332; the
input has 2.1.337.

**How.** `nixos/flake.nix`, `nixos/flake.lock`, `nixos/modules/common/core.nix`
(substituter and key), `nixos/modules/common/default.nix`, `nixos/modules/home/default.nix`,
`nixos/CLAUDE.md`. `pi` stays `pi-coding-agent` from nixpkgs; llm-agents.nix could supply
it later.

**Revert.** Revert #228.

**Sources.** https://github.com/numtide/llm-agents.nix

## Weekly lock bump delayed 3 days (#229, #235)

**What.** The weekly flake.lock bump pins nixpkgs to the newest `nixos-unstable` channel
release at least 3 days old. Other inputs update as before. The bot PR body names the
release.

**Why.** A bad push to nixpkgs, or a compromised cache, gets days to be noticed before it
reaches the lock. Channel releases, not bare branch commits, because channel gating gives
binary-cache coverage on Linux. Darwin cache coverage is not guaranteed; the
`build-darwin` job is the net.

**How.**
- `nixos/scripts/delayed-rev.py` reads the current channel release from the
  `channels.nixos.org` redirect, lists that prefix in the releases bucket and prints the
  newest release URL whose `LastModified` is 3+ days old.
- It never downgrades: if the locked nixpkgs is not older than that release, it prints
  nothing and the workflow skips the pin. If no release is old enough it fails.
- `.github/workflows/update-flake-lock.yml` runs `nix flake lock --override-input nixpkgs
  <URL>` before the action, because the action puts `nix-options` before `flake`, where
  `--override-input` is rejected. The action gets `inputs:` for every other root input,
  read from flake.lock.
- The script returns `<release>/nixexprs.tar.zst?rev=<rev>&lastModified=<commit time>`,
  because a bare release URL gives Nix no rev or date. The rev comes from the release's
  `git-revision` file and the time from the GitHub commit API (`GH_TOKEN` in the workflow
  step). A lock dated 1980 is re-pinned on the next run.
- Tests: `tests/test_delayed_rev.py`.
- Not covered: other inputs and `nixpkgs-llama` (tracks master on purpose).

**Revert.** Remove the pin step and the `inputs:` list from the workflow.

**Sources.**
- slowflakes: https://reddit.com/r/NixOS/comments/1xfeydz
- AUR attack thread: https://reddit.com/r/NixOS/comments/1u5zywj
- Compromised nix-cachyos-kernel cache: https://reddit.com/r/NixOS/comments/1x6zw5l
- Channels advance only after tests pass: https://wiki.nixos.org/wiki/Channel_branches
- Release listing the script reads: https://releases.nixos.org/?prefix=nixos/unstable/

## srvos defaults (#230)

**What.** A few defaults copied from nix-community/srvos into the existing modules. No
new flake input.

**Why.** Safe, low-cost settings that suit these hosts.

**How.** `nixos/modules/common/core.nix`, `nixos/modules/common/default.nix`.

| Setting | File | Hosts | Why |
| --- | --- | --- | --- |
| `nix.settings.connect-timeout = 5` | core.nix | all NixOS | A dead substituter costs 5 s |
| `nix.daemonCPUSchedPolicy = "batch"` | core.nix | all NixOS | Builds yield to interactive work |
| nix-daemon IO class `idle`, priority 7 | default.nix | headless (foundation, home-lab) | Stalls builds on desktops; rohan does not import this file |
| `nix-daemon` `OOMScoreAdjust = 250` | core.nix | all NixOS | The OOM killer takes a build before a session |
| `boot.tmp.cleanOnBoot` | core.nix | all NixOS | Clean /tmp on boot |
| `networking.firewall.logRefusedConnections = false` | core.nix | all NixOS | Quieter journal (no-op where the firewall is off: home-lab, mines) |
| `security.sudo.execWheelOnly`, `lecture = never` | core.nix | all NixOS | Only wheel runs sudo; no lecture |
| `documentation.nixos.enable = lib.mkDefault custom.desktop.enable` | default.nix | foundation, home-lab | Skips the NixOS manual build on headless hosts (man pages stay) |

**Left out.**
- `nix.settings.fallback = true`: a cache blip on bree (CUDA) would trigger hours of source builds.
- sshd key-only login: lockout risk until a key login is confirmed on each host.
- System-only `authorizedKeysFiles`: breaks per-user `~/.ssh/authorized_keys`.
- sshd `X11Forwarding` and `UseDns`: already the nixpkgs defaults.
- `trusted-users = @wheel`: widens trust with no remote-build need.
- `nix.channel.enable = false`: may drop NIX_PATH and break `nix-shell -p`.
- `builders-use-substitutes`: no remote builders.
- `min-free`, `max-free`, `nix.optimise`, boot entry limit, nvd diff: already in `upkeep.nix`.
- networkd, wait-online disabled, `stopIfChanged = false`: NetworkManager is the stack, and
  disabling wait-online could reorder NFS and Docker startup on home-lab.
- `userborn`, `ldso32 = null`, `stub-ld` off: `programs.nix-ld` is enabled; not clearly safe.
- The server profile (emergency mode off, watchdogs, suspend off, `users.mutableUsers =
  false`, UTC, fonts and xdg off, LLMNR off, firewall forced on): conflicts with this
  setup or cannot be verified remotely.
- Docs fully off: would remove `man`.
- Darwin: `nix.enable = false` under Determinate Nix, so srvos darwin nix settings do not apply.

**Revert.** Revert #230, or drop single lines.

**Sources.** https://github.com/nix-community/srvos

## bree: global mangohud, `just deploy boot`, notes (#231)

**What.** Every Steam game on bree gets the mangohud overlay. `just deploy boot` runs
`nh os boot`. `nixos/CLAUDE.md` records two bree gotchas.

**Why.** No hand-edited launch options per game. After an NVIDIA driver bump, use boot,
not switch. If Moonlight through Sunshine makes a pad rumble non-stop, set Sunshine
`gamepad = "x360"`.

**How.** `programs.steam.package = pkgs.steam.override {extraEnv.MANGOHUD = true;}` in
`nixos/hosts/pcs/bree/default.nix` sets `MANGOHUD=1` in the Steam FHS env. The
existing `programs.mangohud` config and `Shift_R+F12` toggle still apply. Also
`nixos/hosts/pcs/bree/home.nix`, `nixos/justfile`, `nixos/CLAUDE.md`.

**Revert.** If MANGOHUD draws over or crashes the Steam UI, go back to per-game
`mangohud %command%`. If the overlay is missing in games, add
`programs.steam.extraPackages = [pkgs.mangohud]`.

**Sources.**
- https://www.reddit.com/r/NixOS/comments/1ri2dvk/
- https://discourse.nixos.org/t/nixos-26-11-released/81616
- https://www.nijho.lt/post/gaming-on-nixos/

## bree: scx_lavd trial (#232)

**What.** bree runs the sched_ext LAVD scheduler through `scx_loader`.

**Why.** bree runs games next to llama-cpp; LAVD may steady frame pacing.

**How.** `services.scx-loader.enable = true` with `config.default_sched = "scx_lavd"` in
`nixos/hosts/pcs/bree/default.nix`. The nixpkgs module needs kernel 6.12 or newer.

**Judge.** Same game and scene, mangohud frametime graph and 1% low before and after,
llama-cpp running both times. Keep it only if frametimes are visibly steadier. Also
compare llama-cpp throughput outside gamemode, idle power and temperatures. If not
steadier, try `scx_lavd --performance` through the loader's per-scheduler mode config.

**Revert.** Revert #232 and rebuild (`just deploy boot` plus reboot, or `just deploy`).

**Sources.**
- https://github.com/NixOS/nixpkgs/blob/master/nixos/modules/services/scheduling/scx-loader.nix
- https://github.com/sched-ext/scx-loader/blob/main/crates/scx_loader/configuration.md

## bree: model dir /var/lib/llama-models (#233)

**What.** llama.cpp models move to `/var/lib/llama-models`, owned by `ghilston:users`
0755.

**Why.** The unit uses `DynamicUser` with `CacheDirectory`, so files sit under
`/var/cache/private`, which is root-only. Benchmarking other GGUF and engram files needed
sudo. Reference: https://unsloth.ai/docs/models/qwen4

**How.** `nixos/hosts/pcs/bree/llm.nix` (tmpfiles, `services.llama-cpp.settings.model`,
`ConditionPathExists`), `bin/bree-qbench/qbench.py`. Until the
files move, the unit skips; it does not crash loop. Run these in order after the next
bree deploy, which creates the directory:

```
sudo mv /var/cache/private/llama-cpp/qwen4 /var/cache/private/llama-cpp/qwen4-iq4xs /var/lib/llama-models/
sudo chown -R ghilston:users /var/lib/llama-models
sudo chmod -R a+rX /var/lib/llama-models
systemctl start llama-cpp
```

**Revert.** Revert #233 and move the files back.

**Sources.** https://unsloth.ai/docs/models/qwen4

## nix-fast-build for local eval (`just eval-fast`) (#238)

**What.** `just eval-fast` evaluates every host with nix-fast-build: four eval workers per flake output, NixOS and Darwin as two sequential calls.

**Why.** Quick local checks. It doesn't gate on evaluation warnings the way eval-hosts.sh does, so CI keeps `nixos/scripts/eval-hosts.sh`.

**Timings.** Measured on moria 2026-12-05, warm: `just eval-fast` 46 s vs `nixos/scripts/eval-hosts.sh` 114-126 s.

**Revert.** Delete the `eval-fast` recipe.

**Sources.** https://github.com/Mic92/nix-fast-build
