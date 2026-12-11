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

  headsetFallback = pkgs.writers.writePython3Bin "headset-fallback" {
    flakeIgnore = ["E501"];
  } (builtins.readFile ./headset-fallback.py);
in {
  services.pipewire.wireplumber.extraConfig = {
    bluetoothEnhancements."monitor.bluez.properties" = {
      "bluez5.enable-msbc" = true;
      "bluez5.enable-sbc-xq" = true;
      "bluez5.codecs" = ["sbc" "sbc_xq" "aac"];
    };

    # Call mode drops AirPods to 16 kHz mono.
    "52-bree-bluetooth"."wireplumber.settings"."bluetooth.autoswitch-to-headset-profile" = false;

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

  # WirePlumber keeps the last-picked default over a new device.
  services.pipewire.extraConfig.pipewire-pulse."92-switch-on-connect"."pulse.cmd" = [
    {
      cmd = "load-module";
      args = "module-switch-on-connect blocklist=hdmi|bluez_input";
    }
  ];

  # The dongle's nodes stay up while the headset is off.
  systemd.user.services.headset-fallback = {
    description = "Move audio off the Arctis 9 while it is powered off";
    wantedBy = ["wireplumber.service"];
    after = ["wireplumber.service"];
    path = [pkgs.pipewire];
    serviceConfig = {
      ExecStart = "${lib.getExe headsetFallback} ${arctisGame} ${arctisMic} ${deskOut} ${yetiMic}";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };
}
