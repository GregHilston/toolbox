# Plasma colours from the Stylix palette.
{
  config,
  lib,
  osConfig,
  ...
}: let
  c = config.lib.stylix.colors;
  rgb = n: "${c."${n}-rgb-r"},${c."${n}-rgb-g"},${c."${n}-rgb-b"}";
  name = "Stylix-${osConfig.custom.theme.scheme}";

  accents = {
    ForegroundActive = rgb "base0D";
    ForegroundLink = rgb "base0D";
    ForegroundVisited = rgb "base0E";
    ForegroundNegative = rgb "base08";
    ForegroundNeutral = rgb "base0A";
    ForegroundPositive = rgb "base0B";
    DecorationFocus = rgb "base0D";
    DecorationHover = rgb "base0C";
  };
  group = bg: alt: fg: inactive:
    accents
    // {
      BackgroundNormal = rgb bg;
      BackgroundAlternate = rgb alt;
      ForegroundNormal = rgb fg;
      ForegroundInactive = rgb inactive;
    };

  scheme = {
    General = {
      ColorScheme = name;
      Name = name;
    };
    "Colors:View" = group "base00" "base01" "base05" "base04";
    "Colors:Window" = group "base01" "base02" "base05" "base04";
    "Colors:Header" = group "base01" "base02" "base05" "base04";
    "Colors:Tooltip" = group "base01" "base02" "base05" "base04";
    "Colors:Complementary" = group "base00" "base01" "base05" "base04";
    "Colors:Button" = group "base02" "base03" "base05" "base04";
    "Colors:Selection" = group "base0D" "base0C" "base00" "base01";
    WM = {
      activeBackground = rgb "base01";
      activeBlend = rgb "base05";
      activeForeground = rgb "base05";
      inactiveBackground = rgb "base00";
      inactiveBlend = rgb "base04";
      inactiveForeground = rgb "base04";
    };
  };
in {
  options.custom.kdeColorScheme = lib.mkOption {
    type = lib.types.str;
    readOnly = true;
    default = name;
  };

  config.xdg.dataFile."color-schemes/${name}.colors".text = lib.generators.toINI {} scheme;
}
