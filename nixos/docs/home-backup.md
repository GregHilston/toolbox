# Home backup (restic to Unraid)

`modules/common/backup-home.nix`, enabled on bree. Daily around 03:30, restic as the user into
`sftp:root@192.168.1.2:/mnt/user/backup/bree-home`: the same Unraid `backup` share and SFTP login
dungeon's tier-1 job uses (`~/Git/home-lab/docs/backup.md`). Unraid's offsite job already excludes
only named `backup/` subfolders, so `bree-home` rides to fob and B2 with the rest.

Failure shows as a KDE notification; details in `journalctl -u restic-backups-home`.

## One-time setup (needs a human)

1. 1Password, vault Infra: new item `restic-bree` with a strong password. Not recoverable if lost.
2. On bree, as the user:
   `mkdir -p ~/.config/restic && (umask 077; op read 'op://Infra/restic-bree/password' > ~/.config/restic/password)`
3. Authorize bree's key on Unraid (from dungeon):
   `ssh ghilston@192.168.1.209 cat .ssh/id_ed25519.pub | ssh root@192.168.1.2 'cat >> /root/.ssh/authorized_keys'`
   Then `ssh root@192.168.1.2 mkdir -p /mnt/user/backup/bree-home`.
4. On bree: `restic -r sftp:root@192.168.1.2:/mnt/user/backup/bree-home -p ~/.config/restic/password -o sftp.args='-i /home/ghilston/.ssh/id_ed25519' init`
5. Switch, then first run: `sudo nixos-rebuild switch ...#bree`, `sudo systemctl start restic-backups-home`.

The key must have no passphrase (BatchMode). A run started before step 4 fails and notifies.

Restore: `restic -r <repo> -p <file> restore latest --target /tmp/r --include <path>`.
