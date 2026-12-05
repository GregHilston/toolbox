{
  config,
  lib,
  pkgs,
  ...
}: let
  wallpaper = repo: rev: path: hash:
    pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/${repo}/${rev}/${path}";
      inherit hash;
    };

  widgets = ws: lib.concatMapStrings (w: "p.addWidget(\"${w}\");\n") ws;

  # Every rice sets every key, so switching back restores.
  rices = {
    default = {
      cursor = "breeze_cursors";
      font = "Noto Sans";
      animation = 0;
      gap = 5;
      blur = true;
      noTileBorder = false;
      folders = null;
      panels = ''
        p = new Panel;
        p.location = "bottom";
        p.height = 46;
        p.floating = true;
        ${widgets ["org.kde.plasma.kickoff" "org.kde.plasma.pager" "org.kde.plasma.icontasks" "org.kde.plasma.marginsseparator" "org.kde.plasma.systemtray" "org.kde.plasma.digitalclock" "org.kde.plasma.showdesktop"]}
      '';
    };

    mocha-dock = {
      scheme = "catppuccin-mocha";
      image = wallpaper "zhichaoh/catppuccin-wallpapers" "1023077979591cdeca76aae94e0359da1707a60e" "landscapes/salty_mountains.png" "sha256-1iGiDF7AteYr+5mzY8NY2krLpQmFJU7PIi+PptEDvKI=";
      cursor = "Bibata-Modern-Classic";
      font = "Inter";
      animation = 0.6;
      gap = 10;
      blur = true;
      noTileBorder = false;
      folders = "violet";
      panels = ''
        p = new Panel;
        p.location = "top";
        p.height = 28;
        p.floating = false;
        ${widgets ["org.kde.plasma.kickoff" "org.kde.plasma.appmenu" "org.kde.plasma.panelspacer" "org.kde.plasma.digitalclock" "org.kde.plasma.panelspacer" "org.kde.plasma.systemtray"]}
        p = new Panel;
        p.location = "bottom";
        p.height = 56;
        p.floating = true;
        p.lengthMode = "fit";
        p.alignment = "center";
        p.hiding = "dodgewindows";
        t = p.addWidget("org.kde.plasma.icontasks");
        t.currentConfigGroup = ["General"];
        t.writeConfig("launchers", "applications:org.kde.dolphin.desktop,applications:com.mitchellh.ghostty.desktop,applications:firefox.desktop,applications:code.desktop,applications:steam.desktop");
      '';
    };

    tokyo-night-tiler = {
      scheme = "tokyo-night-dark";
      image = wallpaper "tokyo-night/wallpapers" "9a72582d7505da9a28b2fd77c155fbf140f6c8f0" "night/minimal/kde_00_2560x1440.png" "sha256-g12Uu/WKhSNIcjkIFXqb7CimZvVQShaCyZBVmrhkubI=";
      cursor = "Bibata-Modern-Ice";
      font = "JetBrainsMono Nerd Font";
      animation = 0;
      gap = 6;
      blur = false;
      noTileBorder = true;
      folders = "indigo";
      panels = ''
        p = new Panel;
        p.location = "top";
        p.height = 28;
        p.floating = false;
        ${widgets ["org.kde.plasma.pager" "org.kde.plasma.panelspacer" "org.kde.plasma.digitalclock" "org.kde.plasma.panelspacer" "org.kde.plasma.systemmonitor.cpu" "org.kde.plasma.systemmonitor.memory" "org.kde.plasma.systemtray"]}
      '';
    };

    gruvbox-cabin = {
      scheme = "gruvbox-dark-medium";
      image = wallpaper "AngelJumbo/gruvbox-wallpapers" "a403bfce623a28ee3c2ead4e33f2f747a6bdaedc" "wallpapers/mix/landscape0.png" "sha256-9PsbUZxOqZpzbXJ3EvUXjVWlq7hQp3LJPh7xrhOMFFs=";
      cursor = "breeze_cursors";
      font = "Inter";
      animation = 0.5;
      gap = 7;
      blur = true;
      noTileBorder = false;
      folders = "paleorange";
      panels = ''
        p = new Panel;
        p.location = "bottom";
        p.height = 36;
        p.floating = false;
        ${widgets ["org.kde.plasma.kickoff" "org.kde.plasma.icontasks" "org.kde.plasma.marginsseparator" "org.kde.plasma.systemtray" "org.kde.plasma.digitalclock"]}
      '';
    };
  };

  rice = rices.${config.custom.rice};
in {
  options.custom = {
    rice = lib.mkOption {
      type = lib.types.enum (lib.attrNames rices);
      default = "default";
    };
    riceSettings = lib.mkOption {
      type = lib.types.attrs;
      readOnly = true;
      default = rice;
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (rice ? scheme) {
      custom.theme.scheme = rice.scheme;
      stylix.image = lib.mkForce rice.image;
    })
    {
      specialisation = lib.genAttrs (lib.remove "default" (lib.attrNames rices)) (name: {
        configuration.custom.rice = name;
      });
    }
  ];
}
