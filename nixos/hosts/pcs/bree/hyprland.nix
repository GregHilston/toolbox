# A second login session, chosen at the SDDM greeter; Plasma stays the autologin.
{
  lib,
  pkgs,
  ...
}: {
  programs.hyprland.enable = true;
  security.pam.services.hyprlock = {};

  # Reuse would resume the live Plasma session instead of starting Hyprland.
  services.displayManager.sddm.settings.Users.ReuseSession = false;

  environment.systemPackages = [
    # Plasma's "Switch User" ends here too; this works without the menu.
    (pkgs.writeShellScriptBin "greeter" ''
      exec busctl call org.freedesktop.DisplayManager \
        /org/freedesktop/DisplayManager/Seat0 \
        org.freedesktop.DisplayManager.Seat SwitchToGreeter
    '')
  ];
}
