# based on these two references:
# 1. https://github.com/namishh/crystal/blob/main/home/namish/conf/browsers/firefox/default.nix
# 2. https://github.com/gvolpe/nix-config/blob/master/home/programs/firefox/default.nix
{pkgs, ...}: {
  programs.firefox = {
    enable = true;
    # Pin the profile location. home-manager is migrating the default from
    # ".mozilla/firefox" to "$XDG_CONFIG_HOME/mozilla/firefox"; keep the legacy
    # path so existing profiles (history/cookies/extensions state) aren't orphaned.
    configPath = ".mozilla/firefox";
    profiles = {
      default = {
        id = 0;
        name = "default";
        isDefault = true;
        settings = {
          "browser.startup.homepage" = "https://google.com";

          "toolkit.legacyUserProfileCustomizations.stylesheets" = true;
          "general.smoothScroll" = true;
          "layers.acceleration.force-enabled" = true;
          "media.av1.enabled" = false;
          "media.ffmpeg.vaapi.enabled" = true;
          "media.hardware-video-decoding.force-enabled" = true;
          "media.rdd-ffmpeg.enabled" = true;
          "widget.dmabuf.force-enabled" = true;
          "widget.use-xdg-desktop-portal" = true;
          # Else Firefox installs declared add-ons disabled.
          "extensions.autoDisableScopes" = 0;
          "extensions.pocket.enabled" = false;
          "extensions.pocket.onSaveRecs" = false;
        };
        search = {
          force = true;
          default = "google";
          order = ["google"];
          engines = {
            "Nix Packages" = {
              urls = [
                {
                  template = "https://search.nixos.org/packages";
                  params = [
                    {
                      name = "type";
                      value = "packages";
                    }
                    {
                      name = "query";
                      value = "{searchTerms}";
                    }
                  ];
                }
              ];
              icon = "''${pkgs.nixos-icons}/share/icons/hicolor/scalable/apps/nix-snowflake.svg";
              definedAliases = ["@np"];
            };
            "bing".metaData.hidden = true;
            "google".metaData.alias = "@g"; # builtin engines only support specifying one additional alias
          };
        };

        extensions.packages = with pkgs.nur.repos.rycee.firefox-addons; [
          vimium
          ublock-origin
          sponsorblock
          darkreader

          # templates: obsidian-clipper/ at the repo root
          web-clipper-obsidian
        ];
      };
    };
  };
}
