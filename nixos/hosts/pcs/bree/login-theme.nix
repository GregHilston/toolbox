# Greeter in the active rice's palette; Stylix themes Plymouth.
{
  config,
  lib,
  pkgs,
  ...
}: let
  rice = config.custom.riceSettings;
  c = config.lib.stylix.colors.withHashtag;

  sddmTheme = pkgs.sddm-astronaut.override {
    themeConfig = {
      Background = "${config.stylix.image}";
      CropBackground = "true";
      DimBackground = "0.35";
      DimBackgroundColor = c.base00;
      BackgroundColor = c.base00;
      PartialBlur = "true";
      HaveFormBackground = "true";
      FormPosition = "center";
      FormBackgroundColor = c.base01;
      RoundCorners = toString (rice.rounding * 2);
      HeaderTextColor = c.base05;
      DateTextColor = c.base05;
      TimeTextColor = c.base05;
      LoginFieldBackgroundColor = c.base02;
      PasswordFieldBackgroundColor = c.base02;
      LoginFieldTextColor = c.base05;
      PasswordFieldTextColor = c.base05;
      UserIconColor = c.base05;
      PasswordIconColor = c.base05;
      PlaceholderTextColor = c.base04;
      WarningColor = c.base08;
      LoginButtonTextColor = c.base00;
      LoginButtonBackgroundColor = c.base0D;
      SystemButtonsIconsColor = c.base05;
      SessionButtonTextColor = c.base05;
      VirtualKeyboardButtonTextColor = c.base05;
      DropdownTextColor = c.base05;
      DropdownSelectedBackgroundColor = c.base02;
      DropdownBackgroundColor = c.base01;
      HighlightTextColor = c.base00;
      HighlightBackgroundColor = c.base0D;
      HighlightBorderColor = c.base0D;
      HoverUserIconColor = c.base0C;
      HoverPasswordIconColor = c.base0C;
      HoverSystemButtonsIconsColor = c.base0C;
      HoverSessionButtonTextColor = c.base0C;
      HoverVirtualKeyboardButtonTextColor = c.base0C;
    };
  };
in {
  # The default keeps the stock greeter and boot; only rices dress them.
  config = lib.mkIf (rice ? scheme) {
    services.displayManager.sddm = {
      theme = "sddm-astronaut-theme";
      extraPackages = with pkgs.kdePackages; [qtsvg qtmultimedia qtvirtualkeyboard];
    };
    environment.systemPackages = [sddmTheme];

    boot = {
      # Stylix themes the splash from the active palette.
      plymouth.enable = true;
      consoleLogLevel = 3;
      kernelParams = ["quiet" "udev.log_level=3"];
    };
  };
}
