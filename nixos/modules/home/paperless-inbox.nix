# Feeds paperless's inbox on dungeon (home-lab docs/syncthing.md). Tailscale
# only: discovery, relays and NAT traversal stay off.
{
  config,
  lib,
  ...
}: let
  cfg = config.custom.paperlessInbox;
in {
  options.custom.paperlessInbox = {
    enable = lib.mkEnableOption "Syncthing folder feeding paperless on dungeon";
    path = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/PaperlessInbox";
    };
    guiPasswordFile = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/.config/syncthing/gui-password";
      description = "Written by `just secrets`; never in the store.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.syncthing = {
      enable = true;
      overrideDevices = true;
      overrideFolders = true;
      guiCredentials = {
        username = config.home.username;
        passwordFile = cfg.guiPasswordFile;
      };
      settings = {
        options = {
          globalAnnounceEnabled = false;
          localAnnounceEnabled = false;
          relaysEnabled = false;
          natEnabled = false;
          urAccepted = -1;
        };
        devices.dungeon = {
          id = "X7KUTM4-4HZTCXP-RTPHNEK-IWTWWUI-IUVUSWS-R3FVLIF-EKNWT43-IIRR5QQ";
          # LAN address at home, Tailscale away.
          addresses = ["tcp://syncthing.grehg2.xyz:22000"];
        };
        folders.paperless-inbox = {
          id = "paperless-inbox";
          inherit (cfg) path;
          devices = ["dungeon"];
          type = "sendreceive";
          ignorePerms = true;
          versioning = null;
        };
      };
    };
  };
}
