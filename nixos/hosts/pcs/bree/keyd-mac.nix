# Mac Cmd shortcuts on the Alt key (the key beside space).
# ScrollLock toggles it off for games.
{
  services.keyd.keyboards.default.settings = {
    main = {
      leftalt = "layer(mac)";
      scrolllock = "toggle(nomac)";
    };

    # Layer without a modifier: unlisted keys lose Alt, so list Alt chords.
    mac = {
      a = "C-a";
      # Insert chords copy/paste in terminals without sending SIGINT.
      c = "C-insert";
      v = "S-insert";
      x = "C-x";
      z = "C-z";
      s = "C-s";
      f = "C-f";
      t = "C-t";
      w = "C-w";
      q = "C-q";
      tab = "A-tab";
      f4 = "A-f4";
      space = "A-space";
    };

    nomac.leftalt = "layer(alt)";
  };
}
