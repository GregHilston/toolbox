# SDDM greeter in the Stylix palette, on Noctalia's wallpaper.
{
  config,
  pkgs,
  vars,
  ...
}: let
  c = config.lib.stylix.colors.withHashtag;
  noctalia = config.home-manager.users.${vars.user.name}.programs.noctalia.package;

  sddmTheme = pkgs.sddm-astronaut.override {
    themeConfig = {
      Background = "${noctalia}/share/noctalia/assets/noctalia-wallpaper.png";
      CropBackground = "true";
      DimBackground = "0.35";
      DimBackgroundColor = c.base00;
      BackgroundColor = c.base00;
      PartialBlur = "true";
      HaveFormBackground = "true";
      FormPosition = "center";
      FormBackgroundColor = c.base01;
      RoundCorners = "16";
      Font = config.stylix.fonts.sansSerif.name;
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
      LoginButtonTextColor = c.base05;
      LoginButtonBackgroundColor = c.base03;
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
  services.displayManager.sddm = {
    theme = "sddm-astronaut-theme";
    extraPackages = with pkgs.kdePackages; [qtsvg qtmultimedia qtvirtualkeyboard];
    settings.Theme = {
      CursorTheme = config.stylix.cursor.name;
      CursorSize = config.stylix.cursor.size;
    };
  };
  # The greeter reads the font by name from system fonts.
  fonts.packages = [config.stylix.fonts.sansSerif.package];
  environment.systemPackages = [sddmTheme config.stylix.cursor.package];
}
