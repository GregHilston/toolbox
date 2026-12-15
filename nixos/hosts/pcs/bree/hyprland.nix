# The autologin session; Plasma stays at the SDDM greeter as the fallback.
{pkgs, ...}: {
  programs.hyprland.enable = true;
  services.displayManager.defaultSession = "hyprland";
  security.pam.services.hyprlock = {};

  # Secret Service for Hyprland; the PAM hook opens it on a greeter login.
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.sddm.enableGnomeKeyring = true;
  # 1Password owns SSH_AUTH_SOCK.
  services.gnome.gcr-ssh-agent.enable = false;

  # Reuse would resume the live Plasma session instead of starting Hyprland.
  services.displayManager.sddm.settings.Users.ReuseSession = false;

  # Screen share times out on a stale PipeWire.
  systemd.user.services.xdg-desktop-portal-hyprland = {
    partOf = ["pipewire.service"];
    after = ["pipewire.service"];
  };

  environment.systemPackages = [
    # The module would replace Plasma's SSH_ASKPASS.
    pkgs.seahorse
    # Plasma's "Switch User" ends here too; this works without the menu.
    (pkgs.writeShellScriptBin "greeter" ''
      exec busctl call org.freedesktop.DisplayManager \
        /org/freedesktop/DisplayManager/Seat0 \
        org.freedesktop.DisplayManager.Seat SwitchToGreeter
    '')
  ];
}
