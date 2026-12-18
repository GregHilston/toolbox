# Google Messages and Fi web calls as app windows. KDE Connect
# (../common/desktop.nix) has no RCS and can't answer calls; these can.
{pkgs, ...}: let
  webApp = name: url: {
    inherit name;
    exec = "${pkgs.chromium}/bin/chromium --app=${url}";
    icon = "internet-chat";
    categories = ["Network" "Chat"];
  };
in {
  xdg.desktopEntries = {
    google-messages = webApp "Messages" "https://messages.google.com/web";
    fi-web-calls = webApp "Fi Calls" "https://messages.google.com/fiwebcalls";
  };
}
