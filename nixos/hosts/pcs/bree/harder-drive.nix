# Only the drive's bree folder is reachable: the raw mount sits under a root-only dir.
{vars, ...}: let
  raw = "/mnt/raw/harder-drive";
in {
  systemd.tmpfiles.rules = ["d /mnt/raw 0700 root root -"];

  # NTFS, shared with Windows: never reformat.
  fileSystems.${raw} = {
    device = "/dev/disk/by-uuid/AEC0FC95C0FC64CD";
    fsType = "ntfs3";
    options = [
      "nofail"
      "x-systemd.automount"
      "x-systemd.device-timeout=10s"
      "noatime"
      "uid=1000"
      "gid=100"
      "umask=022"
      "windows_names"
    ];
  };

  fileSystems."/mnt/bree" = {
    device = "${raw}/bree";
    fsType = "none";
    options = ["bind" "nofail" "x-systemd.requires-mounts-for=${raw}"];
  };
}
