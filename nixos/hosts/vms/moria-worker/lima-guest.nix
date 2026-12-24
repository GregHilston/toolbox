# The disk nixos-lima's image lays out, and what `limactl` needs from a guest.
{
  modulesPath,
  pkgs,
  ...
}: let
  cidata = "/mnt/lima-cidata";
in {
  imports = [(modulesPath + "/profiles/qemu-guest.nix")];

  boot = {
    # Shows up in moria's ~/.lima/moria-worker/serialv.log.
    kernelParams = ["console=hvc0"];
    growPartition = true;
    # The image's 250 MB ESP holds two kernels.
    loader.efi.efiSysMountPoint = "/boot/efi";
    loader.grub = {
      device = "nodev";
      efiSupport = true;
      efiInstallAsRemovable = true;
    };
  };

  fileSystems = {
    "/" = {
      device = "/dev/disk/by-label/nixos";
      fsType = "ext4";
      autoResize = true;
      options = ["noatime" "discard"];
    };
    "/boot/efi" = {
      device = "/dev/disk/by-label/ESP";
      fsType = "vfat";
    };
    ${cidata} = {
      device = "/dev/disk/by-label/cidata";
      fsType = "iso9660";
      options = ["ro" "mode=0700" "dmode=0700" "overriderockperm" "uid=0"];
    };
  };

  # limactl's login user. Its password stays locked, so no `su`.
  users.users.lima = {
    isNormalUser = true;
    uid = 1001;
    extraGroups = ["wheel"];
  };
  security.sudo.wheelNeedsPassword = false;
  # The key arrives at boot, unseen by NixOS's check.
  users.allowNoPasswordLogin = true;

  # limactl runs its checks with /bin/bash.
  systemd.tmpfiles.rules = [
    "L+ /bin/bash - - - - ${pkgs.bash}/bin/bash"
    # The image leaves it 0700; sshd reads it as the user.
    "d /etc/ssh/authorized_keys.d 0755 root root -"
  ];

  systemd.services.lima-init = {
    description = "Take limactl's ssh key and report the boot";
    wantedBy = ["multi-user.target"];
    before = ["sshd.service"];
    unitConfig.RequiresMountsFor = cidata;
    path = [pkgs.yq-go];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      yq '.users[0]["ssh-authorized-keys"][]' ${cidata}/user-data > /etc/ssh/authorized_keys.d/lima
      chmod 644 /etc/ssh/authorized_keys.d/lima
      sed -n 's/^LIMA_CIDATA_IID=//p' ${cidata}/lima.env > /run/lima-boot-done
    '';
  };
}
