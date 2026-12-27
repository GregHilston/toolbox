# Keeps the desktop's X socket alive; Steam needs it.
{
  lib,
  pkgs,
  ...
}: let
  xvfb = pkgs.writeShellApplication {
    name = "Xvfb";
    runtimeEnv.XVFB = "${pkgs.xorg-server}/bin/Xvfb";
    text = builtins.readFile ./xvfb.sh;
  };
  x-socket-heal = pkgs.writeShellApplication {
    name = "x-socket-heal";
    runtimeInputs = [pkgs.coreutils];
    text = builtins.readFile ./x-socket-heal.sh;
  };
  # KWin could inherit a stale second socket.
  session = ["hyprland-session.target"];
in {
  environment.systemPackages = [(lib.hiPrio xvfb)];

  systemd.user.paths.x-socket-heal = {
    wantedBy = session;
    partOf = session;
    pathConfig.PathChanged = "/tmp/.X11-unix";
  };
  systemd.user.services.x-socket-heal = {
    description = "Restore the desktop's X socket";
    serviceConfig = {
      Type = "oneshot";
      # Hyprland creates its two sockets separately.
      ExecStartPre = "${pkgs.coreutils}/bin/sleep 1";
      ExecStart = "${x-socket-heal}/bin/x-socket-heal";
    };
  };
}
