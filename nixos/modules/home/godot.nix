# One Godot for every host; bump here.
{pkgs, ...}: {
  home.packages = [pkgs.godot_4_8];
}
