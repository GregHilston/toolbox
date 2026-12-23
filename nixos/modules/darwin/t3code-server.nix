# The T3 Code server the phone app pairs with. Pairing: nixos/CLAUDE.md, "T3 Code".
{
  config,
  lib,
  pkgs,
  vars,
  ...
}: let
  home = "/Users/${vars.user.name}";
  t3 = lib.getExe' (pkgs.t3code.override {enableCodex = false;}) "t3";
in {
  imports = [./t3code-policy.nix];

  # CLI only: the cask owns the app.
  environment.systemPackages = [
    (pkgs.runCommand "t3" {} "mkdir -p $out/bin && ln -s ${t3} $out/bin/t3")
  ];

  launchd.user.agents.t3code-server.serviceConfig = {
    ProgramArguments = [
      t3
      "serve"
      "--host"
      vars.networking.hosts.${config.networking.hostName}.tailscale
      "--port"
      "3773"
      # The desktop app stops servers in its home.
      "--base-dir"
      "${home}/.t3-server"
      "${home}/Git"
    ];
    WorkingDirectory = "${home}/Git";
    EnvironmentVariables.PATH = "${home}/.local/bin:/etc/profiles/per-user/${vars.user.name}/bin:/run/current-system/sw/bin:/opt/homebrew/bin:/usr/bin:/bin";
    RunAtLoad = true;
    # Also covers boot: the bind fails until Tailscale has the address up.
    KeepAlive = true;
    ThrottleInterval = 30;
    StandardOutPath = "${home}/Library/Logs/t3code-server.log";
    StandardErrorPath = "${home}/Library/Logs/t3code-server.log";
  };
}
