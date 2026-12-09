# The autologin session; Plasma stays at the SDDM greeter as the fallback.
{pkgs, ...}: {
  programs.hyprland.enable = true;
  services.displayManager.defaultSession = "hyprland";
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
