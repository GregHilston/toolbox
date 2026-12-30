# A factory heart. nixos/CLAUDE.md, "Factory hub on bree".
{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  home = "/home/${vars.user.name}";
  engine = "${home}/.auto-factory/engine/systemd";
  units = [
    "auto-factory.target"
    "auto-factory-dolt.service"
    "auto-factory-dispatch.service"
    "auto-factory-train.service"
    "auto-factory-watch.service"
    "auto-factory-t3.service"
  ];
  t3-factory = pkgs.callPackage ./t3-factory-package.nix {};
in {
  # Supervise must survive logout.
  users.users.${vars.user.name}.linger = true;

  systemd.user.services.auto-factory-supervise = {
    description = "auto-factory supervise";
    # The engine checkout is copied in at cutover.
    unitConfig.ConditionPathExists = "${home}/.auto-factory/engine/.venv/bin/factory";
    path = with pkgs; [dolt beads just uv git openssh bubblewrap procps coreutils socat];
    environment = {
      # hc is hand-installed, outside nix.
      PATH = lib.mkForce "${home}/.local/bin:/etc/profiles/per-user/${vars.user.name}/bin:${lib.makeBinPath config.systemd.user.services.auto-factory-supervise.path}:/run/current-system/sw/bin";
    };
    serviceConfig = {
      Type = "oneshot";
      WorkingDirectory = "${home}/.auto-factory/engine";
      ExecStart = "${home}/.auto-factory/engine/.venv/bin/factory supervise --once";
      # Games win over the factory's control plane.
      Nice = 10;
      StandardOutput = "append:${home}/.auto-factory/supervise.log";
      StandardError = "append:${home}/.auto-factory/supervise.log";
    };
  };

  # Off the hub, supervise does nothing.
  systemd.user.timers.auto-factory-supervise = {
    description = "auto-factory supervise, every 60 s";
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "1min";
      OnUnitActiveSec = "60s";
      Unit = "auto-factory-supervise.service";
    };
  };

  systemd.packages = [
    (pkgs.runCommand "auto-factory-units" {} ''
      mkdir -p $out/lib/systemd/user
      for unit in ${toString units}; do
        ln -s ${engine}/$unit $out/lib/systemd/user/$unit
      done
    '')
  ];

  # Pinned, and never on Greg's `t3`.
  environment.systemPackages = [t3-factory];
  # Buildable alone, without a deploy.
  system.build.t3-factory = t3-factory;

  # Dolt, egress proxy, factory's T3; tailnet only.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [3307 3128 3774];
}
