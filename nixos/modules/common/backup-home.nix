# Daily restic backup of the user's home to Unraid over SFTP.
# One-time setup: nixos/docs/home-backup.md
{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  cfg = config.custom.backup.home;
  user = vars.user.name;
  home = config.users.users.${user}.home;
  host = config.networking.hostName;

  excludes = [
    "${home}/.cache"
    "${home}/.local/share/Steam/steamapps/common"
    "${home}/.local/share/Steam/steamapps/shadercache"
    "${home}/.local/share/Steam/steamapps/downloading"
    "${home}/.local/share/Steam/steamapps/workshop"
    "${home}/.steam"
    "${home}/.npm"
    "${home}/.npm-global"
    "${home}/.nix-defexpr"
    "${home}/.nix-profile"
    "${home}/result"
    "${home}/.config/restic"
    "node_modules"
    ".venv"
    "venv"
    "__pycache__"
    ".direnv"
    "target/debug"
    "target/release"
  ];

  notify-failure = pkgs.writeShellScript "backup-home-failed" ''
    export XDG_RUNTIME_DIR=/run/user/$(id -u)
    export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
    ${pkgs.libnotify}/bin/notify-send --app-name=restic --urgency=critical \
      "${host}: home backup failed" \
      "journalctl -u restic-backups-home"
  '';
in {
  options.custom.backup.home = {
    enable = lib.mkEnableOption "daily restic backup of the home directory";
    repository = lib.mkOption {
      type = lib.types.str;
      description = "restic repository, e.g. sftp:root@192.168.1.2:/mnt/user/backup/bree-home";
    };
    passwordFile = lib.mkOption {
      type = lib.types.str;
      default = "${home}/.config/restic/password";
      description = "Read at run time; never in the store or git.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.restic.backups.home = {
      inherit user;
      inherit (cfg) repository passwordFile;
      initialize = true;
      paths = [home];
      exclude = excludes;
      extraBackupArgs = ["--exclude-caches" "--one-file-system"];
      # A timer has nobody to answer a prompt.
      extraOptions = [
        "sftp.args='-i ${home}/.ssh/id_ed25519 -o BatchMode=yes -o StrictHostKeyChecking=accept-new'"
      ];
      timerConfig = {
        OnCalendar = "*-*-* 03:30";
        RandomizedDelaySec = "30min";
        Persistent = true;
      };
      pruneOpts = [
        "--keep-daily 7"
        "--keep-weekly 5"
        "--keep-monthly 12"
        "--keep-yearly 3"
      ];
    };

    systemd.services.restic-backups-home = {
      unitConfig.OnFailure = "restic-backups-home-failed.service";
      serviceConfig = {
        Nice = 19;
        IOSchedulingClass = "idle";
      };
    };

    systemd.services.restic-backups-home-failed.serviceConfig = {
      Type = "oneshot";
      User = user;
      ExecStart = notify-failure;
    };
  };
}
