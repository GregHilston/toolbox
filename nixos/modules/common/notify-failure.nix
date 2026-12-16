# OnFailure=notify-failure@%n.service pops a desktop notification.
{
  config,
  pkgs,
  vars,
  ...
}: let
  host = config.networking.hostName;

  notify = pkgs.writeShellScript "notify-failure" ''
    # System units have no session bus of their own.
    export XDG_RUNTIME_DIR=/run/user/$(id -u)
    export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
    ${pkgs.libnotify}/bin/notify-send --app-name=systemd --urgency=critical \
      "${host}: $1 failed" \
      "journalctl -u $1"
  '';
in {
  systemd.services."notify-failure@" = {
    description = "Notify that %i failed";
    serviceConfig = {
      Type = "oneshot";
      User = vars.user.name;
      ExecStart = "${notify} %i";
    };
  };
}
