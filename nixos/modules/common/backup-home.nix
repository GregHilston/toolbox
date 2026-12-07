# Daily restic backup of the user's home to an append-only rest-server on dungeon.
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
      description = "restic repository, e.g. rest:http://100.103.22.125:8500/bree/";
    };
    environmentFile = lib.mkOption {
      type = lib.types.str;
      default = "${home}/.config/restic/rest.env";
      description = "RESTIC_REST_USERNAME and RESTIC_REST_PASSWORD, read at run time.";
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
      inherit (cfg) repository passwordFile environmentFile;
      initialize = true;
      paths = [home];
      exclude = excludes;
      extraBackupArgs = ["--exclude-caches" "--one-file-system"];
      timerConfig = {
        OnCalendar = "*-*-* 03:30";
        RandomizedDelaySec = "30min";
        Persistent = true;
      };
      # The server is append-only; dungeon prunes.
      pruneOpts = [];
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
