{
  lib,
  pkgs,
  ...
}: let
  yeti = "usb-Blue_Microphones_Yeti_Stereo_Microphone_REV8-00";
  desk = "usb-GeneralPlus_USB_Audio_Device-00";
  arctis = "usb-SteelSeries_SteelSeries_Arctis_9_000000000000-00";

  yetiMic = "alsa_input.${yeti}.analog-stereo";
  deskOut = "alsa_output.${desk}.analog-stereo";
  arctisGame = "alsa_output.${arctis}.stereo-game";
  arctisMic = "alsa_input.${arctis}.mono-chat";

  # The dongle's nodes stay up while the headset is off.
  headsetFallback = pkgs.writeShellApplication {
    name = "headset-fallback";
    runtimeInputs = [pkgs.headsetcontrol pkgs.jq pkgs.pipewire pkgs.coreutils];
    text = ''
      set_default() {
        pw-metadata 0 "default.configured.audio.$1" "{\"name\":\"$2\"}" Spa:String:JSON >/dev/null
      }
      last=
      while true; do
        if headsetcontrol -b -o json 2>/dev/null |
          jq -e 'any(.devices[]; .battery.status | IN("BATTERY_AVAILABLE", "BATTERY_CHARGING"))' >/dev/null; then
          now=on
        else
          now=off
        fi
        if [[ -n $last && $now != "$last" ]]; then
          echo "headset $now"
          if [[ $now == on ]]; then
            set_default sink ${arctisGame}
            set_default source ${arctisMic}
          else
            set_default sink ${deskOut}
            set_default source ${yetiMic}
          fi
        fi
        last=$now
        sleep 5
      done
    '';
  };
in {
  services.pipewire.wireplumber.extraConfig = {
    bluetoothEnhancements."monitor.bluez.properties" = {
      "bluez5.enable-msbc" = true;
      "bluez5.enable-sbc-xq" = true;
      "bluez5.codecs" = ["sbc" "sbc_xq" "aac"];
    };

    "51-bree-audio"."monitor.alsa.rules" = let
      rule = name: update: {
        matches = [{"node.name" = name;}];
        actions.update-props = update;
      };
      card = name: {
        matches = [{"device.name" = name;}];
        actions.update-props."device.disabled" = true;
      };
    in [
      (card "alsa_card.pci-0000_08_00.1") # GPU HDMI
      (card "alsa_card.pci-0000_0a_00.4") # motherboard audio
      (rule "alsa_output.${yeti}.analog-stereo" {"node.disabled" = true;})
      (rule yetiMic {
        "node.description" = "Yeti";
        "priority.session" = 3000;
        "priority.driver" = 3000;
      })
      (rule deskOut {
        "node.description" = "Desk (Sennheiser / Speakers)";
        "priority.session" = 1500;
        "priority.driver" = 1500;
      })
      (rule "alsa_input.${desk}.mono-fallback" {"node.disabled" = true;})
      (rule arctisGame {
        "node.description" = "Arctis 9 Game";
        "priority.session" = 2000;
        "priority.driver" = 2000;
      })
      (rule "alsa_output.${arctis}.stereo-chat" {
        "node.description" = "Arctis 9 Chat";
        "priority.session" = 100;
        "priority.driver" = 100;
      })
      (rule arctisMic {
        "node.description" = "Arctis 9 Mic";
        "priority.session" = 1000;
        "priority.driver" = 1000;
      })
    ];
  };

  systemd.user.services.headset-fallback = {
    description = "Move audio off the Arctis 9 while it is powered off";
    wantedBy = ["wireplumber.service"];
    after = ["wireplumber.service"];
    serviceConfig = {
      ExecStart = lib.getExe headsetFallback;
      Restart = "on-failure";
    };
  };
}
