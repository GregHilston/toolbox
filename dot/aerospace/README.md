# AeroSpace Dotfiles

Tiling window manager config for macOS, managed via GNU Stow.

## Monitor setups

citadel and moria share one config. AeroSpace places each workspace on the first pattern in its list that matches a connected monitor, so changing location needs no edits.

| Setup | 1-2 | 3-7 | 8-9 |
|---|---|---|---|
| Home, three monitors, lid closed | left | middle | right |
| Office, one monitor, lid closed | monitor | monitor | monitor |
| One monitor, laptop open on the right (coworking, or office with a stand) | laptop | monitor | monitor |
| citadel open, moria as its AirPlay display | citadel | citadel | moria |

What each pattern does:

- `built-in` matches only when the lid is open.
- `PA278CV` is the coworking monitor. Naming it means 3-9 land there even on a Mac where it is not main yet.
- `main` is the macOS main display. A plain `2` would be the middle monitor at home but the laptop at coworking.
- `3` exists only with three or more monitors.
- `moria` matches the AirPlay display, "moria (AirPlay)".

### Once per Mac, per new set of monitors

macOS stores the arrangement, not this repo. In System Settings, Displays:

1. Arrange the screens as they physically sit. With an open laptop, drag it to the right of the monitor.
2. Set the monitor to "Main display". At home that is the middle one; for AirPlay it is citadel's own screen.

### When workspaces land on the wrong screen

1. Run `aerospace list-monitors --format '%{monitor-id} %{monitor-name} main=%{monitor-is-main}'`. Ids count from the left.
2. Wrong order or main: fix the arrangement above.
3. Right order and main: run `aerospace reload-config`, which `just deploy` also does. A pull alone does not.
4. See the result with `aerospace list-workspaces --monitor <id>`.

## Known Limitation: No State Persistence

AeroSpace does **not** persist window-to-workspace assignments across restarts. When
the process is killed and restarted (e.g. during `just deploy`), all windows lose
their workspace assignments and pile onto the default workspace.

### Upstream Issues

- [#57 — Persist workspace assignments](https://github.com/nikitabobko/AeroSpace/issues/57) (open, `discussion-needed`) — primary tracking issue
- [#70 — Save/restore layout](https://github.com/nikitabobko/AeroSpace/issues/70) (closed as duplicate of #57) — covers spatial layout, not just workspace assignment
- [#152 — Crash resume functionality](https://github.com/nikitabobko/AeroSpace/issues/152) (open)
- [#107 — Reapply on-window-detected callbacks](https://github.com/nikitabobko/AeroSpace/issues/107) (open, `good-first-issue`) — proposed `reapply-window-rules` command

### Workaround: Save/Restore Around Restarts

Since apps stay running during a nix-darwin rebuild (only AeroSpace restarts),
window IDs are stable. The `just deploy` command in the nixos justfile automatically
saves window state before the rebuild and restores it after, using
`bin/aerospace-save-state.sh` and `bin/aerospace-restore-state.sh`.

The state file is written to `~/.aerospace-windows.json`.

Inspired by [this gist](https://gist.github.com/af3556/59a35c8adeed8294929f1f6f8b0e1de7).
