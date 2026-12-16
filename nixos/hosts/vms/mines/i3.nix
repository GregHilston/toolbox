# Boot entry "i3": X11 + i3 for full-screen use in Fusion. X11 because
# vmware-user's clipboard only speaks X11 selections.
{
  lib,
  pkgs,
  vars,
  ...
}: {
  custom = {
    desktop.enable = true;
    desktop.plasma.enable = false;
    theme.scheme = "tokyo-night-dark";
  };

  services = {
    xserver = {
      enable = true;
      windowManager.i3.enable = true;
      displayManager.lightdm.enable = true;
      # macOS locks the host; blanking here only gets in the way.
      serverFlagsSection = ''
        Option "BlankTime" "0"
        Option "StandbyTime" "0"
        Option "SuspendTime" "0"
        Option "OffTime" "0"
      '';
    };
    displayManager = {
      defaultSession = "none+i3";
      autoLogin = {
        enable = true;
        user = vars.user.name;
      };
    };
  };

  # nh reads this: `just deploy` from i3 stays in i3.
  environment.etc.specialisation.text = "i3";

  boot.kernelModules = ["vmwgfx"];

  # Upstream mounts it as fuse 2, gone from nixpkgs; file drag-and-drop only.
  systemd.units."run-vmblock\\x2dfuse.mount".enable = lib.mkForce false;
  hardware.graphics.enable = true;

  # bree's wallpaper; the repo default is the cabin.
  stylix.image = lib.mkForce ../../pcs/bree/wallpapers/deep-blue-nebula.jpg;

  stylix.cursor = {
    package = pkgs.bibata-cursors;
    name = "Bibata-Modern-Classic";
    size = 48;
  };

  home-manager.users.${vars.user.name} = {config, ...}: let
    mod = "Mod1";
    workspaces = lib.range 1 9;

    # Outputs in preference order, so one monitor still holds every workspace.
    outputsOf = n:
      if n <= 2
      then ["Virtual-1"]
      else if n <= 7
      then ["Virtual-2" "Virtual-1"]
      else ["Virtual-3" "Virtual-2" "Virtual-1"];

    dirs = {
      h = "left";
      j = "down";
      k = "up";
      l = "right";
      Left = "left";
      Down = "down";
      Up = "up";
      Right = "right";
    };
  in {
    custom.programs.vscode.enable = false;
    # The Mac's FluidVoice types into the VM.
    services.handy.enable = false;

    xsession = {
      enable = true;
      windowManager.i3 = {
        enable = true;
        config = {
          modifier = mod;
          terminal = "ghostty";
          menu = "dmenu_run";
          floating.modifier = mod;
          gaps = {
            inner = 5;
            outer = 5;
          };

          keybindings =
            {
              "${mod}+Return" = "exec ghostty";
              "Mod4+Return" = "exec ghostty";
              "${mod}+d" = "exec dmenu_run";
              "Mod4+space" = "exec dmenu_run";
              "${mod}+Shift+q" = "kill";
              "${mod}+f" = "fullscreen toggle";
              "${mod}+slash" = "layout toggle split";
              "${mod}+comma" = "layout tabbed";
              "${mod}+b" = "split h";
              "${mod}+v" = "split v";
              "${mod}+Shift+space" = "floating toggle";
              "${mod}+Tab" = "workspace back_and_forth";
              "${mod}+Shift+Tab" = "move workspace to output next";
              "${mod}+Shift+semicolon" = ''mode "service"'';
              # i3 skips the axis with no split.
              "${mod}+minus" = "resize shrink width 50 px; resize shrink height 50 px";
              "${mod}+equal" = "resize grow width 50 px; resize grow height 50 px";
              "${mod}+Shift+equal" = "exec --no-startup-id ${lib.getExe pkgs.i3-balance-workspace}";
              "${mod}+Shift+c" = "reload";
              "${mod}+Shift+r" = "restart";
              "${mod}+Shift+e" = "exec i3-nagbar -t warning -m 'Exit i3?' -B 'Yes' 'i3-msg exit'";
            }
            // lib.listToAttrs (lib.concatMap (n: [
                (lib.nameValuePair "${mod}+${toString n}" "workspace number ${toString n}")
                (lib.nameValuePair "${mod}+Shift+${toString n}" "move container to workspace number ${toString n}")
              ])
              workspaces)
            // lib.concatMapAttrs (key: d: {
              "${mod}+${key}" = "focus ${d}";
              "${mod}+Shift+${key}" = "move ${d}";
            })
            dirs;

          modes.service = {
            f = "floating toggle; mode default";
            Escape = "mode default";
          };

          workspaceOutputAssign =
            map (n: {
              workspace = toString n;
              output = outputsOf n;
            })
            workspaces;

          bars = [
            ({statusCommand = "${pkgs.i3status}/bin/i3status";}
              // config.stylix.targets.i3.exportedBarConfig)
          ];
        };
      };
    };

    # 1.5x of 96 on Fusion's 2x Retina framebuffer.
    xresources.properties."Xft.dpi" = 144;
  };
}
