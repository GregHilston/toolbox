# nixos/hosts/vms/mines/default.nix
{
  lib,
  pkgs,
  vars,
  ...
}: {
  # Imports your common/default.nix to share settings
  imports = [
    ../../../modules/common
    ../../../modules/common/toolbox-deploy.nix
    # run `sudo nixos-generate-config --show-hardware-config > hardware-configuration.nix` to generate
    ./hardware-configuration.nix
  ];

  # Headless; the i3 boot entry turns the GUI stack on (./i3.nix).
  custom.desktop.enable = lib.mkDefault false;
  # Playwright's downloaded Chromium runs here without a desktop.
  custom.desktop.chromiumLibs.enable = true;

  home-manager.users.${vars.user.name}.programs.direnv-instant.enable = true;

  virtualisation.vmware.guest.enable = true;

  boot.kernelPackages = pkgs.linuxPackages_latest;

  programs.mosh.enable = true;

  # macOS guards the console; no second login.
  services.getty.autologinUser = vars.user.name;

  specialisation.i3.configuration.imports = [./i3.nix];

  # Setup qemu so we can run x86_64 binaries on aarch64
  # Reference: mitchellh-nixos-config/machines/vm-aarch64.nix:8
  boot.binfmt.emulatedSystems = ["x86_64-linux"];

  # Share macOS host filesystem at /host
  # Provides read-write access to entire macOS filesystem with umask=22
  # Reference: mitchellh-nixos-config/machines/vm-aarch64.nix:21-32
  # nixpkgs dropped fuse 2's mount.fuse; fuse3 takes `prog#source`.
  system.fsPackages = [pkgs.fuse3];
  fileSystems."/host" = {
    fsType = "fuse3";
    device = "/run/current-system/sw/bin/vmhgfs-fuse#.host:/";
    options = [
      "umask=22" # New files readable by group/others, writable by owner only
      "uid=1000" # Files owned by ghilston user
      "gid=1000" # Files owned by ghilston group
      "allow_other" # Allow other users to access
      "auto_unmount" # Auto-unmount on failure
      "defaults"
      # A missing share dropped boot to emergency mode.
      "nofail"
      "x-systemd.automount"
    ];
  };

  # Enable SSH for Remote-SSH connections from macOS VS Code.
  # Shared sshd settings come from ../../../modules/common.
  services.openssh.enable = true;

  # Use the systemd-boot EFI boot loader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Fix boot console mode for VMware/Parallels compatibility
  # Prevents "error switching console mode" on boot
  # Reference: mitchellh-nixos-config/machines/vm-shared.nix:41
  boot.loader.systemd-boot.consoleMode = "0";

  # Override the hostname from "nixos-vm" to "mines".
  networking.hostName = lib.mkDefault "mines";

  # Disable firewall for VM NAT networking
  # Safe for VM with NAT, easier for web app testing
  # Reference: mitchellh-nixos-config/machines/vm-shared.nix:148-149
  networking.firewall.enable = false;

  # Disable the EDNS0 resolver option (drops `options edns0` from resolv.conf).
  #
  # VMware Fusion's NAT DNS proxy (192.168.180.2) cannot handle EDNS0 queries: with
  # it enabled, every glibc lookup (git, curl, ping, nix substituters) fails with
  # "server returned answer with no data", while `host`/`dig` mislead by resolving
  # fine. Confirmed by isolation — the exact same NAT nameserver resolves correctly
  # the instant `options edns0` is removed. Raw IP routing is unaffected.
  networking.resolvconf.dnsExtensionMechanism = false;

  # Prepend public resolvers ahead of the NAT proxy.
  #
  # Disabling EDNS0 fixes *glibc* lookups, but the NAT proxy (192.168.180.2) still
  # fails under the many concurrent queries Go's own resolver fires inside a Nix FOD
  # build sandbox — a from-source flake input like `crit` dies with "lookup
  # proxy.golang.org ... no such host" even though `getent` resolves fine. Raw UDP/53
  # to 1.1.1.1 and 8.8.8.8 works through the NAT, so route DNS there first; the NAT
  # proxy stays as a fallback. `insertNameservers` is the NetworkManager-specific knob
  # that reaches resolv.conf — `networking.nameservers` is silently ignored under
  # NetworkManager + openresolv.
  networking.networkmanager.insertNameservers = ["1.1.1.1" "8.8.8.8"];

  # zram swap: give the kernel reclaimable headroom so a memory spike doesn't
  # instantly OOM-kill the foreground scope (tmux/Claude Code/nix eval). The VM
  # ships with NO swap (Swap: 0B), so any transient overshoot of its RAM cap goes
  # straight to the OOM killer. zram is compressed RAM-backed swap — no disk I/O,
  # ideal for a VM — sized at 50% of RAM (zstd ~3:1, so ~15GiB device costs ~5GiB).
  # Complementary host-side lever: raise this guest's RAM in VMware Fusion (moria
  # has 128GB; the guest currently sees ~31GiB) if builds still press against it.
  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };

  # NFS server to share VM filesystem with macOS host
  # Enables performant filesystem access from macOS apps (Bruno, Finder, etc.)
  services.nfs.server = {
    enable = true;
    exports = ''
      /home/${vars.user.name} *(rw,sync,no_subtree_check,all_squash,anonuid=1000,anongid=1000,insecure)
    '';
  };

  # Passwordless sudo for VM development workflow
  # Safe for VM-only environment, reduces development friction
  # Reference: mitchellh-nixos-config/machines/vm-shared.nix:54-55
  security.sudo.wheelNeedsPassword = false;
}
