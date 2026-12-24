# Boot into a session when a monitor is connected but lists no modes.
# Hyprland aborts on such a monitor (hyprwm/Hyprland#16370).
{pkgs, ...}: {
  # Aquamarine skips the monitor, as if unplugged.
  nixpkgs.overlays = [
    (_: prev: {
      aquamarine = prev.aquamarine.overrideAttrs (old: {
        patches = (old.patches or []) ++ [./aquamarine-modeless.patch];
      });
    })
  ];

  # Kernels prefix a hand-written event's variables.
  services.udev.extraRules = ''
    SUBSYSTEM=="drm", ACTION=="change", ENV{SYNTH_ARG_HOTPLUG}=="1", ENV{HOTPLUG}="1"
  '';

  # A monitor that recovers by itself sends no hotplug.
  systemd.services.modeless-monitor = {
    description = "Re-probe connected monitors that list no modes";
    wantedBy = ["multi-user.target"];
    path = [pkgs.util-linux];
    serviceConfig.Restart = "on-failure";
    script = ''
      declare -A dark
      while sleep 30; do
        for c in /sys/class/drm/card*-*; do
          [ "$(cat "$c/status")" = connected ] || { unset "dark[$c]"; continue; }
          [ -n "$(cat "$c/modes")" ] || { dark[$c]=1; echo detect > "$c/status"; }
          [ -n "''${dark[$c]:-}" ] && [ -n "$(cat "$c/modes")" ] || continue
          echo "$c has modes again"
          echo "change $(uuidgen) HOTPLUG=1" > "$c/device/uevent"
          unset "dark[$c]"
        done
      done
    '';
  };
}
