# Greeter and boot splash in the active rice's palette.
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

  # Script-module theme: palette background and a progress bar.
  plymouthTheme = pkgs.runCommand "rice-plymouth" {nativeBuildInputs = [pkgs.imagemagick];} ''
    dir=$out/share/plymouth/themes/rice
    mkdir -p $dir
    magick -size 360x6 xc:'${c.base02}' $dir/track.png
    magick -size 360x6 xc:'${c.base0D}' $dir/fill.png
    cat > $dir/rice.plymouth <<EOT
    [Plymouth Theme]
    Name=rice
    ModuleName=script

    [script]
    ImageDir=$dir
    ScriptFile=$dir/rice.script
    EOT
    cat > $dir/rice.script <<'EOT'
    Window.SetBackgroundTopColor(${rgb01 "base00"});
    Window.SetBackgroundBottomColor(${rgb01 "base00"});
    track = Image("track.png");
    fill = Image("fill.png");
    cx = Window.GetWidth() / 2;
    cy = Window.GetHeight() / 2;
    track_sprite = Sprite(track);
    track_sprite.SetPosition(cx - track.GetWidth() / 2, cy + 20, 1);
    bar = Sprite();
    bar.SetPosition(cx - track.GetWidth() / 2, cy + 20, 2);
    fun progress(duration, progress) {
      bar.SetImage(fill.Scale(Math.Max(1, track.GetWidth() * progress), fill.GetHeight()));
    }
    Plymouth.SetBootProgressFunction(progress);
    EOT
  '';

  rgb01 = n: let
    col = config.lib.stylix.colors;
    f = ch: lib.strings.floatToString (lib.toInt col."${n}-dec-${ch}" / 255.0);
  in "${f "r"}, ${f "g"}, ${f "b"}";
in {
  services.displayManager.sddm = {
    theme = "sddm-astronaut-theme";
    extraPackages = with pkgs.kdePackages; [qtsvg qtmultimedia qtvirtualkeyboard];
  };
  environment.systemPackages = [sddmTheme];

  boot = {
    plymouth = {
      enable = true;
      theme = "rice";
      themePackages = [plymouthTheme];
    };
    consoleLogLevel = 3;
    initrd.verbose = false;
    kernelParams = ["quiet" "udev.log_level=3"];
  };
}
