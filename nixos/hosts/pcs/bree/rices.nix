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

  # Without explicit launchers, icontasks falls back to Plasma's stock set.
  launchers = "applications:org.kde.dolphin.desktop,applications:com.mitchellh.ghostty.desktop,applications:firefox.desktop,applications:code.desktop,applications:steam.desktop";
  tasks = ''
    t = p.addWidget("org.kde.plasma.icontasks");
    t.currentConfigGroup = ["General"];
    t.writeConfig("launchers", "${launchers}");
  '';
  widgets = ws:
    lib.concatMapStrings (w:
      if w == "tasks"
      then tasks
      else "p.addWidget(\"${w}\");\n")
    ws;

  # A rice states only what differs from this dark Breeze + Kvantum baseline.
  base = {
    polarity = "dark";
    laf = "org.kde.breezedark.desktop";
    icons = "Papirus-Dark";
    kvantum = true;
    titlebar = {
      left = "M";
      right = "IAX";
      border = "Normal";
    };
    rounding = 8;
    blur = true;
    noTileBorder = false;
  };

  rices = lib.mapAttrs (_: r: base // r) {
    # Plasma as shipped plus the shared tweaks; the way back from any rice.
    default = {
      cursor = "breeze_cursors";
      font = "Noto Sans";
      animation = 0;
      gap = 5;
      folders = null;
      kvantum = false;
      titlebar = {
        left = "MS";
        right = "HIAX";
        border = "Normal";
      };
      panels = ''
        p = new Panel;
        p.location = "bottom";
        p.height = 46;
        p.floating = true;
        ${widgets ["org.kde.plasma.kickoff" "org.kde.plasma.pager" "org.kde.plasma.icontasks" "org.kde.plasma.marginsseparator" "org.kde.plasma.systemtray" "org.kde.plasma.digitalclock" "org.kde.plasma.showdesktop"]}
      '';
    };

    # macOS-like: global-menu bar on top, floating dock, buttons on the left.
    mocha-dock = {
      scheme = "catppuccin-mocha";
      image = wallpaper "zhichaoh/catppuccin-wallpapers" "1023077979591cdeca76aae94e0359da1707a60e" "landscapes/salty_mountains.png" "sha256-1iGiDF7AteYr+5mzY8NY2krLpQmFJU7PIi+PptEDvKI=";
      cursor = "Bibata-Modern-Classic";
      font = "Inter";
      animation = 0.4;
      gap = 10;
      rounding = 12;
      titlebar = {
        left = "XIA";
        right = "";
        border = "Normal";
      };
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
        ${widgets ["tasks"]}
      '';
    };

    # i3 on Plasma: no borders, thin bar, system monitors, no animation.
    tokyo-night-tiler = {
      scheme = "tokyo-night-dark";
      image = wallpaper "tokyo-night/wallpapers" "9a72582d7505da9a28b2fd77c155fbf140f6c8f0" "night/minimal/kde_00_2560x1440.png" "sha256-g12Uu/WKhSNIcjkIFXqb7CimZvVQShaCyZBVmrhkubI=";
      cursor = "Bibata-Modern-Ice";
      font = "JetBrainsMono Nerd Font";
      animation = 0;
      gap = 6;
      rounding = 0;
      blur = false;
      noTileBorder = true;
      titlebar = {
        left = "";
        right = "X";
        border = "None";
      };
      folders = "indigo";
      panels = ''
        p = new Panel;
        p.location = "top";
        p.height = 28;
        p.floating = false;
        ${widgets ["org.kde.plasma.pager" "org.kde.plasma.panelspacer" "org.kde.plasma.digitalclock" "org.kde.plasma.panelspacer" "org.kde.plasma.systemmonitor.cpu" "org.kde.plasma.systemmonitor.memory" "org.kde.plasma.systemtray"]}
      '';
    };

    # Warm and flat: one full-width bottom panel, soft animation.
    gruvbox-cabin = {
      scheme = "gruvbox-dark-medium";
      image = wallpaper "AngelJumbo/gruvbox-wallpapers" "a403bfce623a28ee3c2ead4e33f2f747a6bdaedc" "wallpapers/mix/landscape0.png" "sha256-9PsbUZxOqZpzbXJ3EvUXjVWlq7hQp3LJPh7xrhOMFFs=";
      cursor = "breeze_cursors";
      font = "Inter";
      animation = 0.4;
      gap = 8;
      rounding = 4;
      titlebar = {
        left = "M";
        right = "IAX";
        border = "Tiny";
      };
      folders = "paleorange";
      panels = ''
        p = new Panel;
        p.location = "bottom";
        p.height = 36;
        p.floating = false;
        ${widgets ["org.kde.plasma.kickoff" "tasks" "org.kde.plasma.marginsseparator" "org.kde.plasma.systemtray" "org.kde.plasma.digitalclock"]}
      '';
    };

    # Cold and frosted: one translucent floating bar with the tasks inside.
    nord-frost = {
      scheme = "nord";
      image = wallpaper "linuxdotexe/nordic-wallpapers" "7a8e3bcabafbefd1c5b19229841b9bf377a4b765" "wallpapers/arctic-landscape.png" "sha256-JwT9Qwl4wpbggELtzA3Yf2vVhSBHsdoyaWlopG/0atE=";
      cursor = "Bibata-Modern-Ice";
      font = "Inter";
      animation = 0.35;
      gap = 12;
      rounding = 10;
      folders = "nordic";
      panels = ''
        p = new Panel;
        p.location = "top";
        p.height = 34;
        p.floating = true;
        ${widgets ["org.kde.plasma.kickoff" "org.kde.plasma.pager" "tasks" "org.kde.plasma.panelspacer" "org.kde.plasma.systemtray" "org.kde.plasma.digitalclock"]}
      '';
    };

    # A quiet vertical rail on the left.
    moon-rail = {
      scheme = "rose-pine-moon";
      image = wallpaper "rose-pine/wallpapers" "5231136a4c03c027bad61f9a9d775f23feb1e5d9" "illustration/leafy-moon.png" "sha256-adxw9sKppsEs9IliLtmFpF54nrp6hr8/C0YkXxaZglU=";
      cursor = "Bibata-Modern-Classic";
      font = "Inter";
      animation = 0.4;
      gap = 9;
      rounding = 14;
      titlebar = {
        left = "XIA";
        right = "";
        border = "Normal";
      };
      folders = "violet";
      panels = ''
        p = new Panel;
        p.location = "left";
        p.height = 52;
        p.floating = true;
        ${widgets ["org.kde.plasma.kickoff" "org.kde.plasma.pager" "tasks" "org.kde.plasma.panelspacer" "org.kde.plasma.systemtray" "org.kde.plasma.digitalclock"]}
      '';
    };

    # The light one: paper tones, no blur, a thin top bar that hides itself.
    paper-dawn = {
      scheme = "rose-pine-dawn";
      polarity = "light";
      laf = "org.kde.breeze.desktop";
      icons = "Papirus-Light";
      image = wallpaper "rose-pine/wallpapers" "5231136a4c03c027bad61f9a9d775f23feb1e5d9" "illustration/leafy-dawn.png" "sha256-yk0epLXCV5wwxbiRG9gpmuB/jUM4vr+wukkRMACcuXI=";
      cursor = "Bibata-Modern-Classic";
      font = "Inter";
      animation = 0.3;
      gap = 14;
      rounding = 6;
      blur = false;
      titlebar = {
        left = "";
        right = "IAX";
        border = "Tiny";
      };
      folders = "paleorange";
      panels = ''
        p = new Panel;
        p.location = "top";
        p.height = 26;
        p.floating = false;
        p.hiding = "autohide";
        ${widgets ["org.kde.plasma.appmenu" "org.kde.plasma.panelspacer" "org.kde.plasma.digitalclock" "org.kde.plasma.panelspacer" "org.kde.plasma.systemtray"]}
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
    {
      stylix.polarity = lib.mkForce rice.polarity;
      specialisation = lib.genAttrs (lib.remove "default" (lib.attrNames rices)) (name: {
        configuration.custom.rice = name;
      });
    }
    (lib.mkIf (rice ? scheme) {
      custom.theme.scheme = rice.scheme;
      stylix.image = lib.mkForce rice.image;
    })
  ];
}
