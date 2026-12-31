# Look and theme: Noctalia owns colors; flip schemes in Settings -> Appearance.
{
  config,
  lib,
  pkgs,
  ...
}: {
  stylix.targets = {
    noctalia.enable = false;
    gtk.enable = false;
  };

  programs.noctalia.settings = {
    shell.font_family = config.stylix.fonts.sansSerif.name;
    theme = {
      mode = "dark";
      source = "wallpaper";
      wallpaper_scheme = "m3-content";
      templates = {
        enable_builtin_templates = true;
        builtin_ids = ["ghostty" "gtk3" "gtk4" "qt" "hyprland" "btop"];
      };
    };
  };

  # Noctalia writes this on first run; Stylix colours until then.
  programs.ghostty.settings.config-file = "?${config.xdg.configHome}/ghostty/themes/noctalia";

  home.packages = [pkgs.qt6Packages.qt6ct pkgs.libsForQt5.qt5ct];

  gtk = {
    enable = true;
    theme = {
      name = "adw-gtk3-dark";
      package = pkgs.adw-gtk3;
    };
    # Noctalia's gtk4 template colours GTK4 apps.
    gtk4.theme = null;
  };

  dconf.settings."org/gnome/desktop/interface".color-scheme = "prefer-dark";

  # Noctalia's qt template fills colors/noctalia.conf.
  xdg.configFile = let
    qtct = v: {
      Appearance = {
        style = "Fusion";
        color_scheme_path = "${config.xdg.configHome}/${v}/colors/noctalia.conf";
        custom_palette = true;
        icon_theme = "Papirus-Dark";
      };
    };
  in {
    "qt6ct/qt6ct.conf".text = lib.generators.toINI {} (qtct "qt6ct");
    "qt5ct/qt5ct.conf".text = lib.generators.toINI {} (qtct "qt5ct");
  };
}
