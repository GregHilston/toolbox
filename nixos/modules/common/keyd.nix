# Caps Lock as the voice-input key (Linux half).
#
# keyd remaps Caps Lock at the evdev level to F18, held for as long as the key
# is down. Caps Lock never toggles caps. Handy binds that F18 as its
# push-to-talk key — the package itself is a GUI/per-user app, so it lives in
# ../home/default.nix behind the same custom.desktop.enable gate, per
# nixos/CLAUDE.md's app-placement rule.
#
# The macOS half is Karabiner-Elements + FluidVoice — see dot/karabiner/.
# Both platforms emit F18 for dictation. No tap = Escape on either: a tap/hold
# split delays every recording, and Escape has its own key.
#
# Gated on custom.desktop.enable (isengard, mines, bree): dictation needs a graphical
# session and audio, so the headless hosts and rohan's TTY writerdeck skip it.
#
# Only bree is verified; isengard and mines are untested.
# Hold-to-talk works on bree (Plasma Wayland). If a hold never stops
# recording on X11, switch Handy to toggle mode rather than chasing keyd.
{
  config,
  lib,
  ...
}:
lib.mkIf config.custom.desktop.enable {
  services.keyd = {
    enable = true;
    keyboards.default = {
      # The wildcard only matches devices keyd identifies as keyboards, so this
      # won't grab pointers.
      ids = ["*"];
      settings.main.capslock = "f18";
    };
  };
}
