# Off until Greg follows the PR checklist; keys must exist first.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: {
  imports = [inputs.lanzaboote.nixosModules.lanzaboote];

  options.custom.secureBoot.enable = lib.mkEnableOption "Secure Boot signed with lanzaboote";

  config = lib.mkIf config.custom.secureBoot.enable {
    environment.systemPackages = [pkgs.sbctl];

    # lanzaboote replaces the systemd-boot installer.
    boot.loader.systemd-boot.enable = lib.mkForce false;

    boot.lanzaboote = {
      enable = true;
      pkiBundle = "/var/lib/sbctl";
    };
  };
}
