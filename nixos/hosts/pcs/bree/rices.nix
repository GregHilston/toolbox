{
  config,
  lib,
  ...
}: let
  # Without explicit launchers, icontasks falls back to Plasma's stock set.
  launchers = "applications:slack.desktop,applications:discord.desktop,applications:steam.desktop,applications:com.mitchellh.ghostty.desktop,applications:firefox.desktop";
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
        ${widgets ["org.kde.plasma.kickoff" "org.kde.plasma.pager" "tasks" "org.kde.plasma.marginsseparator" "org.kde.plasma.systemtray" "org.kde.plasma.digitalclock" "org.kde.plasma.showdesktop"]}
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

  config.stylix.polarity = lib.mkForce rice.polarity;
}
