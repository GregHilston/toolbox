# Super as the Mac's Cmd key.
_: let
  ctrl = keys:
    builtins.listToAttrs (map (k: {
        name = k;
        value = "C-${k}";
      })
      keys);
  passThrough = mods:
    builtins.listToAttrs (map (k: {
      name = k;
      value = "${mods}${k}";
    }) ["left" "right" "up" "down" "h" "j" "k" "l"]);
in {
  services.keyd.keyboards.default.settings = {
    # b, g, k are zellij and shell keys.
    meta =
      ctrl ["a" "d" "f" "l" "n" "o" "p" "q" "r" "s" "t" "w" "x" "z" "minus" "equal" "0"]
      // {
        # Keeps Ghostty's Ctrl+C as SIGINT.
        c = "C-insert";
        v = "S-insert";
        left = "home";
        right = "end";
        up = "C-home";
        down = "C-end";
        backspace = "macro(S-home backspace)";
      };
    # Shift carries through; Hyprland needs these.
    "meta+shift".q = "M-S-q";
    # Alt pane keys, as on the Macs.
    "meta+alt" = passThrough "M-A-";
    "meta+alt+shift" = passThrough "M-A-S-";
    "control+meta" = {
      q = "C-M-q";
      v = "C-M-v";
      s = "C-M-s";
      p = "C-M-p";
      w = "C-M-w";
    };
  };
}
