# SSH client config.
#
# Uses the newer `programs.ssh.settings` schema (home-manager deprecated
# `programs.ssh.matchBlocks`). Each attribute name becomes a `Host <name>` block,
# and the values are OpenSSH directive names verbatim (HostName, User, IdentityFile,
# Port, ForwardAgent, IdentitiesOnly …) — what used to live under `extraOptions` is
# now just more directives in the same block.
#
# Two things keep this table short:
#   * The remote login lives in config/vars.nix next to the host's addresses
#     (`hosts.<name>.user`), because it describes the *remote* machine. It used
#     to be `vars.user.name`, which is the *local* account and is "greghilston"
#     on the work laptop — wrong for every personal box, which is why moria
#     needed a hardcoded exception.
#   * IdentityFile is set once in the `Host *` block, which OpenSSH applies to
#     every host. Repeating it per block bought nothing.
{
  lib,
  osConfig ? {},
  vars,
  ...
}: let
  inherit (vars.networking) hosts tailnet;
  # Names, not IPs: leases drift, nodes re-register.
  meshHost = name: let
    h = hosts.${name};
    common = {User = h.user;} // lib.optionalAttrs (h ? sshPort) {Port = h.sshPort;};
  in {
    ${name} = common // {HostName = h.lan;};
    "${name}ts" = common // {HostName = "${name}.${tailnet}";};
  };
  # Dead links drop in 90s instead of hanging a session.
  # 1Password's approval-gated key stalls headless ssh.
  mesh = lib.mapAttrs (_: h:
    h
    // {
      ServerAliveInterval = 30;
      IdentitiesOnly = true;
    }) (lib.mergeAttrsList (map meshHost ["moria" "dungeon" "citadel" "foundation" "bree" "steamdeck"]));
  # Reused sockets ride out Wi-Fi blips; bree only, since parallel agent
  # sessions to the Macs would hit sshd's MaxSessions.
  keepAlive = {
    ControlMaster = "auto";
    ControlPath = "~/.ssh/cm-%C";
    ControlPersist = "10m";
  };
in {
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;

    settings =
      mesh
      // {
        bree = mesh.bree // keepAlive;
        breets = mesh.breets // keepAlive;
        "github.com" = {
          HostName = "github.com";
          User = "git";
        };
        "unraid" = {
          HostName = hosts.unraid.lan;
          User = hosts.unraid.user;
        };
        "unraidts" = {
          HostName = hosts.unraid.tailscale;
          User = hosts.unraid.user;
        };
        "home-server" = {
          HostName = hosts.home-server.tailscale;
          User = hosts.home-server.user;
        };
        # The VMware address answers only on moria.
        "mines" = {
          HostName = "mines.${tailnet}";
          User = hosts.mines.user;
          # Agent forwarding so the VM can reach GitHub with the host's key.
          IdentitiesOnly = true;
          ForwardAgent = true;
        };
        "minests" = {
          HostName = "mines.${tailnet}";
          User = hosts.mines.user;
          IdentitiesOnly = true;
          ForwardAgent = true;
        };
        "moria-worker" = {
          HostName = "moria-worker.${tailnet}";
          User = hosts.moria-worker.user;
          ServerAliveInterval = 30;
          IdentitiesOnly = true;
          # The hub connects unattended; 1Password would prompt.
          IdentityAgent = "none";
        };
        "rohan" = {
          HostName = hosts.rohan.lan;
          User = hosts.rohan.user;
        };
        "fob" = {
          HostName = hosts.fob.tailscale;
          User = hosts.fob.user;
        };
        "pixel" = {
          HostName = hosts.pixel.lan;
          User = hosts.pixel.user;
          Port = hosts.pixel.sshPort;
        };
        # Hetzner VPS: debrief, and Gridkeep prod (#616).
        "debrief" = {
          HostName = "178.105.216.204";
          User = "root";
          IdentityFile = "\"~/.ssh/foo hetzner server\"";
          IdentitiesOnly = true;
        };
        "*" =
          {
            # bree has only an ed25519 key; missing files are skipped.
            IdentityFile = ["~/.ssh/id_rsa" "~/.ssh/id_ed25519"];
          }
          // lib.optionalAttrs (osConfig.custom.desktop.enable or false) {
            # Needs "Use the SSH agent" on in 1Password.
            IdentityAgent = "~/.1password/agent.sock";
          };
      };
  };
}
