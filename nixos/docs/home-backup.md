# Home backup (restic to dungeon)

`modules/common/backup-home.nix`, enabled on bree. Daily around 03:30, restic as the user into
`rest:http://100.103.22.125:8500/bree/`: an append-only `rest-server` on dungeon (home-lab
`docs/bree-backup.md`) that stores the repo on Unraid's `backup` share, so Unraid's offsite job
carries it to fob and B2.

bree holds one HTTP login that can add snapshots and nothing else, so a compromised bree cannot
delete its backups. There is no ssh key to Unraid. Prune cannot run here (`pruneOpts = []`):
dungeon prunes weekly (7 daily, 5 weekly, 12 monthly, 3 yearly). Traffic is plain HTTP over
Tailscale, which WireGuard encrypts; restic encrypts the data itself.

Failure shows as a KDE notification; details in `journalctl -u restic-backups-home`.

## One-time setup (needs a human)

1. 1Password, vault Infra: item `restic-bree` with two fields, both strong random:
   `password` (restic repo password, not recoverable if lost) and `rest_password` (login to
   rest-server).
2. Deploy home-lab's `rest-server` first (`~/Git/home-lab/docs/bree-backup.md`, Deploy).
3. On bree, as the user:
   ```
   mkdir -p ~/.config/restic && cd ~/.config/restic && umask 077
   OP_CACHE=false op read 'op://Infra/restic-bree/password' > password
   printf 'RESTIC_REST_USERNAME=bree\nRESTIC_REST_PASSWORD=%s\n' "$(OP_CACHE=false op read 'op://Infra/restic-bree/rest_password')" > rest.env
   ```
4. Switch (the first run creates the repo): `sudo nixos-rebuild switch ...#bree`,
   `sudo systemctl start restic-backups-home`.

Steam keeps `userdata` and `compatdata` (local saves); game files and shader caches are skipped. `~/Downloads` is skipped: move anything worth keeping out of it.

Restore: `sudo restic-home snapshots`, or
`sudo restic-home restore latest --target /tmp/r --include <path>` (the wrapper has the repo and
credentials).
